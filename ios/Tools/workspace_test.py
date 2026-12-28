#!/usr/bin/env python3
"""Workspace end to end in the iOS Simulator or the Mac app, without touching the screen.

Drives the app through ios/Sources/App/WorkspaceTestHooks.swift, which is inert unless
the app is launched with PSCALI_WORKSPACE_TEST=1. This script does that. Commands typed
into a session write files under ~ (the container's Documents/home), so a pass means the
right shell really ran the command, not only that a view exists.

Usage:
  ios/Tools/workspace_test.py --app <PSCAL.app> --device <simulator UDID> [--out DIR]
  ios/Tools/workspace_test.py --app <PSCAL.app> --platform mac [--out DIR]

On a Mac the app (a Debug build, for the pictures) runs behind whatever is on the screen, as a
copy with a name and a folder of its own, so the user's settings and files are left alone. It
needs a login at the screen, and no permissions. --only runs some of the parts.

Exit status 0 when every check passed; each failure is printed. A simulator that is not
booted is booted, and it is shut down again at the end.
"""

import argparse
import json
import os
import shutil
import signal
import struct
import subprocess
import sys
import tempfile
import time
import wave
import zlib

BUNDLE = "com.pscal.PSCAL"
NOTIFY = "com.pscal.PSCAL.workspace-test"
LAUNCH_ATTEMPTS = 5


def run(*cmd, check=True, env=None):
    result = subprocess.run(cmd, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, env=env)
    if check and result.returncode != 0:
        raise RuntimeError("%s failed (%d): %s" % (" ".join(cmd), result.returncode, result.stdout))
    return result.stdout.strip()


class App:
    def __init__(self, udid, app_path, out_dir):
        self.udid = udid
        self.app_path = app_path
        self.out_dir = out_dir
        self.seq = 0
        self.data = None
        self.started = time.strftime("%Y-%m-%d %H:%M:%S")

    def simctl(self, *args, **kw):
        return run("xcrun", "simctl", *args, **kw)

    def boot(self):
        self.simctl("bootstatus", self.udid, "-b")

    def shutdown(self):
        self.simctl("shutdown", self.udid, check=False)

    def install(self):
        self.simctl("uninstall", self.udid, BUNDLE, check=False)
        time.sleep(4)
        self.simctl("install", self.udid, self.app_path)
        # A location dialog would keep the app inactive, and so without a first responder.
        self.simctl("privacy", self.udid, "grant", "location-always", BUNDLE, check=False)
        # The last line: xcrun can print notices of its own first (an Xcode component it wants to install).
        self.data = self.simctl("get_app_container", self.udid, BUNDLE, "data").splitlines()[-1]

    def launch(self, hooks=True):
        env = dict(os.environ)
        if hooks:
            env["SIMCTL_CHILD_PSCALI_WORKSPACE_TEST"] = "1"
        for attempt in range(1, LAUNCH_ATTEMPTS + 1):
            self.terminate()
            before = {pid for pid, _, _ in self.web_helpers()}
            ready = os.path.join(self.hook_dir, "ready.json")
            if os.path.exists(ready):
                os.remove(ready)
            launched = self.simctl("launch", "--terminate-running-process", self.udid, BUNDLE, env=env)
            missing = self.missing_web_helpers(int(launched.rsplit(":", 1)[1]), before)
            if not missing:
                return
            print("  WebKit's %s did not start in the simulator (launch %d of %d)"
                  % (" and ".join(missing), attempt, LAUNCH_ATTEMPTS), flush=True)
        raise RuntimeError("WebKit does not start in this simulator, which says nothing about the app")

    @staticmethod
    def web_helpers():
        """(pid, parent, name) of WebKit's helper processes in all simulators."""
        rows = [line.split(None, 2) for line in run("ps", "-Ao", "pid=,ppid=,comm=").splitlines()]
        return [(int(pid), int(parent), os.path.basename(path)) for pid, parent, path in rows
                if os.path.basename(path).startswith("com.apple.WebKit.")]

    def missing_web_helpers(self, app_pid, before, timeout=20):
        """Which of the two processes behind every page never came up with the app.

        On some hosts a simulator's WebKit processes die as they launch, for hours at a time, and
        after two such launches WebKit can take a dead one for running until the app ends. Without
        the GPU process pages stay blank, and without the Networking one an http page loads for
        ever, though neither has to do with the app. WebKit itself notices the first after 15 s."""
        parent = run("ps", "-o", "ppid=", "-p", str(app_pid), check=False).strip()
        wanted = ("com.apple.WebKit.Networking", "com.apple.WebKit.GPU")
        deadline = time.time() + timeout
        last = set()
        while True:
            now = {(pid, name) for pid, its_parent, name in self.web_helpers()
                   if str(its_parent) == parent and pid not in before}
            # One that's dying at launch is gone by the next look.
            up = {name for _, name in now & last}
            missing = [name for name in wanted if name not in up]
            if not missing or time.time() >= deadline:
                return missing
            last = now
            time.sleep(0.5)

    def failed_web_launches(self):
        """How many of WebKit's processes failed to launch for the app in this run. A page that
        needed one can hang or go blank, and WebKit doesn't always tell the app."""
        logged = self.simctl("spawn", self.udid, "log", "show", "--style", "compact", "--start", self.started, "--predicate",
                             'process == "PSCAL" AND subsystem == "com.apple.WebKit" '
                             'AND eventMessage BEGINSWITH "Error launching process"', check=False)
        return sum("Error launching process" in line for line in logged.splitlines() if "PSCAL[" in line)

    def terminate(self):
        self.simctl("terminate", self.udid, BUNDLE, check=False)

    @property
    def hook_dir(self):
        return os.path.join(self.data, "tmp", "workspace-test")

    @property
    def home(self):
        return os.path.join(self.data, "Documents", "home")

    def wait_ready(self, timeout=60):
        deadline = time.time() + timeout
        ready = os.path.join(self.hook_dir, "ready.json")
        while time.time() < deadline:
            if os.path.exists(ready):
                return True
            time.sleep(0.25)
        return False

    def send(self, verb, rest="", timeout=20):
        self.seq += 1
        line = "%d %s %s\n" % (self.seq, verb, rest)
        os.makedirs(self.hook_dir, exist_ok=True)
        tmp = os.path.join(self.hook_dir, "cmd.tmp")
        with open(tmp, "w") as handle:
            handle.write(line)
        os.replace(tmp, os.path.join(self.hook_dir, "cmd.txt"))
        self.notify()
        result = os.path.join(self.hook_dir, "result-%d.json" % self.seq)
        deadline = time.time() + timeout
        while time.time() < deadline:
            if os.path.exists(result):
                with open(result) as handle:
                    return json.load(handle)
            time.sleep(0.1)
        return None

    def notify(self):
        self.simctl("spawn", self.udid, "notifyutil", "-p", NOTIFY)

    def dump(self):
        return self.send("dump")

    def clean_up(self):
        self.terminate()

    def screenshot(self, name):
        if self.out_dir:
            self.simctl("io", self.udid, "screenshot", os.path.join(self.out_dir, name + ".png"), check=False)

    def wait_file(self, name, tab=None, command=None, timeout=45):
        """Waits for ~/name, typing the command again every 15 s if the shell wasn't ready."""
        path = os.path.join(self.home, name)
        deadline = time.time() + timeout
        next_type = 0
        while time.time() < deadline:
            if os.path.exists(path) and os.path.getsize(path) > 0:
                time.sleep(0.2)
                with open(path) as handle:
                    return handle.read().strip()
            if command and time.time() >= next_type:
                self.send("type", "%s %s\\n" % (tab, command))
                next_type = time.time() + 15
            time.sleep(0.25)
        return None

    def clear_file(self, name):
        path = os.path.join(self.home, name)
        if os.path.exists(path):
            os.remove(path)


class MacApp(App):
    """The Mac app, here. Its settings go by its name, so the copy has another."""

    NAME = "com.pscal.PSCAL.workspacetest"

    def __init__(self, app_path, out_dir):
        super().__init__(None, app_path, out_dir)
        self.pid = None
        self.work = os.path.realpath(tempfile.mkdtemp(prefix="workspace-mac-"))

    def boot(self):
        pass

    def shutdown(self):
        pass

    def install(self):
        self.data = os.path.join(self.work, "folder")
        os.makedirs(os.path.join(self.data, "tmp"))
        copy = os.path.join(self.work, "PSCAL.app")
        run("cp", "-R", self.app_path, copy)
        run("/usr/libexec/PlistBuddy", "-c", "Set :CFBundleIdentifier " + self.NAME, copy + "/Contents/Info.plist")
        # Not with the hardened runtime: signed by nobody, it won't load a Debug build's own library.
        run("codesign", "-f", "-s", "-", copy)
        self.app_path = copy
        self.forget_settings()
        # Two sessions from the start would shift every count.
        run("defaults", "write", self.NAME, "com.pscal.terminal.initialTabCount", "-int", "1")

    def forget_settings(self):
        run("defaults", "delete", self.NAME, check=False)

    def running(self):
        listed = run("pgrep", "-f", self.app_path + "/Contents/MacOS/PSCAL", check=False)
        return {int(pid) for pid in listed.split()}

    def launch(self, hooks=True):
        self.terminate()
        ready = os.path.join(self.hook_dir, "ready.json")
        if os.path.exists(ready):
            os.remove(ready)
        run("open", "-g", "-n", "--env", "PSCAL_MAC_FOLDER=" + self.data,
            *(("--env", "PSCALI_WORKSPACE_TEST=1") if hooks else ()),
            # To look into a crash, such as NSZombieEnabled=YES.
            *(word for item in os.environ.get("WORKSPACE_TEST_ENV", "").split() for word in ("--env", item)),
            "--stderr", os.path.join(self.out_dir, "app.err"), self.app_path,
            "--args", "-com.pscal.welcome.seen", "YES")
        deadline = time.time() + 20
        while time.time() < deadline and not self.pid:
            self.pid = min(self.running(), default=None)
            time.sleep(0.1)
        if not self.pid:
            raise RuntimeError("the app did not start")

    def terminate(self):
        """As iOS ends an app, without notice."""
        if self.pid is None:
            return
        try:
            os.kill(self.pid, signal.SIGKILL)
            deadline = time.time() + 10
            while time.time() < deadline:
                os.kill(self.pid, 0)
                time.sleep(0.1)
        except ProcessLookupError:
            pass
        self.pid = None

    def failed_web_launches(self):
        return 0

    def notify(self):
        run("notifyutil", "-p", NOTIFY)

    def screenshot(self, name):
        self.send("picture", os.path.join(self.out_dir, name + ".png"))

    def clean_up(self):
        self.terminate()
        self.forget_settings()
        shutil.rmtree(self.work, ignore_errors=True)


class Results:
    def __init__(self):
        self.failures = []
        self.passed = 0

    def check(self, name, ok, detail=""):
        if ok:
            self.passed += 1
            print("PASS", name, flush=True)
        else:
            self.failures.append(name)
            print("FAIL", name, detail, flush=True)
        return ok


def wait_for(app, predicate, timeout=20):
    deadline = time.time() + timeout
    last = None
    while time.time() < deadline:
        last = app.dump()
        if last and predicate(last):
            return last
        time.sleep(0.3)
    return last


