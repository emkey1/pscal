"""What each tool is given as its program: nothing, a folder, a file it may not read, a pipe, a file that is
no program. The front ends and the VM's tools all say it the same way, `tool: name: reason`.
"""
import os

from cases import Case, EXTENSIONS

FRONT_ENDS = ("pascal", "clike", "rea", "aether")
COMPILERS = FRONT_ENDS + ("pscaljson2bc",)
LOADERS = ("pscalvm", "pscald")
SEVEN = {"pascal": "program p; begin writeln(7); end.\n", "clike": 'int main() { printf("7\\n"); return 0; }\n', "rea": "writeln(7);\n",
         "aether": "fn main() -> Void { fx { println(7); } }\n", "exsh": "echo 7\n"}
REMARK = {"pascal": "{ %s }\n", "clike": "/* %s */\n", "rea": "/* %s */\n", "aether": "// %s\n", "exsh": "# %s\n"}
MISSING, FOLDER, DENIED = "No such file or directory", "Is a directory", "Permission denied"


def given(tool, what, arg, status, message, **more):
    return Case("sources/%s/%s" % (tool, what), tool, None, status, "", once=message, arg=arg, lines=8, **more)


CASES = []
for tool in COMPILERS + ("exsh",):
    shell = tool == "exsh"
    CASES += [given(tool, "no such file", "nothing", 127 if shell else 1, "%s: nothing: %s" % (tool, MISSING)),
              given(tool, "a folder", "folder", 126 if shell else 1, "%s: folder: %s" % (tool, FOLDER), files={"folder/": ""})]
    if os.getuid() != 0:
        CASES.append(given(tool, "a file it may not read", "secret", 126 if shell else 1, "%s: secret: %s" % (tool, DENIED), files={"secret": ("x\n", 0)}))
for tool in LOADERS:
    CASES += [given(tool, "no such file", "nothing", 1, "nothing: cannot open: " + MISSING),
              given(tool, "a folder", "folder", 1, "folder: cannot read: " + FOLDER, files={"folder/": ""}),
              given(tool, "an empty file", "empty", 1, "truncated header (0 bytes)", files={"empty": ""}),
              given(tool, "a file that is no bytecode", "text", 1, "not a PSB3 bytecode file", files={"text": "This is a text of some length.\n" * 9})]
CASES += [
    Case("sources/pscalasm/a folder", "pscalasm", None, 1, "", says=FOLDER, files={"folder/": ""}, commands=[["pscalasm", "folder", "out.pbc"]]),
    Case("sources/pscalasm/no such file", "pscalasm", None, 1, "", says=MISSING, commands=[["pscalasm", "nothing", "out.pbc"]]),
]
for tool in FRONT_ENDS + ("exsh",):
    # A pipe has no size to ask for, and holds 64 KB at most: the program is longer.
    long = REMARK[tool] % ("x" * 300000) + SEVEN[tool]
    CASES += [Case("sources/%s/a pipe" % tool, tool, None, 0, "7\n", arg="/dev/stdin", stdin=long),
              Case("sources/%s/a long remark" % tool, tool, long, 0, "7\n")]
for tool in FRONT_ENDS:
    CASES.append(Case("sources/%s/bytes that are no text" % tool, tool, b"\x7fELF\x02\x01\x01\x00" + bytes(range(256)) * 40, 1, "", lines=8))
