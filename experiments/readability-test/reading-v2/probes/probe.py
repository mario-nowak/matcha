import re, subprocess, json
R = "/Users/marionowak/projects/matcha/experiments/readability-test/reading-v2"
P = R + "/probes"
CHK = "/Users/marionowak/projects/matcha/experiments/reference-checker"
OUT = "/private/tmp/claude-501/s/087276385691/scratchpad/out.rmeta"

# n: (matcha_use, rust_use, [(label, matcha_write, rust_write, [names needing var/mut])])
# A use that ends with ")" is a call and is printed as is in Rust.
SPEC = {
 "01": ("push.*.x", "push.x", [
   ("ship", "ship = Body { position = Point { x = 1, y = 1 }, velocity = Point { x = 1, y = 1 } };", "ship = Body { position: Point { x: 1, y: 1 }, velocity: Point { x: 1, y: 1 } };", []),
   ("ship.position", "ship.position = Point { x = 9, y = 9 };", "ship.position = Point { x: 9, y: 9 };", []),
   ("ship.velocity", "ship.velocity = Point { x = 9, y = 9 };", "ship.velocity = Point { x: 9, y: 9 };", []),
   ("beacon", "beacon = Point { x = 9, y = 9 };", "beacon = Point { x: 9, y: 9 };", []),
   ("cap", "cap = 9;", "cap = 9;", [])]),
 "02": ("corner.*.x", "corner.x", [
   ("home", "home = Point { x = 9, y = 9 };", "home = Point { x: 9, y: 9 };", []),
   ("shop", "shop = Point { x = 9, y = 9 };", "shop = Point { x: 9, y: 9 };", ["shop"]),
   ("park", "park = Point { x = 9, y = 9 };", "park = Point { x: 9, y: 9 };", []),
   ("homeLabel", "homeLabel = Label { anchor = *park, size = 9 };", "home_label = Label { anchor: &park, size: 9 };", ["homeLabel", "home_label"]),
   ("shopLabel", "shopLabel = Label { anchor = *park, size = 9 };", "shop_label = Label { anchor: &park, size: 9 };", ["shopLabel", "shop_label"]),
   ("layer", "layer = Layer { top = *shopLabel, bottom = *shopLabel };", "layer = Layer { top: &shop_label, bottom: &shop_label };", ["layer"])]),
 "03": ("boost(1)", "boost(1)", [
   ("scores", "append(scores, 9);", "scores.push(9);", []),
   ("bonus", "bonus = 9;", "bonus = 9;", []),
   ("log", "append(log, 9);", "log.push(9);", []),
   ("limit", "limit = 9;", "limit = 9;", [])]),
 "04": ("cursor.hint.*.x", "cursor.hint.x", [
   ("first", "first = Point { x = 9, y = 9 };", "first = Point { x: 9, y: 9 };", ["first"]),
   ("second", "second = Point { x = 9, y = 9 };", "second = Point { x: 9, y: 9 };", ["second"]),
   ("third", "third = Point { x = 9, y = 9 };", "third = Point { x: 9, y: 9 };", []),
   ("note", "note = Point { x = 9, y = 9 };", "note = Point { x: 9, y: 9 };", []),
   ("guide", "guide = *second;", "guide = &second;", [])]),
 "05": ("start.*.x", "start.x", [
   ("depot", "depot = Point { x = 9, y = 9 };", "depot = Point { x: 9, y: 9 };", ["depot"]),
   ("market", "market = Point { x = 9, y = 9 };", "market = Point { x: 9, y: 9 };", []),
   ("harbor", "harbor = Point { x = 9, y = 9 };", "harbor = Point { x: 9, y: 9 };", ["harbor"]),
   ("route", "route = Route { stops = List(*depot), length = 1 };", "route = Route { stops: vec![&depot], length: 1 };", [])]),
 "06": ("chosen.*.*.x", "chosen.x", [
   ("north", "north = Point { x = 9, y = 9 };", "north = Point { x: 9, y: 9 };", []),
   ("south", "south = Point { x = 9, y = 9 };", "south = Point { x: 9, y: 9 };", ["south"]),
   ("zone", "zone = Area { low = Point { x = 1, y = 1 }, high = Point { x = 2, y = 2 } };", "zone = Area { low: Point { x: 1, y: 1 }, high: Point { x: 2, y: 2 } };", []),
   ("weights", "append(weights, 9);", "weights.push(9);", []),
   ("targets", "append(targets, *south);", "targets.push(&south);", ["targets"]),
   ("scale", "scale = 9;", "scale = 9;", [])]),
 "07": ("tip.*", "*tip", [
   ("cursor", "cursor = Point { x = 9, y = 9 };", "cursor = Point { x: 9, y: 9 };", []),
   ("ruler", "ruler = Point { x = 9, y = 9 };", "ruler = Point { x: 9, y: 9 };", []),
   ("spare", "spare = Point { x = 9, y = 9 };", "spare = Point { x: 9, y: 9 };", []),
   ("step", "step = 9;", "step = 9;", [])]),
 "08": ("clamp(1)", "clamp(1)", [
   ("low", "low = Point { x = 9, y = 9 };", "low = Point { x: 9, y: 9 };", ["low"]),
   ("high", "high = Point { x = 9, y = 9 };", "high = Point { x: 9, y: 9 };", []),
   ("origin", "origin = Point { x = 9, y = 9 };", "origin = Point { x: 9, y: 9 };", []),
   ("total", "total = 9;", "total = 9;", []),
   ("bound", "bound = *origin;", "bound = &origin;", [])]),
 "09": ("held.*", "*held", [
   ("depot.counts", "append(depot.counts, 9);", "depot.counts.push(9);", []),
   ("depot.total", "depot.total = 9;", "depot.total = 9;", []),
   ("spare", "spare = Stock { counts = List(9), total = 9 };", "spare = Stock { counts: vec![9], total: 9 };", [])]),
 "10": ("anchor.*.x", "anchor.x", [
   ("dock", "dock = Point { x = 9, y = 9 };", "dock = Point { x: 9, y: 9 };", []),
   ("mill", "mill = Point { x = 9, y = 9 };", "mill = Point { x: 9, y: 9 };", ["mill"]),
   ("gate", "gate = Point { x = 9, y = 9 };", "gate = Point { x: 9, y: 9 };", []),
   ("first", "first = Pin { spot = *gate, weight = 9 };", "first = Pin { spot: &gate, weight: 9 };", []),
   ("second", "second = Pin { spot = *gate, weight = 9 };", "second = Pin { spot: &gate, weight: 9 };", [])]),
 "11": ("batch.rules.*.limit", "batch.rules.limit", [
   ("jobs", "append(jobs, 9);", "jobs.push(9);", []),
   ("done", "append(done, 9);", "done.push(9);", []),
   ("config", "config = Settings { limit = 9, step = 9 };", "config = Settings { limit: 9, step: 9 };", []),
   ("fallback", "fallback = Settings { limit = 9, step = 9 };", "fallback = Settings { limit: 9, step: 9 };", [])]),
 "12": ("focus.*.x", "focus.x", [
   ("road", "road = Segment { from = Point { x = 1, y = 1 }, to = Point { x = 2, y = 2 } };", "road = Segment { from: Point { x: 1, y: 1 }, to: Point { x: 2, y: 2 } };", []),
   ("road.from", "road.from = Point { x = 9, y = 9 };", "road.from = Point { x: 9, y: 9 };", []),
   ("road.to", "road.to = Point { x = 9, y = 9 };", "road.to = Point { x: 9, y: 9 };", []),
   ("rail", "rail = Segment { from = Point { x = 1, y = 1 }, to = Point { x = 2, y = 2 } };", "rail = Segment { from: Point { x: 1, y: 1 }, to: Point { x: 2, y: 2 } };", []),
   ("frame", "frame = Segment { from = Point { x = 1, y = 1 }, to = Point { x = 2, y = 2 } };", "frame = Segment { from: Point { x: 1, y: 1 }, to: Point { x: 2, y: 2 } };", [])]),
}

