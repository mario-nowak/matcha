import fc from "fast-check";
import { describe, expect, it } from "vitest";
import { interpret } from "../src/interpreter.ts";
import { checkProgram, type Verdict } from "../src/model/checker.ts";
import { createCoreProgramArbitrary } from "../src/model/generator.ts";
import { UnsupportedError } from "../src/model/operations.ts";
import { parseProgram } from "../src/parser.ts";

// The new checker, built from docs/feature-designs/value-semantics/path-model.md. It covers the core of the language.

declare const process: { env: Record<string, string | undefined> };

// A generated program is checked after every statement, so one run costs more than a run of the older fuzz test.
const runCount = Math.ceil(Number(process.env.FUZZ_RUNS ?? 2000) / 5);
const seed = process.env.FUZZ_SEED === undefined ? undefined : Number(process.env.FUZZ_SEED);

const writers = ["var x = 1;", "var y = 2;", "var z = 3;", "var a = &x;", "var b = &y;"];

function checkSource(lines: string[]): Verdict {
    return checkProgram(parseProgram(lines.join("\n")));
}

function findViolations(lines: string[], choices: boolean[] = []): string[] {
    return interpret(parseProgram(lines.join("\n")), choices).violations.map((violation) => violation.kind);
}

describe("model checker", () => {
    describe("L1 exclusive writer", () => {
        it("rejects a write to the target while the write reference is still in use", () => {
            const result = checkSource(["var x = 1;", "val w = &x;", "x = 2;", "w.* = 3;"]);

            expect(result).toMatchObject({ accepted: false, law: "L1 exclusive writer", line: 3 });
        });

        it("accepts a write to another field through the same reference", () => {
            const result = checkSource(["item Stock = structure { count: int; total: int; };", "var depot = Stock { count = 1, total = 2 };", "val keeper = &depot;", "val held = &keeper.*.count;", "keeper.*.total = 5;", "held.* = 3;"]);

            expect(result).toEqual({ accepted: true });
        });

        it("keeps the first target locked when the reference on the way gets a new target", () => {
            const lines = [...writers, "val held = &a.*;", "a = &z;", "x = 4;", "held.* = 5;"];

            const result = checkSource(lines);

            expect(result).toMatchObject({ accepted: false, law: "L1 exclusive writer", line: 8 });
            expect(findViolations(lines)).toEqual(["unique-alias"]);
        });

        it("rejects a write when each branch derives the references in the other direction", () => {
            const lines = [...writers, "var m = &z;", "if ? {", "    m = &a.*;", "    b = &m.*;", "    m = &z;", "} else {", "    b = &x;", "    a = &b.*;", "}", "a.* = 2;", "b.* = 3;"];

            const result = checkSource(lines);

            expect(result).toMatchObject({ accepted: false, law: "L1 exclusive writer", line: 15 });
            expect(findViolations(lines, [true])).toEqual(["unique-alias"]);
        });

        it("keeps every reference locked that a longer path followed", () => {
            const lines = [...writers, "val outer = &a;", "val held = &outer.*.*;", "a.* = 2;", "held.* = 3;"];

            const result = checkSource(lines);

            expect(result).toMatchObject({ accepted: false, law: "L1 exclusive writer", line: 8 });
            expect(findViolations(lines)).toEqual(["unique-alias"]);
        });

        it("keeps the old target locked when a store may have gone to another reference", () => {
            const lines = [...writers, "var outer = &a;", "if ? {", "    outer = &b;", "}", "outer.* = &z;", "x = 5;", "a.* = 6;"];

            const result = checkSource(lines);

            expect(result).toMatchObject({ accepted: false, law: "L1 exclusive writer", line: 11 });
            expect(findViolations(lines, [true])).toEqual(["unique-alias"]);
        });
    });

    describe("L2 stable reader", () => {
        it("rejects a write to the target while the read reference is still in use", () => {
            const result = checkSource(["var x = 1;", "val r = *x;", "x = 2;", "val v = r.*;"]);

            expect(result).toMatchObject({ accepted: false, law: "L2 stable reader", line: 3 });
        });

        it("counts a borrow of a reference as a use of the reference", () => {
            const lines = ["var x = 1;", "val r = *x;", "x = 2;", "val rr = *r;", "val v = rr.*.*;"];

            const result = checkSource(lines);

            expect(result).toMatchObject({ accepted: false, law: "L2 stable reader", line: 3 });
            expect(findViolations(lines)).toEqual(["shared-write"]);
        });

        it("accepts a new value for a reference that was only read to reach the target", () => {
            const result = checkSource(["var x = 1;", "var r = *x;", "val rr = *r;", "r = *rr.*.*;", "val v = r.*;"]);

            expect(result).toEqual({ accepted: true });
        });
    });

    describe("L3 no dangling", () => {
        it("rejects the end of a block while a reference into the block is still in use", () => {
            const result = checkSource(["var x = 1;", "var r = *x;", "{", "    val inner = 2;", "    r = *inner;", "}", "val v = r.*;"]);

            expect(result).toMatchObject({ accepted: false, law: "L3 no dangling", line: 6 });
        });

        it("accepts the end of a reference that was only on the way to the target", () => {
            const result = checkSource(["var x = 1;", "var y = 2;", "var held = &y;", "{", "    val inner = &x;", "    held = &inner.*;", "}", "held.* = 3;"]);

            expect(result).toEqual({ accepted: true });
        });
    });

    describe("L4 write permission", () => {
        it("rejects a write through a read reference", () => {
            const result = checkSource(["var x = 1;", "val w = &x;", "val r = *w;", "r.*.* = 2;"]);

            expect(result).toMatchObject({ accepted: false, law: "L4 write permission", line: 4 });
        });
    });

    describe("L5 one owner", () => {
        it("rejects a moved name when it is used again", () => {
            const result = checkSource(["var x = 1;", "val w = &x;", "val moved = w;", "w.* = 2;"]);

            expect(result).toMatchObject({ accepted: false, law: "L5 one owner", line: 4 });
        });

        it("rejects a move while a reference through the moved value is still in use", () => {
            const lines = ["var x = 1;", "var w = &x;", "val held = &w.*;", "val moved = w;", "moved.* = 2;", "held.* = 3;"];

            const result = checkSource(lines);

            expect(result).toMatchObject({ accepted: false, law: "L1 exclusive writer", line: 4 });
            expect(findViolations(lines)).toEqual(["unique-alias"]);
        });
    });

    it("refuses programs outside the core instead of giving a verdict", () => {
        const program = parseProgram("var values = List(1, 2);");

        expect(() => checkProgram(program)).toThrow(UnsupportedError);
    });

    it("accepts no program that breaks at run time when growing random programs along its border", () => {
        const isAccepted = (source: string): boolean => checkProgram(parseProgram(source)).accepted;

        fc.assert(
            fc.property(createCoreProgramArbitrary(isAccepted), ({ source, choices }) => {
                const program = parseProgram(source);
                const violations = checkProgram(program).accepted ? interpret(program, choices).violations : [];
                if (violations.length > 0) {
                    throw new Error(`hole: the model checker accepts a program that breaks at run time\n${source}\nchoices: ${JSON.stringify(choices)}\n${violations.map((violation) => violation.message).join("\n")}`);
                }
            }),
            { numRuns: runCount, seed },
        );

        expect(true).toBe(true);
    }, runCount * 300);
});