def page_has(app, tab, text, timeout=15):
    """Whether that session's page gets this text, and what the page has: "N rows", and the last of them without
    the blanks at their ends."""
    deadline = time.time() + timeout
    while True:
        app.send("page-text", tab)
        shown = wait_for(app, lambda d: d["pageText"], timeout=5)["pageText"]
        shown = "\n".join(row.rstrip(" ") for row in shown.split("\n"))
        if text in shown or time.time() > deadline:
            return text in shown, shown
        time.sleep(0.5)


def check_output(app, results, tab, which, meanwhile=None):
    """A terminal that was out of sight has what was printed meanwhile, and gets what is printed from now on."""
    if meanwhile:
        found, shown = page_has(app, tab, meanwhile)
        results.check("%s has what was printed meanwhile" % which, found, shown[-300:])
    number = results.passed
    app.send("type", "%s echo no''w-%d\\n" % (tab, number))
    found, shown = page_has(app, tab, "now-%d" % number)
    results.check("%s gets what is printed now" % which, found, shown[-300:])


def lose_page(app, results, tab, which):
    """Until the next page is up nothing may ask: WebKit doesn't answer for one that is gone."""
    app.send("lose-page", tab)
    gone = wait_for(app, lambda d: not tab_info(d, tab).get("loaded"))
    back = wait_for(app, lambda d: tab_info(d, tab).get("loaded"))
    results.check("%s is lost, and another is loaded" % which, not tab_info(gone, tab).get("loaded")
                  and tab_info(back, tab).get("loaded"), back)


def tab_info(dump, tab_id):
    for tab in dump["tabs"]:
        if tab["id"] == tab_id:
            return tab
    return {}


def window_info(dump, window_id):
    for window in dump.get("windows", []):
        if window["id"] == window_id:
            return window
    return {}


def hosted_info(window, tab_id):
    for tab in window.get("tabs", []):
        if tab["id"] == tab_id:
            return tab
    return {}


def size_of(app, tab, name):
    app.clear_file(name)
    text = app.wait_file(name, tab, "stty size > ~/%s" % name)
    if not text:
        return None
    parts = text.split()
    return (int(parts[0]), int(parts[1])) if len(parts) == 2 else None


def page_in_place(info):
    """Whether a terminal's page is where its host shows it, and its grid is for the host's size."""
    page = info.get("page")
    if not page:
        return False
    near = lambda a, b: all(abs(x - y) < 1 for x, y in zip(a, b))
    return near(page["offset"], (0, 0)) and near(page["size"], page["host"]) and near(page["measured"], page["host"])


def check_page(app, results, tab, where):
    """A page out of place shows no new output, though the shell behind it goes on running."""
    time.sleep(1)
    dump = wait_for(app, lambda d: page_in_place(tab_info(d, tab)), 5)
    info = tab_info(dump, tab)
    results.check("the page is in place and its grid fits %s" % where, page_in_place(info), info)


def run_tests(app, results):
    app.launch()
    results.check("hooks answer", app.wait_ready(), "no ready.json")
    first = wait_for(app, lambda d: d.get("mode") == "tabs" and d["tabs"])
    results.check("starts in tabs", first and first["mode"] == "tabs", first)
    root_tab = first["tabs"][0]["id"]

    # Into Workspace: the root session gets a window and keeps running.
    app.send("workspace")
    dump = wait_for(app, lambda d: len(d.get("windows", [])) == 1 and tab_info(d, root_tab).get("webAttached"))
    results.check("root session gets a window", dump and len(dump.get("windows", [])) == 1, dump)
    root_win = dump["windows"][0]["id"]
    results.check("root window has no close button", not window_info(dump, root_win)["closable"])
    dump = wait_for(app, lambda d: d.get("keyInputFocused"))
    results.check("root terminal takes the keyboard", dump and dump["keyInputFocused"], dump)
    root_pid = app.wait_file("wt_root.pid", root_tab, "echo $$ > ~/wt_root.pid")
    results.check("root shell runs commands", bool(root_pid), root_pid)

    # A second window: both on screen, one with the keyboard.
    app.send("open-terminal")
    dump = wait_for(app, lambda d: len(d.get("windows", [])) == 2 and len(d["tabs"]) == 2)
    results.check("New Terminal opens a window", dump and len(dump.get("windows", [])) == 2, dump)
    other_tab = [t["id"] for t in dump["tabs"] if t["id"] != root_tab][0]
    other_win = [w["id"] for w in dump["windows"] if w["id"] != root_win][0]
    dump = wait_for(app, lambda d: tab_info(d, root_tab).get("webAttached") and tab_info(d, other_tab).get("webAttached")
                    and tab_info(d, other_tab).get("loaded"))
    results.check("both terminals stay attached", dump and tab_info(dump, root_tab).get("webAttached")
                  and tab_info(dump, other_tab).get("webAttached"), dump)
    results.check("new window has the keyboard", window_info(dump, other_win).get("focused")
                  and dump["selectedId"] == other_tab
                  and not hosted_info(window_info(dump, root_win), root_tab).get("focused"), dump)
    results.check("new window is in front", window_info(dump, other_win).get("front"), dump)
    other_pid = app.wait_file("wt_other.pid", other_tab, "echo $$ > ~/wt_other.pid")
    results.check("second shell runs commands", bool(other_pid), other_pid)
    results.check("the shells are different", other_pid != root_pid, (root_pid, other_pid))
    app.screenshot("two-windows")

    # A session behind another still runs and its grid follows its own window.
    late = app.wait_file("wt_root2", root_tab, "echo behind > ~/wt_root2")
    results.check("a window behind another keeps running", late == "behind", late)
    root_size = size_of(app, root_tab, "wt_root.size")
    app.send("frame", "%d 0.05 0.5 0.45 0.3" % other_win)
    time.sleep(1.5)
    small = size_of(app, other_tab, "wt_other.small")
    app.send("frame", "%d 0.05 0.1 0.9 0.5" % other_win)
    # Up to a few seconds on a busy host.
    for _ in range(5):
        time.sleep(1.5)
        large = size_of(app, other_tab, "wt_other.large")
        if small and large and large[1] > small[1]:
            break
    results.check("resizing a window resizes its terminal", small and large and large[1] > small[1], (small, large))
    root_size2 = size_of(app, root_tab, "wt_root.size2")
    results.check("the other terminal keeps its size", root_size == root_size2, (root_size, root_size2))

    # Focus moves with the window.
    app.send("focus", str(root_win))
    dump = wait_for(app, lambda d: d["selectedId"] == root_tab and window_info(d, root_win).get("front"))
    results.check("focus brings a window forward", dump and dump["selectedId"] == root_tab
                  and window_info(dump, root_win).get("focused") and not window_info(dump, other_win).get("focused"), dump)
    dump = wait_for(app, lambda d: d.get("keyInputFocused"))
    results.check("the focused terminal has the keyboard", dump and dump["keyInputFocused"], dump)
    app.send("focus-desktop")
    dump = wait_for(app, lambda d: not d.get("keyInputFocused") and not any(w["focused"] for w in d["windows"]))
    results.check("a tap on the desktop takes the keyboard away", dump and not dump["keyInputFocused"], dump)
    still = app.wait_file("wt_root3", root_tab, "echo unfocused > ~/wt_root3")
    results.check("nothing focused, sessions still run", still == "unfocused", still)

    # Tabs in a window.
    app.send("new-tab", str(other_win))
    dump = wait_for(app, lambda d: len(window_info(d, other_win).get("tabs", [])) == 2)
    results.check("New Tab adds to the window", dump and len(window_info(dump, other_win).get("tabs", [])) == 2
                  and len(dump["windows"]) == 2, dump)
    tab3 = window_info(dump, other_win)["selectedTab"]
    results.check("the new tab is selected", tab3 not in (root_tab, other_tab) and dump["selectedId"] == tab3, dump)
    dump = wait_for(app, lambda d: tab_info(d, tab3).get("webAttached") and not tab_info(d, other_tab).get("webAttached"))
    results.check("only the shown tab is attached", dump and tab_info(dump, tab3).get("webAttached")
                  and not tab_info(dump, other_tab).get("webAttached")
                  and not hosted_info(window_info(dump, other_win), other_tab).get("visible"), dump)
    hidden = app.wait_file("wt_hidden", other_tab, "echo hidden > ~/wt_hidden")
    results.check("a hidden tab keeps running", hidden == "hidden", hidden)
    app.send("select-tab", "%d 0" % other_win)
    dump = wait_for(app, lambda d: tab_info(d, other_tab).get("webAttached") and d["selectedId"] == other_tab)
    results.check("selecting a tab shows it", dump and dump["selectedId"] == other_tab
                  and tab_info(dump, other_tab).get("webAttached"), dump)
    check_output(app, results, other_tab, "a tab shown again", "echo hidden > ~/wt_hidden")
    app.send("close-tab", tab3)
    dump = wait_for(app, lambda d: len(window_info(d, other_win).get("tabs", [])) == 1 and len(d["tabs"]) == 2)
    results.check("closing a tab keeps the window", dump and len(dump["windows"]) == 2
                  and len(dump["tabs"]) == 2, dump)

    # Zoom and back.
    before = window_info(app.dump(), other_win)["frame"]
    app.send("zoom", str(other_win))
    dump = wait_for(app, lambda d: window_info(d, other_win).get("zoomed"))
    surface = dump["surface"]
    frame = window_info(dump, other_win)["frame"]
    results.check("zoom fills the desktop", frame[2] == surface[0] and abs(frame[1] + frame[3] - surface[1]) < 1, (frame, surface))
    app.send("zoom", str(other_win))
    dump = wait_for(app, lambda d: not window_info(d, other_win).get("zoomed"))
    results.check("zoom comes back", window_info(dump, other_win)["frame"] == before, (before, window_info(dump, other_win)))

    # Ending a shell closes its tab, and the window with its last one.
    app.send("type", "%s exit\\n" % other_tab)
    dump = wait_for(app, lambda d: len(d.get("windows", [])) == 1, timeout=30)
    results.check("exit closes the window", dump and len(dump.get("windows", [])) == 1 and len(dump["tabs"]) == 1, dump)
    results.check("focus falls back to what is left", dump and dump["selectedId"] == root_tab
                  and window_info(dump, root_win).get("focused"), dump)

    # The window's × ends the session.
    app.send("open-terminal")
    dump = wait_for(app, lambda d: len(d.get("windows", [])) == 2)
    closing = [w["id"] for w in dump["windows"] if w["id"] != root_win][0]
    app.send("close", str(closing))
    dump = wait_for(app, lambda d: len(d.get("windows", [])) == 1 and len(d["tabs"]) == 1)
    results.check("the window's close ends its session", dump and len(dump["tabs"]) == 1, dump)

    # Back and forth: moving between tabs and Workspace must not stop a session's output. There is
    # more of it than a screen holds, so that the page's host is scrolled when the page moves in.
    text = app.wait_file("wt_filled", root_tab, "seq 1 200; echo f > ~/wt_filled")
    results.check("the terminal has scrollback", text == "f", text)
    check_page(app, results, root_tab, "in Workspace")
    for round_number in range(3):
        app.send("tabs")
        dump = wait_for(app, lambda d: d["mode"] == "tabs" and tab_info(d, root_tab).get("webAttached"))
        results.check("back to tabs %d" % round_number, dump and dump["mode"] == "tabs", dump)
        name = "wt_tabs%d" % round_number
        text = app.wait_file(name, root_tab, "echo t > ~/%s" % name)
        results.check("the session runs in tabs %d" % round_number, text == "t", text)
        check_page(app, results, root_tab, "in tabs %d" % round_number)
        app.send("workspace")
        dump = wait_for(app, lambda d: d["mode"] == "workspace" and len(d.get("windows", [])) == 1
                        and tab_info(d, root_tab).get("webAttached"))
        results.check("into Workspace %d" % round_number, dump and dump["mode"] == "workspace", dump)
        name = "wt_ws%d" % round_number
        text = app.wait_file(name, root_tab, "echo w > ~/%s" % name)
        results.check("the session runs in Workspace %d" % round_number, text == "w", text)
        check_page(app, results, root_tab, "in Workspace %d" % round_number)
    app.screenshot("after-round-trips")

    run_desktop_tests(app, results, root_tab, root_win_after_round_trips(app, root_tab))


