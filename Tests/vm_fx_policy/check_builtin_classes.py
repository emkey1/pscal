#!/usr/bin/env python3
"""Every core builtin must have an effect class, or be listed as having none.

--deny lets a builtin it knows nothing about through, so a name added to the dispatch
table without a class is a hole in the sandbox: Pascal's Rewrite emptied files under
--deny io that way. usage: check_builtin_classes.py [path to builtin.c]
"""
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
SOURCE = HERE.parents[1] / "components/pscal-core/src/backend_ast/builtin.c"


def names(source, opening):
    start = source.index(opening)
    table = source[start:source.index("\n};", start)]
    table = re.sub(r"/\*.*?\*/|//[^\n]*", "", table, flags=re.S)
    return [n.lower() for n in re.findall(r'\{\s*"([^"]+)"\s*,', table)]


def main():
    source = Path(sys.argv[1] if len(sys.argv) > 1 else SOURCE).read_text()
    core = set(names(source, "vmBuiltinDispatchTable[] = {"))
    classed = names(source, "kEffectClassifiedNames[] = {")
    without = [word for line in (HERE / "builtins_without_effects.txt").read_text().splitlines()
               if not line.startswith("#") for word in line.split()]
    if len(core) < 300 or len(classed) < 100:
        sys.exit(f"read only {len(core)} builtins and {len(classed)} classes: has builtin.c changed its layout?")
    problems = [f"{n}: no effect class. Add it to kEffectClassifiedNames in builtin.c, or to "
                "builtins_without_effects.txt if it does nothing outside the program"
                for n in sorted(core - set(classed) - set(without))]
    problems += [f"{n}: in both lists" for n in sorted(set(classed) & set(without))]
    problems += [f"{n}: in builtins_without_effects.txt, but no such builtin" for n in sorted(set(without) - core)]
    problems += [f"{n}: twice in kEffectClassifiedNames" for n in sorted({n for n in classed if classed.count(n) > 1})]
    if problems:
        sys.exit("\n".join(problems))
    print(f"{len(core)} core builtins: {len(core & set(classed))} with an effect class, {len(without)} without")


main()
