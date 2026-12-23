import { describe, expect, it } from "vitest";
import { checkProgram, type Law, type Verdict } from "../src/checker.ts";
import { parseProgram } from "../src/parser.ts";

// Holes found by the review of docs/feature-designs/value-semantics/reference-rules.md on 2026-12-21. For each rejected
// program, the interpreter reports a real error at run time. See "Holes found by the review" in FINDINGS.md.

function checkSource(lines: string[]): Verdict {
    return checkProgram(parseProgram(lines.join("\n")));
}

function expectRejection(result: Verdict, law: Law, line: number, message?: RegExp): void {
    expect(result).toMatchObject({ accepted: false, law, line });
    if (message) {
        expect(result).toMatchObject({ message: expect.stringMatching(message) });
    }
}

const firstOfList = ["item firstOf(l: *List<*int>): **int -> l.* = {", "    val s = items(l.*);", "    return *s[0];", "};"];

describe("call results that point at list elements (R24, R28)", () => {
    it("rejects with L2 when checking a write to the target of a list element that a call result points at", () => {
        const result = checkSource([...firstOfList, "var a = 1;", "var refs = List(*a, *a);", "val r = firstOf(*refs);", "val inner = r.*;", "a = 3;", "val v = inner.*;"]);

        expectRejection(result, "L2 stable reader", 9);
    });

    it("accepts a write to a place that no list element points at when checking a call result that points at a list element", () => {
        const result = checkSource([...firstOfList, "var a = 1;", "var b = 2;", "var refs = List(*a, *a);", "val r = firstOf(*refs);", "val inner = r.*;", "b = 3;", "val v = inner.*;"]);

        expect(result).toEqual({ accepted: true });
    });

    it("rejects with L2 when checking a write to the target of a reference that was stored through a call result into a list element", () => {
        const result = checkSource([
            "item firstOf(l: &List<*int>): &*int -> l.* = {",
            "    val s = mutableItems(l.*);",
            "    return &s[0];",
            "};",
            "var a = 1;",
            "var b = 2;",
            "var refs = List(*a, *a);",
            "val r = firstOf(&refs);",
            "r.* = *b;",
            "b = 3;",
            "val reader = items(refs);",
            "val v = reader[0].*;",
        ]);

        expectRejection(result, "L2 stable reader", 10);
    });

    it("rejects with L2 when checking a write to the target of a list element in a structure field that a call result points at", () => {
        const result = checkSource([
            "item Bag[numbers] = moving structure {",
            "    values: List<*int -> numbers>;",
            "};",
            "item firstOf(bag: *Bag): **int -> bag.* = {",
            "    val s = items(bag.*.values);",
            "    return *s[0];",
            "};",
            "var a = 1;",
            "var myBag = Bag { values = List(*a) };",
            "val r = firstOf(*myBag);",
            "val inner = r.*;",
            "a = 3;",
            "val v = inner.*;",
        ]);

        expectRejection(result, "L2 stable reader", 12);
    });
});

const lever = ["item Lever[slots, numbers] = moving structure {", "    handle: &(*int -> numbers) -> slots;", "};"];