def root_win_after_round_trips(app, root_tab):
    dump = app.dump()
    for window in dump.get("windows", []):
        if hosted_info(window, root_tab):
            return window["id"]
    return None


def run_desktop_tests(app, results, root_tab, root_win):
    """Virtual Desktops, the Desktops applet, and an arrangement across a relaunch."""
    app.send("desktops", "3")
    dump = wait_for(app, lambda d: d.get("desktopCount") == 3)
    results.check("Desktops can be added", dump and dump["desktopCount"] == 3, dump)
    results.check("the active Desktop stays put", dump and dump["activeDesktop"] == 0, dump)

    # A window on another Desktop: hidden, detached, still running.
    app.send("open-terminal")
    dump = wait_for(app, lambda d: len(d.get("windows", [])) == 2)
    other_win = [w["id"] for w in dump["windows"] if w["id"] != root_win][0]
    other_tab = window_info(dump, other_win)["selectedTab"]
    app.send("assign", "%d 1" % other_win)
    dump = wait_for(app, lambda d: window_info(d, other_win).get("hidden"))
    results.check("assigning to another Desktop hides a window", dump and window_info(dump, other_win).get("hidden")
                  and window_info(dump, other_win).get("desktop") == 1, dump)
    results.check("focus falls back on this Desktop", dump and window_info(dump, root_win).get("focused")
                  and dump["selectedId"] == root_tab, dump)
    dump = wait_for(app, lambda d: not tab_info(d, other_tab).get("webAttached"))
    results.check("a window on another Desktop detaches its terminal", dump
                  and not tab_info(dump, other_tab).get("webAttached"), dump)
    text = app.wait_file("wt_desk_hidden", other_tab, "echo hidden > ~/wt_desk_hidden")
    results.check("a session on another Desktop keeps running", text == "hidden", text)

    app.send("switch", "1")
    dump = wait_for(app, lambda d: d.get("activeDesktop") == 1 and not window_info(d, other_win).get("hidden"))
    results.check("switching shows that Desktop's windows", dump and not window_info(dump, other_win)["hidden"]
                  and window_info(dump, root_win)["hidden"], dump)
    results.check("switching focuses that Desktop's window", dump and window_info(dump, other_win).get("focused")
                  and dump["selectedId"] == other_tab, dump)
    dump = wait_for(app, lambda d: tab_info(d, other_tab).get("webAttached") and tab_info(d, other_tab).get("loaded"))
    results.check("its terminal attaches again", dump and tab_info(dump, other_tab).get("webAttached"), dump)
    check_output(app, results, other_tab, "a terminal back from another Desktop", "echo hidden > ~/wt_desk_hidden")
    app.screenshot("desktop-2")

    # More than is held for a page that nobody sees. The end of it counts, and has to be there once.
    app.clear_file("wt_flood")
    app.send("type", "%s clear; seq 100000000 100300000; echo flooded > ~/wt_flood\\n" % root_tab)
    flood = app.wait_file("wt_flood", timeout=120)
    results.check("a hidden session prints 3 MB", flood == "flooded", flood)

    app.send("switch", "2")
    dump = wait_for(app, lambda d: d.get("activeDesktop") == 2)
    results.check("an empty Desktop has nothing focused", dump and not any(w["focused"] for w in dump["windows"])
                  and not dump.get("keyInputFocused"), dump)
    app.send("select-session", root_tab)
    dump = wait_for(app, lambda d: d.get("activeDesktop") == 0)
    results.check("selecting a session goes to its Desktop", dump and dump["activeDesktop"] == 0
                  and window_info(dump, root_win).get("focused"), dump)
    found, shown = page_has(app, root_tab, "\n100300000\n")
    results.check("the end of a flood is on its page once", found and shown.count("\n100300000\n") == 1, shown[-300:])
    check_output(app, results, root_tab, "a terminal after a flood")
    row = next((row for row in page_has(app, root_tab, "")[1].split("\n") if "echo no''w" in row), "")
    results.check("the prompt after it has the cursor", row and "    " not in row.rstrip(), row)

    # The system can end a page's process, seen or not. The page that comes in its place has what was on it.
    if "usage" in app.send("lose-page").get("error", ""):
        for tab in root_tab, other_tab:
            app.send("type", "%s clear; echo ke''pt-%s\\n" % (tab, tab))
            page_has(app, tab, "kept-%s" % tab)
        lose_page(app, results, other_tab, "a page on another Desktop")
        lose_page(app, results, root_tab, "a page in sight")
        check_output(app, results, root_tab, "the page after one in sight", "kept-%s" % root_tab)
        app.send("switch", "1")
        wait_for(app, lambda d: tab_info(d, other_tab).get("webAttached") and tab_info(d, other_tab).get("loaded"))
        check_output(app, results, other_tab, "the page after one on another Desktop", "kept-%s" % other_tab)
        app.send("switch", "0")
        wait_for(app, lambda d: d.get("activeDesktop") == 0)
    else:
        print("not tried, for it takes a Debug build: a page whose process the system ends")

    # The Desktops applet is one window, shared by every Desktop.
    app.send("open-tool", "workspaces")
    dump = wait_for(app, lambda d: any(w["tool"] == "workspaces" for w in d.get("windows", [])))
    results.check("the Desktops applet opens", dump and any(w["tool"] == "workspaces" for w in dump["windows"]), dump)
    tool_win = [w["id"] for w in dump["windows"] if w["tool"] == "workspaces"][0]
    results.check("an applet in front has no terminal with the keyboard", dump and not dump.get("keyInputFocused")
                  or wait_for(app, lambda d: not d.get("keyInputFocused")), dump)
    app.screenshot("desktops-applet")
    app.send("switch", "1")
    dump = wait_for(app, lambda d: d.get("activeDesktop") == 1)
    results.check("the Desktops applet shows on every Desktop", dump and not window_info(dump, tool_win)["hidden"], dump)
    app.send("open-tool", "workspaces")
    dump = wait_for(app, lambda d: d.get("activeDesktop") == 1)
    results.check("opening it again keeps one window", dump and sum(w["tool"] == "workspaces" for w in dump["windows"]) == 1, dump)

    # Save and Restore: a Save is a real change, and Restore moves windows rather than ending shells.
    dump = app.dump()
    results.check("nothing is saved yet", dump and not dump["saved"], dump)
    app.send("frame", "%d 0.1 0.2 0.5 0.4" % other_win)
    time.sleep(0.5)
    app.send("save-arrangement")
    dump = wait_for(app, lambda d: d.get("saved"))
    results.check("Save records the arrangement", dump and dump["saved"], dump)
    saved_frame = window_info(dump, other_win)["frame"]
    app.send("assign", "%d 2" % other_win)
    dump = wait_for(app, lambda d: window_info(d, other_win).get("desktop") == 2)
    results.check("moving a window to another Desktop reads as unsaved", dump and not dump["saved"], dump)
    app.send("frame", "%d 0.3 0.1 0.4 0.3" % other_win)
    time.sleep(0.5)
    app.send("restore-arrangement")
    dump = wait_for(app, lambda d: window_info(d, other_win).get("desktop") == 1 and d.get("saved"))
    results.check("Restore moves the window back", dump and window_info(dump, other_win)["desktop"] == 1
                  and window_info(dump, other_win)["frame"] == saved_frame, dump)
    results.check("Restore keeps the session", dump and tab_info(dump, other_tab), dump)
    pid_before = app.wait_file("wt_desk_pid1", other_tab, "echo $$ > ~/wt_desk_pid1")
    pid_after = app.wait_file("wt_desk_pid2", other_tab, "echo $$ > ~/wt_desk_pid2")
    results.check("the shell is the same one after Restore", pid_before and pid_before == pid_after, (pid_before, pid_after))

    # A locked Desktop stays; the first always does. Removing one closes what it holds.
    app.send("remove-desktop", "0")
    dump = wait_for(app, lambda d: d.get("desktopCount") == 3)
    results.check("the first Desktop can't be removed", dump and dump["desktopCount"] == 3, dump)
    app.send("remove-desktop", "2")
    dump = wait_for(app, lambda d: d.get("desktopCount") == 2)
    results.check("removing a Desktop shrinks the count", dump and dump["desktopCount"] == 2, dump)

    # Back to tabs and back: the arrangement stays for this run.
    app.send("tabs")
    wait_for(app, lambda d: d["mode"] == "tabs")
    app.send("workspace")
    dump = wait_for(app, lambda d: d["mode"] == "workspace" and d.get("desktopCount") == 2 and len(d.get("windows", [])) >= 2)
    results.check("coming back from tabs keeps the arrangement", dump and dump["desktopCount"] == 2
                  and any(hosted_info(w, other_tab) and w["desktop"] == 1 for w in dump["windows"]), dump)

    # A relaunch: fresh shells where the saved ones were. Saved above with 3 Desktops.
    app.send("save-arrangement")
    wait_for(app, lambda d: d.get("saved"))
    app.terminate()
    time.sleep(2)
    app.launch()
    time.sleep(1)
    results.check("hooks answer after a relaunch", app.wait_ready(), "no ready.json")
    first = wait_for(app, lambda d: d.get("mode") == "tabs" and d["tabs"])
    app.send("workspace")
    dump = wait_for(app, lambda d: d.get("mode") == "workspace" and len(d.get("windows", [])) >= 2)
    results.check("a relaunch restores the windows", dump and len([w for w in dump["windows"] if not w["tool"]]) == 2, dump)
    results.check("a relaunch restores the Desktops", dump and dump["desktopCount"] == 2, dump)
    results.check("a relaunch puts a fresh shell where the saved one was", dump
                  and any(not w["tool"] and w["desktop"] == 1 for w in dump["windows"]), dump)
    results.check("a relaunch reads as saved", dump and dump["saved"], dump)
    app.screenshot("after-relaunch")

    run_applet_tests(app, results)


