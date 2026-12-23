import json, re
R = "/Users/marionowak/projects/matcha/experiments/readability-test/reading-v2"
K = "/private/tmp/claude-501/s/087276385691/scratchpad/v2/key"
results = json.load(open(R + "/probes/results.json"))
controls = json.load(open(R + "/probes/controls.json"))
spec_src = open(R + "/probes/probe.py").read()
ns = {}
exec(spec_src.split("def run_mt")[0], ns)
SPEC = ns["SPEC"]

TRAPS = {
 "1": "reborrow", "2": "chain through stored references", "3": "only one argument flows",
 "4": "late use", "5": "loop or branch", "6": "closure", "7": "generic `T` is a reference",
 "8": "two reference fields",
}

PAIRS = {
 "01": dict(topic="A reborrow passed to a function with two reference parameters, where only one flows into the result", traps="1, 3, 4", verdict="accepted", err=("-", "-"),
   qm="`ship`", qr="`ship`", agree=True,
   result="Both languages agree. The Matcha arrow `-> body.*.velocity` names one field, but the argument is the reborrow `&pilot.*`, so `push` keeps `pilot` in use, and `pilot` is a write reference to all of `ship`. Rust behaves the same way through the implicit reborrow of `pilot`. `beacon` and `cap` do not flow into the result."),
 "02": dict(topic="References stored in structures, read through a chain of references, and used again many lines later", traps="2, 4", verdict="one error", err=("29", "32"),
   qm="`home`", qr="`home`, `shop`, `home_label`, `shop_label`", agree=False,
   result="**The languages disagree on question 3.** In Matcha, `corner` is a copy of the reference in `homeLabel.anchor`. A copy takes over the arrow of its source (R5), so `corner` points at `home` only. In Rust, `Layer<'a>` holds `&'a Label<'a>`, so the borrows of the labels and the references inside them share one lifetime. `corner` has type `&'a Point`, so it keeps the loans of `home_label`, `shop_label`, `home` and `shop` alive. `layer` is free in both languages, because `corner` does not depend on the borrow `view`."),
 "03": dict(topic="Closures that capture by reference and are called again many lines later", traps="6, 4", verdict="one error", err=("26", "27"),
   qm="`scores`, `limit`", qr="`scores`, `limit`", agree=True,
   result="Both languages agree. `boost` captures `best` and `limit`, and `best` points into `scores`. `bonus` and `log` belong to `record`, not to `boost`. The error is the write to `bonus`: `record` captures it and is called again at Matcha line 30 and Rust line 31."),
 "04": dict(topic="A reference that may point at different places after a loop with a branch, stored next to a write reference in one structure", traps="5, 8", verdict="accepted", err=("-", "-"),
   qm="`first`, `second`, `note`", qr="`first`, `second`, `third`, `note`", agree=False,
   result="**The languages disagree on question 3.** `guide` keeps `first` if the loop runs zero times, and it may point at `second` or `note` after it. Matcha follows each field, so `cursor.hint` does not cover `third`. Rust's `Cursor<'a>` has one lifetime for both fields, so a use of `cursor.hint` keeps the `&mut third` loan of `cursor.focus` alive too."),
 "05": dict(topic="A generic function whose `T` is a reference at the call, with a list of references in a structure", traps="7, 2", verdict="accepted", err=("-", "-"),
   qm="`depot`, `market`", qr="`depot`, `market`, `harbor`", agree=False,
   result="**The languages disagree on question 3.** Matcha resolves the arrow `-> values[_].*` at the call: `start` points where the list's references point at that moment, at `depot` or `market`. In Rust, `T` is `&'a Point` with the one lifetime of `Route<'a>`. The later `route.stops.push(&harbor)` puts the loan of `harbor` into the same lifetime, so `start` keeps `harbor` borrowed. Neither language keeps `route` borrowed, because `start` points past the list."),
 "06": dict(topic="A generic function and a plain function with several reference parameters, where only one flows into the result", traps="7, 3", verdict="one error", err=("29", "33"),
   qm="`north`, `south`, `targets`", qr="`north`, `south`, `targets`", agree=True,
   result="Both languages agree. `chosen` points into an element of `targets`, and that element points at `north` or `south`. `weights` does not flow into the result of `pick`, and `corner` returns into `zone` only, so `weights`, `scale` and `zone` can change. The error is the write to `north` while `chosen` is still used on the next line."),
 "07": dict(topic="A structure with a write reference and a read reference, and reborrows of the write reference", traps="1, 8", verdict="one error", err=("25", "29"),
   qm="`cursor`", qr="`cursor`, `ruler`", agree=False,
   result="**The languages disagree on question 3.** `tip` comes from a reborrow of `editor.target`. Matcha follows that field only, so `tip` covers `cursor`. Rust's `Editor<'a>` has one lifetime for both fields. The reborrow of `*editor.target` needs `'a` to outlive `tip`, so the loan of `ruler` in `editor.guide` stays alive too. The error itself is the same in both: `editor.guide` is still used on the next line."),
 "08": dict(topic="Closures that capture a reference that points at one of two places after a branch", traps="6, 5", verdict="accepted", err=("-", "-"),
   qm="`low`, `high`, `bound`", qr="`low`, `high`", agree=False,
   result="**The languages disagree on question 3.** `bound` points at `low` or `high`, and `clamp` reads through it. A Matcha closure captures the name `bound` with `*` (R31), so a new value for `bound` is an error while `clamp` is in use. A Rust closure captures places (edition 2021 and later): `clamp` borrows the point behind `bound`, not the variable `bound`. So rustc accepts a new value for `bound`. `origin` and `total` are arguments or captures of other closures, not of `clamp`."),
 "09": dict(topic="A reborrow of a write reference, with a result that is used again many lines later", traps="1, 4", verdict="one error", err=("27", "30"),
   qm="`depot` (both `depot.counts` and `depot.total`)", qr="`depot` (both `depot.counts` and `depot.total`)", agree=True,
   result="Both languages agree. The Matcha arrow names `stock.*.counts`, but the argument is the reborrow `&keeper.*`, so `held` keeps `keeper` in use, and `keeper` covers all of `depot`. Rust reborrows `keeper` implicitly, with the same effect. The error is the write through `keeper` while `held` is still used at Matcha line 29 and Rust line 32."),
 "10": dict(topic="References stored in structures and read through a chain, in a structure with a write reference field and a read reference field", traps="2, 8", verdict="accepted", err=("-", "-"),
   qm="`mill`", qr="`dock`, `mill`", agree=False,
   result="**The languages disagree on question 3.** In Matcha, `anchor` is a copy of the reference in `second.spot`, so it points at `mill` only. Rust's `Board<'a, 'b>` keeps the borrows of the pins (`'a`) apart from the references inside them (`'b`), but both pins share `'b`. `anchor` has type `&'b Point`, so it keeps the loans of `dock` and `mill` alive. `first` and `second` are free in both languages. `gate` is borrowed only after the `// MARK` line."),
 "11": dict(topic="A structure with a write reference field and a read reference field, where the read field changes on one path, and a use many lines later", traps="8, 5, 4", verdict="one error", err=("25", "28"),
   qm="`config`, `fallback`", qr="`jobs`, `config`, `fallback`", agree=False,
   result="**The languages disagree on question 3.** `batch.rules` points at `config` or, on one path, at `fallback`. Matcha follows the field `rules` alone. Rust's `Batch<'a>` has one lifetime for both fields, so a use of `batch.rules` keeps the `&mut jobs` loan of `batch.queue` alive too. The error is the write to `fallback` while `batch` is still used at Matcha line 30 and Rust line 33."),
 "12": dict(topic="A function with two lifetimes, where only one argument flows into the result, called in a loop with a branch", traps="3, 5", verdict="accepted", err=("-", "-"),
   qm="`road`, `rail`", qr="`road`, `rail`", agree=True,
   result="Both languages agree. After the loop, `focus` points into `road` (no iteration, or the `else` path) or into `rail`. `frame` is the window argument, which does not flow into the result. After the `// MARK` line, `focus` gets a new value that points into `rail` only, so the later writes to `road` are fine."),
}

