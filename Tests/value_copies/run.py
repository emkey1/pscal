#!/usr/bin/env python3
"""Copies of arrays and records stay apart: random Pascal programs against a model.

    Tests/value_copies/run.py PASCAL [--programs N] [--seed S] [--native] [--keep DIR]

A Pascal array or record is a value: after `b := a`, or in a routine that got it as a
parameter without `var`, a change of the one is no change of the other. The VM shares
the storage until somebody writes, and three things went wrong with that:

- a write with a variable index (`x[i].id := 7`, x passed by value) went into the
  storage before it was made x's own, and changed the caller's array;
- a write to a variable by its name, while a parameter had its value, moved the
  variable to new storage: a `var` parameter, a pointer or a `with` that led into it
  stayed behind, in storage that was freed with the parameter;
- a write through such an address changed a value that shared the storage.

Each program declares nested arrays, records, strings and sets, and copies, passes and
changes them and their parts in every way that Pascal has: by constant and variable
indices, by value, `const` and `var` parameters, function results, `with`, pointers,
memory from `new`, and routines in routines that change what is around them. It prints
parts of its variables and parameters as it goes, and all of its variables at the end.
A model in Python (plain objects, copied whole at each assignment) says what it has to
print. A dynamic array is no value but a reference, and so it is in the model: SetLength
gives a variable elements of its own when another one has the array too, and otherwise
the array stays, with every address into it. What a shorter one cuts off lives on for the
addresses that lead into it.

A `const` parameter may be the variable itself or a copy of it, so it is read only
before anything else can be written.

Every program runs in the VM with and without the optimizer; with --native it runs
translated to C as well. A seed gives the same programs on every machine.
"""

import argparse
import concurrent.futures
import copy
import os
import random
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]

# ---- The types ----------------------------------------------------------------------------------------------
INT, STR, SET, BYTE, REAL, CHAR = "integer", "string", "TS", "byte", "double", "char"
SCALARS = (INT, STR, SET, BYTE, REAL, CHAR)


class Arr:
    def __init__(self, name, size, elem, second=0):
        self.name, self.size, self.elem, self.second = name, size, elem, second


class Dyn(Arr):
    """An `array of` with elements 0 to 2, of which the programs use 1 and 2."""


class Rec:
    def __init__(self, name, fields):
        self.name, self.fields = name, fields


class Shared(list):
    """The elements of a dynamic array: whoever copies the array has the same ones."""

    def __deepcopy__(self, _):
        return self


TI = Arr("TI", 3, INT)
TB = Arr("TB", 4, BYTE)
TM = Arr("TM", 2, INT, 3)
TT = Arr("TT", 2, STR)
TR = Rec("TR", [("id", INT), ("tag", STR), ("s", TI), ("x", REAL)])
TA = Arr("TA", 3, TR)
TD = Dyn("TD", 2, TR)
TQ = Rec("TQ", [("a", TA), ("r", TR), ("m", TM), ("t", SET), ("b", TB), ("w", TT), ("d", TD)])
TZ = Arr("TZ", 2, TQ)
AGGREGATES = [TI, TB, TM, TT, TR, TA, TD, TQ, TZ]
DECLARATIONS = """type
  TS = set of 0..7;
  TI = array[1..3] of integer;
  TB = array[1..4] of byte;
  TM = array[1..2, 1..3] of integer;
  TT = array[1..2] of string;
  TR = record id: integer; tag: string; s: TI; x: double; end;
  TA = array[1..3] of TR;
  TD = array of TR;
  TQ = record a: TA; r: TR; m: TM; t: TS; b: TB; w: TT; d: TD; end;
  TZ = array[1..2] of TQ;
  PI = ^TI; PB = ^TB; PM = ^TM; PT = ^TT; PR = ^TR; PA = ^TA; PD = ^TD; PQ = ^TQ; PZ = ^TZ; PN = ^integer; PY = ^byte; PS = ^string;
"""
# A pointer variable's letter for each type that one points to.
POINTED = [(t.name[1], t) for t in AGGREGATES] + [("N", INT), ("Y", BYTE), ("S", STR)]


