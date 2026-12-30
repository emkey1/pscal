#!/usr/bin/env python3
"""What the documents name is there.

Reads every tracked Markdown file of this repository and of the ones under components/ and src/smallclue, and says
which of these are wrong:

  - a link to a file that isn't there, or to a heading that the file doesn't have, also one to a page of these
    repositories on GitHub;
  - a file or folder that the text names (`src/vm/vm.c`, `Tests/run_all_tests`). Its place counts from the root of
    this repository or of the document's own, from the document's folder, or from the root of a repository that the
    paragraph names ("pscal-core's `src/vm/step.h`");
  - a block of code under a line `<!-- from FILE -->` that isn't in FILE.

Plans, reports, release notes and archived pages say what was so once: only their links are checked.

  run.py [FILE.md...]     exit status 0 when nothing is wrong
"""
import glob
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
PARTS = {name: "components/" + name for name in ("pscal-core", "pascal", "clike", "rea", "aether", "exsh")}
PARTS["smallclue"] = "src/smallclue"
# Documents about another time. What they name was there then.
PAST = re.compile(r"(^|/)(archive|releases|proposals|benchmarks|clean-room|bench/results|results/decisions|training)/|"
                  r"(^|/)(RELEASE_NOTES|CHANGELOG)[^/]*$|"
                  r"_(plan|PLAN|scope|decisions|changelog|findings|stage0)\.md$|ideas_and_todo\.md$|roadmap\.md$|"
                  r"_proposal\.md$|race_retest\.md$|COMPARISON[^/]*\.md$")
# Folders that a word must begin with to be taken for a path, besides the ones that are there.
FOLDERS = {"src", "docs", "tests", "tools", "lib", "examples", "Docs", "Tests", "Examples", "components", "third-party",
           "ios", "cmake"}
PATH = re.compile(r"(?<![\w/.$~}>:-])(?:\./)?([A-Za-z][\w.+-]*(?:/[\w.+*-]+)+)/?(?![\w/<{$-]|\.\{)")
MADE = re.compile(r"(^|/)(build|DerivedData|out)(/|$)|(^|/)[A-Z]+(\.\w+)?(/|$)(?<!README.md)(?<!LICENSE)")
# Files that no clone has when it is new.
NOT_YET = {
    "bench/destinations.local.json": "a user's own list of models for Aether's benchmark",
    "bin/tiny.pbc": "the Tiny compiler, compiled by the build",
    "third-party/curl-8.24.0": "curl's source, which somebody who builds the apps puts there",
    "third-party/openssh/config.h": "made by OpenSSH's configure in a SmallCLUE that is built by itself",
    "Tests/aether_doc_bench": "where Aether's benchmark was; its old reports name that folder",
}
OURS = re.compile(r"https://github\.com/emkey1/([\w-]+)/(?:blob|tree)/main/([^#?]+)(?:#(.*))?$")
FENCE = re.compile(r"^\s*(```+|~~~+)")
FROM = re.compile(r"^\s*<!-- from (\S+) -->\s*$")


def tracked():
    """The Markdown files, as paths from ROOT."""
    found = []
    for part in ["."] + sorted(PARTS.values()):
        folder = os.path.join(ROOT, part)
        done = subprocess.run(["git", "-C", folder, "ls-files", "-co", "--exclude-standard", "*.md"],
                              capture_output=True, text=True)
        names = done.stdout.split("\n") if done.returncode == 0 else [
            os.path.relpath(path, folder) for path in glob.glob(folder + "/**/*.md", recursive=True)]
        for name in names:
            path = os.path.normpath(os.path.join(part, name))
            if name and os.path.isfile(os.path.join(ROOT, path)) and not path.startswith("third-party/"):
                if "/third-party/" not in path and "/external/" not in path and path not in found:
                    found.append(path)
    return found


def part_of(path):
    return next((part for part in PARTS.values() if path.startswith(part + "/")), "")


def slug(heading):
    """The anchor that GitHub gives a heading."""
    text = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", heading.strip().strip("#").strip())
    text = re.sub(r"[`*]|(?<!\w)_|_(?!\w)", "", text).lower()
    return re.sub(r"[^\w\- ]", "", text).replace(" ", "-")


def anchors(path, kept={}):
    if path not in kept:
        found, fenced = {}, False
        for line in open(os.path.join(ROOT, path), encoding="utf-8", errors="replace"):
            if FENCE.match(line):
                fenced = not fenced
            head = None if fenced else re.match(r"^#{1,6}\s+(.*)$", line)
            if head:
                name = slug(head.group(1))
                found[name if name not in found else "%s-%d" % (name, found[name])] = 1
                found[name] = found.get(name, 0) + 1 if name in found else 1
            for name in re.findall(r"<a (?:id|name)=\"([^\"]+)\"", line):
                found[name] = 1
        kept[path] = set(found)
    return kept[path]