APPLETS = ["clock", "monitor", "networks", "status", "launcher", "shortcuts", "sessions", "themes", "settings", "diagnostics",
           "filemanager", "motepad", "markdown", "imageviewer", "storage",
           "browser", "videoplayer", "audio", "equalizer"]


def inside(frame, surface):
    return frame[0] >= -0.5 and frame[1] >= -0.5 and frame[0] + frame[2] <= surface[0] + 0.5 and frame[1] + frame[3] <= surface[1] + 0.5


def run_applet_tests(app, results):
    """Each applet at its opening size, then what the kit gives them all, then `ws`."""
    dump = wait_for(app, lambda d: d.get("mode") == "workspace")
    results.check("the theme draws a wallpaper", dump and dump.get("hasWallpaper"), dump)
    results.check("Graphite is the default theme", dump and dump.get("theme") == "graphite", dump)
    root = [t["id"] for t in dump["tabs"] if t["root"]][0]

    for tool in APPLETS:
        before = len(app.dump().get("windows", []))
        app.send("open-or-focus", tool)
        dump = wait_for(app, lambda d: any(w["tool"] == tool for w in d.get("windows", [])))
        results.check("%s opens" % tool, dump and any(w["tool"] == tool for w in dump.get("windows", [])), dump)
        if not dump:
            continue
        window = [w for w in dump["windows"] if w["tool"] == tool][0]
        results.check("%s opens in front" % tool, window["front"] and window["focused"], window)
        results.check("%s fits the desktop" % tool, inside(window["frame"], dump["surface"]), (window, dump["surface"]))
        results.check("%s adds one window" % tool, len(dump["windows"]) == before + 1, dump)
        time.sleep(1)
        app.screenshot("applet-%s" % tool)
        app.send("open-or-focus", tool)
        dump = wait_for(app, lambda d: sum(w["tool"] == tool for w in d.get("windows", [])) == 1)
        results.check("%s keeps one window when asked again" % tool,
                      dump and sum(w["tool"] == tool for w in dump["windows"]) == 1, dump)
        app.send("close", str(window["id"]))
        dump = wait_for(app, lambda d: not any(w["tool"] == tool for w in d.get("windows", [])))
        results.check("%s closes" % tool, dump and not any(w["tool"] == tool for w in dump["windows"]), dump)

    # Every shell must have outlived all of that.
    text = app.wait_file("wt_after_applets", root, "echo alive > ~/wt_after_applets")
    results.check("the shell runs after the applets", text == "alive", text)

    # A theme reaches everything open, and it's saved.
    app.send("open-or-focus", "monitor")
    dump = wait_for(app, lambda d: any(w["tool"] == "monitor" for w in d.get("windows", [])))
    monitor = [w for w in dump["windows"] if w["tool"] == "monitor"][0]
    rings_size = monitor["frame"][3]
    for theme in ["aurora", "solstice", "graphite"]:
        app.send("theme", theme)
        dump = wait_for(app, lambda d: d.get("theme") == theme)
        results.check("theme %s applies" % theme, dump and dump["theme"] == theme, dump)
        time.sleep(0.5)
        app.screenshot("theme-%s" % theme)
    app.send("gauge", "bar")
    dump = wait_for(app, lambda d: window_info(d, monitor["id"])["frame"][3] < rings_size)
    results.check("Monitor resizes for bar gauges", dump and window_info(dump, monitor["id"])["frame"][3] < rings_size, dump)
    app.screenshot("monitor-bars")
    app.send("gauge", "ring")
    dump = wait_for(app, lambda d: window_info(d, monitor["id"])["frame"][3] == rings_size)
    results.check("Monitor resizes back for rings", dump and window_info(dump, monitor["id"])["frame"][3] == rings_size, dump)

    # The text size is per window, grows Monitor's window, and is saved with the arrangement.
    app.send("text-scale", "%d 1" % monitor["id"])
    dump = wait_for(app, lambda d: window_info(d, monitor["id"]).get("textScale", 1) > 1)
    results.check("the text size steps up", dump and window_info(dump, monitor["id"])["textScale"] > 1, dump)
    results.check("Monitor's window grows with its text", dump and window_info(dump, monitor["id"])["frame"][2] > monitor["frame"][2], dump)
    scale = window_info(dump, monitor["id"])["textScale"]
    app.screenshot("monitor-large-text")
    app.send("save-arrangement")
    wait_for(app, lambda d: d.get("saved"))

    # A Launcher shortcut: a {token} opens an applet, a command runs in a new terminal.
    app.send("add-shortcut", "probe echo launched > ~/wt_launcher")
    dump = wait_for(app, lambda d: d.get("shortcuts") == 1)
    results.check("a shortcut is added", dump and dump["shortcuts"] == 1, dump)
    app.send("open-or-focus", "launcher")
    wait_for(app, lambda d: any(w["tool"] == "launcher" for w in d.get("windows", [])))
    time.sleep(0.5)
    app.screenshot("launcher-one-shortcut")
    tabs_before = len(app.dump()["tabs"])
    app.clear_file("wt_launcher")
    app.send("run-shortcut", "echo launched > ~/wt_launcher")
    dump = wait_for(app, lambda d: len(d["tabs"]) == tabs_before + 1)
    results.check("a shortcut opens a terminal", dump and len(dump["tabs"]) == tabs_before + 1, dump)
    text = app.wait_file("wt_launcher", timeout=30)
    results.check("a shortcut's command runs once the prompt is up", text == "launched", text)
    # A program File Manager runs: a window with no prompt, which waits for a key and closes.
    with open(os.path.join(app.home, "wt_prog"), "w") as handle:
        handle.write("#!/bin/sh\nread line\necho \"ran $line $0\" > ~/wt_prog_out\n")
    os.chmod(os.path.join(app.home, "wt_prog"), 0o755)
    app.clear_file("wt_prog_out")
    tabs_before = [t["id"] for t in app.dump()["tabs"]]
    app.send("run-program", "~/wt_prog")
    dump = wait_for(app, lambda d: len(d["tabs"]) == len(tabs_before) + 1)
    results.check("a program opens a window", dump and len(dump["tabs"]) == len(tabs_before) + 1, dump)
    prog = [t["id"] for t in (dump or {}).get("tabs", []) if t["id"] not in tabs_before]
    if prog:
        time.sleep(4)
        results.check("a program's window has no prompt running other commands",
                      not os.path.exists(os.path.join(app.home, "wt_prog_out")), None)
        text = app.wait_file("wt_prog_out", prog[0], "typed", timeout=30)
        results.check("a program reads its window's input", bool(text) and text.startswith("ran typed"), text)
        time.sleep(1.5)
        still = any(t["id"] == prog[0] for t in app.dump()["tabs"])
        results.check("a program's window stays up when it ends", still, None)
        app.send("type", "%s x" % prog[0])
        dump = wait_for(app, lambda d: not any(t["id"] == prog[0] for t in d["tabs"]))
        results.check("a key closes a program's window", dump is not None and not any(t["id"] == prog[0] for t in dump["tabs"]), dump)
    # The same window closes on a tap once its program has ended, and a tap before then does nothing.
    with open(os.path.join(app.home, "wt_prog2"), "w") as handle:
        handle.write("#!/bin/sh\nsleep 3\necho done > ~/wt_prog2_out\n")
    os.chmod(os.path.join(app.home, "wt_prog2"), 0o755)
    app.clear_file("wt_prog2_out")
    tabs_before = [t["id"] for t in app.dump()["tabs"]]
    app.send("run-program", "~/wt_prog2")
    dump = wait_for(app, lambda d: len(d["tabs"]) == len(tabs_before) + 1)
    prog = [t["id"] for t in (dump or {}).get("tabs", []) if t["id"] not in tabs_before]
    if prog:
        time.sleep(1)
        app.send("tap-terminal", str(prog[0]))
        time.sleep(1)
        dump = app.dump()
        results.check("a tap while a program runs leaves its window open",
                      dump is not None and any(t["id"] == prog[0] for t in dump["tabs"]),
                      [(t["id"], t.get("title")) for t in (dump or {}).get("tabs", [])])
        text = app.wait_file("wt_prog2_out", timeout=30)
        results.check("a tap while a program runs does not stop it", text == "done", text)
        time.sleep(1.5)
        app.send("tap-terminal", str(prog[0]))
        dump = wait_for(app, lambda d: not any(t["id"] == prog[0] for t in d["tabs"]))
        results.check("a tap closes a program's window once it has ended",
                      dump is not None and not any(t["id"] == prog[0] for t in dump["tabs"]), dump)
    app.send("run-shortcut", "{clock}")
    dump = wait_for(app, lambda d: any(w["tool"] == "clock" for w in d.get("windows", [])))
    results.check("a {token} opens its applet", dump and any(w["tool"] == "clock" for w in dump["windows"]), dump)

    # `ws`, from a real shell.
    app.clear_file("wt_ws_status")
    text = app.wait_file("wt_ws_status", root, "ws status > ~/wt_ws_status")
    results.check("ws status says hosted", bool(text) and "hosted=1" in text and "clock" in text, text)
    app.send("close", str([w["id"] for w in app.dump()["windows"] if w["tool"] == "clock"][0]))
    wait_for(app, lambda d: not any(w["tool"] == "clock" for w in d.get("windows", [])))
    app.send("type", "%s ws open clock\\n" % root)
    dump = wait_for(app, lambda d: any(w["tool"] == "clock" for w in d.get("windows", [])))
    results.check("ws open opens an applet", dump and any(w["tool"] == "clock" for w in dump["windows"]), dump)
    app.send("focus", str([w["id"] for w in dump["windows"] if hosted_info(w, root)][0]))
    app.clear_file("wt_ws_applets")
    text = app.wait_file("wt_ws_applets", root, "ws applets > ~/wt_ws_applets")
    results.check("ws applets lists it", bool(text) and " clock " in text, text)
    app.clear_file("wt_ws_bad")
    text = app.wait_file("wt_ws_bad", root, "ws open nosuchtool 2> ~/wt_ws_bad")
    results.check("ws open refuses an unknown tool", bool(text) and "no such tool" in text, text)

    # And it answers honestly from tabs, without hanging the shell.
    app.send("tabs")
    wait_for(app, lambda d: d["mode"] == "tabs")
    app.clear_file("wt_ws_tabs")
    text = app.wait_file("wt_ws_tabs", root, "ws status > ~/wt_ws_tabs")
    results.check("ws status says not hosted in tabs", bool(text) and "hosted=0" in text, text)
    app.clear_file("wt_ws_tabs2")
    text = app.wait_file("wt_ws_tabs2", root, "ws open clock 2> ~/wt_ws_tabs2")
    results.check("ws open refuses in tabs", bool(text) and "not under Workspace" in text, text)
    app.send("workspace")
    wait_for(app, lambda d: d["mode"] == "workspace")

    # A relaunch keeps the theme's choice, the applet and its text size.
    app.send("theme", "solstice")
    wait_for(app, lambda d: d.get("theme") == "solstice")
    app.terminate()
    time.sleep(2)
    app.launch()
    time.sleep(1)
    results.check("hooks answer after the applet relaunch", app.wait_ready(), "no ready.json")
    wait_for(app, lambda d: d.get("mode") == "tabs" and d["tabs"])
    app.send("workspace")
    dump = wait_for(app, lambda d: d.get("mode") == "workspace" and any(w["tool"] == "monitor" for w in d.get("windows", [])))
    results.check("a relaunch keeps the theme", dump and dump.get("theme") == "solstice", dump)
    window = next((w for w in (dump or {}).get("windows", []) if w["tool"] == "monitor"), None)
    results.check("a relaunch restores the applet", window is not None, dump)
    results.check("a relaunch restores its text size", window and window["textScale"] == scale, window)
    app.screenshot("after-applet-relaunch")


