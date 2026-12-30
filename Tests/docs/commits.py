#!/usr/bin/env python3
"""Every commit that the documents name is there.

Runs aether's tools/check_doc_refs.py over the Markdown files of this repository, of the ones under components/ and of
src/smallclue. A commit may be in any of them, or in the forks under third-party/; aether's own run of that program
knows only aether, rea and pscal-core. The records of Aether's benchmark and training runs are left out, since they name
commits and files of other projects. commits.allowlist has what only looks like a commit of ours.

  commits.py     exit status 0 when nothing is wrong, 77 where a repository's history isn't complete
"""
import glob
import os
import re
import subprocess
import sys

sys.dont_write_bytecode = True
from run import PARTS, ROOT, part_of, tracked

CHECKER = os.path.join(ROOT, "components/aether/tools/check_doc_refs.py")
RECORDS = re.compile(r"^components/aether/(bench|results|training)/")
REPOS = dict(PARTS, micro="third-party/micro", openrsync="third-party/openrsync")


def main():
    documents = [path for path in tracked() if not RECORDS.match(path)]
    known = dict(os.environ, PSCAL_UMBRELLA=ROOT, AETHER_REA_DIR=os.path.join(ROOT, PARTS["rea"]),
                 AETHER_PSCAL_CORE_DIR=os.path.join(ROOT, PARTS["pscal-core"]))
    found = wrong = 0
    for name, part in [("pscal", "")] + sorted(PARTS.items()):
        folder = os.path.join(ROOT, part) if part else ROOT
        command = [sys.executable, "-B", CHECKER, "--root", folder]
        command += [word for path in documents if part_of(path) == part
                    for word in ("--glob", glob.escape(os.path.relpath(os.path.join(ROOT, path), folder)))]
        command += [word for other, place in REPOS.items() if place != part and other not in ("rea", "pscal-core")
                    for word in ("--repo", "%s=%s" % (other, os.path.join(ROOT, place)))]
        if name != "aether":  # it has a list of its own
            command += ["--allowlist", os.path.join(ROOT, "Tests/docs/commits.allowlist")]
        done = subprocess.run(command, capture_output=True, text=True, env=known)
        if done.returncode == 77 or "incomplete history" in done.stdout:
            print(done.stdout.strip())
            return 77
        counted = re.search(r"doc commit references: (\d+)", done.stdout)
        found += int(counted.group(1)) if counted else 0
        print("%s: %s" % (name, counted.group(0) if counted else "the checker failed"))
        if done.returncode != 0 or not counted:
            wrong += 1
            print("".join(line + "\n" for line in (done.stdout + done.stderr).split("\n")
                          if not line.startswith(("doc commit", "  resolved"))).strip())
    if found < 500:  # aether's change log alone has more
        print("Only %d commits found: this doesn't read what it should." % found)
        wrong += 1
    print("%d commits named, %d repositories with a wrong one" % (found, wrong))
    return 1 if wrong else 0


if __name__ == "__main__":
    sys.exit(main())