def clean(text):
    lines = text.splitlines()
    drop = ("zoxide:", "Please ensure that zoxide", "If the issue persists", "https://github.com/ajeetdsouza", "Disable this message")
    lines = [l for l in lines if not l.startswith(drop)]
    while lines and not lines[0].strip():
        lines.pop(0)
    out = []
    for l in lines:
        if out and not out[-1].strip() and not l.strip():
            continue
        out.append(l)
    return "\n".join(out).rstrip()

def mark_line(n, ext):
    src = open(f"{R}/{n}.{ext}").read().splitlines()
    return next(i for i, l in enumerate(src) if "// MARK" in l) + 1

def short(verdict):
    v = verdict.replace("checker: ", "").replace("rustc: ", "")
    if v == "accepted":
        return "accepted"
    return "**rejected**: " + v

out = []
out.append("""# Answer key, round 2

Readers never see this file.

## How the key was made

1. Questions 1 and 2 come from the tools. Matcha: `npm run check -- <file>`, run in `experiments/reference-checker`. Only the `checker:` line counts. The `interpreter:` line runs one path, with every `?` false, and is shown because the command prints it. Rust: `rustc 1.96.0` with `--edition 2024 --crate-type lib --emit=metadata -A dead_code`. A library crate never calls `main`, so `-A dead_code` hides the warnings that every function is unused. The line `exit code: N` is added by the shell.
2. Question 3 comes from probes, not from opinion. For each candidate place, a copy of the program ends at the `// MARK` line, writes the place, and then uses the marked reference once. A rejection means that the marked reference can point into the place.
3. Each rejected probe has a control: the same copy without the later use. Every control is accepted. So each rejection comes from the marked reference, not from something else in the program.
4. For a program with an error, the probe copy ends before the error line, because every `// MARK` line comes before the first error.
5. A whole-variable write overlaps every field. So when only a field conflicts, the key names the field. When every probed field of a variable conflicts, the key names the variable.
6. A probe writes a whole variable where it can. A list is written with `append` or `push`, which is a write to the whole list. Pair 09 writes the two fields of `depot` one by one, to show that the arrow `-> stock.*.counts` does not narrow the conflict to `depot.counts`.
7. `probes/probe.py` builds every probe and control, runs both tools, and writes `probes/results.json` and `probes/controls.json`. The probe files are in `probes/`, named `NN-place.mt` and `NN-place.rs`, with `-control` for the controls.
8. Every program with an error was also checked with the error line removed. Both tools accept that copy, so each program has exactly one error.

## Scoring

1. Question 1 is correct if the answer matches the tool.
2. Question 2 is correct if the line number matches. For an accepted program, the correct answer is `-`.
3. Question 3 is correct if the set of places is exactly the key's set for the reader's language. Score a whole variable as equal to the list of all its fields. Record partial answers too: places missing and places too many.

## Traps

Each pair uses at least two of these traps. Each trap appears in at least two pairs.

| Trap | Meaning | Pairs |
|---|---|---|
| 1 | Reborrows: `&w.*` in Matcha, implicit reborrows in Rust | 01, 07, 09 |
| 2 | References stored in structures, then read through a chain of two or more references | 02, 05, 10 |
| 3 | A function with two or more arrows or lifetimes, where only one argument flows into the result | 01, 06, 12 |
| 4 | A reference that is used again many lines later | 01, 02, 03, 09, 11 |
| 5 | A loop or branch, where a reference may point at different places on different paths | 04, 08, 11, 12 |
| 6 | Closures that capture by reference | 03, 08 |
| 7 | Generic functions with a `T` that is a reference at the call | 05, 06 |
| 8 | A structure with references in two fields, where a write to one field's target is allowed and a write to the other is not | 04, 07, 10, 11 |

## Summary

| Program | Topic | Traps | Verdict | First error: Matcha / Rust | Question 3: Matcha | Question 3: Rust | Question 3 agrees? |
|---|---|---|---|---|---|---|---|""")
for n, p in PAIRS.items():
    err = "-" if p["err"][0] == "-" else f"line {p['err'][0]} / line {p['err'][1]}"
    out.append(f"| {n} | {p['topic']} | {p['traps']} | {p['verdict']} | {err} | {p['qm']} | {p['qr']} | {'yes' if p['agree'] else '**no**'} |")
