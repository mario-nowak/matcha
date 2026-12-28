import re, subprocess, os, sys, json
R = "/Users/marionowak/projects/matcha/experiments/readability-test/reading"
P = "/private/tmp/claude-501/s/087276385691/scratchpad/readability/probes"
CHK = "/Users/marionowak/projects/matcha/experiments/reference-checker"
OUT = "/private/tmp/claude-501/s/087276385691/scratchpad/out.rmeta"

# n: (matcha_use, rust_use, [(label, matcha_write, rust_write, [names needing var/mut])])
SPEC = {
 "01": ("nearest.*.x", "nearest.x", [
   ("home", "home = Point { x = 9, y = 9 };", "home = Point { x: 9, y: 9 };", ["home"]),
   ("shop", "shop = Point { x = 9, y = 9 };", "shop = Point { x: 9, y: 9 };", ["shop"]),
   ("park", "park = Point { x = 9, y = 9 };", "park = Point { x: 9, y: 9 };", ["park"])]),
 "02": ("target.*.x", "target.x", [
   ("road", "road = Line { start = Point { x = 1, y = 1 }, end = Point { x = 2, y = 2 } };", "road = Line { start: Point { x: 1, y: 1 }, end: Point { x: 2, y: 2 } };", ["road"]),
   ("road.start", "road.start = Point { x = 9, y = 9 };", "road.start = Point { x: 9, y: 9 };", ["road"]),
   ("road.end", "road.end = Point { x = 9, y = 9 };", "road.end = Point { x: 9, y: 9 };", ["road"]),
   ("origin", "origin = Point { x = 9, y = 9 };", "origin = Point { x: 9, y: 9 };", ["origin"])]),
 "03": ("bounds.first.*.x", "bounds.first.x", [
   ("stops", "append(stops, Point { x = 9, y = 9 });", "stops.push(Point { x: 9, y: 9 });", ["stops"]),
   ("origin", "origin = Point { x = 9, y = 9 };", "origin = Point { x: 9, y: 9 };", ["origin"])]),
 "04": ("range.highest.*.x", "range.highest.x", [
   ("samples", "append(samples, Point { x = 9, y = 9 });", "samples.push(Point { x: 9, y: 9 });", ["samples"]),
   ("archive", "append(archive, Point { x = 9, y = 9 });", "archive.push(Point { x: 9, y: 9 });", ["archive"])]),
 "05": ("mover.step.*.x", "mover.step.x", [
   ("ball", "ball = Body { position = Point { x = 1, y = 1 }, velocity = Point { x = 1, y = 1 } };", "ball = Body { position: Point { x: 1, y: 1 }, velocity: Point { x: 1, y: 1 } };", ["ball"]),
   ("ball.position", "ball.position = Point { x = 9, y = 9 };", "ball.position = Point { x: 9, y: 9 };", ["ball"]),
   ("ball.velocity", "ball.velocity = Point { x = 9, y = 9 };", "ball.velocity = Point { x: 9, y: 9 };", ["ball"])]),
 "06": ("mover.step.*.x", "mover.step.x", [
   ("ball.position", "ball.position = Point { x = 9, y = 9 };", "ball.position = Point { x: 9, y: 9 };", ["ball"]),
   ("ball.velocity", "ball.velocity = Point { x = 9, y = 9 };", "ball.velocity = Point { x: 9, y: 9 };", ["ball"]),
   ("puck.position", "puck.position = Point { x = 9, y = 9 };", "puck.position = Point { x: 9, y: 9 };", ["puck"]),
   ("puck.velocity", "puck.velocity = Point { x = 9, y = 9 };", "puck.velocity = Point { x: 9, y: 9 };", ["puck"])]),
 "07": ("picked.*.y", "picked.y", [
   ("left", "left = Point { x = 9, y = 9 };", "left = Point { x: 9, y: 9 };", ["left"]),
   ("middle", "middle = Point { x = 9, y = 9 };", "middle = Point { x: 9, y: 9 };", ["middle"]),
   ("right", "right = Point { x = 9, y = 9 };", "right = Point { x: 9, y: 9 };", ["right"]),
   ("chosen", "chosen = Selection { target = *left };", "chosen = Selection { target: &left };", ["chosen"])]),
 "08": ("newest.*.x", "newest.x", [
   ("home", "home = Point { x = 9, y = 9 };", "home = Point { x: 9, y: 9 };", ["home"]),
   ("office", "office = Point { x = 9, y = 9 };", "office = Point { x: 9, y: 9 };", ["office"]),
   ("cafe", "cafe = Point { x = 9, y = 9 };", "cafe = Point { x: 9, y: 9 };", ["cafe"]),
   ("visited", "append(visited, *home);", "visited.push(&home);", ["visited"])]),
 "09": ("middle.*.x", "middle.x", [
   ("start", "start = Point { x = 9, y = 9 };", "start = Point { x: 9, y: 9 };", ["start"]),
   ("end.* (the cell from the first create)", "end.* = Point { x = 9, y = 9 };", "*end = Point { x: 9, y: 9 };", []),
   ("path", "path = Segment { from = *start, to = *start };", "path = Segment { from: &start, to: &start };", ["path"]),
   ("pool", "pool = Arena();", "pool = Arena { cells: RefCell::new(Vec::new()) };", ["pool"])]),
 "10": ("second.*.anchor.*.x + second.*.size", "second.anchor.x + second.size", [
   ("home", "home = Point { x = 9, y = 9 };", "home = Point { x: 9, y: 9 };", ["home"]),
   ("shop", "shop = Point { x = 9, y = 9 };", "shop = Point { x: 9, y: 9 };", ["shop"]),
   ("pool", "pool = Arena();", "pool = Arena { cells: RefCell::new(Vec::new()) };", ["pool"])]),
 "11": ("anchor.*.x", "anchor.x", [
   ("home", "home = Point { x = 9, y = 9 };", "home = Point { x: 9, y: 9 };", ["home"]),
   ("park", "park = Point { x = 9, y = 9 };", "park = Point { x: 9, y: 9 };", ["park"]),
   ("marker", "marker = Shape.Circle(9);", "marker = Shape::Circle(9);", ["marker"])]),
 "12": ("low.*", "*low", [
   ("sensor", "sensor = Reading.Exact(9);", "sensor = Reading::Exact(9);", ["sensor"]),
   ("minimum", "minimum = 9;", "minimum = 9;", ["minimum"]),
   ("backup", "backup = 9;", "backup = 9;", ["backup"])]),
}

