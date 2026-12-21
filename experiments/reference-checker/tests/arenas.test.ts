import { describe, expect, it } from "vitest";
import { checkProgram, type CheckResult } from "../src/checker.ts";
import { parseProgram } from "../src/parser.ts";

const structures = ["item Point = structure { x: int; y: int; };", "item Link = structure { value: int; next: *int; };"];

// Line numbers in the tests count from the first line after the structures, and after the mode line.
function checkAutomatic(lines: string[]): CheckResult {
    const result = checkProgram(parseProgram([...structures, ...lines].join("\n")));

    return result.accepted ? result : { ...result, line: result.line - structures.length };
}

function checkExplicit(lines: string[]): CheckResult {
    const result = checkProgram(parseProgram(["explicit frees;", ...structures, ...lines].join("\n")));

    return result.accepted ? result : { ...result, line: result.line - structures.length - 1 };
}

function expectRejection(result: CheckResult, rule: string, line: number): void {
    expect(result).toMatchObject({ accepted: false, rule, line });
}

function expectTypeRejection(result: CheckResult, rule: string): void {
    expect(result).toMatchObject({ accepted: false, rule: "type", message: expect.stringContaining(`${rule}:`) });
}

const makeFresh = ["item makeFresh(arena: *Arena): &Point -> new arena.* = {", "    return createMutable(arena.*, Point { x = 1, y = 2 });", "};"];
const findAny = ["item findAny(pool: *Arena): &Point -> pool.* = {", "    return createMutable(pool.*, Point { x = 1, y = 2 });", "};"];

describe("arenas", () => {
    describe("create", () => {
        it("accepts both write references when checking two createMutable results from different sites used at the same time", () => {
            const result = checkAutomatic([
                "val arena = Arena();",
                "val first = createMutable(arena, Point { x = 1, y = 2 });",
                "val second = createMutable(arena, Point { x = 3, y = 4 });",
                "first.*.x = 5;",
                "second.*.x = 6;",
                "val sum = first.*.y + second.*.y;",
            ]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects with R9 when checking a borrow of the whole arena while a write reference into it is in use", () => {
            const result = checkAutomatic(["val arena = Arena();", "val first = createMutable(arena, 1);", "val whole = *arena;", "first.* = 2;"]);

            expectRejection(result, "R9", 3);
        });

        it("rejects with R9 when checking a move of the arena while a write reference into it is in use", () => {
            const result = checkAutomatic(["val arena = Arena();", "val first = createMutable(arena, 1);", "val moved = arena;", "first.* = 2;"]);

            expectRejection(result, "R9", 3);
        });

        it("accepts the link when checking a value in an arena that points at another value created in the same body", () => {
            const result = checkAutomatic(["val arena = Arena();", "val first = create(arena, 1);", "val second = create(arena, Link { value = 2, next = first });", "val x = second.*.next.*;"]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects with R8 when checking a write to a local that a value in an arena still points into", () => {
            const result = checkAutomatic(["var x = 1;", "val arena = Arena();", "val link = create(arena, Link { value = 1, next = *x });", "x = 2;", "val y = link.*.next.*;"]);

            expectRejection(result, "R8", 4);
        });

        it("rejects with the type rule R43 when checking a create of a value that owns memory", () => {
            const result = checkAutomatic(["val arena = Arena();", "val boxed = create(arena, Box(1));"]);

            expectTypeRejection(result, "R43");
        });
    });

    describe("frees", () => {
        it("rejects with R8 when checking a free of the arena while a value from it is used", () => {
            const result = checkExplicit(["val arena = Arena();", "val point = create(arena, Point { x = 1, y = 2 });", "free(arena);", "val x = point.*.x;"]);

            expectRejection(result, "R8", 3);
        });

        it("accepts the arena when checking a free after the last use of its values and explicit frees", () => {
            const result = checkExplicit(["val arena = Arena();", "val point = create(arena, Point { x = 1, y = 2 });", "val x = point.*.x;", "free(arena);"]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects with R37 when checking an arena that is never freed and explicit frees", () => {
            const result = checkExplicit(["val arena = Arena();", "val point = create(arena, Point { x = 1, y = 2 });"]);

            expectRejection(result, "R37", 2);
        });

        it("rejects with R10 when checking a value from an arena that is used after the arena's block without explicit frees", () => {
            const result = checkAutomatic(["val seed = 0;", "var keep = *seed;", "{", "    val arena = Arena();", "    keep = create(arena, 1);", "}", "val x = keep.*;"]);

            expectRejection(result, "R10", 7);
        });
    });

    describe("new arrows", () => {
        it("accepts both write references when checking a function with a new arrow that is called twice", () => {
            const result = checkAutomatic([...makeFresh, "val pool = Arena();", "val handle = *pool;", "val first = makeFresh(handle);", "val second = makeFresh(handle);", "first.*.x = 2;", "second.*.x = 3;", "val sum = first.*.x + second.*.x;"]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects with R9 when checking a function with a plain arrow into the arena that is called twice", () => {
            const result = checkAutomatic([...findAny, "val arena = Arena();", "val handle = *arena;", "val first = findAny(handle);", "val second = findAny(handle);", "first.*.x = 2;", "second.*.x = 3;"]);

            expectRejection(result, "R9", 7);
        });

        it("rejects with R44 when checking a callee that returns an existing arena value under a new arrow", () => {
            const result = checkAutomatic([...findAny, "item makeFresh(arena: *Arena): &Point -> new arena.* = {", "    return findAny(arena);", "};"]);

            expectRejection(result, "R44", 5);
        });

        it("rejects with R44 when checking a callee that returns a parameter under a new arrow", () => {
            const result = checkAutomatic(["item makeFresh(arena: *Arena, point: *Point): *Point -> new arena.* = {", "    return point;", "};"]);

            expectRejection(result, "R44", 2);
        });

        it("rejects with the type rule R44 when checking a new arrow on a parameter that is not an arena", () => {
            const result = checkAutomatic(["item makeFresh(point: *Point): *Point -> new point.* = {", "    return point;", "};"]);

            expectTypeRejection(result, "R44");
        });
    });

    describe("callee stores", () => {
        const stash = ["item stash(arena: &Arena -> target.*, target: *int): *Link -> arena.* = {", "    return create(arena.*, Link { value = 1, next = target });", "};"];

        it("accepts the read when checking a value that a callee stored into the arena and that is read before a write", () => {
            const result = checkAutomatic([...stash, "var x = 1;", "var pool = Arena();", "val link = stash(&pool, *x);", "val y = link.*.next.*;", "x = 2;"]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects with R10 when checking a value that a callee stored into the arena and that dangles after its block", () => {
            const result = checkAutomatic([...stash, "var pool = Arena();", "val seed = 0;", "var keep = *seed;", "{", "    var y = 1;", "    val link = stash(&pool, *y);", "    keep = link.*.next;", "}", "val z = keep.*;"]);

            expectRejection(result, "R10", 12);
        });

        it("rejects with R22 when checking a callee that stores a reference to a parameter into the arena without an arrow", () => {
            const result = checkAutomatic(["item stash(arena: *Arena, target: *int): unit = {", "    val link = create(arena.*, Link { value = 1, next = target });", "};"]);

            expectRejection(result, "R22", 3);
        });
    });
});
