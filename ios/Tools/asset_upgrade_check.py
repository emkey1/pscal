#!/usr/bin/env python3
"""An app update keeps what its owner changed or added in ~/Examples, ~/Docs and /etc, and updates the rest.

Compiles the app's RuntimeAssetInstaller.swift into a small program in a bundle of its own and runs
that as one build after another over the same folder, so it needs a Mac with swiftc, and no app,
simulator or device. etc_upgrade_check.py works the app itself, for /etc.

Usage: asset_upgrade_check.py [--installer RuntimeAssetInstaller.swift]
"""

import argparse
import os
import plistlib
import shutil
import subprocess
import sys
import tempfile
import time
import uuid
from pathlib import Path

MAIN = """import Foundation
enum AppPaths {
    static let documents = URL(fileURLWithPath: ProcessInfo.processInfo.environment["T_DOCS"]!, isDirectory: true)
}
func pscalRuntimeRenewLinks() -> Int { 0 }
RuntimeAssetInstaller.shared.prepareWorkspace()
"""
TOKEN = "@PSCAL_INSTALL_ROOT_RESOLVED@"
WORDS = "words = '%s/etc/words'; "
OWNERS = "{ the owner's }\n"


def files(build: int) -> dict:
    """What a build ships. Its number is in the text of every file."""
    every = {
        "Examples/clike/base/simple_web_server": f'str root = "{TOKEN}"; // {build}\n',
        "Examples/pascal/base/hello": f"program hello; {{ {build} }}\n",
        "Examples/pascal/base/fib": f"program fib; {{ {build} }}\n",
        "Examples/pascal/base/hangman": f"{WORDS % TOKEN}{{ {build} }}\n",
        "Examples/pascal/base/hangman2": f"{WORDS % TOKEN}{{ {build} }}\n",
        "Examples/exsh/base/tool": f"#!/bin/exsh\necho {build}\n",
        "Docs/README.md": f"docs {build}\n",
        "Docs/guide.md": f"guide {build}\n",
        "etc/hosts": f"127.0.0.1 localhost # {build}\n",
        "etc/termcap": f"# {build}\n",
    }
    if build == 1:
        every.update({"Examples/pascal/old/dropped": "program dropped;\n",
                      "Examples/pascal/base/dropped2": "program dropped2;\n",
                      "Docs/gone.md": "gone\n"})
    else:
        every["Examples/pascal/base/later"] = f"program later; {{ {build} }}\n"
        every["Examples/pascal/base/folder"] = f"program folder; {{ {build} }}\n"
    return every


