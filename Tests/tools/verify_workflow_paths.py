#!/usr/bin/env python3
"""Every file and folder of this repository that a workflow names is there, but
for those that git ignores: a job makes them itself.

A workflow that runs seldom, a release or a nightly one, would otherwise tell
of a file that has moved only on the day it is needed.
"""
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
FOLDERS = ("Docs", "Tests", "cmake", "components", "ios", "lib", "src", "third-party", "tools")
# Not after a slash or a word: "$DIR/Tests/x" and "../lib/x" are places elsewhere.
PATH = re.compile(r"(?<![\w./$}-])(?:\./)?((?:" + "|".join(FOLDERS) + r")/[\w./+-]+)")


def ignored(path: str) -> bool:
    return subprocess.run(["git", "check-ignore", "-q", path], cwd=ROOT).returncode == 0


def main() -> int:
    named = set()
    for workflow in sorted((ROOT / ".github" / "workflows").glob("*.yml")):
        for line in workflow.read_text(encoding="utf-8").splitlines():
            for match in PATH.finditer(line):
                named.add((workflow.name, match.group(1).rstrip(".")))
    missing = sorted((name, path) for name, path in named if not (ROOT / path).exists() and not ignored(path))
    for name, path in missing:
        print(f"{name} names {path}, which is not there")
    if not named:
        print("no workflow names a path, so this looks for the wrong thing")
    print(f"{len(named)} paths, {len(missing)} missing")
    return 1 if missing or not named else 0


if __name__ == "__main__":
    sys.exit(main())