def type_name(t):
    return t if t in SCALARS else t.name


def fresh(t):
    """The value that `clear` gives a variable of the type."""
    if t is INT or t is BYTE:
        return 0
    if t is REAL:
        return 0.0
    if t is STR or t is CHAR:
        return "a"
    if t is SET:
        return frozenset()
    if isinstance(t, Rec):
        return {name: fresh(ft) for name, ft in t.fields}
    if t.second:
        return [[fresh(t.elem) for _ in range(t.second)] for _ in range(t.size)]
    return (Shared if isinstance(t, Dyn) else list)(fresh(t.elem) for _ in range(t.size))


def shown(t, v):
    """What `show` prints for a value of the type."""
    if t is INT or t is BYTE:
        return "%d " % v
    if t is REAL:
        return "%.1f " % v
    if t is STR or t is CHAR:
        return v + " "
    if t is SET:
        return "".join(str(k) for k in range(8) if k in v) + ". "
    if isinstance(t, Rec):
        return "".join(shown(ft, v[name]) for name, ft in t.fields)
    if t.second:
        return "".join(shown(t.elem, e) for row in v for e in row)
    return "".join(shown(t.elem, e) for e in v)


def routines():
    """`clear` and `show` for each type."""
    out = []
    for t in AGGREGATES:
        n = t.name
        if isinstance(t, Rec):
            clear = " ".join(leaf_clear("v." + name, ft) for name, ft in t.fields)
            show = " ".join(leaf_show("v." + name, ft) for name, ft in t.fields)
            loop = ""
        elif t.second:
            clear = "for i := 1 to %d do for j := 1 to %d do %s" % (t.size, t.second, leaf_clear("v[i, j]", t.elem))
            show = "for i := 1 to %d do for j := 1 to %d do %s" % (t.size, t.second, leaf_show("v[i, j]", t.elem))
            loop = "var i, j: integer; "
        else:
            clear = "for i := 1 to %d do %s" % (t.size, leaf_clear("v[i]", t.elem))
            if isinstance(t, Dyn):
                clear = "v := nil; setlength(v, %d); " % (t.size + 1) + clear
            show = "for i := 1 to %d do %s" % (t.size, leaf_show("v[i]", t.elem))
            loop = "var i: integer; "
        out.append("procedure clear%s(var v: %s); %sbegin %s end;" % (n, n, loop, clear))
        out.append("procedure show%s(const v: %s); %sbegin %s end;" % (n, n, loop, show))
    return "\n".join(out) + "\n"


def leaf_clear(where, t):
    if t is STR:
        return where + " := 'a';"
    if t is SET:
        return where + " := [];"
    if t in SCALARS:
        return where + " := 0;"
    return "clear%s(%s);" % (t.name, where)


def leaf_show(where, t):
    if t is SET:
        return "showset(%s);" % where
    if t is REAL:
        return "write(%s:0:1, ' ');" % where
    if t in SCALARS:
        return "write(%s, ' ');" % where
    return "show%s(%s);" % (t.name, where)


# ---- Places: a variable and the way into it ------------------------------------------------------------------
class Place:
    """`name`, or `name^` for a pointer, then steps: a field's name or a tuple of index texts. Inside `with R do`
    a place in R is `hidden`: its name, R's in the model, is not written."""

    def __init__(self, name, t, steps=(), pointer=False, hidden=False):
        self.name, self.type, self.steps, self.pointer, self.hidden = name, t, tuple(steps), pointer, hidden

    def text(self):
        out = "" if self.hidden else self.name + ("^" if self.pointer else "")
        for step in self.steps:
            if isinstance(step, str):
                out += ("." if out else "") + step
            else:
                out += "[" + ", ".join(step) + "]"
        return out

    def step(self, step, t):
        return Place(self.name, t, self.steps + (step,), self.pointer, self.hidden)


INDEX = {"1": lambda e: 1, "2": lambda e: 2, "i": lambda e: e.get("i"), "j": lambda e: e.get("j"),
         "3 - i": lambda e: 3 - e.get("i"), "3 - j": lambda e: 3 - e.get("j")}


