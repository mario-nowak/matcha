import { describe, expect, it } from "vitest";
import { interpret, type Violation } from "../src/interpreter.ts";
import { parseProgram } from "../src/parser.ts";

function runLines(lines: string[], choices?: boolean[]) {
    return interpret(parseProgram(lines.join("\n")), choices);
}

function summarize(violations: Violation[]): { kind: Violation["kind"]; line: number }[] {
    return violations.map(({ kind, line }) => ({ kind, line }));
}

describe("interpreter", () => {
    it("reports no violations and computes the values when a read reference ends before its target is assigned", () => {
        const lines = ["var a = 1;", "val r = *a;", "val b = r.* + 1;", "a = 5;"];

        const result = runLines(lines);

        expect(result.violations).toEqual([]);
        expect(result.finalValues).toEqual(new Map([["a", 5], ["b", 2]]));
    });

    it("reports a shared write when the target is assigned while a read reference is still used", () => {
        const lines = ["var a = 1;", "val r = *a;", "a = 2;", "val b = r.*;"];

        const result = runLines(lines);

        expect(summarize(result.violations)).toEqual([{ kind: "shared-write", line: 3 }]);
    });

    it("reports a shared write when writing through a read reference", () => {
        const lines = ["var a = 1;", "val r = *a;", "r.* = 2;"];

        const result = runLines(lines);

        expect(summarize(result.violations)).toEqual([{ kind: "shared-write", line: 3 }]);
    });

    it("reports a unique alias when the target is read while a write reference is still used", () => {
        const lines = ["var a = 1;", "val w = &a;", "val b = a;", "w.* = 3;"];

        const result = runLines(lines);

        expect(summarize(result.violations)).toEqual([{ kind: "unique-alias", line: 3 }]);
    });

    it("reports no violations when a reborrow is used while the original write reference is idle", () => {
        const lines = ["var a = 1;", "val w = &a;", "val v = &w.*;", "v.* = 2;", "w.* = 3;"];

        const result = runLines(lines);

        expect(result.violations).toEqual([]);
        expect(result.finalValues).toEqual(new Map([["a", 3]]));
    });

    it("reports a unique alias when the original write reference is used during the life of its reborrow", () => {
        const lines = ["var a = 1;", "val w = &a;", "val v = &w.*;", "w.* = 3;", "v.* = 2;"];

        const result = runLines(lines);

        expect(summarize(result.violations)).toEqual([{ kind: "unique-alias", line: 4 }]);
    });

    it("reports a use after free and stops when a reference into a block-local is followed after the block ends", () => {
        const lines = ["var a = 1;", "var r = &a;", "{", "    var b = 2;", "    r = &b;", "}", "r.* = 3;", "a = 4;"];

        const result = runLines(lines);

        expect(summarize(result.violations)).toEqual([{ kind: "use-after-free", line: 7 }]);
        expect(result.finalValues).toEqual(new Map([["a", 1]]));
    });

    it("reports a shared write on the reference cell when writing through it while a read reference to the reference is still used", () => {
        const lines = ["var a = 1;", "var x = &a;", "val s = *x;", "x.* = 2;", "val b = s.*.*;"];

        const result = runLines(lines);

        expect(summarize(result.violations)).toEqual([{ kind: "shared-write", line: 4 }]);
    });

    it("reports no violations when reading through a read reference to a write reference", () => {
        const lines = ["var a = 1;", "var x = &a;", "val s = *x;", "val b = s.*.*;", "x.* = 2;"];

        const result = runLines(lines);

        expect(result.violations).toEqual([]);
        expect(result.finalValues).toEqual(new Map([["a", 2], ["b", 1]]));
    });

    it.each([
        { choices: [true], expectedValue: 2 },
        { choices: [false], expectedValue: 3 },
        { choices: [], expectedValue: 3 },
    ])("runs the branch picked by the choice when an if runs with the choices $choices", ({ choices, expectedValue }) => {
        const lines = ["var a = 1;", "if ? {", "    a = 2;", "} else {", "    a = 3;", "}"];

        const result = runLines(lines, choices);

        expect(result.violations).toEqual([]);
        expect(result.finalValues).toEqual(new Map([["a", expectedValue]]));
    });

    it("reports a use after free when a reference into a then branch local is followed after the if", () => {
        const lines = ["var a = 1;", "var r = &a;", "if ? {", "    var b = 2;", "    r = &b;", "}", "r.* = 3;"];

        const result = runLines(lines, [true]);

        expect(result.violations).toEqual([
            { kind: "use-after-free", line: 7, message: "line 7: follows a reference to 'b', which was freed at the end of the block on line 6" },
        ]);
    });

    it("reports a use after free when a reference from the previous iteration is followed", () => {
        const lines = ["var a = 1;", "var r = &a;", "while ? {", "    r.* = 3;", "    var b = 2;", "    r = &b;", "}"];

        const result = runLines(lines, [true, true]);

        expect(summarize(result.violations)).toEqual([{ kind: "use-after-free", line: 4 }]);
        expect(result.finalValues).toEqual(new Map([["a", 3]]));
    });

    it("reports no violations when a loop runs once and its local is not followed afterwards", () => {
        const lines = ["var a = 1;", "var r = &a;", "while ? {", "    r.* = 3;", "    var b = 2;", "    r = &b;", "}"];

        const result = runLines(lines, [true]);

        expect(result.violations).toEqual([]);
    });

    it("reports a shared write when the target is written in one iteration and read through a reference from before the loop in the next", () => {
        const lines = ["var a = 1;", "val r = *a;", "while ? {", "    if ? {", "        a = 2;", "    } else {", "        val b = r.*;", "    }", "}"];

        const result = runLines(lines, [true, true, true, false]);

        expect(summarize(result.violations)).toEqual([{ kind: "shared-write", line: 5 }]);
    });

    it("stops a loop after 6 iterations when the choices stay true", () => {
        const lines = ["var n = 0;", "while ? {", "    n = n + 1;", "}"];

        const result = runLines(lines, Array<boolean>(20).fill(true));

        expect(result.finalValues).toEqual(new Map([["n", 6]]));
    });

    it("runs no iteration when a loop runs without choices", () => {
        const lines = ["var n = 0;", "while ? {", "    n = n + 1;", "}"];

        const result = runLines(lines);

        expect(result.finalValues).toEqual(new Map([["n", 0]]));
    });
});