UNICODE_NAME = "héllo wörld ☃ 日本語.txt"


def tiny_png(width=64, height=48):
    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xffffffff)
    row = b"\x00" + bytes(x % 256 for x in range(width * 3))
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(row * height)) + chunk(b"IEND", b""))


def make_file_tree(base):
    """Everything the file applets must survive, made from outside the app."""
    if os.path.isdir(base):
        shutil.rmtree(base)
    os.makedirs(base)

    def put(name, data):
        path = os.path.join(base, name)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "wb") as handle:
            handle.write(data)

    put("plain.txt", b"hello\n")
    put("other.txt", b"other\n")
    put(UNICODE_NAME, "snow ☃\n".encode())
    put("gone-soon.txt", b"keep me\n")
    put("note.md", b"# Title\n\nSome *text* and a [link](plain.txt).\n")
    put("pic.png", tiny_png())
    put("zero.png", b"")
    put("corrupt.png", b"\x89PNG\r\n\x1a\n" + b"not an image" * 64)
    put("latin1.txt", b"caf\xe9\n")
    put("large.txt", b"a" * (9 * 1024 * 1024))
    put("doomed/inside.txt", b"x")
    put("mntsrc/held.txt", b"held\n")
    os.symlink("plain.txt", os.path.join(base, "link.txt"))
    os.symlink("nowhere", os.path.join(base, "broken"))
    os.symlink("loop", os.path.join(base, "loop"))
    os.makedirs(os.path.join(base, "big"))
    for index in range(10000):
        open(os.path.join(base, "big", "f%05d" % index), "w").close()
    deep = "/".join(["d" * 38] * 20)
    put(deep + "/leaf.txt", b"leaf\n")
    return deep


def check_websites_leave(app, results, browser_id, port, web):
    """No website becomes a page in the Browser. What a person asks for goes to Safari, which
    under test is only recorded; what a page does by itself is refused."""
    local = "http://127.0.0.1:%s/" % port

    def go(address):
        app.send("browser-go", "%s %s" % (browser_id, address))

    def stays(name, state, title):
        # Long enough for a page that did get through to load and change the title.
        time.sleep(2)
        now = applet_window(app.dump(), browser_id)["applet"]
        results.check(name, bool(state) and now["title"] == title, now)

    go(local + "page.html")
    wait_applet(app, browser_id, lambda s: s["title"] == "Local Page" and not s["loading"], 30)
    for typed, sent in (("https://example.com/typed", "https://example.com/typed"),
                        ("example.org", "https://example.org"),
                        ("http://127.example.com/", "http://127.example.com/"),
                        ("http://localhost.example.com/", "http://localhost.example.com/"),
                        ("http://localhost@example.net/", "http://localhost@example.net/")):
        go(typed)
        state = wait_applet(app, browser_id, lambda s: s["safari"] == sent, 10)
        results.check("Browser sends %s to Safari" % typed, state and state["safari"] == sent, state)
    stays("and keeps its page", True, "Local Page")

    go("http://localhost:%s/other.html" % port)
    state = wait_applet(app, browser_id, lambda s: s["title"] == "Other Page", 30)
    results.check("Browser takes localhost by name", state and state["title"] == "Other Page", state)

    pages = {
        "Script Goes": "<script>onload = () => { location = 'https://example.com/script' }</script>",
        "Script Clicks": "<a id=a href='https://example.com/click'>x</a><script>onload = () => a.click()</script>",
        "Script Opens": "<script>onload = () => window.open('https://example.com/window')</script>",
        "Framed": "<iframe src='https://example.com/frame'></iframe>",
    }
    for number, (title, body) in enumerate(pages.items()):
        name = "away%d.html" % number
        with open(os.path.join(web, name), "w") as handle:
            handle.write("<!doctype html><title>%s</title>%s" % (title, body))
        want = body.split("example.com/")[1].split("'")[0]
        go(local + name)
        # A pop-up without a tap is stopped by WebKit before the app hears of it.
        if title == "Script Opens":
            state = wait_applet(app, browser_id, lambda s: s["title"] == title, 30)
        else:
            state = wait_applet(app, browser_id, lambda s: s["refused"].endswith("/" + want), 30)
            results.check("Browser refuses a website: %s" % title, state and state["refused"].endswith("/" + want), state)
        stays("Browser stays on its page: %s" % title, state, title)
        if title == "Script Goes":
            results.check("and says where websites open", state and "Safari" in state["message"], state)

    go(local + "page.html")
    wait_applet(app, browser_id, lambda s: s["title"] == "Local Page" and not s["loading"], 30)
    go(local + "away")
    state = wait_applet(app, browser_id, lambda s: s["refused"].endswith("/redirected"), 30)
    stays("Browser refuses a redirect to a website", state and state["refused"].endswith("/redirected"), "Local Page")
    now = applet_window(app.dump(), browser_id)["applet"]
    results.check("a refused redirect says where websites open", "Safari" in now["message"], now)
    results.check("nothing a page did by itself reached Safari", now["safari"] == "http://localhost@example.net/", now)

    # From `ws open` or an older version's saved tab: a message, and Go opens it.
    app.send("open-file", "browser https://example.com/shell")
    state = wait_applet(app, browser_id, lambda s: s["address"] == "https://example.com/shell" and s["message"], 20)
    results.check("a website from ws open waits for Go", state and "Safari" in state["message"] and state["safari"] != state["address"], state)
    go("")
    state = wait_applet(app, browser_id, lambda s: "of your own" in s["message"], 20)
    results.check("the start page says what opens here", state and "of your own" in state["message"], state)
    app.screenshot("browser-start")


def applet_windows(dump, tool):
    return [w for w in (dump or {}).get("windows", []) if w["tool"] == tool]


def applet_window(dump, serial):
    return next((w for w in (dump or {}).get("windows", []) if w["id"] == serial), None)


def open_file(app, tool, path):
    """Opens a path in a new window of the tool, and returns that window."""
    before = {w["id"] for w in applet_windows(app.dump(), tool)}
    app.send("open-file", "%s %s" % (tool, path))
    dump = wait_for(app, lambda d: any(w["id"] not in before for w in applet_windows(d, tool)))
    return next((w for w in applet_windows(dump, tool) if w["id"] not in before), None)


def wait_applet(app, serial, predicate, timeout=20):
    dump = wait_for(app, lambda d: applet_window(d, serial) and predicate(applet_window(d, serial)["applet"]), timeout)
    window = applet_window(dump, serial)
    return window["applet"] if window else None


def file_op(app, token, operation, path=""):
    app.send("file-op", "%s %s %s" % (token, operation, path))
    dump = wait_for(app, lambda d: d.get("fileResult", {}).get("token") == token, 30)
    return (dump or {}).get("fileResult", {})


def close_tools(app, *tools):
    for tool in tools:
        for window in applet_windows(app.dump(), tool):
            app.send("close", str(window["id"]))