class Letter:
    """The first character of a string, as a place of its own."""

    def __init__(self, holder, key):
        self.holder, self.key = holder, key

    def __getitem__(self, _):
        return self.holder[self.key][0]

    def __setitem__(self, _, letter):
        self.holder[self.key] = letter + self.holder[self.key][1:]


class TooLong(Exception):
    pass


class Env:
    """The model's variables: each name stands for a cell [value], a var parameter for a reference (holder, key)."""

    def __init__(self, globals_, locals_, around=None):
        self.globals, self.locals, self.around = globals_, locals_, around

    def cell(self, name):
        if name in self.locals:
            return self.locals[name]
        return self.around.cell(name) if self.around else self.globals[name]

    def get(self, name):
        holder, key = self.cell(name)
        return holder[key]

    def put(self, name, value):
        holder, key = self.cell(name)
        holder[key] = value

    def ref(self, place):
        """(holder, key) of the place."""
        holder, key = self.cell(place.name)
        if place.pointer:
            holder, key = holder[key]
        for step in place.steps:
            if not isinstance(step, str) and isinstance(holder[key], str):
                holder, key = Letter(holder, key), 0
                continue
            holder = holder[key]
            if isinstance(step, str):
                key = step
            else:
                for index in step[:-1]:
                    holder = holder[INDEX[index](self) - 1]
                key = INDEX[step[-1]](self) - 1
        return holder, key

    def read(self, place):
        holder, key = self.ref(place)
        return holder[key]

    def write(self, place, value):
        holder, key = self.ref(place)
        # In place, so that pointers and var parameters into the old value stay true.
        settle(holder, key, holder[key], copy.deepcopy(value))


def settle(holder, key, old, value):
    if isinstance(old, dict):
        for name in old:
            settle(old, name, old[name], value[name])
    elif isinstance(old, list) and not isinstance(old, Shared):
        for k in range(len(old)):
            settle(old, k, old[k], value[k])
    else:
        holder[key] = value


