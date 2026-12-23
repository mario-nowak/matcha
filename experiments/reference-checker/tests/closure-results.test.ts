import { describe, expect, it } from "vitest";
import { checkProgram, type Law, type Verdict } from "../src/checker.ts";
import { interpret } from "../src/interpreter.ts";
import { parseProgram } from "../src/parser.ts";

// R56: a closure that leaves a call keeps the loans of its captures. See "Slice 17" in RULES.md. For each rejection
// with a reference rule, the interpreter reports a real error on the same program.

function checkSource(lines: string[]): Verdict {
    return checkProgram(parseProgram(lines.join("\n")));
}

function expectRejection(result: Verdict, law: Law, line: number, message?: RegExp): void {
    expect(result).toMatchObject({ accepted: false, law, line });
    if (message) {
        expect(result).toMatchObject({ message: expect.stringMatching(message) });
    }
}

function countViolations(lines: string[]): number {
    return interpret(parseProgram(lines.join("\n")), []).violations.length;
}

const plainPass = ["item pass(^value: (int) => int): (int) => int -> value.* = {", "    return value;", "};"];
const genericPass = ["item pass<T>(^value: T): T = {", "    return value;", "};"];
const genericKeep = ["item keep<T>(list: &List<T>, ^kept: T): unit = {", "    append(list.*, kept);", "};"];
const reader = ["var sum = 0;", "var reader = (m: int) => sum + m;"];
const writer = ["var sum = 0;", "var writer = (m: int) => {", "    sum = sum + m;", "};"];

describe("closures that a call gives back (R56)", () => {
    it("rejects with the type rule when checking a function that returns a closure without an arrow", () => {
        const result = checkSource(["item pass(^value: (int) => int): (int) => int = {", "    return value;", "};", ...reader, "var g = pass(^reader);", "sum = 5;", "val y = g(1);"]);

        expectRejection(result, "types", 1, /R21: the result of 'pass' holds the reference \(int\) => int without an arrow/);
    });

    it("rejects with L2 when checking a write to a place that a reading closure captured while its copy from a plain function is still called", () => {
        const lines = [...plainPass, ...reader, "var g = pass(^reader);", "sum = 5;", "val y = g(1);"];

        const result = checkSource(lines);

        expectRejection(result, "L2 stable reader", 7);
        expect(countViolations(lines)).toBeGreaterThan(0);
    });

    it("accepts a write to a place that a reading closure captured when checking a closure from a plain function after its last call", () => {
        const result = checkSource([...plainPass, ...reader, "var g = pass(^reader);", "val y = g(1);", "sum = 5;"]);

        expect(result).toEqual({ accepted: true });
    });

    it("accepts writes to any place when checking a closure that captures nothing and comes back from a plain function", () => {
        const result = checkSource([...plainPass, "var sum = 0;", "var plain = (m: int) => m + 1;", "var g = pass(^plain);", "sum = 5;", "val y = g(1);"]);

        expect(result).toEqual({ accepted: true });
    });

    it("rejects with L6 when checking a function that returns its closure parameter under an arrow to another parameter", () => {
        const result = checkSource(["item pick(x: *int, ^value: (int) => int): (int) => int -> x.* = {", "    return value;", "};", "var a = 1;", "var plain = (m: int) => m;", "var g = pick(*a, ^plain);"]);

        expectRejection(result, "L6 honest signature", 2, /may point into 'value\.\?'/);
    });

    it("rejects with L2 when checking a write to the target of a parameter that a closure created in the callee captured", () => {
        const lines = ["item make(x: *int): (int) => int -> x.* = {", "    return (n: int) => n + x.*;", "};", "var a = 1;", "var g = make(*a);", "a = 2;", "val y = g(1);"];

        const result = checkSource(lines);

        expectRejection(result, "L2 stable reader", 6);
        expect(countViolations(lines)).toBeGreaterThan(0);
    });

    it("accepts a write to another place when checking a closure that the callee created over a parameter's target", () => {
        const result = checkSource(["item make(x: *int): (int) => int -> x.* = {", "    return (n: int) => n + x.*;", "};", "var a = 1;", "var b = 1;", "var g = make(*a);", "b = 2;", "val y = g(1);"]);

        expect(result).toEqual({ accepted: true });
    });
});