def run_mt(path):
    out = subprocess.run(f'cd {CHK} && source ~/.nvm/nvm.sh >/dev/null 2>&1 && nvm use >/dev/null 2>&1 && node scripts/check.ts {path}', shell=True, executable='/bin/bash', capture_output=True, text=True).stdout
    return [l for l in out.splitlines() if l.startswith("checker:")][0]

def run_rs(path):
    r = subprocess.run(["rustc", "--edition", "2024", "--crate-type", "lib", "--emit=metadata", "-o", OUT, "-A", "warnings", path], capture_output=True, text=True)
    if r.returncode == 0:
        return "rustc: accepted"
    lines = r.stderr.splitlines()
    errs = []
    for i, l in enumerate(lines):
        if l.startswith("error[") or (l.startswith("error:") and "aborting" not in l):
            loc = next((x.strip() for x in lines[i+1:i+3] if x.strip().startswith("-->")), "")
            loc = loc.replace(P + "/", "")
            errs.append(f"{l} {loc}")
    return "rustc: " + " | ".join(errs)

def make(n, lang, write, use, names, with_use):
    src = open(f"{R}/{n}.{lang}").read().splitlines()
    mark = next(i for i, l in enumerate(src) if "// MARK" in l)
    out = []
    for l in src[:mark+1]:
        for nm in names:
            if lang == "mt":
                l = re.sub(rf"^val {nm} = ", f"var {nm} = ", l)
            else:
                l = re.sub(rf"^(\s*)let {nm} = ", rf"\1let mut {nm} = ", l)
        out.append(l)
    probe_line = len(out) + 1
    if lang == "mt":
        out += [write] + ([f"val probeUse = {use};"] if with_use else [])
    else:
        out += ["    " + write] + ([f'    println!("{{}}", {use});'] if with_use else []) + ["}"]
    return "\n".join(out) + "\n", probe_line

results = {}
controls = {}
for n, (muse, ruse, cands) in SPEC.items():
    for label, mw, rw, names in cands:
        safe = label.replace(".", "-")
        for lang, w, use in (("mt", mw, muse), ("rs", rw, ruse)):
            text, line = make(n, lang, w, use, names, True)
            path = f"{P}/{n}-{safe}.{lang}"
            open(path, "w").write(text)
            verdict = run_mt(path) if lang == "mt" else run_rs(path)
            verdict = verdict.replace(P + "/", "")
            results.setdefault(n, []).append((label, lang, line, w, verdict))
            print(n, lang, label, "| probe line", line, "|", verdict, flush=True)
            if "accepted" not in verdict:
                ctext, _ = make(n, lang, w, use, names, False)
                cpath = f"{P}/{n}-{safe}-control.{lang}"
                open(cpath, "w").write(ctext)
                cverdict = run_mt(cpath) if lang == "mt" else run_rs(cpath)
                controls[f"{n}|{label}|{lang}"] = cverdict.replace(P + "/", "")
                print("   control:", cverdict, flush=True)
json.dump(results, open(f"{P}/results.json", "w"), indent=1)
json.dump(controls, open(f"{P}/controls.json", "w"), indent=1)