def run_mt(path):
    out = subprocess.run(f'cd {CHK} && source ~/.nvm/nvm.sh >/dev/null 2>&1 && nvm use >/dev/null 2>&1 && node scripts/check.ts {path}', shell=True, executable='/bin/bash', capture_output=True, text=True).stdout
    return [l for l in out.splitlines() if l.startswith("checker:")][0]

def run_rs(path):
    r = subprocess.run(["rustc", "--edition", "2024", "--crate-type", "bin", "--emit=metadata", "-o", OUT, "-A", "warnings", path], capture_output=True, text=True)
    if r.returncode == 0:
        return "rustc: accepted"
    lines = r.stderr.splitlines()
    errs = []
    for i, l in enumerate(lines):
        if l.startswith("error[") or (l.startswith("error:") and "aborting" not in l):
            loc = next((x.strip() for x in lines[i+1:i+3] if x.strip().startswith("-->")), "")
            errs.append(f"{l} {loc}")
    return "rustc: " + " | ".join(errs)

def make(n, lang, write, use, names):
    src = open(f"{R}/{n}.{lang}").read().splitlines()
    mark = next(i for i, l in enumerate(src) if "// MARK" in l)
    head = src[:mark+1]
    out = []
    for l in head:
        for nm in names:
            if lang == "mt":
                l = re.sub(rf"^val {nm} = ", f"var {nm} = ", l)
            else:
                l = re.sub(rf"^(\s*)let {nm} = ", rf"\1let mut {nm} = ", l)
        out.append(l)
    probe_line = len(out) + 1
    if lang == "mt":
        out += [write, f"val probeUse = {use};"]
    else:
        out += ["    " + write, f'    println!("{{}}", {use});', "}"]
    return "\n".join(out) + "\n", probe_line

results = {}
for n, (muse, ruse, cands) in SPEC.items():
    for label, mw, rw, names in cands:
        for lang, w, use in (("mt", mw, muse), ("rs", rw, ruse)):
            text, line = make(n, lang, w, use, names)
            safe = re.sub(r"[^a-z.]", "", label.split(" ")[0]).replace(".", "-")
            path = f"{P}/{n}-{safe}.{lang}"
            open(path, "w").write(text)
            verdict = run_mt(path) if lang == "mt" else run_rs(path)
            results.setdefault(n, []).append((label, lang, line, w, verdict))
            print(n, lang, label, "| probe line", line, "|", verdict, flush=True)
json.dump(results, open(f"{P}/results.json", "w"), indent=1)
