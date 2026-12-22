// Run with Node 24 from experiments/reference-checker. No generated files.
// Two independent checks: the authority relation in section 2.3, then source
// regressions against the prototype. The finite relation has no heap or CFG.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { checkProgram } from "../src/checker.ts";
import { interpret } from "../src/interpreter.ts";
import { parseProgram } from "../src/parser.ts";

// Three single-valued, unique reference slots. Concrete values are linked
// objects. Reusing a slot never changes earlier objects' parent pointers.
const slots = [0, 1, 2];
const operations = [];
for (const to of slots) {
    operations.push({ kind: "root", to }, { kind: "end", to });
    for (const from of slots) {
        operations.push({ kind: "borrow", to, from });
        if (from !== to) operations.push({ kind: "move", to, from });
    }
}

function concreteStep(values, { kind, to, from }) {
    const next = values.slice();
    if (kind === "move") {
        next[to] = values[from];
        next[from] = null;
    } else if (kind === "end") {
        next[to] = null;
    } else {
        next[to] = { parent: kind === "root" ? null : values[from] };
    }
    return next;
}

function isDerived(value, ancestor) {
    for (let cursor = value; cursor; cursor = cursor.parent) {
        if (cursor === ancestor) return true;
    }
    return false;
}

// Bit h in row v means the current value at v can act through the current
// loan at h. This only tests ancestry, never writability or overlap.
function authority(values) {
    return values.map(value => slots.reduce((row, h) =>
        isDerived(value, values[h]) ? row | (1 << h) : row, 0));
}

function transfer(rows, { kind, to, from }) {
    const next = rows.map(row => row & ~(1 << to));
    if (kind === "move") {
        next[to] = next[from];
        next[from] = 0;
        return next.map(row => row & (1 << from) ? (row & ~(1 << from)) | (1 << to) : row);
    }
    const inherited = kind === "borrow" ? next[from] : 0;
    next[to] = kind === "end" ? 0 : inherited | (1 << to);
    return next;
}

const join = (left, right) => left.map((row, i) => row & right[i]);
const histories = new Map();
const work = [[null, null, null]];
let steps = 0;
while (work.length) {
    const values = work.pop();
    const rows = authority(values);
    // Future operations can observe only occupancy and ancestry among
    // current slots. Dead intermediate loans can never be named again.
    const key = rows.join(",");
    if (histories.has(key)) continue;
    histories.set(key, values);
    for (const op of operations) {
        if (op.from !== undefined && !values[op.from]) continue;
        const after = concreteStep(values, op);
        assert.deepEqual(transfer(rows, op), authority(after), JSON.stringify({ rows, op }));
        work.push(after);
        steps++;
    }
}

let joins = 0;
let unionWouldGrant = 0;
for (const a of histories.values()) {
    for (const b of histories.values()) {
        const left = authority(a);
        const right = authority(b);
        const merged = join(left, right);
        for (const v of slots) {
            for (const h of slots) {
                const expected = isDerived(a[v], a[h]) && isDerived(b[v], b[h]);
                assert.equal(Boolean(merged[v] & (1 << h)), expected);
                if (a[v] && b[v] && a[h] && b[h] && !expected && ((left[v] | right[v]) & (1 << h))) {
                    unionWouldGrant++;
                }
            }
        }
        // A transfer after a join must not create spurious permission.
        for (const op of operations) {
            if (op.from !== undefined && (!a[op.from] || !b[op.from])) continue;
            const result = transfer(merged, op);
            for (const path of [a, b]) {
                const actual = authority(concreteStep(path, op));
                assert.deepEqual(join(result, actual), result, JSON.stringify({ left, right, op }));
            }
        }
        joins++;
    }
}
assert.deepEqual([histories.size, steps, joins], [29, 519, 841], "finite domain coverage");
assert.ok(unionWouldGrant > 0, "negative control: union should grant unjustified ancestry");
console.log("Authority:", histories.size, "states,", steps, "steps,", joins, "ordered joins");

// These test the prototype separately. An expected rejection must have
// the specified cause. An acceptance must also pass the concrete run.
let runs = 0;
function check(name, source, expected = "accepted", choices = [[]], errors) {
    const program = parseProgram(source);
    const verdict = checkProgram(program);
    assert.equal(verdict.accepted ? "accepted" : verdict.law.split(" ")[0], expected, name + " " + JSON.stringify(verdict));
    for (const [index, path] of choices.entries()) {
        const { violations } = interpret(program, path);
        if (verdict.accepted) assert.deepEqual(violations, [], name);
        if (errors) assert.deepEqual(violations.map(v => v.kind), errors[index], name + " path " + path);
        runs++;
    }
}

check("projected store after free", "explicit frees; var b = Box(1); free(b); b.* = 42;", "L5", [[]], [["use-after-move"]]);
check("whole root revival", "explicit frees; var b = Box(1); free(b); b = Box(2); b.* = 3; free(b);");
check("immutable binding of writer", "var x = 1; val w = &x; w.* = 2;");
check("shared step cannot write", "var x = 1; val w = &x; val r = *w; r.*.* = 2;", "L4", [[]], [["shared-write"]]);
check("value changed in its old slot",
    "var x = 1; var w = &x; val child = &w.*; w = &child.*; child.* = 2; w.* = 3;", "L1", [[]], [["unique-alias"]]);
const branch = "var x = 1; var y = 2; var w = &x; val child = &w.*; if ? { w = &child.*; } else { w = &y; } ";
check("reversed ancestry on one edge", branch + "child.* = 2; w.* = 3;", "L1", [[true], [false]], [["unique-alias"], []]);
check("fresh unrelated value", "var x = 1; var y = 2; var w = &x; val child = &w.*; w = &y; w.* = 3; child.* = 4;");
check("incoming parameter and surviving result",
    "item pass(p: &int): &int -> p.* = { return &p.*; }; var x = 1; val w = pass(&x); w.* = 3;");
check("earlier argument kept until call",
    "item pair(p: &int, q: *int): unit = { }; var x = 1; pair(&x, *x);", "L1");
check("cleanup on both exits",
    "explicit frees; item finish(): int ! = { val b = Box(1); defer free(b); if ? { fail; } return b.*; }; val answer = try finish();",
    "accepted", [[true], [false]]);
check("error cleanup after transfer",
    "explicit frees; item consume(^owned: Box<int>): int ! = { free(owned); if ? { fail; } return 1; }; " +
    "item finish(^b: Box<int>): int ! = { errdefer free(b); return try consume(^b); }; val box = Box(1); val answer = try finish(^box);", "L5", [[true], [false]], [["use-after-move"], []]);

const probes = ["L2", "L1", "L4", "L2", "accepted", "accepted", "accepted", "accepted", "accepted", "accepted",
    "accepted", "types", "types", "L3", "L6", "L6", "L2"];
for (const [index, expected] of probes.entries()) {
    const name = "p" + String(index + 1).padStart(2, "0");
    const file = new URL("../examples/core-model/" + name + ".mt", import.meta.url);
    check(name, readFileSync(file, "utf8"), expected);
}
console.log("Prototype:", runs, "runs including", probes.length, "existing probes");