# The index of the pages in the apps, which ios/Tools/bundle_docs.sh collects from these folders. Aether's page and the
# licences come from the two scripts named here.
APP_INDEX = "ios/AppDocs/README.md"
APP_FOLDERS = ["Docs"] + ["components/%s/docs" % part for part in ("pascal", "clike", "rea", "exsh", "pscal-core")]
APP_OTHERS = {"Aether/": "components/aether/docs/", "Licenses/": "ios/Tools/bundle_licences.sh"}


def in_the_app(name):
    for start, place in APP_OTHERS.items():
        if name.startswith(start):
            return place + name[len(start):] if place.endswith("/") else place
    return next((folder + "/" + name for folder in APP_FOLDERS
                 if exists(os.path.join(ROOT, folder, name))), os.path.join(os.path.dirname(APP_INDEX), name))


def links(path, text):
    here = os.path.dirname(path)
    bare = re.sub(r"(?s)(```|~~~).*?\1|`[^`\n]*`", "", text)
    targets = re.findall(r"\]\(\s*<?([^)\s>]+)>?(?:\s+\"[^\"]*\")?\s*\)", bare)
    targets += re.findall(r"(?m)^\s*\[[^\]]+\]:\s+(\S+)", bare)
    for target in targets:
        ours = OURS.match(target)
        if ours and (ours.group(1) == "pscal" or ours.group(1) in PARTS):
            there, anchor = os.path.normpath(os.path.join(PARTS.get(ours.group(1), ""), ours.group(2))), ours.group(3)
        elif re.match(r"[a-z][a-z0-9+.-]*:", target):
            continue
        else:
            name, _, anchor = target.partition("#")
            there = os.path.normpath(os.path.join(here, name)) if name else path
            if path == APP_INDEX and name:
                there = in_the_app(name)
        if not exists(os.path.join(ROOT, there)):
            yield "link to %s: no such file" % target
        elif anchor and there.endswith(".md") and anchor.lower() not in anchors(there):
            yield "link to %s: no such heading" % target


def exists(path, listed={}):
    """Is it there under just this name? A Mac's file system takes a name in any case."""
    if not os.path.exists(path):
        return False
    path = os.path.normpath(path)
    while len(path) > len(ROOT):
        path, name = os.path.split(path)
        if path not in listed:
            listed[path] = set(os.listdir(path))
        if name not in listed[path]:
            return False
    return True


def is_there(name, folders):
    for folder in folders:
        path = os.path.join(ROOT, folder, name)
        if any(exists(found) for found in (glob.glob(path) if "*" in name else [path])):
            return True
    return False


def paths(path, text):
    own = part_of(path)
    roots = ["", own, os.path.dirname(path)]
    lines = text.split("\n")
    known = FOLDERS | {name for folder in {"", own} for name in os.listdir(os.path.join(ROOT, folder))
                       if os.path.isdir(os.path.join(ROOT, folder, name)) and not name.startswith((".", "build"))}
    for number, line in enumerate(lines, 1):
        for word in PATH.finditer(re.sub(r"\]\([^)]*\)|https?://\S+", " ", line)):
            name = word.group(1).rstrip(".")
            if name.split("/")[0] not in known or MADE.search(name) or "NAME" in name:
                continue
            if any(name == other or name.startswith(other + "/") for other in NOT_YET):
                continue
            if own == PARTS["aether"] and name.startswith("external/"):
                name = name.replace("external", "components", 1)  # its copies of two repositories, for a build by itself
            if is_there(name, roots):
                continue
            first = number - 1
            while first > 0 and lines[first].startswith("|"):  # a table belongs to the paragraph above it
                first -= 1
            around = " ".join(lines[max(0, first - 3):number + 2])
            named = [part for part_name, part in PARTS.items()
                     if re.search(r"(?<![\w-])%s(?![\w-])" % part_name, around, re.I)]
            if not is_there(name, named):
                yield "line %d: no %s" % (number, name)


def flush(lines):
    """The lines without what they are indented by, which a page may leave out."""
    return "\n".join(line.strip() for line in lines)


def quotations(text):
    lines = text.split("\n")
    for number, line in enumerate(lines):
        source = FROM.match(line)
        if not source:
            continue
        end = next((n for n in range(number + 2, len(lines)) if FENCE.match(lines[n])), None)
        block = flush(lines[number + 2:end])
        file = os.path.join(ROOT, source.group(1))
        if not os.path.exists(file) or end is None or not FENCE.match(lines[number + 1]):
            yield "line %d: no block or no %s" % (number + 1, source.group(1))
        elif block not in flush(open(file, encoding="utf-8").read().split("\n")):
            yield "line %d: the code isn't in %s" % (number + 1, source.group(1))


def main():
    files = [os.path.relpath(os.path.abspath(name), ROOT) for name in sys.argv[1:]] or tracked()
    wrong = 0
    for path in files:
        with open(os.path.join(ROOT, path), encoding="utf-8", errors="replace") as handle:
            text = handle.read()
        found = list(links(path, text)) + list(quotations(text))
        if not PAST.search(path):
            found += paths(path, text)
        for what in found:
            print("FAIL %s: %s" % (path, what))
        wrong += len(found)
    print("%d documents, %d wrong" % (len(files), wrong))
    return 1 if wrong else 0


if __name__ == "__main__":
    sys.exit(main())
