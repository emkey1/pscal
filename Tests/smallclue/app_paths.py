"""Paths as an app's tools show them.

A tool of the iOS and Mac apps takes the home folder for its root: it finds /tmp/x at ~/tmp/x, and shows ~/tmp/x as
/tmp/x. The suites here run on such a tool too, in a home that holds all their files (Tests/tools/in_own_home.sh).
"""
import os
import subprocess
from typing import Callable


def shown_by(tool: str) -> Callable[[str], str]:
    """What turns a path, or a text with paths in it, into what this tool shows."""
    # Only the apps' tools have addt.
    if subprocess.run([tool, "type", "addt"], capture_output=True).returncode != 0:
        return lambda text: text
    home = os.path.normpath(os.environ["HOME"])
    homes = sorted({home, os.path.realpath(home)}, key=len, reverse=True)

    def shown(text: str) -> str:
        for home in homes:
            text = text.replace(home + "/", "/")
        return text

    return shown