# ---- Programs --------------------------------------------------------------------------------------------------
class Program:
    def __init__(self, rng):
        self.rng = rng
        self.looks = 0
        self.routines = {}      # by number, one inside another by a pair: (name, parameters, result, locals, body)
        self.globals = [("g%s%d" % (t.name[1], k), t) for t in AGGREGATES for k in (1, 2)]
        self.heap = [("k1", TQ), ("k2", TQ), ("k3", TA)]
        self.everywhere = [Place(n, t) for n, t in self.globals] + [Place(n, t, (), True) for n, t in self.heap]
        for n in range(rng.randint(3, 6)):
            self.routines[n] = self.routine(n)
        everything = self.everywhere
        self.main = self.body(everything, self.pointers("h"), rng.randint(6, 16), 2, list(k for k in self.routines if isinstance(k, int)))
        for k in list(self.routines):
            if isinstance(k, int):
                self.main += self.call(k, everything, everything)

    def pointers(self, letter):
        return [(letter + short, t) for short, t in POINTED]

    def index(self):
        return self.rng.choice(["1", "2", "i", "i", "j", "j", "3 - i", "3 - j"])

    def inside(self, place):
        """One step into an aggregate."""
        t = place.type
        if isinstance(t, Rec):
            name, ft = self.rng.choice(t.fields)
            return place.step(name, ft)
        if t.second:
            return place.step((self.index(), self.index()), t.elem)
        return place.step((self.index(),), t.elem)

    def scalar(self, places, want=None):
        for _ in range(80):
            place = self.rng.choice(places)
            while place.type not in SCALARS:
                place = self.inside(place)
            # An element of an array of strings is a long string, whose characters move with each new text.
            if want is CHAR and place.type is STR and place.steps and isinstance(place.steps[-1], str):
                return place.step(("1",), CHAR)
            if place.type is want or (want is None and place.type is not CHAR):
                return place
        return None

    def aggregate(self, places, want=None):
        for _ in range(160):
            place = self.rng.choice(places)
            while place.type not in SCALARS and (self.rng.random() < 0.45 or (place.hidden and not place.steps)):
                place = self.inside(place)
            if place.type not in SCALARS and (want is None or place.type is want):
                return place
        return None

    def part(self, places, t):
        return self.scalar(places, t) if t in SCALARS else self.aggregate(places, t)

    def routine(self, n, around=()):
        """Routine n. One inside it has the number (n, 1), and what is `around` it for places."""
        rng = self.rng
        inner = "" if around else rng.choice(["", "x"])
        p, l = ("u", "v") if around else ("p", "l")
        kinds = []
        for _ in range(rng.randint(1, 3)):
            kind = rng.choice(["", "", "", "var ", "var ", "const "])
            t = rng.choice([TR, TA, TA, TQ, TZ, TI, TB, TM, TT, TD])
            if kind == "var " and rng.random() < 0.4:
                t = rng.choice([INT, STR, BYTE, SET, CHAR])
            kinds.append((kind, t))
        result = rng.choice([None, None, None, INT, STR, rng.choice(AGGREGATES), rng.choice(AGGREGATES)])
        params = [("%s%d" % (p, k), kind, t) for k, (kind, t) in enumerate(kinds)]
        locals_ = [("%s%d" % (l, k), rng.choice(AGGREGATES)) for k in range(rng.randint(1, 2))]
        values = [Place(name, t) for name, kind, t in params if not kind]
        const = [Place(name, t) for name, kind, t in params if kind == "const "]
        own = values + [Place(name, t) for name, t in locals_]
        # What it was given by value, it also changes by name.
        near = [g for g in self.everywhere if g.type in (TA, TQ, TZ) or any(g.type is t for _, _, t in params)]
        earlier = [k for k in self.routines if isinstance(k, int)]
        body = self.body(own, [], rng.randint(0, 3), 0, [], const) if const else []
        places = [Place(name, t) for name, kind, t in params if kind == "var "] + own * 2 + rng.sample(near, min(4, len(near)))
        if inner:
            self.routines[n, 1] = self.routine(n, places)
            earlier += [(n, 1)] * 3
        body += self.body(places + list(around), self.pointers("q"), rng.randint(3, 9), 1, earlier)
        for place in values:
            for _ in range(2):
                body.append(self.look([place]))
        if result:
            body.append(("result", self.part(places, result) or (Place("gR1", TR).step("id" if result is INT else "tag", result)
                                                                  if result in SCALARS else Place("g%s1" % result.name[1], result))))
        return ("r%d%s" % (n, "x" if around else ""), params, result, locals_, body)

    def look(self, places):
        place = self.aggregate(places) if self.rng.random() < 0.3 else None
        self.looks += 1
        return ("look", place or self.scalar(places), self.looks)

    def call(self, k, writable, readable):
        """A call of routine k, often with the same variable for more than one parameter."""
        rng = self.rng
        name, params, result, _, _ = self.routines[k]
        whole = [p for p in writable if p.type in (TA, TD, TQ, TZ) and not p.steps and not p.hidden]
        if whole and rng.random() < 0.6:
            chosen = rng.choice(whole)
            writable, readable = [chosen] * 3 * len(writable) + writable, [chosen] * 3 * len(readable) + readable
        args = [self.part(writable if kind == "var " else readable, t) for _, kind, t in params]
        if not all(args):
            return []
        # A function's result as it is, for a parameter of another or to be printed.
        for a, (_, kind, t) in enumerate(params):
            made = [m for m in self.routines if isinstance(m, int) and isinstance(k, int) and m < k and self.routines[m][2] is t]
            if kind != "var " and made and rng.random() < 0.3:
                m = rng.choice(made)
                given = [self.part(writable if kind == "var " else readable, t) for _, kind, t in self.routines[m][1]]
                if all(given):
                    args[a] = ("call", m, given)
        if result and rng.random() < 0.3:
            self.looks += 1
            return [("print", ("call", k, args), result, self.looks)]
        target = self.part(writable, result) if result else None
        if result is INT and target and rng.random() < 0.5:
            return [("store", target, ("+", ("place", self.scalar(readable, INT)), ("call", k, args)))]
        return [("call", k, args, target)] if target or not result else []

    def body(self, places, pointers, count, depth, callable_, read_only=(), inside_with=False):
        rng = self.rng
        out, set_ = [], []
        read = list(places) + list(read_only)
        for _ in range(count):
            here = places + set_ * 2
            kind = rng.choices(["store", "copy", "call", "turn", "loop", "with", "point", "text", "inc", "twice", "look", "twins", "own", "length"],
                               [10, 7, 10, 5, 3 if depth else 0, 0 if inside_with else 3, 4, 4, 3, 5, 4, 3, 1, 3])[0]
            if kind == "store":
                target = self.scalar(here)
                out.append(("store", target, self.value(target.type, read + set_)))
            elif kind == "twice":
                target = self.scalar(here, INT)
                if target:
                    out.append(("store", target, ("+", ("place", target), ("number", rng.randint(1, 9)))))
            elif kind == "look":
                out.append(self.look(read + set_))
            elif kind == "copy":
                target = self.aggregate(here)
                source = self.aggregate(read + set_, target.type) if target else None
                if target and source:
                    out.append(("copy", target, source))
            elif kind == "twins":
                # a := b, a store into one of them, a look at both
                target = self.aggregate(here)
                source = self.aggregate(here, target.type) if target else None
                if target and source:
                    out.append(("copy", target, source))
                    changed = self.scalar([rng.choice([target, source])])
                    out.append(("store", changed, self.value(changed.type, read)))
                    out += [self.look([target]), self.look([source])]
            elif kind == "own":
                target = self.aggregate(here, TD)
                if target:
                    out.append(("own", target))
            elif kind == "length":
                target = self.aggregate(here, TD)
                if target:
                    out.append(("length", target, rng.choice([2, 2, 3, 3, 4, 5, 9, 40])))
            elif kind == "call" and callable_:
                out += self.call(rng.choice(callable_), here, read + set_)
            elif kind == "turn":
                out.append(("turn", rng.choice("ij")))
            elif kind == "loop":
                out.append(("loop", rng.choice("ij"),
                            self.body(places, [], rng.randint(1, 4), depth - 1, callable_, read_only, inside_with), "n%d" % depth))
            elif kind == "with":
                target = None
                for _ in range(20):
                    target = self.aggregate(here)
                    if target and isinstance(target.type, Rec):
                        break
                if target and isinstance(target.type, Rec):
                    name = "w%d" % depth
                    inner = self.body(places + [Place(name, target.type, (), True, True)] * (1 + len(places)), [], rng.randint(1, 4),
                                      0, callable_, read_only, True)
                    out.append(("with", target, name, inner))
            elif kind == "point" and pointers:
                name, t = rng.choice(pointers)
                target = self.part(places, t)
                if target:
                    out.append(("point", name, target))
                    set_ = [p for p in set_ if p.name != name] + [Place(name, t, (), True)]
            elif kind == "text":
                target = self.scalar(here, STR)
                if target:
                    out.append(("text", target, rng.choice(["add", "letter", "delete", "insert"]), rng.choice("bcdxyz")))
            elif kind == "inc":
                target = self.scalar(here, rng.choice([INT, SET]))
                if target:
                    out.append(("inc", target, rng.randint(0, 7)))
        return out

    def value(self, t, places):
        rng = self.rng
        source = self.scalar(places, t)
        choice = rng.random()
        if t is INT or t is BYTE:
            if source is None or choice < 0.35:
                return ("number", rng.randint(0, 99))
            if choice < 0.6 or t is BYTE:
                return ("place", source)
            return ("+", ("place", source), ("number", rng.randint(1, 9)))
        if source is not None and choice < 0.6:
            return ("place", source)
        if t is REAL:
            return ("real", rng.randint(0, 99) / 2)
        if t is CHAR:
            return ("text", rng.choice("bcdxyz"))
        if t is STR:
            return ("text", "".join(rng.choice("bcdxyz") for _ in range(rng.randint(1, 4))))
        return ("set", frozenset(rng.sample(range(8), rng.randint(0, 3))))

    # ---- as Pascal ------------------------------------------------------------------------------------------
    def expr(self, e):
        if isinstance(e, Place):
            return e.text()
        if e[0] == "place":
            return e[1].text()
        if e[0] == "call":
            return "%s(%s)" % (self.routines[e[1]][0], ", ".join(self.expr(a) for a in e[2]))
        if e[0] == "number":
            return str(e[1])
        if e[0] == "real":
            return "%.1f" % e[1]
        if e[0] == "text":
            return "'%s'" % e[1]
        if e[0] == "set":
            return "[%s]" % ", ".join(str(k) for k in sorted(e[1]))
        return "%s + %s" % (self.expr(e[1]), self.expr(e[2]))

    def lines(self, body, pad):
        out = []
        for s in body:
            if s[0] == "store":
                out.append("%s := %s;" % (s[1].text(), self.expr(s[2])))
            elif s[0] == "copy":
                out.append("%s := %s;" % (s[1].text(), s[2].text()))
            elif s[0] == "look":
                out.append("write('#%d '); %s writeln;" % (s[2], leaf_show(s[1].text(), s[1].type)))
            elif s[0] == "print":
                out.append("write('#%d '); %s writeln;" % (s[3], leaf_show(self.expr(s[1]), s[2])))
            elif s[0] == "own":
                out.append("%s := copy(%s);" % (s[1].text(), s[1].text()))
            elif s[0] == "length":
                where = s[1].text()
                out.append("setlength(%s, %d);" % (where, s[2]))
                if s[2] == 2:
                    out.append("setlength(%s, 3); clearTR(%s[2]);" % (where, where))
            elif s[0] == "call":
                out.append("%s := %s;" % (s[3].text(), self.expr(s)) if s[3] else self.expr(s) + ";")
            elif s[0] == "turn":
                out.append("%s := 3 - %s;" % (s[1], s[1]))
            elif s[0] == "loop":
                out += ["for %s := 1 to 2 do" % s[3], "begin", "  %s := %s;" % (s[1], s[3])] + self.lines(s[2], "  ") + ["end;"]
            elif s[0] == "with":
                out += ["with %s do" % s[1].text(), "begin"] + self.lines(s[3], "  ") + ["end;"]
            elif s[0] == "point":
                out.append("%s := @%s;" % (s[1], s[2].text()))
            elif s[0] == "text":
                where = s[1].text()
                out.append({"add": "%s := %s + '%s';" % (where, where, s[3]), "letter": "%s[1] := '%s';" % (where, s[3]),
                            "delete": "if length(%s) > 1 then delete(%s, 2, 1);" % (where, where),
                            "insert": "insert('%s', %s, 1);" % (s[3], where)}[s[2]])
            elif s[0] == "inc":
                where = s[1].text()
                out.append("inc(%s, %d);" % (where, s[2]) if s[1].type is INT else "include(%s, %d);" % (where, s[2]))
            elif s[0] == "result":
                out.append("result := %s;" % s[1].text())
        return [pad + line for line in out]

    def text(self):
        out = ["program copies;", "{$mode objfpc}", DECLARATIONS, "var"]
        out += ["  %s: %s;" % (name, t.name) for name, t in self.globals] + ["  %s: ^%s;" % (name, t.name) for name, t in self.heap]
        out.append("procedure showset(const v: TS); var k: integer; begin for k := 0 to 7 do if k in v then write(k); write('. ') end;")
        out.append(routines())
        for n in self.routines:
            if isinstance(n, int):
                out += self.routine_lines(n)
        out.append("procedure run;")
        out.append("var i, j, n0, n1, n2: integer; " + " ".join("h%s: P%s;" % (short, short) for short, _ in POINTED))
        out += ["begin", "  i := 1; j := 2;"] + self.lines(self.main, "  ") + ["end;", "begin"]
        out += ["  clear%s(%s);" % (t.name, name) for name, t in self.globals]
        out += ["  new(%s); clear%s(%s^);" % (name, t.name, name) for name, t in self.heap]
        out.append("  run;")
        out += ["  write('%s '); show%s(%s); writeln;" % (p.name, p.type.name, p.text()) for p in self.everywhere]
        out.append("end.")
        return "\n".join(out) + "\n"

    def routine_lines(self, n):
        name, params, result, locals_, body = self.routines[n]
        head = "; ".join("%s%s: %s" % (kind, p, type_name(t)) for p, kind, t in params)
        out = ["%s %s(%s)%s;" % ("function" if result else "procedure", name, head, ": " + type_name(result) if result else "")]
        out.append("var i, j, n0, n1, n2: integer; " + " ".join("%s: %s;" % (l, t.name) for l, t in locals_))
        out.append("  " + " ".join("q%s: P%s;" % (short, short) for short, _ in POINTED))
        if (n, 1) in self.routines:
            out += ["  " + line for line in self.routine_lines((n, 1))]
        out.append("begin")
        out.append("  i := 1; j := 2; " + " ".join("clear%s(%s);" % (t.name, l) for l, t in locals_))
        return out + self.lines(body, "  ") + ["end;"]

    # ---- in the model ---------------------------------------------------------------------------------------
    def evaluate(self, e, env):
        if isinstance(e, Place):
            return env.read(e)
        if e[0] == "place":
            return env.read(e[1])
        if e[0] == "call":
            return self.called(e[1], e[2], env)
        if e[0] == "+":
            return self.evaluate(e[1], env) + self.evaluate(e[2], env)
        return e[1]

    def variable(self, value):
        """A place for a new variable, one of those that hold what is in it."""
        self.held.append([value])
        return self.held[-1], 0

    def holders(self, array):
        """How many times the variables hold the dynamic array."""
        count, rest = 0, [value for cell in self.held for value in cell]
        while rest:
            value = rest.pop()
            if isinstance(value, dict):
                rest += value.values()
            elif isinstance(value, list):
                count += value is array
                if not isinstance(value, Shared):
                    rest += value
        return count

    def called(self, k, args, env):
        before = len(self.held)
        result = self.call_with(k, args, env)
        del self.held[before:]
        return result

    def call_with(self, k, args, env):
        _, params, result, locals_, inner = self.routines[k]
        own = {"i": ([1], 0), "j": ([2], 0), "result": ([fresh(result) if result else None], 0)}
        for (name, kind, _), arg in zip(params, args):
            own[name] = env.ref(arg) if kind == "var " else self.variable(copy.deepcopy(self.evaluate(arg, env)))
        for name, t in locals_:
            own[name] = self.variable(fresh(t))
        here = Env(env.globals, own, None if isinstance(k, int) else env)
        self.run_body(inner, here)
        return here.get("result")

    def run_body(self, body, env):
        for s in body:
            self.steps += 1
            if self.steps > 4000:
                raise TooLong
            if s[0] == "store":
                env.write(s[1], self.evaluate(s[2], env))
            elif s[0] == "copy":
                env.write(s[1], env.read(s[2]))
            elif s[0] == "look":
                self.out.append("#%d %s\n" % (s[2], shown(s[1].type, env.read(s[1]))))
            elif s[0] == "print":
                self.out.append("#%d " % s[3])
                self.out.append(shown(s[2], self.evaluate(s[1], env)) + "\n")
            elif s[0] == "own":
                env.write(s[1], Shared(copy.deepcopy(list(env.read(s[1])))))
            elif s[0] == "length":
                holder, key = env.ref(s[1])
                if self.holders(holder[key]) > 1:
                    holder[key] = Shared(copy.deepcopy(list(holder[key])))
                if s[2] == 2:
                    holder[key][1] = fresh(TR)
            elif s[0] == "call":
                result = self.called(s[1], s[2], env)
                if s[3]:
                    env.write(s[3], result)
            elif s[0] == "turn":
                env.put(s[1], 3 - env.get(s[1]))
            elif s[0] == "loop":
                for n in (1, 2):
                    env.put(s[1], n)
                    self.run_body(s[2], env)
            elif s[0] == "with":
                env.locals[s[2]] = ([env.ref(s[1])], 0)     # the record is found once, before the first statement
                self.run_body(s[3], env)
            elif s[0] == "point":
                env.locals[s[1]] = ([env.ref(s[2])], 0)
            elif s[0] == "text":
                old = env.read(s[1])
                if len(old) > 200:
                    raise TooLong
                env.write(s[1], {"add": old + s[3], "letter": s[3] + old[1:], "delete": old[:1] + old[2:], "insert": s[3] + old}[s[2]])
            elif s[0] == "inc":
                env.write(s[1], env.read(s[1]) + s[2] if s[1].type is INT else env.read(s[1]) | {s[2]})
            elif s[0] == "result":
                env.put("result", copy.deepcopy(env.read(s[1])))

    def expected(self):
        self.out, self.steps, self.held = [], 0, []
        env = Env({name: self.variable(fresh(t)) for name, t in self.globals}, {"i": ([1], 0), "j": ([2], 0)})
        env.globals.update((name, ([self.variable(fresh(t))], 0)) for name, t in self.heap)
        self.run_body(self.main, env)
        return "".join(self.out) + "".join("%s %s\n" % (p.name, shown(p.type, env.read(p))) for p in self.everywhere)


