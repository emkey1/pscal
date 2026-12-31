"""What the tables in this folder are made of."""

# Any exit status will do, as long as the program ended by itself: not by a signal, and in time.
ENDS = "ends by itself"

# Files that are pipes. Nobody opens the first. The second is open all the time but never read or written, so
# a line from it never comes and it is soon full. The third is open from the start and read a second
# after its writer has come.
NOBODY, SILENT, LATE = [type(name, (), {}) for name in ("NOBODY", "SILENT", "LATE")]

EXTENSIONS = {"pascal": "pas", "clike": "cl", "rea": "rea", "aether": "aether", "exsh": "sh"}


class Case:
    """One program and what has to come of it.

    text      the program, or a function that makes it, or None for one that is not written (see `arg`)
    status    its exit status, or ENDS
    out       all of its standard output, or None if that is not checked
    says      each of these is in its output or its messages
    once      so is each of these, one time only
    never     none of these is
    files     more files beside it: name -> text, or (text, mode), or one of the pipes above; a name that ends
              in / is a folder
    arg       what the tool is given in place of the program's file
    args      options before it
    commands  other commands for the same files, and the last of them is judged; `>` as in the shell
    stdin     what is typed
    redirect  `< mute` or `> mute`, as in the shell, for a file `mute`
    signal    "INT" or "TERM", which it gets a moment after it has made the file `ready`
    late      says what is wrong with the text that the reader of the LATE pipe got
    stack     KB of stack
    limit     seconds
    lines     the most lines it may print
    apart     needs programs of its own on disk, which the app has not
    """

    def __init__(self, name, tool, text=None, status=0, out=None, says=(), once=(), never=(), files=None, arg=None,
                 args=(), commands=None, stdin=None, redirect="", signal=None, late=None, stack=None, limit=20, lines=60,
                 apart=False):
        self.name, self.tool, self.text, self.status, self.out = name, tool, text, status, out
        self.says, self.once, self.never = [[x] if isinstance(x, str) else list(x) for x in (says, once, never)]
        self.files, self.arg, self.args, self.commands = files or {}, arg, list(args), commands
        self.stdin, self.redirect, self.signal, self.late = stdin, redirect, signal, late
        self.stack, self.limit, self.lines, self.apart = stack, limit, lines, apart
        self.file = "t." + EXTENSIONS[tool] if tool in EXTENSIONS else None

    def also(self, status, printed):
        """What else is wrong, for a case with a rule of its own."""
        return []