acc = [n for n, p in PAIRS.items() if p["verdict"] == "accepted"]
dis = [n for n, p in PAIRS.items() if not p["agree"]]
out.append(f"""
Six pairs are accepted ({", ".join(acc)}) and six have one error. Every pair has the same verdict in both languages, and the error is on the same statement.

Question 3 disagrees in {len(dis)} pairs ({", ".join(dis)}):

1. One lifetime for a structure (04, 07, 11): idiomatic Rust gives a structure of references one lifetime. A use of one field keeps the loans of every field alive. Matcha arrows follow each field.
2. One lifetime for nested references (02, 10): `&'a Label<'a>`, or two pins of one `Board<'a, 'b>`, put several targets into one lifetime. A reference copied out of one of them keeps all of them borrowed in Rust. In Matcha, a copy takes over the arrow of its source only.
3. One lifetime for all elements of a list (05): a reference pushed into a `Vec<&'a Point>` later joins the lifetime of a result that was taken before the push. A Matcha arrow `-> values[_].*` is resolved at the call.
4. Closure captures (08): a Matcha closure captures the name `bound`. A Rust closure captures the place behind the reference, so a new value for `bound` is allowed. Here Matcha is the stricter language.

## Found while building the programs

The prototype is stricter than needed at one more spot. A call result whose arrow follows references stored behind a reference argument keeps that reference in use, although the result points past it. Example: with `val planner = *route;` and `val start = first(items(planner.*.stops));`, where `first` has the arrow `-> values[_].*`, the checker rejects `append(route.stops, *harbor);` while `start` is in use (R8: `planner` is still in use). The interpreter finds no violation, and rustc accepts the same code. The same call with `items(route.stops)` is accepted. The non-generic arrow `-> values[_].*` on `[]*Point` behaves the same. Pair 05 avoids this spot: it calls `first(items(route.stops))`.
""")