def run_file_tests(app, results):
    """The file applets on what makes file code fail, and the service's refusals."""
    base = os.path.join(app.home, "wt_files")
    deep = make_file_tree(base)
    dump = wait_for(app, lambda d: d.get("mode") == "workspace")
    root = [t["id"] for t in dump["tabs"] if t["root"]][0]
    app.clear_file("wt_home")
    # pwd, not $HOME, which holds the host path: applets go by the paths programs see.
    home = app.wait_file("wt_home", root, "(cd ~ && pwd) > ~/wt_home")
    results.check("the shell says where home is", bool(home), home)
    shown = "%s/wt_files" % home

    # File Manager.
    close_tools(app, "filemanager")
    wait_for(app, lambda d: not applet_windows(d, "filemanager"))
    app.send("open-or-focus", "filemanager")
    dump = wait_for(app, lambda d: applet_windows(d, "filemanager") and not applet_windows(d, "filemanager")[0]["applet"].get("loading"))
    files = applet_windows(dump, "filemanager")[0]
    results.check("File Manager starts at home", files["applet"]["path"] == home, files["applet"])
    fm = files["id"]

    def go(path, predicate=lambda state: True, timeout=30):
        app.send("fm-navigate", "%d %s" % (fm, path))
        return wait_applet(app, fm, lambda s: s["path"] == path and not s["loading"] and predicate(s), timeout)

    state = go(shown)
    names = set((state or {}).get("names", []))
    for name in ["plain.txt", UNICODE_NAME, "link.txt", "broken", "loop", "big", "doomed"]:
        results.check("the listing shows %s" % name, name in names, sorted(names))
    app.screenshot("files-listing")
    began = time.time()
    state = go("%s/big" % shown, lambda s: s["count"] == 10000)
    results.check("10,000 entries list in time", state and state["count"] == 10000, state)
    print("  10,000 entries: %.1f s" % (time.time() - began), flush=True)
    results.check("the app answers while they're shown", app.dump() is not None)
    app.screenshot("files-big")
    state = go("%s/%s" % (shown, deep), lambda s: s["count"] == 1)
    results.check("a deep path lists", state and state["names"] == ["leaf.txt"], state)
    state = go("%s/doomed" % shown, lambda s: s["count"] == 1)
    results.check("a folder about to go lists", state and state["count"] == 1, state)
    shutil.rmtree(os.path.join(base, "doomed"))
    app.send("fm-refresh", str(fm))
    state = wait_applet(app, fm, lambda s: not s["loading"] and s["count"] == 0)
    results.check("a folder deleted while shown empties", state and state["count"] == 0, state)
    app.send("dismiss-presented")
    state = go(shown)
    results.check("File Manager goes on after that", state and "plain.txt" in state["names"], state)

    # MotePad, from a real shell for one and the hook for the name a shell would need quoted.
    before = {w["id"] for w in applet_windows(app.dump(), "motepad")}
    app.send("focus", str([w["id"] for w in app.dump()["windows"] if hosted_info(w, root)][0]))
    app.send("type", "%s ws open motepad %s/plain.txt\\n" % (root, shown))
    dump = wait_for(app, lambda d: any(w["id"] not in before for w in applet_windows(d, "motepad")))
    pad = next((w for w in applet_windows(dump, "motepad") if w["id"] not in before), None)
    results.check("ws open hands a path to MotePad", pad is not None, dump)
    if pad:
        state = wait_applet(app, pad["id"], lambda s: s["length"] > 0)
        results.check("MotePad reads the file", state and state["text"] == "hello\n" and not state["dirty"], state)
        app.send("motepad-insert", "%d more\\n" % pad["id"])
        state = wait_applet(app, pad["id"], lambda s: s["dirty"])
        results.check("typing marks it changed", state and state["dirty"], state)
        app.screenshot("motepad-typed")
        app.send("motepad-save", str(pad["id"]))
        state = wait_applet(app, pad["id"], lambda s: not s["dirty"])
        results.check("Save clears the mark", state and not state["dirty"], state)
        with open(os.path.join(base, "plain.txt")) as handle:
            text = handle.read()
        results.check("Save reaches the disk", "more" in text and "hello" in text, text)
    window = open_file(app, "motepad", "%s/%s" % (shown, UNICODE_NAME))
    state = wait_applet(app, window["id"], lambda s: s["length"] > 0) if window else None
    results.check("MotePad opens a Unicode name", state and state["text"] == "snow ☃\n", state)
    for name in ["latin1.txt", "large.txt"]:
        with open(os.path.join(base, name), "rb") as handle:
            before_bytes = handle.read()
        window = open_file(app, "motepad", "%s/%s" % (shown, name))
        time.sleep(2)
        state = applet_window(app.dump(), window["id"])["applet"] if window else None
        results.check("MotePad refuses %s" % name, state and state["length"] == 0 and not state["dirty"], state)
        app.screenshot("motepad-refuses-%s" % name.split(".")[0])
        app.send("dismiss-presented")
        with open(os.path.join(base, name), "rb") as handle:
            results.check("%s is unchanged" % name, handle.read() == before_bytes)
    window = open_file(app, "motepad", "%s/gone-soon.txt" % shown)
    if window:
        wait_applet(app, window["id"], lambda s: s["length"] > 0)
        os.remove(os.path.join(base, "gone-soon.txt"))
        time.sleep(5)
        state = applet_window(app.dump(), window["id"])["applet"]
        results.check("a file deleted while open keeps its text", state["text"] == "keep me\n", state)
        app.screenshot("motepad-file-gone")
        app.send("dismiss-presented")
    close_tools(app, "motepad")
    wait_for(app, lambda d: not applet_windows(d, "motepad"))
    app.send("dismiss-presented")

    # The viewers.
    window = open_file(app, "markdown", "%s/note.md" % shown)
    state = wait_applet(app, window["id"], lambda s: s["length"] > 0) if window else None
    results.check("Markdown renders a file", state and not state["message"], state)
    app.screenshot("markdown-note")
    window = open_file(app, "markdown", "%s/missing.md" % shown)
    state = wait_applet(app, window["id"], lambda s: s["message"]) if window else None
    results.check("Markdown says a file is missing", state and state["message"], state)
    window = open_file(app, "imageviewer", "%s/pic.png" % shown)
    state = wait_applet(app, window["id"], lambda s: s["hasImage"]) if window else None
    results.check("Image Viewer shows an image", state and state["hasImage"], state)
    app.screenshot("image-viewer")
    for name in ["zero.png", "corrupt.png"]:
        window = open_file(app, "imageviewer", "%s/%s" % (shown, name))
        state = wait_applet(app, window["id"], lambda s: s["message"]) if window else None
        results.check("Image Viewer says %s is unreadable" % name, state and state["message"] and not state["hasImage"], state)
    close_tools(app, "markdown", "imageviewer")

    # Storage over the whole tree, the big folder included.
    close_tools(app, "storage")
    wait_for(app, lambda d: not applet_windows(d, "storage"))
    app.send("open-or-focus", "storage")
    dump = wait_for(app, lambda d: applet_windows(d, "storage") and not applet_windows(d, "storage")[0]["applet"].get("scanning"), 60)
    results.check("Storage finishes its scan", bool(dump), dump)
    app.screenshot("storage-scanned")
    close_tools(app, "storage")

    # What the service must refuse, whatever an applet asks.
    for token, path in [("r-home", home), ("r-root", "/"), ("r-empty", "")]:
        result = file_op(app, token, "remove-tree", path)
        results.check("the service refuses removing %r" % path, result.get("token") == token and not result.get("ok"), result)
    results.check("home is still there", os.path.isdir(app.home))
    result = file_op(app, "l-big", "list", "%s/big" % shown)
    results.check("the service lists a big folder", result.get("count") == 10000, result)
    result = file_op(app, "l-loop", "list", "%s/loop" % shown)
    results.check("a symlink loop is an error, not a hang", result.get("token") == "l-loop" and not result.get("ok"), result)
    app.clear_file("wt_mount_ok")
    app.send("focus", str([w["id"] for w in app.dump()["windows"] if hosted_info(w, root)][0]))
    mounted = app.wait_file("wt_mount_ok", root, "mkdir -p ~/wt_mnt && mount -o bind ~/wt_files/mntsrc ~/wt_mnt && echo ok > ~/wt_mount_ok")
    results.check("mount -o bind works", mounted == "ok", mounted)
    result = file_op(app, "r-mount", "remove-tree", "%s/wt_mnt" % home)
    results.check("the service refuses removing a mount target", not result.get("ok") and "mount" in result.get("error", ""), result)
    results.check("the mounted folder's own files stay", os.path.exists(os.path.join(base, "mntsrc", "held.txt")))
    result = file_op(app, "l-mount", "list", "%s/wt_mnt" % home)
    results.check("a mount target lists its source", result.get("count") == 1, result)
    app.clear_file("wt_umount_ok")
    text = app.wait_file("wt_umount_ok", root, "umount ~/wt_mnt; echo $? > ~/wt_umount_ok")
    results.check("umount works", text == "0", text)

    # Two windows of one applet and a folder come back, on a launch straight into Workspace,
    # when the runtime may not have set its paths up yet.
    first = open_file(app, "motepad", "%s/plain.txt" % shown)
    second = open_file(app, "motepad", "%s/other.txt" % shown)
    results.check("two MotePad windows open", first is not None and second is not None and first["id"] != second["id"])
    app.send("fm-navigate", "%d %s" % (fm, shown))
    wait_applet(app, fm, lambda s: s["path"] == shown and not s["loading"])
    app.send("save-arrangement")
    wait_for(app, lambda d: d.get("saved"))
    app.send("opens-at-launch", "1")
    # A folder outside the app's Documents, mounted with -p: /etc/fstab has only a label for it.
    outside = os.path.join(app.data, "Library", "wt_outside")
    os.makedirs(outside, exist_ok=True)
    os.makedirs(os.path.join(app.home, "wt_kept"), exist_ok=True)
    with open(os.path.join(outside, "held.txt"), "w") as handle:
        handle.write("held\n")
    label = (app.send("mount-label", outside) or {}).get("label", "")
    results.check("a folder outside gets a label", label.startswith("UUID="), label)
    fstab = os.path.join(app.data, "Documents", "etc", "fstab")
    with open(fstab, "a") as handle:
        handle.write("%s /home/wt_kept bind rw 0 0\n" % label)
    app.terminate()
    time.sleep(2)
    app.launch()
    time.sleep(1)
    results.check("hooks answer after the file relaunch", app.wait_ready(), "no ready.json")
    dump = wait_for(app, lambda d: d.get("mode") == "workspace" and len(applet_windows(d, "motepad")) == 2, 30)
    results.check("a launch into Workspace restores both MotePads", bool(dump), app.dump())
    if dump:
        wait_for(app, lambda d: all(w["applet"]["length"] > 0 for w in applet_windows(d, "motepad")))
        paths = sorted(w["applet"]["path"] for w in applet_windows(app.dump(), "motepad"))
        results.check("each keeps its file", paths == ["%s/other.txt" % shown, "%s/plain.txt" % shown], paths)
        window = next(iter(applet_windows(dump, "filemanager")), None)
        results.check("File Manager comes back", window is not None, dump)
        if window:
            state = wait_applet(app, window["id"], lambda s: not s["loading"] and s["path"] == shown)
            results.check("its folder resolves at launch", state and "plain.txt" in state["names"], state)
    app.screenshot("after-file-relaunch")
    dump = app.dump()
    root = [t["id"] for t in dump["tabs"] if t["root"]][0]
    app.clear_file("wt_restored")
    text = app.wait_file("wt_restored", root, "(cat ~/wt_kept/held.txt; sudo umount -p ~/wt_kept; echo $?) > ~/wt_restoring 2>&1; mv ~/wt_restoring ~/wt_restored")
    results.check("a folder mounted with -p comes back in the next launch", text == "held\n0", text)
    app.send("opens-at-launch", "0")