describe("closures that a generic call gives back (R56, R36)", () => {
    it("rejects with L2 when checking a write to a place that a reading closure captured while its copy from a generic function is still called", () => {
        const lines = [...genericPass, ...reader, "var g = pass(^reader);", "sum = 5;", "val y = g(1);"];

        const result = checkSource(lines);

        expectRejection(result, "L2 stable reader", 7);
        expect(countViolations(lines)).toBeGreaterThan(0);
    });

    it("rejects with L1 when checking a read of a place that a writing closure captured while its copy from a generic function is still called", () => {
        const lines = [...genericPass, ...writer, "var g = pass(^writer);", "val r = *sum;", "g(1);", "val y = r.*;"];

        const result = checkSource(lines);

        expectRejection(result, "L1 exclusive writer", 9);
        expect(countViolations(lines)).toBeGreaterThan(0);
    });

    it("accepts a read of a place that a writing closure captured when checking a closure from a generic function after its last call", () => {
        const result = checkSource([...genericPass, ...writer, "var g = pass(^writer);", "g(1);", "val r = *sum;", "val y = r.*;"]);

        expect(result).toEqual({ accepted: true });
    });
});

describe("closures that a call stores (R56, R22)", () => {
    const plainKeep = ["item keep[listTarget](list: &List<(int) => int -> listTarget>, ^value: (int) => int -> listTarget): unit = {", "    append(list.*, value);", "};"];

    it("rejects with L6 when checking a function that stores its closure parameter into a list parameter that has no name in common with it", () => {
        const result = checkSource(["item keep(list: &List<(int) => int>, ^value: (int) => int): unit = {", "    append(list.*, value);", "};", "var fs = List((k: int) => k);", "var plain = (m: int) => m;", "keep(&fs, ^plain);"]);

        expectRejection(result, "L6 honest signature", 3, /may point into 'value\.\?'/);
    });

    it("rejects with L2 when checking a write to a place that a stored closure captured while the list is still used", () => {
        const lines = [...plainKeep, ...reader, "var fs = List((k: int) => k);", "keep(&fs, ^reader);", "sum = 5;", "for f in items(fs) {", "    val y = f(1);", "}"];

        const result = checkSource(lines);

        expectRejection(result, "L2 stable reader", 8);
        expect(countViolations(lines)).toBeGreaterThan(0);
    });

    it("accepts a write to a place that a stored closure captured when checking a list after its last use", () => {
        const result = checkSource([...plainKeep, ...reader, "var fs = List((k: int) => k);", "keep(&fs, ^reader);", "for f in items(fs) {", "    val y = f(1);", "}", "sum = 5;"]);

        expect(result).toEqual({ accepted: true });
    });

    it("rejects with L1 when checking a read of a place that a writing closure captured after a generic function stored the closure in a list that is still used", () => {
        const lines = [...genericKeep, ...writer, "var other = 0;", "var fs = List((k: int) => {", "    other = other + k;", "});", "keep(&fs, ^writer);", "val r = *sum;", "for f in mutableItems(fs) {", "    f(1);", "}", "val y = r.*;"];

        const result = checkSource(lines);

        expectRejection(result, "L1 exclusive writer", 13);
        expect(countViolations(lines)).toBeGreaterThan(0);
    });

    it("accepts a read of a place that a writing closure captured when checking a list from a generic function after its last use", () => {
        const result = checkSource([...genericKeep, ...writer, "var other = 0;", "var fs = List((k: int) => {", "    other = other + k;", "});", "keep(&fs, ^writer);", "for f in mutableItems(fs) {", "    f(1);", "}", "val r = *sum;", "val y = r.*;"]);

        expect(result).toEqual({ accepted: true });
    });
});

describe("references that a call of a closure parameter gives (R56, R24)", () => {
    const program = (signature: string): string[] => [
        `item stash${signature}: unit = {`,
        "    val r = f();",
        "    slot.* = r.*;",
        "};",
        "var x = 1;",
        "var p = *x;",
        "var a = 2;",
        "var home = *a;",
        "val get = () => *p;",
        "stash(&home, ^get);",
        "x = 3;",
        "val v = home.*;",
    ];

    it("rejects with L6 when checking a store of a reference through the result of a closure parameter that has no name in common with the slot", () => {
        const result = checkSource(program("(slot: &*int, ^f: () => **int)"));

        expectRejection(result, "L6 honest signature", 4, /may point into 'f\.\?'/);
    });

    it("rejects with L2 when checking a write to a place that a closure reaches through its captures after a call stored a reference from it", () => {
        const lines = program("[place](slot: &(*int -> place), ^f: () => **int -> place)");

        const result = checkSource(lines);

        expectRejection(result, "L2 stable reader", 11);
        expect(countViolations(lines)).toBeGreaterThan(0);
    });
});