describe("stores through write references that a parameter's value reaches (R22)", () => {
    it("rejects with L3 when checking a store of a reference to a local through a write reference inside a ^ structure parameter", () => {
        const result = checkSource([
            ...lever,
            "item stash(^lever: Lever): unit = {",
            "    val local = 5;",
            "    lever.handle.* = *local;",
            "};",
            "var a = 1;",
            "var slot = *a;",
            "var myLever = Lever { handle = &slot };",
            "stash(^myLever);",
            "val v = slot.*;",
        ]);

        expectRejection(result, "L3 no dangling", 7, /'local' ends here/);
    });

    it("rejects with L3 when checking a store of a reference to a local through a write reference inside a ^ box parameter", () => {
        const result = checkSource([
            "item stash(^boxed: Box<&*int>): unit = {",
            "    val local = 5;",
            "    boxed.*.* = *local;",
            "};",
            "var a = 1;",
            "var slot = *a;",
            "var myBox = Box(&slot);",
            "stash(^myBox);",
            "val v = slot.*;",
        ]);

        expectRejection(result, "L3 no dangling", 4, /'local' ends here/);
    });

    it("rejects with L3 when checking a store of a reference to a local through a write reference inside a closure parameter", () => {
        const result = checkSource([
            ...lever,
            "var a = 1;",
            "var slot = *a;",
            "var myLever = Lever { handle = &slot };",
            "val stash = (lever: Lever) => {",
            "    val local = 5;",
            "    lever.handle.* = *local;",
            "};",
            "stash(myLever);",
            "val v = slot.*;",
        ]);

        expectRejection(result, "L3 no dangling", 10, /'local' ends here/);
    });

    it("rejects with L6 when checking a store through a reference behind a write reference parameter that has no name in common with the value", () => {
        const result = checkSource([
            ...lever,
            "item stash(lever: &Lever, other: *int): unit = {",
            "    lever.*.handle.* = other;",
            "};",
            "var a = 1;",
            "var b = 2;",
            "var slot = *a;",
            "var myLever = Lever { handle = &slot };",
            "stash(&myLever, *b);",
            "b = 3;",
            "val v = slot.*;",
        ]);

        expectRejection(result, "L6 honest signature", 6, /may point into 'other\.\*'/);
    });

    it("rejects with L2 at the caller when checking a store through a list element of a write reference parameter that shares a name with the value", () => {
        const result = checkSource([
            "item stash[writersTarget](writers: &List<&(*int -> writersTarget)>, other: *int -> writersTarget): unit = {",
            "    val slice = mutableItems(writers.*);",
            "    slice[0].* = other;",
            "};",
            "var a = 1;",
            "var b = 2;",
            "var slot = *a;",
            "var myList = List(&slot);",
            "stash(&myList, *b);",
            "b = 3;",
            "val v = slot.*;",
        ]);

        expectRejection(result, "L2 stable reader", 10);
    });

    it("accepts a store of the old target through a write reference inside a ^ structure parameter", () => {
        const result = checkSource([
            ...lever,
            "item touch(^lever: Lever): unit = {",
            "    lever.handle.* = lever.handle.*;",
            "};",
            "var a = 1;",
            "var slot = *a;",
            "var myLever = Lever { handle = &slot };",
            "touch(^myLever);",
            "val v = slot.*;",
        ]);

        expect(result).toEqual({ accepted: true });
    });
});

const writingClosure = ["var sum = 0;", "var addToSum = (n: int) => {", "    sum = sum + n;", "};"];

describe("closure types at generic calls (R32, R35)", () => {
    it("rejects with the type rule R32 when checking a generic call that passes a writing closure to a * parameter of a function type", () => {
        const result = checkSource(["item apply<T: Copyable>(action: *(int) => unit, given: T): unit = {", "    action(1);", "};", ...writingClosure, "apply(*addToSum, 1);"]);

        expectRejection(result, "types", 8, /^R32:/);
    });

    it("rejects with the type rule when checking a generic call that passes a writing closure to a by-value parameter of a written function type", () => {
        const result = checkSource(["item run<T: Copyable>(^action: (int) => unit, given: T): unit = {", "    action(1);", "};", ...writingClosure, "run(^addToSum, 1);"]);

        expectRejection(result, "types", 8, /argument 1 of 'run' needs/);
    });

    it("rejects with the type rule when checking a generic call whose write reference argument points at a closure type that cannot take the closure the call may store", () => {
        const result = checkSource([
            "item put<T>(^value: T, slot: &T): unit = {",
            "    val old = replace(&slot.*, value);",
            "};",
            "var reader = (k: int) => {",
            "    val z = k;",
            "};",
            ...writingClosure,
            "put(^addToSum, &reader);",
            "val r = *sum;",
            "reader(1);",
            "val y = r.*;",
        ]);

        expectRejection(result, "types", 11, /argument 2 of 'put' points at/);
    });

    it("rejects with the type rule when checking a generic call with '^' on a value that is not a place", () => {
        const result = checkSource(["item pass<T>(^value: T): T = {", "    return value;", "};", "var a = 1;", "val r = pass(^&a);"]);

        expectRejection(result, "types", 5, /'\^' needs a place/);
    });
});
