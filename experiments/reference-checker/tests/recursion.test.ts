import { describe, expect, it } from "vitest";
import { checkProgram, type Law, type Verdict } from "../src/checker.ts";
import { arenaLibrary } from "../src/library.ts";
import { parseProgram } from "../src/parser.ts";

const structures = ["item Point = structure { x: int; y: int; };"];

// Line numbers in the tests count from the first line after the structures, and after the mode line.
function checkAutomatic(lines: string[]): Verdict {
    const result = checkProgram(parseProgram([...structures, ...lines, ...arenaLibrary].join("\n")));

    return result.accepted ? result : { ...result, line: result.line - structures.length };
}

function checkExplicit(lines: string[]): Verdict {
    const result = checkProgram(parseProgram(["explicit frees;", ...structures, ...lines, ...arenaLibrary].join("\n")));

    return result.accepted ? result : { ...result, line: result.line - structures.length - 1 };
}

function expectRejection(result: Verdict, law: Law, line: number): void {
    expect(result).toMatchObject({ accepted: false, law, line });
}

// Lines 1 to 7.
const build = [
    "item build(arena: *Arena): *Point -> new arena.* = {",
    "    if ? {",
    "        return create(*arena.*, Point { x = 0, y = 0 });",
    "    }",
    "    val inner = build(arena);",
    "    return create(*arena.*, Point { x = inner.*.x + 1, y = 0 });",
    "};",
];

describe("recursion", () => {
    it("accepts the result when checking a recursive function with a `new` result and a base case", () => {
        const result = checkExplicit([...build, "val pool = Arena { used = 0 };", "val point = build(*pool);", "val x = point.*.x;", "free(pool);"]);

        expect(result).toEqual({ accepted: true });
    });

    it("accepts the result when checking a recursive function that returns the result of its own call", () => {
        const result = checkAutomatic(["item deepest(arena: *Arena): *Point -> new arena.* = {", "    if ? {", "        return create(*arena.*, Point { x = 0, y = 0 });", "    }", "    return deepest(arena);", "};"]);

        expect(result).toEqual({ accepted: true });
    });

    it("rejects with L2 when checking a free of the arena while the result of a recursive call is in use", () => {
        const result = checkExplicit([...build, "val pool = Arena { used = 0 };", "val point = build(*pool);", "free(pool);", "val x = point.*.x;"]);

        expectRejection(result, "L2 stable reader", 10);
    });

    it("rejects with L6 when checking a recursive function that returns a reference no arrow names", () => {
        const result = checkAutomatic(["item walk(first: *Point, second: *Point): *Point -> first.* = {", "    if ? {", "        return first;", "    }", "    return walk(second, first);", "};"]);

        expectRejection(result, "L6 honest signature", 5);
    });

    it("accepts the box when checking a recursive function that passes its owned box down and frees it in the base case", () => {
        const result = checkExplicit(["item drop(^b: Box<int>): int = {", "    if ? {", "        free(b);", "        return 0;", "    }", "    return drop(^b);", "};"]);

        expect(result).toEqual({ accepted: true });
    });

    it("rejects with L5 when checking a recursive function with ! that frees a box after a failing call took it", () => {
        const result = checkExplicit([
            "item drop(^b: Box<int>): int ! = {",
            "    errdefer free(b);",
            "    if ? {",
            "        fail;",
            "    }",
            "    if ? {",
            "        free(b);",
            "        return 0;",
            "    }",
            "    return try drop(^b);",
            "};",
        ]);

        expectRejection(result, "L5 one owner", 2);
    });

    it("accepts the box when checking a recursive function with ! that frees its box before the base case fails", () => {
        const result = checkExplicit([
            "item drop(^b: Box<int>): int ! = {",
            "    if ? {",
            "        free(b);",
            "        fail;",
            "    }",
            "    if ? {",
            "        free(b);",
            "        return 0;",
            "    }",
            "    return try drop(^b);",
            "};",
        ]);

        expect(result).toEqual({ accepted: true });
    });
});
