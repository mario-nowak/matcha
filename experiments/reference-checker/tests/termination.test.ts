import { describe, expect, it } from "vitest";
import { intType } from "../src/ast.ts";
import { checkProgram, type Verdict } from "../src/checker.ts";
import { interpret } from "../src/interpreter.ts";
import { parseProgram } from "../src/parser.ts";
import { maxPathSegments, normalizeSegments } from "../src/types.ts";

// The checker must always give a verdict. See "A checker that did not terminate" in FINDINGS.md. Each program here made
// the fixpoint over states run forever: a value read through the result of a closure call took the closure's holders
// at their own paths, so a loop made the holder keys longer on every pass. For each rejection with a reference rule,
// the interpreter reports a real error on the same program.

function checkSource(lines: string[]): Verdict {
    return checkProgram(parseProgram(lines.join("\n")));
}

function countViolations(lines: string[], choices: boolean[]): number {
    return interpret(parseProgram(lines.join("\n")), choices).violations.length;
}

describe("termination of the checker", () => {
    describe("values read through a closure call", () => {
        const movedList = ["var v2 = List(0);", "var v3 = items(v2);", "for v5 in v3 {", "    var v7 = [^v2] () => v5;", "    val v9 = v7();", "    append(v2, v9.*);", "}"];

        it("rejects with L5 when checking a loop that moves a list into a closure and appends a value read through the closure's result", () => {
            const result = checkSource(movedList);

            expect(result).toMatchObject({ accepted: false, law: "L5 one owner", line: 4 });
        });

        it("finds a use after a move when running a loop that moves a list into a closure and appends to it", () => {
            const count = countViolations(movedList, []);

            expect(count).toBeGreaterThan(0);
        });

        const refilledList = ["var a = 1;", "var w = List(0);", "while ? {", "    val c = [^w] () => *a;", "    val r = c();", "    w = List(r.*);", "}"];

        it("accepts when checking a loop that moves a list into a closure and refills it with a value read through the closure's result", () => {
            const result = checkSource(refilledList);

            expect(result).toEqual({ accepted: true });
        });

        it("finds no violation when running two passes of a loop that refills a list moved into a closure", () => {
            const count = countViolations(refilledList, [true, true, false]);

            expect(count).toBe(0);
        });

        const refilledReferences = ["var a = 1;", "val p = *a;", "var w = List(*a);", "while ? {", "    val c = [^w] () => *p;", "    val r = c();", "    w = List(r.*);", "}", "a = 2;", "val s = items(w);", "val x = s[0].*;"];

        it("rejects with L2 when checking a write to a place that a reference read through a closure's result points at", () => {
            const result = checkSource(refilledReferences);

            expect(result).toMatchObject({ accepted: false, law: "L2 stable reader", line: 9 });
        });

        it("finds a write to a shared place when running a loop that refills a list with a reference read through a closure's result", () => {
            const count = countViolations(refilledReferences, [true, false]);

            expect(count).toBeGreaterThan(0);
        });
    });

    describe("the limit on paths", () => {
        it("throws an internal error when normalizing a path with more segments than the limit", () => {
            const segments = Array.from({ length: maxPathSegments + 1 }, (_, index) => `field${index}`);

            expect(() => normalizeSegments(intType, segments, new Map())).toThrow(/^internal: a path has more than/);
        });
    });
});
