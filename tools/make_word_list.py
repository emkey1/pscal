#!/usr/bin/env python3
"""Makes etc/words, the list the hangman examples pick from, so that where it comes from is known.

It holds the words of PSCAL's own documentation, in at least three of its files, that are also in web2: the headwords of
Webster's Second International of 1934, whose copyright has lapsed. BSD and macOS have that as /usr/share/dict/web2.

  tools/make_word_list.py          writes etc/words, and the copy that CLike's own tests have
  tools/make_word_list.py --check  says what is wrong with etc/words as it is; needs no web2, and uses it if it is there
"""
import collections
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
WORDS = ROOT / "etc" / "words"
CLIKES = ROOT / "components" / "clike" / "tests" / "etc" / "words"  # for its tests alone; the same list
WEB2 = Path("/usr/share/dict/web2")
LONGEST = 14
# Not for a guessing game: abbreviations and leftovers of code that Webster happens to have as well.
NOT_THESE = set("alod avo bam char christ con echo err ess fae grep hex init int ism lath lys mho mon ret sib sla sri stat "
                "syre tae trig tst tyre unix ure var vei wen xor yan yen".split())
OTHERS = re.compile(r"(^|/)(third-party|third_party|external|bench|training|results|smallclue|LICENSE)")


def webster() -> set:
    return {w for w in WEB2.read_text().split() if w.isascii() and w.isalpha() and w.islower()}


def made() -> list:
    names = subprocess.run(["git", "ls-files", "--recurse-submodules", "*.md"], cwd=ROOT, check=True,
                           capture_output=True, text=True).stdout.splitlines()
    known = webster()
    files = collections.Counter()
    for name in names:
        if OTHERS.search(name):
            continue
        text = (ROOT / name).read_text(errors="ignore")
        text = re.sub(r"`[^`\n]*`", " ", re.sub(r"```.*?```", " ", text, flags=re.S))
        files.update(set(re.findall(r"(?<![\w/.\-'])[a-z]{4,%d}(?![\w/\-'(=])" % LONGEST, text)) & known)
    return sorted(w for w, count in files.items() if count >= 3 and w not in NOT_THESE)


def wrong(words: list) -> list:
    said = []
    if words != sorted(set(words)):
        said.append("not sorted, or a word is there twice")
    said += [f"not a plain word: {w}" for w in words if not re.fullmatch(r"[a-z]{4,%d}" % LONGEST, w)]
    if WEB2.exists():
        said += [f"not in web2: {w}" for w in sorted(set(words) - webster())]
    if sum(6 <= len(w) <= 9 for w in words) < 1000:
        said.append("fewer than 1000 words of 6 to 9 letters, which hangman5 wants")
    return said


def main() -> int:
    if sys.argv[1:] == ["--check"]:
        said = wrong(WORDS.read_text().splitlines())
        if CLIKES.exists() and CLIKES.read_bytes() != WORDS.read_bytes():
            said.append("components/clike/tests/etc/words is another list")
        print("\n".join(said[:20]) if said else "etc/words is as it should be")
        return 1 if said else 0
    if sys.argv[1:]:
        print(__doc__.strip(), file=sys.stderr)
        return 2
    words = made()
    for path in (WORDS, CLIKES):
        path.write_text("".join(w + "\n" for w in words))
    print(f"{len(words)} words")
    return 0


if __name__ == "__main__":
    sys.exit(main())