class Check:
    def __init__(self, work: Path, program: Path, record: bool):
        self.work, self.program, self.record = work, program, record
        self.docs = work / "Documents"
        self.home = self.docs / "home"
        self.failures = []

    def run(self, build: int) -> Path:
        """Installs a build in a new folder, as an update does, and starts it."""
        app = self.work / "Bundle/Application" / str(uuid.uuid4()).upper() / "T.app"
        app.mkdir(parents=True)
        shutil.copy2(self.program, app / "T")
        plist = {"CFBundleIdentifier": "test.installer", "CFBundleExecutable": "T", "CFBundleVersion": str(build)}
        (app / "Info.plist").write_bytes(plistlib.dumps(plist))
        built = time.time() - 1000
        for name, text in files(build).items():
            (app / name).parent.mkdir(parents=True, exist_ok=True)
            (app / name).write_text(text)
            os.utime(app / name, (built, built))
        self.start(app)
        return app

    def start(self, app: Path) -> None:
        env = dict(os.environ, T_DOCS=str(self.docs))
        subprocess.run([str(app / "T")], env=env, check=True, capture_output=True, timeout=120)

    def write(self, name: str, text: str, append: bool = False) -> None:
        """The owner changes or makes a file, some time after the update."""
        with open(self.home / name, "a" if append else "w") as f:
            f.write(text)
        later = time.time() + 100
        os.utime(self.home / name, (later, later))

    def want(self, what: str, name: str, text) -> None:
        path = self.home / name
        have = path.read_text() if path.exists() else None
        if have != text:
            self.failures.append(f"{what}: {name} is {have!r}, want {text!r}")

    def updates(self) -> None:
        first = self.run(1)
        self.want("installed", "Examples/pascal/base/hangman", f"{WORDS % first}{{ 1 }}\n")
        self.write("Examples/pascal/base/hello", OWNERS, append=True)
        (self.home / "Examples/pascal/base/hello").chmod(0o755)
        self.write("Examples/pascal/base/hangman2", OWNERS, append=True)
        self.write("Examples/pascal/base/dropped2", OWNERS, append=True)
        self.write("Examples/pascal/base/MyGame", f"{WORDS % first}{OWNERS}")
        self.write("Examples/pascal/base/later", OWNERS)
        (self.home / "Examples/pascal/base/folder").mkdir()
        self.write("Examples/pascal/base/folder/mine", OWNERS)
        self.write("Docs/guide.md", OWNERS, append=True)
        self.write("Docs/notes.md", OWNERS)
        self.write("../etc/hosts", OWNERS, append=True)
        # With this one missing the whole folder used to be replaced.
        (self.home / "Examples/clike/base/simple_web_server").unlink()

        self.start(first)
        what = "the same build again"
        self.want(what, "Examples/pascal/base/hello", "program hello; { 1 }\n" + OWNERS)
        self.want(what, "Examples/pascal/base/MyGame", f"{WORDS % first}{OWNERS}")
        self.want(what, "Examples/clike/base/simple_web_server", f'str root = "{first}"; // 1\n')
        self.want(what, "Docs/notes.md", OWNERS)

        if not self.record:  # as a build before 39 left it
            for name in (".examples.shipped", ".docs.shipped", "../.etc.shipped"):
                (self.home / name).unlink(missing_ok=True)
        second = self.run(2)
        what = "an update"
        self.want(what, "Examples/pascal/base/hello", "program hello; { 1 }\n" + OWNERS)
        if (self.home / "Examples/pascal/base/hello").stat().st_mode & 0o777 != 0o755:
            self.failures.append(f"{what}: Examples/pascal/base/hello lost its execute bit")
        self.want(what, "Examples/pascal/base/hangman2", f"{WORDS % second}{{ 1 }}\n{OWNERS}")
        self.want(what, "Examples/pascal/base/dropped2", "program dropped2;\n" + OWNERS)
        self.want(what, "Examples/pascal/base/MyGame", f"{WORDS % second}{OWNERS}")
        self.want(what, "Examples/pascal/base/later", OWNERS)
        self.want(what, "Examples/pascal/base/folder/mine", OWNERS)
        self.want(what, "Docs/guide.md", "guide 1\n" + OWNERS)
        self.want(what, "Docs/notes.md", OWNERS)
        self.want(what, "../etc/hosts", "127.0.0.1 localhost # 1\n" + OWNERS)
        self.want(what, "../etc/termcap", "# 2\n")
        self.want(what, "Examples/pascal/base/fib", "program fib; { 2 }\n")
        self.want(what, "Examples/pascal/base/hangman", f"{WORDS % second}{{ 2 }}\n")
        self.want(what, "Examples/clike/base/simple_web_server", f'str root = "{second}"; // 2\n')
        self.want(what, "Examples/exsh/base/tool", "#!/bin/exsh\necho 2\n")
        if not os.access(self.home / "Examples/exsh/base/tool", os.X_OK):
            self.failures.append(f"{what}: Examples/exsh/base/tool can't be run")
        self.want(what, "Docs/README.md", "docs 2\n")
        # Nobody can tell whose these are without a record, so then they stay.
        self.want(what, "Examples/pascal/old/dropped", None if self.record else "program dropped;\n")
        self.want(what, "Docs/gone.md", None if self.record else "gone\n")

        # An older build, which kept no record, over a newer one: the folder is that build's.
        shutil.rmtree(self.home / "Examples")
        for name, text in files(1).items():
            if name.startswith("Examples/"):
                (self.home / name).parent.mkdir(parents=True, exist_ok=True)
                (self.home / name).write_text(text.replace(TOKEN, str(first)))
        (self.home / ".examples.version").write_text("1\n")
        self.write("Examples/pascal/base/hello", OWNERS, append=True)
        third = self.run(3)
        what = "an update after an older build"
        self.want(what, "Examples/pascal/base/fib", "program fib; { 3 }\n")
        self.want(what, "Examples/pascal/base/hangman", f"{WORDS % third}{{ 3 }}\n")
        self.want(what, "Examples/pascal/base/hello", "program hello; { 1 }\n" + OWNERS)
        self.want(what, "Docs/README.md", "docs 3\n")
        self.want(what, "Docs/notes.md", OWNERS)


def main() -> int:
    installer = Path(__file__).resolve().parent.parent / "Sources/App/RuntimeAssetInstaller.swift"
    parser = argparse.ArgumentParser(description="An app update keeps the owner's files in ~/Examples, ~/Docs and /etc.")
    parser.add_argument("--installer", type=Path, default=installer)
    args = parser.parse_args()
    failures = []
    with tempfile.TemporaryDirectory() as temporary:
        work = Path(temporary).resolve()
        (work / "main.swift").write_text(MAIN)
        subprocess.run(["swiftc", "-o", work / "T", work / "main.swift", args.installer.resolve()], check=True)
        for record in (True, False):
            check = Check(work / ("record" if record else "none"), work / "T", record)
            check.updates()
            failures += [f"{'with a record' if record else 'with no record'}, {f}" for f in check.failures]
    for failure in failures:
        print("FAIL", failure)
    print("asset upgrade check:", f"{len(failures)} failed" if failures else "passed")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
