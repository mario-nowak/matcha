import { describe, expect, it } from "vitest";
import { checkProgram, type Law, type Verdict } from "../src/checker.ts";
import { arenaLibrary } from "../src/library.ts";
import { parseProgram } from "../src/parser.ts";

const structures = ["item Point = structure { x: int; y: int; };", "item Link[place] = structure { value: int; next: *int -> place; };"];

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

function expectTypeRejection(result: Verdict, rule: string): void {
    expect(result).toMatchObject({ accepted: false, law: "types", message: expect.stringContaining(`${rule}:`) });
}

const makeFresh = ["item makeFresh(arena: *Arena): &Point -> new arena.* = {", "    return createMutable(*arena.*, Point { x = 1, y = 2 });", "};"];
const findAny = ["item findAny(pool: *Arena): &Point -> pool.* = {", "    return createMutable(*pool.*, Point { x = 1, y = 2 });", "};"];

describe("arenas", () => {
    describe("create", () => {
        it("accepts both write references when checking two createMutable results from different sites used at the same time", () => {
            const result = checkAutomatic([
                "val arena = Arena { used = 0 };",
                "val first = createMutable(*arena, Point { x = 1, y = 2 });",
                "val second = createMutable(*arena, Point { x = 3, y = 4 });",
                "first.*.x = 5;",
                "second.*.x = 6;",
                "val sum = first.*.y + second.*.y;",
            ]);

            expect(result).toEqual({ accepted: true });
        });

        it("accepts the borrow when checking a borrow of the whole arena while a write reference into it is in use", () => {
            const result = checkAutomatic(["val arena = Arena { used = 0 };", "val first = createMutable(*arena, 1);", "val whole = *arena;", "first.* = 2;"]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects with L1 when checking a move of the arena while a write reference into it is in use", () => {
            const result = checkAutomatic(["val arena = Arena { used = 0 };", "val first = createMutable(*arena, 1);", "val moved = arena;", "first.* = 2;"]);

            expectRejection(result, "L1 exclusive writer", 3);
        });

        it("accepts the link when checking a value in an arena that points at another value created in the same body", () => {
            const result = checkAutomatic(["val arena = Arena { used = 0 };", "val first = create(*arena, 1);", "val second = create(*arena, Link { value = 2, next = first });", "val x = second.*.next.*;"]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects with L2 when checking a write to a local that a value in an arena still points into", () => {
            const result = checkAutomatic(["var x = 1;", "val arena = Arena { used = 0 };", "val link = create(*arena, Link { value = 1, next = *x });", "x = 2;", "val y = link.*.next.*;"]);

            expectRejection(result, "L2 stable reader", 4);
        });

        it("rejects with the type rule R43 when checking a create of a value that owns memory", () => {
            const result = checkAutomatic(["val arena = Arena { used = 0 };", "val boxed = create(*arena, Box(1));"]);

            expectTypeRejection(result, "R43");
        });
    });

    describe("frees", () => {
        it("rejects with L2 when checking a free of the arena while a value from it is used", () => {
            const result = checkExplicit(["val arena = Arena { used = 0 };", "val point = create(*arena, Point { x = 1, y = 2 });", "free(arena);", "val x = point.*.x;"]);

            expectRejection(result, "L2 stable reader", 3);
        });

        it("accepts the arena when checking a free after the last use of its values and explicit frees", () => {
            const result = checkExplicit(["val arena = Arena { used = 0 };", "val point = create(*arena, Point { x = 1, y = 2 });", "val x = point.*.x;", "free(arena);"]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects with L7 when checking an arena that is never freed and explicit frees", () => {
            const result = checkExplicit(["val arena = Arena { used = 0 };", "val point = create(*arena, Point { x = 1, y = 2 });"]);

            expectRejection(result, "L7 nothing forgotten", 2);
        });

        it("rejects with L3 when checking a value from an arena that is used after the arena's block without explicit frees", () => {
            const result = checkAutomatic(["val seed = 0;", "var keep = *seed;", "{", "    val arena = Arena { used = 0 };", "    keep = create(*arena, 1);", "}", "val x = keep.*;"]);

            expectRejection(result, "L3 no dangling", 6);
        });
    });

    describe("new places", () => {
        it("accepts both write references when checking a function with a `new` result that is called twice", () => {
            const result = checkAutomatic([...makeFresh, "val pool = Arena { used = 0 };", "val handle = *pool;", "val first = makeFresh(handle);", "val second = makeFresh(handle);", "first.*.x = 2;", "second.*.x = 3;", "val sum = first.*.x + second.*.x;"]);

            expect(result).toEqual({ accepted: true });
        });

        it("accepts both cells when checking a function with a plain path into the arena that is called twice", () => {
            const result = checkAutomatic([...findAny, "val arena = Arena { used = 0 };", "val handle = *arena;", "val first = findAny(handle);", "val second = findAny(handle);", "first.*.x = 2;", "second.*.x = 3;"]);

            expect(result).toEqual({ accepted: true });
        });

        it("accepts the `new` result when checking a callee that returns the cell of another function with a plain path", () => {
            const result = checkAutomatic([...findAny, "item makeFresh(arena: *Arena): &Point -> new arena.* = {", "    return findAny(arena);", "};"]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects with L6 when checking a callee that returns a parameter as a `new` result", () => {
            const result = checkAutomatic(["item makeFresh(arena: *Arena, point: *Point): *Point -> new arena.* = {", "    return point;", "};"]);

            expectRejection(result, "L6 honest signature", 2);
        });

        it("rejects with the type rule R44 when checking a `new` result from a parameter that is not an arena", () => {
            const result = checkAutomatic(["item makeFresh(point: *Point): *Point -> new point.* = {", "    return point;", "};"]);

            expectTypeRejection(result, "R44");
        });
    });

    describe("callee stores", () => {
        const stash = ["item stash(arena: &Arena, target: *int): *Link[target.*] -> arena.* = {", "    return create(*arena.*, Link { value = 1, next = target });", "};"];

        it("accepts the read when checking a value that a callee stored into the arena and that is read before a write", () => {
            const result = checkAutomatic([...stash, "var x = 1;", "var pool = Arena { used = 0 };", "val link = stash(&pool, *x);", "val y = link.*.next.*;", "x = 2;"]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects with L3 when checking a value that a callee stored into the arena and that dangles after its block", () => {
            const result = checkAutomatic([...stash, "var pool = Arena { used = 0 };", "val seed = 0;", "var keep = *seed;", "{", "    var y = 1;", "    val link = stash(&pool, *y);", "    keep = link.*.next;", "}", "val z = keep.*;"]);

            expectRejection(result, "L3 no dangling", 11);
        });

        it("accepts a callee that stores a reference to a parameter into the arena when the caller cannot reach the new cell", () => {
            const result = checkAutomatic(["item stash(arena: *Arena, target: *int): unit = {", "    val link = create(*arena.*, Link { value = 1, next = target });", "};"]);

            expect(result).toEqual({ accepted: true });
        });
    });
});
