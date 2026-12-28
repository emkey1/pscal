#!/usr/bin/env python3
"""--step and --step-from (vm/step.h): step.py FRONT_END SAMPLE.

Stepping a program to its end gives what running it gives, and each command
stops where it says, for the sample in each language.
"""
import json
import os
import signal
import subprocess
import sys
import tempfile
import time

front_end, sample = sys.argv[1:3]
language = os.path.basename(front_end)
lines = open(sample, encoding="utf-8").read().split("\n")
failures = 0


def check(what, ok):
    global failures
    if not ok:
        failures += 1
        print(f"FAIL {language}: {what}")


def line_with(text, after=0):
    return next(n for n, line in enumerate(lines, 1) if n > after and text in line)


def run(*options):
    done = subprocess.run([front_end, "--no-cache", *options, sample], capture_output=True, timeout=60)
    return done.returncode, done.stdout, done.stderr


def stepped(commands):
    with tempfile.TemporaryDirectory() as folder:
        out, orders = os.path.join(folder, "out"), os.path.join(folder, "in")
        with open(orders, "w") as file:
            file.write("".join(command + "\n" for command in commands))
        result = run(f"--step={out}", f"--step-from={orders}")
        states = [json.loads(line) for line in open(out, encoding="utf-8")]
    check(f"{commands[:3]}: the program ran to its end as it does by itself", result == plain)
    check(f"{commands[:3]}: the last state is the end", states[-1].get("ended") is True)
    return states[:-1]


def value(places, name):
    return next((p["value"] for p in places if p["name"].lower().split("@")[0] == name.lower()), None)


plain = run()
check("runs", plain[0] == 0 and b"14 20" in plain[1] or b"34" in plain[1])

# Every instruction, each following from the one before.
with tempfile.TemporaryDirectory() as folder:
    out = os.path.join(folder, "out")
    check("--step alone: same output", run(f"--step={out}") == plain)
    states = [json.loads(line) for line in open(out, encoding="utf-8")]
end = states.pop()
check("steps count up by one", [s["step"] for s in states] == list(range(len(states))))
check("the end counts them all", end.get("ended") and end["step"] == len(states))
check("starts at the first instruction", states[0]["at"] == 0)
with tempfile.TemporaryDirectory() as folder:
    out = os.path.join(folder, "out")
    subprocess.run([front_end, f"--explore={out}", sample], check=True)
    code = next(r for r in map(json.loads, open(out, encoding="utf-8")) if r.get("code") == "compiled")
starts = {i["at"] for i in code["instructions"]}
check("stops only where instructions start", all(s["at"] in starts for s in states))

# In the routine that squares: its parameter, by name.
square = line_with({"pascal": "N * N"}.get(language, "* n"))
inside = [s for s in states if s.get("line") == square]
check("the routine is on top of the stack", inside and all(s["frames"][-1]["name"].lower() == "evensquare" for s in inside))
check("its parameter has its name and value", inside and value(inside[0]["frames"][-1]["locals"], "n") == "2")
names = [p["name"].lower() for s in states for f in s["frames"] for p in f["locals"] if s is inside[0]]
check(f"each variable once, none that isn't the program's: {names}", len(names) == len(set(names)) and "main" not in names)
check("what it has pushed is on its stack",
      any([v["value"] for v in s["frames"][-1]["stack"]][-2:] == ["2", "2"] for s in inside))
if language in ("pascal", "rea"):  # in the others they are all main's
    check("globals at the end", value(end["globals"], "total") == "20")
else:
    check("main's variables at its end", value([s for s in states if s["frames"][-1]["name"] == "main"][-1]["frames"][-1]["locals"], "total") == "20")

# Commands. The call is on one line of the loop, the next on the line after.
call = line_with({"pascal": ":= EvenSquare("}.get(language, "= evenSquare("))
to_call = [f"until {call}"]
check("until", [s.get("line") for s in stepped(to_call)][-1] == call)
states = stepped(to_call + ["over"])
check("over", states[-1]["line"] == call + 1 and len(states[-1]["frames"]) == len(states[-2]["frames"]))
states = stepped(to_call + ["line"])
check("line goes into a routine", states[-1]["frames"][-1]["name"].lower() == "evensquare")
states = stepped(to_call + ["line", "out"])
check("out", len(states[-1]["frames"]) == len(states[-3]["frames"]) and states[-1]["line"] == call)
target = max(starts)
check("to", stepped([f"to {target}"])[-1]["at"] == target)
check("step", [s["step"] for s in stepped(["step", "step", "nonsense", "step"])] == [0, 1, 2, 3])
check("run", len(stepped(["run"])) == 1)

# Waiting on a pipe: it answers each command, and Ctrl-C ends it.
with tempfile.TemporaryDirectory() as folder:
    out, orders = os.path.join(folder, "out"), os.path.join(folder, "in")
    os.mkfifo(out)
    os.mkfifo(orders)
    program = subprocess.Popen([front_end, f"--step={out}", f"--step-from={orders}", sample],
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    answers, commands = open(out, encoding="utf-8"), open(orders, "w")
    check("a pipe: the first state", json.loads(answers.readline())["step"] == 0)
    commands.write("step\n")
    commands.flush()
    check("a pipe: the next", json.loads(answers.readline())["step"] == 1)
    before = time.time()
    program.send_signal(signal.SIGINT)
    try:
        program.wait(5)
    except subprocess.TimeoutExpired:
        program.kill()
    check("Ctrl-C while it waits", program.returncode in (130, -signal.SIGINT) and time.time() - before < 2)

code, _, errors = run("--step=/nowhere/at/all")
check("a file it can't write", code != 0 and b"/nowhere/at/all" in errors)

print(f"{language}: stepped, {end['step']} instructions" + (f", {failures} failures" if failures else ""))
sys.exit(1 if failures else 0)