def make_media_tree(base):
    """Real media where the host's tools can make it. Returns what could be made."""
    if os.path.isdir(base):
        shutil.rmtree(base)
    os.makedirs(os.path.join(base, "music"))
    os.makedirs(os.path.join(base, "web"))
    tone = os.path.join(base, "music", "tone.wav")
    with wave.open(tone, "wb") as handle:
        handle.setnchannels(1)
        handle.setsampwidth(2)
        handle.setframerate(8000)
        handle.writeframes(struct.pack("<h", 800) * 8000 * 30)
    made = {"wav"}
    for suffix, fmt, codec in [("m4a", "m4af", "aac"), ("flac", "flac", "flac")]:
        result = subprocess.run(["afconvert", "-f", fmt, "-d", codec, tone, os.path.join(base, "music", "tone." + suffix)],
                                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        if result.returncode == 0:
            made.add(suffix)
    with open(os.path.join(base, "music", "corrupt.mp3"), "wb") as handle:
        handle.write(b"not audio" * 256)
    open(os.path.join(base, "music", "zero.wav"), "w").close()
    ffmpeg = shutil.which("ffmpeg")
    if ffmpeg:
        result = subprocess.run([ffmpeg, "-y", "-loglevel", "error", "-f", "lavfi", "-i", "testsrc=duration=30:size=320x240:rate=15",
                                 "-f", "lavfi", "-i", "sine=frequency=440:duration=30", "-c:v", "libx264", "-pix_fmt", "yuv420p",
                                 "-c:a", "aac", os.path.join(base, "clip.mp4")], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        if result.returncode == 0:
            made.add("mp4")
    with open(os.path.join(base, "bad.mp4"), "wb") as handle:
        handle.write(b"not a video" * 256)
    open(os.path.join(base, "zero.mp4"), "w").close()
    with open(os.path.join(base, "list.m3u"), "w") as handle:
        handle.write("#EXTM3U\n#EXTINF:-1,One\nhttp://127.0.0.1:9/one\n#EXTINF:-1,Two\nhttp://127.0.0.1:9/two\n")
    for name, title in [("page.html", "Local Page"), ("other.html", "Other Page")]:
        with open(os.path.join(base, "web", name), "w") as handle:
            handle.write("<!doctype html><title>%s</title><h1>%s</h1>\n" % (title, title))
    return made


def run_media_tests(app, results):
    """Browser, Video, Music and Equalizer on real files, and who gets the audio."""
    base = os.path.join(app.home, "wt_media")
    made = make_media_tree(base)
    print("  media made: %s" % ", ".join(sorted(made)), flush=True)
    dump = wait_for(app, lambda d: d.get("mode") == "workspace")
    root = [t["id"] for t in dump["tabs"] if t["root"]][0]
    app.clear_file("wt_home")
    home = app.wait_file("wt_home", root, "(cd ~ && pwd) > ~/wt_home")
    shown = "%s/wt_media" % home

    # Browser. A local server proves plain http reaches the page, which needs Info.plist's say.
    # -u: piped, it would otherwise hold its banner back until it exits, and the read below hangs.
    # /away redirects to a website.
    serve = ("import http.server as h\n"
             "class H(h.SimpleHTTPRequestHandler):\n"
             " def do_GET(s):\n"
             "  if s.path != '/away': return super().do_GET()\n"
             "  s.send_response(302); s.send_header('Location', 'https://example.com/redirected'); s.end_headers()\n"
             "s = h.ThreadingHTTPServer(('127.0.0.1', 0), H)\n"
             "print('on port %d ' % s.server_port)\n"
             "s.serve_forever()\n")
    server = subprocess.Popen([sys.executable, "-I", "-u", "-c", serve],
                              cwd=os.path.join(base, "web"), stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
    try:
        banner = server.stdout.readline()
        port = banner.split(" port ")[1].split(" ")[0] if " port " in banner else None
        results.check("the test's web server starts", bool(port), banner)
        app.send("open-file", "browser %s/web/page.html" % shown)
        dump = wait_for(app, lambda d: applet_windows(d, "browser") and applet_windows(d, "browser")[0]["applet"]["title"] == "Local Page", 30)
        results.check("Browser shows a local page", bool(dump), app.dump())
        browser = applet_windows(app.dump(), "browser")
        browser_id = browser[0]["id"] if browser else None
        app.screenshot("browser-local")
        if browser_id and port:
            app.send("open-file", "browser http://127.0.0.1:%s/other.html" % port)
            state = wait_applet(app, browser_id, lambda s: s["title"] == "Other Page", 30)
            results.check("Browser loads plain http", bool(state), applet_window(app.dump(), browser_id))
            results.check("a second address stays in one window", len(applet_windows(app.dump(), "browser")) == 1, app.dump())
            app.send("focus", str([w["id"] for w in app.dump()["windows"] if hosted_info(w, root)][0]))
            app.send("type", "%s ws open browser http://127.0.0.1:%s/page.html\\n" % (root, port))
            state = wait_applet(app, browser_id, lambda s: s["title"] == "Local Page", 30)
            results.check("ws open hands an address to Browser", bool(state), applet_window(app.dump(), browser_id))
            check_websites_leave(app, results, browser_id, port, os.path.join(base, "web"))
            app.send("open-file", "browser http://127.0.0.1:%s/page.html" % port)
            wait_applet(app, browser_id, lambda s: s["title"] == "Local Page" and not s["message"], 30)
        if browser_id:
            desktop = applet_window(app.dump(), browser_id)["desktop"]
            other = 0 if desktop != 0 else 1
            app.send("desktops", "2")
            app.send("switch", str(other))
            state = wait_applet(app, browser_id, lambda s: s["suspended"] and not s["attached"])
            results.check("Browser lets its page go on another Desktop", bool(state), applet_window(app.dump(), browser_id))
            app.send("switch", str(desktop))
            state = wait_applet(app, browser_id, lambda s: s["attached"] and not s["suspended"])
            results.check("Browser comes back with its page", state and state["title"] == "Local Page", state)
            app.send("open-file", "browser %s/web/missing.html" % shown)
            state = wait_applet(app, browser_id, lambda s: s["message"])
            results.check("Browser says a file is missing", bool(state), applet_window(app.dump(), browser_id))
            app.send("dismiss-presented")
        close_tools(app, "browser")
    finally:
        server.terminate()
        server.wait()

    # Music: the good files play, the bad ones are skipped, and nothing brings the app down.
    close_tools(app, "audio")
    wait_for(app, lambda d: not applet_windows(d, "audio"))
    app.send("open-file", "audio %s/music" % shown)
    dump = wait_for(app, lambda d: applet_windows(d, "audio") and applet_windows(d, "audio")[0]["applet"]["tracks"] >= len(made & {"wav", "m4a", "flac"}), 30)
    results.check("Music loads a folder", bool(dump), app.dump())
    music = applet_windows(app.dump(), "audio")
    music_id = music[0]["id"] if music else None
    if music_id:
        app.send("music-play")
        state = wait_applet(app, music_id, lambda s: s["playing"] and s["time"] > 0.2, 30)
        results.check("Music plays, past whatever can't", bool(state), applet_window(app.dump(), music_id))
        app.screenshot("music-playing")
        before = (applet_window(app.dump(), music_id) or {}).get("applet", {})
        app.send("music-config-change")
        state = wait_applet(app, music_id, lambda s: s["restarts"] > before.get("restarts", 0) and s["playing"], 20)
        results.check("Music restarts when the audio hardware changes", bool(state), applet_window(app.dump(), music_id))
        app.send("open-or-focus", "equalizer")
        dump = wait_for(app, lambda d: applet_windows(d, "equalizer"))
        equalizer = applet_windows(dump, "equalizer")[0] if dump else None
        results.check("Equalizer has its bands", equalizer and equalizer["applet"]["bands"] >= 5, equalizer)
        app.screenshot("equalizer")
        close_tools(app, "equalizer")

    # Video takes the audio from Music, and bad files only cost a message.
    if "mp4" in made:
        window = open_file(app, "videoplayer", "%s/clip.mp4" % shown)
        state = wait_applet(app, window["id"], lambda s: s["playing"] and s["holdsSession"], 30) if window else None
        results.check("Video plays a real file", bool(state), window and applet_window(app.dump(), window["id"]))
        app.screenshot("video-playing")
        if music_id:
            state = wait_applet(app, music_id, lambda s: not s["playing"], 10)
            results.check("Video pauses Music rather than playing over it", bool(state), applet_window(app.dump(), music_id))
        if window:
            app.send("close", str(window["id"]))
    else:
        print("SKIP video playback: no ffmpeg to make a clip", flush=True)
    for name in ["bad.mp4", "zero.mp4"]:
        window = open_file(app, "videoplayer", "%s/%s" % (shown, name))
        state = wait_applet(app, window["id"], lambda s: s["message"], 30) if window else None
        results.check("Video says %s won't play" % name, state and not state["playing"], window and applet_window(app.dump(), window["id"]))
    window = open_file(app, "videoplayer", "%s/list.m3u" % shown)
    state = wait_applet(app, window["id"], lambda s: s["channels"] == 2, 20) if window else None
    results.check("Video reads a playlist", bool(state), window and applet_window(app.dump(), window["id"]))
    app.send("dismiss-presented")
    close_tools(app, "videoplayer", "audio")
    results.check("the app answers after all of that", app.dump() is not None)


def click_link(app, tab, timeout=10):
    """Clicks the last link on the page, once the page shows one. Says what became of it."""
    deadline = time.time() + timeout
    while True:
        time.sleep(0.5)
        app.send("click-link", tab)
        clicked = wait_for(app, lambda d: d["linkClick"], timeout=5)["linkClick"]
        if clicked == "clicked" or time.time() > deadline:
            return clicked


def run_terminal_tests(app, results):
    """What a program sees of its terminal from inside the app, as it would on Linux."""
    dump = wait_for(app, lambda d: d.get("mode") == "workspace")
    root = [t["id"] for t in dump["tabs"] if t["root"]][0]
    window = next((w for w in dump["windows"] if hosted_info(w, root)), None)
    results.check("the root window is found", window is not None, dump)
    if not window:
        return
    app.send("focus", str(window["id"]))
    app.send("frame", "%d 0.05 0.1 0.8 0.5" % window["id"])
    time.sleep(1)

    # A resize reaches the program in the foreground, not only the size it would read next.
    app.clear_file("wt_winch")
    app.clear_file("wt_winch_ready")
    script = os.path.join(app.home, "wt_winch.sh")
    with open(script, "w") as handle:
        handle.write("trap 'stty size > ~/wt_winch; exit 0' WINCH\n"
                     "echo up > ~/wt_winch_ready\n"
                     "i=0\nwhile [ $i -lt 300 ]; do sleep 0.1; i=$((i + 1)); done\n")
    ready = app.wait_file("wt_winch_ready", root, "exsh ~/wt_winch.sh")
    results.check("a foreground script is running", ready == "up", ready)
    app.send("frame", "%d 0.05 0.1 0.6 0.4" % window["id"])
    text = app.wait_file("wt_winch", timeout=15)
    # A trap on iOS doesn't fire yet for any signal, on any terminal layer. The terminal's own
    # part is proven by Tests/ios_vproc's differential test. Make this a check once it does.
    print("%s a resize runs a foreground script's trap (%s)" % ("PASS" if text else "KNOWN", text), flush=True)
    if not text:
        app.send("interrupt", root)
    time.sleep(1)

    # Resizing to the size it already has sends nothing, as on Linux.
    app.clear_file("wt_winch_same")
    with open(script, "w") as handle:
        handle.write("trap 'echo extra >> ~/wt_winch_same' WINCH\n"
                     "echo up > ~/wt_winch_ready2\ni=0\nwhile [ $i -lt 30 ]; do sleep 0.1; i=$((i + 1)); done\n"
                     "echo done >> ~/wt_winch_same\n")
    app.clear_file("wt_winch_ready2")
    ready = app.wait_file("wt_winch_ready2", root, "exsh ~/wt_winch.sh")
    frame = window_info(app.dump(), window["id"])["frame"]
    surface = app.dump()["surface"]
    app.send("frame", "%d %f %f %f %f" % (window["id"], frame[0] / surface[0], frame[1] / surface[1], frame[2] / surface[0], frame[3] / surface[1]))
    text = app.wait_file("wt_winch_same", timeout=15)
    results.check("a resize to the same size sends no signal", ready == "up" and text == "done", text)

    # Where a link leads is up to whatever wrote it. Web pages and mail open at once, the rest is asked about.
    with open(script, "w") as handle:
        handle.write("printf '\\033[H\\033[2J\\033]8;;%s\\033\\\\a link\\033]8;;\\033\\\\\\n' \"$1\"; echo up > ~/wt_link\n")
    opened = app.dump()["links"]
    for address, asks in (("https://example.com/page", False), ("mailto:someone@example.com", False),
                          ("file:///etc/hosts", True), ("x-other-app://do?this=1", True)):
        app.clear_file("wt_link")
        app.wait_file("wt_link", root, "exsh ~/wt_winch.sh '%s'" % address)
        clicked = click_link(app, root)
        if asks:
            state = wait_for(app, lambda d: address in d["asked"], timeout=10)
            results.check("a link to %s is asked about" % address, state and address in state["asked"] and state["links"] == opened,
                          state and (clicked, state["asked"], state["links"]))
            app.screenshot("link-question")
            app.send("dismiss-presented")
            state = wait_for(app, lambda d: not d["asked"], timeout=10)
            results.check("and Cancel leaves it", state and state["links"] == opened, state and (state["asked"], state["links"]))
        else:
            opened = opened + [address]
            state = wait_for(app, lambda d: d["links"] == opened, timeout=10)
            results.check("a link to %s opens at once" % address, state and state["links"] == opened and not state["asked"],
                          state and (clicked, state["asked"], state["links"]))

    # Ctrl-Z and Ctrl-C through the host's own calls, which now send key bytes.
    # On its own line: an interactive shell abandons the rest of a list on Ctrl-C, as bash does.
    app.clear_file("wt_ctrl_c")
    app.send("type", "%s sleep 20\\n" % root)
    time.sleep(2)
    app.send("interrupt", root)
    time.sleep(1)
    app.send("type", "%s echo $? > ~/wt_ctrl_c\\n" % root)
    text = app.wait_file("wt_ctrl_c", timeout=10)
    results.check("the interrupt key ends a foreground command", text == "130", text)
    app.clear_file("wt_ctrl_z")
    app.send("type", "%s sleep 20\\n" % root)
    time.sleep(2)
    app.send("suspend", root)
    time.sleep(1)
    text = app.wait_file("wt_ctrl_z", root, "jobs > ~/wt_ctrl_z", timeout=15)
    results.check("the suspend key stops a foreground command", bool(text) and "Stopped" in text, text)
    app.send("type", "%s kill %%1\\n" % root)

    # What is typed behind the keys that end an editor is for the shell, even all at once.
    # What is typed before its screen is up is not for it, and on a busy machine that takes seconds.
    screen_has = {"vi": "\n~\n~\n", "micro": "| ft:"}
    for editor, leave in (("vi", ":q!\\n"), ("micro", "\x11")):
        app.clear_file("wt_warm")
        app.send("type", "%s cd ~; %s\\n" % (root, editor))
        found, shown = page_has(app, root, screen_has[editor], timeout=60)
        results.check("%s is up" % editor, found, shown[-300:])
        app.send("type", "%s %s" % (root, leave))
        time.sleep(1)
        app.send("type", "%s echo up > ~/wt_warm\\n" % root)
        app.wait_file("wt_warm", timeout=8)
    app.clear_file("wt_keep.txt")
    for name, start, keys in (("wt_vi", "vi wt_keep.txt", "ione\x1b:wq\\n"), ("wt_vi_q", "vi wt_keep.txt", ":q!\\n"),
                              ("wt_micro", "micro wt_keep.txt", "\x11"), ("wt_micro_n", "micro wt_keep.txt", "two\x11n")):
        app.clear_file(name)
        app.send("type", "%s cd ~; %s\\n" % (root, start))
        page_has(app, root, screen_has[start.split()[0]], timeout=30)
        app.send("type", "%s %secho kept > ~/%s; cat wt_keep.txt >> ~/%s\\n" % (root, keys, name, name))
        text = app.wait_file(name, timeout=8)
        results.check("%s: what is typed as it ends reaches the shell" % name, text == "kept\none", text)
        if text is None:
            app.send("type", "%s \x1b:q!\\n" % root)
            app.send("type", "%s \x11n" % root)
            time.sleep(1)

    # A turn of the device settles on the size the view measures, and back again. In a tab the
    # terminal fills the screen, so its grid must change shape. A size left behind fails here.
    app.send("tabs")
    wait_for(app, lambda d: d.get("mode") == "tabs")
    time.sleep(1)
    upright = size_of(app, root, "wt_rot_up")
    app.send("rotate", "landscape")
    time.sleep(2)
    # An iPad in a window can refuse a turn that nobody made with their hands.
    if app.dump().get("landscape"):
        turned = size_of(app, root, "wt_rot_side")
        results.check("a rotation gives the terminal a wider, shorter grid",
                      upright and turned and turned[1] > upright[1] and turned[0] < upright[0], (upright, turned))
        app.screenshot("terminal-landscape")
        app.send("rotate", "portrait")
        time.sleep(2)
        back = size_of(app, root, "wt_rot_back")
        results.check("rotating back restores the grid", back == upright, (upright, back))
    else:
        print("SKIP rotation: this device stayed upright", flush=True)
    app.send("workspace")
    wait_for(app, lambda d: d.get("mode") == "workspace")


def open_tab(app):
    before = {tab["id"] for tab in app.dump()["tabs"]}
    app.send("open-terminal")
    dump = wait_for(app, lambda d: {tab["id"] for tab in d["tabs"]} - before)
    new = {tab["id"] for tab in dump["tabs"]} - before if dump else set()
    return new.pop() if new else None


def close_tab(app, tab):
    app.send("close-tab", tab)
    wait_for(app, lambda d: not tab_info(d, tab))


def run_editor_tests(app, results):
    """micro and vi in tabs of their own. Every open micro is in the app's own process and in one Go runtime,
    so what happens to one of them must reach neither the app nor the micro of another tab."""
    def lives(after):
        time.sleep(1)
        alive = app.dump() is not None
        results.check("the app lives after %s" % after, alive)
        return alive

    def answers(tab, name, command="echo up"):
        """What COMMAND prints in the shell of that tab, which has its terminal back."""
        app.clear_file(name)
        return app.wait_file(name, tab, "%s > ~/%s" % (command, name), timeout=20)

    def shows(tab, text, what):
        found, shown = page_has(app, tab, text)
        results.check(what, found, shown[-400:])
        return found

    folders = {}
    for name, mask in (("ed_one", "077"), ("ed_two", "022")):
        folder = os.path.join(app.home, name)
        shutil.rmtree(folder, ignore_errors=True)
        os.makedirs(folder)
        with open(os.path.join(folder, "a.txt"), "w") as handle:
            handle.write("the text of %s\n" % name)
        tab = open_tab(app)
        ready = answers(tab, name + "_ready", "cd ~/%s && umask %s && echo up" % (name, mask))
        results.check("a tab for %s" % name, ready == "up", ready)
        folders[name] = (tab, folder)
    one, two = folders["ed_one"][0], folders["ed_two"][0]
    for name, (tab, _) in folders.items():
        app.send("type", "%s micro a.txt\\r" % tab)
        shows(tab, "the text of %s" % name, "micro shows the file in %s" % name)

    # A new file goes where the editor of its tab was started, with the mask of that shell.
    for name, mode in (("ed_one", 0o600), ("ed_two", 0o644)):
        tab, folder = folders[name]
        app.send("type", "%s \x05" % tab)
        page_has(app, tab, "\n>", timeout=5)
        app.send("type", "%s save new.txt\\r" % tab)
        made = os.path.join(folder, "new.txt")
        for _ in range(40):
            if os.path.exists(made):
                break
            time.sleep(0.25)
        got = oct(os.stat(made).st_mode & 0o777) if os.path.exists(made) else "no file"
        results.check("micro in %s saves a new file there" % name, got == oct(mode), got)

    # One Ctrl-q ends each, and the first is no matter for the second.
    for name, other in (("ed_one", "ed_two"), ("ed_two", None)):
        tab = folders[name][0]
        app.send("type", "%s \x11" % tab)
        back = answers(tab, name + "_back")
        results.check("Ctrl-q leaves micro in %s" % name, back == "up", back)
        if not lives("micro in %s was left" % name):
            return
        if other:
            shows(folders[other][0], "the text of %s" % other, "micro in %s goes on" % other)

    # A kill, from another tab.
    for number, signal_name in ((15, "TERM"), (9, "KILL")):
        app.send("type", "%s sh -c 'echo $$ > ~/ed_pid; exec micro a.txt'\\r" % two)
        shows(two, "the text of ed_two", "micro is open for SIG%s" % signal_name)
        answers(one, "ed_kill", "kill -%s $(cat ~/ed_pid); echo $?" % signal_name)
        status = answers(two, "ed_status", "echo $?")
        results.check("SIG%s ends micro" % signal_name, status == str(128 + number), status)
        if not lives("micro was killed by SIG%s" % signal_name):
            return

    # Its tab is closed: what was typed isn't lost.
    app.send("type", "%s micro a.txt\\r" % one)
    shows(one, "the text of ed_one", "micro is open in the tab to be closed")
    app.send("type", "%s unsaved: " % one)
    shows(one, "unsaved: the text", "micro has text that isn't in the file")
    close_tab(app, one)
    if not lives("a tab with micro was closed"):
        return
    app.send("type", "%s micro ../ed_one/a.txt\\r" % two)
    shows(two, "[r]ecover, [i]gnore", "micro tells of the text it kept")
    app.send("type", "%s r\\r" % two)
    shows(two, "unsaved: the text of ed_one", "micro has that text again")
    app.send("type", "%s \x13" % two)
    time.sleep(1)
    app.send("type", "%s \x11" % two)
    back = answers(two, "ed_two_back", "cat ~/ed_one/a.txt")
    results.check("and saves it", back == "unsaved: the text of ed_one", back)

    app.send("type", "%s vi a.txt\\r" % two)
    shows(two, "the text of ed_two", "vi is open in the tab to be closed")
    close_tab(app, two)
    if not lives("a tab with vi was closed"):
        return
    three = open_tab(app)
    results.check("a third tab", answers(three, "ed_three_ready") == "up")
    app.send("type", "%s vi ~/ed_two/a.txt\\r" % three)
    shows(three, "the text of ed_two", "vi opens the file that was open in it")
    app.send("type", "%s :q!\\r" % three)
    back = answers(three, "ed_three_back")
    results.check("vi is left", back == "up", back)
    close_tab(app, three)


def run_inert_control(app, results):
    """A launch without the variable must not answer. SIMCTL_CHILD_ variables stay in the
    environment until the simulator shuts down, so this needs a shutdown first."""
    app.terminate()
    app.shutdown()
    app.boot()
    if os.path.isdir(app.hook_dir):
        shutil.rmtree(app.hook_dir)
    app.launch(hooks=False)
    time.sleep(8)
    answer = app.send("dump", timeout=6)
    results.check("hooks are inert without the variable", answer is None, answer)
    app.terminate()


PARTS = {"windows": run_tests, "files": run_file_tests, "media": run_media_tests, "terminal": run_terminal_tests,
         "editors": run_editor_tests, "inert": run_inert_control}


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--app", required=True)
    parser.add_argument("--platform", choices=("ios", "mac"), default="ios")
    parser.add_argument("--device", help="a simulator's UDID; not for a Mac")
    parser.add_argument("--only", choices=sorted(PARTS), nargs="+", help="these parts and no others")
    parser.add_argument("--out", default=None, help="directory for screenshots")
    parser.add_argument("--keep", action="store_true", help="leave the simulator booted")
    args = parser.parse_args()
    if args.platform == "ios" and not args.device:
        parser.error("--device is needed for iOS")
    out_dir = args.out or tempfile.mkdtemp(prefix="workspace-test-")
    out_dir = os.path.abspath(out_dir)
    os.makedirs(out_dir, exist_ok=True)

    app = MacApp(args.app, out_dir) if args.platform == "mac" else App(args.device, args.app, out_dir)
    results = Results()
    app.boot()
    try:
        app.install()
        if args.only and "windows" not in args.only:
            app.launch()
            app.wait_ready()
            wait_for(app, lambda d: d.get("mode") == "tabs" and d["tabs"])
            app.send("workspace")
        for name, part in PARTS.items():
            if not args.only or name in args.only:
                part(app, results)
        broken = app.failed_web_launches() if results.failures else 0
    finally:
        app.clean_up()
        if not args.keep:
            app.shutdown()
    print("%d passed, %d failed" % (results.passed, len(results.failures)))
    print("screenshots in", out_dir)
    for name in results.failures:
        print("FAILED:", name)
    if broken:
        print("WebKit's processes failed to launch %d times in this simulator, which can fail checks on pages by itself: "
              "run this again once the host is healthy" % broken)
    return 1 if results.failures else 0


if __name__ == "__main__":
    sys.exit(main())