def programs(seed, count):
    """The first `count` programs of the seed that come to an end soon enough: (number, source, what it prints)."""
    n = 0
    while count:
        program = Program(random.Random("%s/%d" % (seed, n)))
        try:
            expected = program.expected()
        except TooLong:
            pass
        else:
            yield n, program.text(), expected
            count -= 1
        n += 1


def check(job):
    binary, (n, text, expected), modes, folder = job
    path = Path(folder) / ("copies_%d.pas" % n)
    path.write_text(text, encoding="utf-8")
    env = dict(os.environ, PASCAL_LIB_DIR=os.environ.get("PASCAL_LIB_DIR") or str(ROOT / "lib" / "pascal"))
    limit = float(os.environ.get("TEST_TIMEOUT") or 60)
    wrong = []
    for mode in modes:
        try:
            run = subprocess.run([binary, "--no-cache", *mode, str(path)], capture_output=True, text=True, errors="replace",
                                 stdin=subprocess.DEVNULL, timeout=limit, env=env)
        except subprocess.TimeoutExpired:
            wrong.append((mode, "no end within %g s" % limit))
            continue
        if run.returncode != 0 or run.stdout != expected:
            got, want = run.stdout.splitlines(), expected.splitlines()
            first = next((k for k in range(len(want)) if k >= len(got) or got[k] != want[k]), 0)
            wrong.append((mode, "status %d\n    prints  %s\n    must be %s%s" % (
                run.returncode, got[first] if first < len(got) else "(nothing)", want[first], ("\n    " + run.stderr.strip()[:400]) if run.stderr.strip() else "")))
    if not wrong:
        path.unlink()
    return n, wrong


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n", 1)[0])
    parser.add_argument("pascal")
    parser.add_argument("--programs", type=int, default=300)
    parser.add_argument("--seed", default="1")
    parser.add_argument("--native", action="store_true", help="run each program translated to C as well")
    parser.add_argument("--keep", help="a folder for the programs that fail")
    parser.add_argument("--jobs", type=int, default=min(8, os.cpu_count() or 1))
    options = parser.parse_args()
    binary = str(Path(options.pascal).resolve())
    modes = [[], ["-O0"]] + ([["--native"]] if options.native else [])
    with tempfile.TemporaryDirectory(prefix="value_copies.") as made:
        folder = options.keep or made
        os.makedirs(folder, exist_ok=True)
        with concurrent.futures.ThreadPoolExecutor(options.jobs) as pool:
            jobs = [pool.submit(check, (binary, program, modes, folder)) for program in programs(options.seed, options.programs)]
            failed = [(n, wrong) for n, wrong in (job.result() for job in jobs) if wrong]
        for n, wrong in failed[:10]:
            print("[FAIL] program %d of seed %s" % (n, options.seed))
            for mode, what in wrong:
                print("  %s: %s" % (" ".join(mode) or "VM", what))
        print("%d programs, %d wrong" % (len(jobs), len(failed)))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