for n, p in PAIRS.items():
    mt = clean(open(f"{K}/{n}.mt.txt").read())
    rs = clean(open(f"{K}/{n}.rs.txt").read())
    acc_m = "yes" if p["verdict"] == "accepted" else "no"
    out.append(f"""
## {n}

Topic: {p['topic']}. Traps: {p['traps']}.

| Language | 1. Accepted? | 2. First error line | 3. Places |
|---|---|---|---|
| Matcha | {acc_m} | {p['err'][0]} | {p['qm']} |
| Rust | {acc_m} | {p['err'][1]} | {p['qr']} |

### Matcha: `npm run check -- ../readability-test/reading-v2/{n}.mt`

```text
{mt}
```

### Rust: `rustc --edition 2024 --crate-type lib --emit=metadata -A dead_code -o <scratchpad>/out.rmeta {n}.rs`

```text
{rs}
```

### Probes for question 3
""")
    muse, ruse, cands = SPEC[n]
    out.append(f"Each probe copies the program up to and including the `// MARK` line (Matcha line {mark_line(n, 'mt')}, Rust line {mark_line(n, 'rs')}), adds the write below, then uses the marked reference once: Matcha `val probeUse = {muse};`, Rust `println!(\"{{}}\", {ruse});` and the closing `}}`. A `val` or `let` of the written name becomes `var` or `let mut`. A control copy without the later use must be accepted.\n")
    out.append("| Place | Matcha write | Matcha result | Rust write | Rust result | Controls |")
    out.append("|---|---|---|---|---|---|")
    rows = {}
    for label, lang, line, w, verdict in results[n]:
        rows.setdefault(label, {})[lang] = (w, verdict)
    for label, _, _, _ in cands:
        mw, mv = rows[label]["mt"]
        rw, rv = rows[label]["rs"]
        ctrl = []
        for lang, name in (("mt", "Matcha"), ("rs", "Rust")):
            key = f"{n}|{label}|{lang}"
            if key in controls:
                ctrl.append(f"{name} {controls[key].replace('checker: ', '').replace('rustc: ', '')}")
        out.append(f"| `{label}` | `{mw}` | {short(mv)} | `{rw}` | {short(rv)} | {'; '.join(ctrl) if ctrl else '-'} |")
    out.append(f"\nResult: {p['result']}\n")

open(R + "/answers.md", "w").write("\n".join(out).rstrip() + "\n")
