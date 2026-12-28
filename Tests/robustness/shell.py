"""The shell calling itself without end. It says so and goes on with the next line; it never runs out of stack.

How deep it goes depends on the stack. What bash does as well is tested in the shell's own corpus,
components/exsh/tests.
"""
from cases import Case

NEXT = "\necho the next line runs\n"
FORMS = {
    "a function": "f() { f; }; f",
    "two functions": "f() { g; }; g() { f; }; f",
    "a function in a group": "f() { { if true; then for i in 1; do f; done; fi; }; }; f",
    "eval": "x='eval \"$x\"'; eval \"$x\"",
    "a function's arithmetic": "x='y'; y='x'; echo $((x))",
    "a file that reads itself": ". ./again.sh",
}
CASES = []
for stack in (8192, 1024):
    for name, text in FORMS.items():
        CASES.append(Case("shell/%d KB/%s calls itself" % (stack, name), "exsh", text + NEXT, 0, "the next line runs\n", says="exceeded", stack=stack,
                          files={"again.sh": ". ./again.sh\n"}, lines=12))
CASES += [
    Case("shell/FUNCNEST", "exsh", "FUNCNEST=5\nf() { echo $1; f $(($1 + 1)); }\nf 1; echo not reached\necho the next line runs\n", 0,
         "1\n2\n3\n4\n5\nthe next line runs\n", says="maximum function nesting level exceeded (5)"),
    # Each level is a process of its own, up to the stack's end.
    Case("shell/a command substitution calls itself", "exsh", "f() { echo x$(f); }\nf > out; echo ended\n", 0, "ended\n", says="exceeded", stack=1024, limit=60, lines=400),
    # A pipe is open only between the two commands it joins, so any number of them needs few files.
    Case("shell/200 commands in a pipeline and 60 files", "exsh", "ulimit -Sn 60\np=cat; i=0; while [ $i -lt 199 ]; do p=\"$p | cat\"; i=$((i+1)); done\n"
         "eval \"echo through | $p\"; echo \"after $? ${#PIPESTATUS[@]}\"\n", 0, "through\nafter 0 1\n"),
    # Without one the script ends, and a substitution is empty; both used to go on in silence.
    Case("shell/no file left for a pipe", "exsh", "x=$(echo sub); echo \"$x\"\nulimit -n 4\nx=$(echo sub); echo \"<$x>\"\necho through | cat\necho not reached\n",
         129, "sub\n<>\n", once=("cannot make pipe for command substitution: ", "pipe error: "), lines=5, apart=True),
]
