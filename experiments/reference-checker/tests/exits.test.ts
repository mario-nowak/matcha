import { describe, expect, it } from "vitest";
import { checkProgram, type Law, type Verdict } from "../src/checker.ts";
import { parseProgram } from "../src/parser.ts";

const structures = ["item Point = structure { x: int; y: int; };", "item Selection[place] = structure { target: *Point -> place; };"];

// Line numbers in the tests count from the first line after the structures, and after the mode line.
function checkAutomatic(lines: string[]): Verdict {
    const result = checkProgram(parseProgram([...structures, ...lines].join("\n")));

    return result.accepted ? result : { ...result, line: result.line - structures.length };
}

function checkExplicit(lines: string[]): Verdict {
    const result = checkProgram(parseProgram(["explicit frees;", ...structures, ...lines].join("\n")));

    return result.accepted ? result : { ...result, line: result.line - structures.length - 1 };
}

function expectRejection(result: Verdict, law: Law, line: number): void {
    expect(result).toMatchObject({ accepted: false, law, line });
}

function expectTypeRejection(result: Verdict, rule: string): void {
    expect(result).toMatchObject({ accepted: false, law: "types", message: expect.stringContaining(`${rule}:`) });
}

// Lines 1 to 4.
const mayFail = ["item mayFail(value: int): int ! = {", "    if ? { fail; }", "    return value;", "};"];
// Lines 1 to 4.
const consume = ["item consume(^owned: Box<int>): int ! = {", "    free(owned);", "    return 1;", "};"];

describe("exits", () => {
    describe("return", () => {
        it("rejects with L7 when checking a return before a local box is freed", () => {
            const result = checkExplicit(["item f(): int = {", "    val b = Box(1);", "    if ? {", "        return 1;", "    }", "    free(b);", "    return 2;", "};"]);

            expectRejection(result, "L7 nothing forgotten", 4);
        });

        it("accepts the box when checking a return after the box is freed on that path", () => {
            const result = checkExplicit(["item f(): int = {", "    val b = Box(1);", "    if ? {", "        free(b);", "        return 1;", "    }", "    free(b);", "    return 2;", "};"]);

            expect(result).toEqual({ accepted: true });
        });

        it("accepts the box when checking a return from a nested block and a defer that frees it", () => {
            const result = checkExplicit(["item f(): int = {", "    val b = Box(1);", "    defer free(b);", "    while ? {", "        {", "            return 1;", "        }", "    }", "    return 2;", "};"]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects with L7 when checking a return that only an errdefer would free from", () => {
            const result = checkExplicit(["item f(): int ! = {", "    val b = Box(1);", "    errdefer free(b);", "    if ? {", "        return 1;", "    }", "    free(b);", "    return 2;", "};"]);

            expectRejection(result, "L7 nothing forgotten", 5);
        });

        it("rejects with L7 when checking a return before a defer that is registered later", () => {
            const result = checkExplicit(["item f(): int = {", "    val b = Box(1);", "    if ? {", "        return 1;", "    }", "    defer free(b);", "    return 2;", "};"]);

            expectRejection(result, "L7 nothing forgotten", 4);
        });

        it("rejects with L7 when checking a return from a loop body whose local box is not freed", () => {
            const result = checkExplicit(["item f(): int = {", "    while ? {", "        val b = Box(1);", "        if ? {", "            return 1;", "        }", "        free(b);", "    }", "    return 2;", "};"]);

            expectRejection(result, "L7 nothing forgotten", 5);
        });

        it("rejects with L7 when checking a return that leaves an owned parameter unconsumed", () => {
            const result = checkExplicit(["item f(^b: Box<int>): int = {", "    if ? {", "        return 1;", "    }", "    free(b);", "    return 2;", "};"]);

            expectRejection(result, "L7 nothing forgotten", 3);
        });

        it("accepts the move when checking a return of an owned box in the middle of the body", () => {
            const result = checkExplicit(["item f(^b: Box<int>): Box<int> = {", "    if ? {", "        return b;", "    }", "    free(b);", "    return Box(2);", "};"]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects with L6 when checking a return in the middle of the body that points where no arrow allows", () => {
            const result = checkAutomatic(["item pick(first: *Point, second: *Point): *Point -> first.* = {", "    if ? {", "        return second;", "    }", "    return first;", "};"]);

            expectRejection(result, "L6 honest signature", 3);
        });

        it("rejects with L7 when checking a return in a closure body that leaves a local box unfreed", () => {
            const result = checkExplicit(["val f = (n: int) => {", "    val b = Box(n);", "    if ? {", "        return 1;", "    }", "    free(b);", "    return 2;", "};", "val r = f(1);"]);

            expectRejection(result, "L7 nothing forgotten", 4);
        });

        it("rejects with L7 when checking a return from a drain loop over boxes", () => {
            const result = checkExplicit(["item f(^l: List<Box<int>>): int = {", "    for b in drain(l) {", "        free(b);", "        if ? {", "            return 1;", "        }", "    }", "    return 2;", "};"]);

            expectRejection(result, "L7 nothing forgotten", 5);
        });

        it("accepts the loop when checking a return from a drain loop over ints", () => {
            const result = checkExplicit(["item f(^l: List<int>): int = {", "    for n in drain(l) {", "        if ? {", "            return n;", "        }", "    }", "    return 2;", "};"]);

            expect(result).toEqual({ accepted: true });
        });
    });

    describe("fail", () => {
        it("rejects with L7 when checking a fail before a local box is freed", () => {
            const result = checkExplicit(["item f(): int ! = {", "    val b = Box(1);", "    if ? {", "        fail;", "    }", "    free(b);", "    return 2;", "};"]);

            expectRejection(result, "L7 nothing forgotten", 4);
        });

        it("accepts the box when checking a fail and an errdefer that frees it", () => {
            const result = checkExplicit(["item f(): Box<int> ! = {", "    val b = Box(1);", "    errdefer free(b);", "    if ? {", "        fail;", "    }", "    return b;", "};"]);

            expect(result).toEqual({ accepted: true });
        });

        it("accepts the box when checking a fail and a defer that frees it", () => {
            const result = checkExplicit(["item f(): int ! = {", "    val b = Box(1);", "    defer free(b);", "    if ? {", "        fail;", "    }", "    return 2;", "};"]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects with L7 when checking the normal end of a function whose only free is an errdefer", () => {
            const result = checkExplicit(["item f(): int ! = {", "    val b = Box(1);", "    errdefer free(b);", "    if ? {", "        fail;", "    }", "    return 2;", "};"]);

            expectRejection(result, "L7 nothing forgotten", 7);
        });

        it("rejects with L7 when checking a fail that leaves an owned parameter unconsumed", () => {
            const result = checkExplicit(["item f(^b: Box<int>): int ! = {", "    if ? {", "        fail;", "    }", "    free(b);", "    return 1;", "};"]);

            expectRejection(result, "L7 nothing forgotten", 3);
        });

        it("rejects with L6 when checking a fail after a store that the signature does not allow", () => {
            const result = checkAutomatic(["item select(selection: &Selection, point: *Point): unit ! = {", "    if ? {", "        selection.*.target = point;", "        fail;", "    }", "};"]);

            expectRejection(result, "L6 honest signature", 4);
        });

        it("accepts the store when checking a fail after a store that the signature allows", () => {
            const result = checkAutomatic(["item select[place](selection: &Selection[place], point: *Point -> place): unit ! = {", "    if ? {", "        selection.*.target = point;", "        fail;", "    }", "};"]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects with L7 when checking a fail at the top level while a file is open", () => {
            const result = checkAutomatic(["val f = open();", "if ? {", "    fail;", "}", "close(f);"]);

            expectRejection(result, "L7 nothing forgotten", 3);
        });

        it("accepts the file when checking a fail at the top level and an errdefer that closes it", () => {
            const result = checkAutomatic(["val f = open();", "errdefer close(f);", "if ? {", "    fail;", "}", "close(f);"]);

            expect(result).toEqual({ accepted: true });
        });
    });

    describe("try", () => {
        it("accepts the call when checking a try in a function declared with !", () => {
            const result = checkExplicit([...mayFail, "item g(): int ! = {", "    val n = try mayFail(1);", "    return n;", "};"]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects with L7 when checking a try while a local box is not freed on the error path", () => {
            const result = checkExplicit([...mayFail, "item g(): int ! = {", "    val b = Box(1);", "    val n = try mayFail(1);", "    free(b);", "    return n;", "};"]);

            expectRejection(result, "L7 nothing forgotten", 7);
        });

        it("accepts the box when checking a try and an errdefer that frees it", () => {
            const result = checkExplicit([...mayFail, "item g(): int ! = {", "    val b = Box(1);", "    errdefer free(b);", "    val n = try mayFail(1);", "    free(b);", "    return n;", "};"]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects with L5 when checking an errdefer that frees a box moved into a failing call", () => {
            const result = checkExplicit([...consume, "item g(^b: Box<int>): int ! = {", "    errdefer free(b);", "    val n = try consume(^b);", "    return n;", "};"]);

            expectRejection(result, "L5 one owner", 6);
        });

        it("accepts the move when checking a try that moves an owned parameter into the failing call", () => {
            const result = checkExplicit([...consume, "item g(^b: Box<int>): int ! = {", "    val n = try consume(^b);", "    return n;", "};"]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects with L7 when checking a try whose later arguments are not evaluated on the error path", () => {
            const result = checkExplicit([...mayFail, ...consume.map((line) => line.replace("consume(^owned: Box<int>): int !", "take(count: int, ^owned: Box<int>): int")), "item g(): int ! = {", "    val b = Box(1);", "    val n = take(try mayFail(1), ^b);", "    return n;", "};"]);

            expectRejection(result, "L7 nothing forgotten", 11);
        });

        it("rejects with L7 when checking a try in a loop body whose local box is not freed on the error path", () => {
            const result = checkExplicit([...mayFail, "item g(): int ! = {", "    var total = 0;", "    while ? {", "        val b = Box(1);", "        total = total + try mayFail(1);", "        free(b);", "    }", "    return total;", "};"]);

            expectRejection(result, "L7 nothing forgotten", 9);
        });

        it("accepts the box when checking a try in a loop body with a defer that frees it", () => {
            const result = checkExplicit([...mayFail, "item g(): int ! = {", "    var total = 0;", "    while ? {", "        val b = Box(1);", "        defer free(b);", "        total = total + try mayFail(1);", "    }", "    return total;", "};"]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects with L7 when checking a try at the top level while a file is open", () => {
            const result = checkAutomatic([...mayFail, "val f = open();", "val n = try mayFail(1);", "close(f);"]);

            expectRejection(result, "L7 nothing forgotten", 6);
        });

        it("accepts the call when checking a try that stands alone as a statement", () => {
            const result = checkAutomatic(["item check(n: int): unit ! = {", "    if ? { fail; }", "};", "try check(1);"]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects with L6 when checking a try after a store that the signature does not allow", () => {
            const result = checkAutomatic([...mayFail, "item select(selection: &Selection, point: *Point): unit ! = {", "    if ? {", "        selection.*.target = point;", "        val n = try mayFail(1);", "        fail;", "    }", "};"]);

            expectRejection(result, "L6 honest signature", 8);
        });
    });

    describe("type rules", () => {
        it("rejects with R47 when checking a fail in a function without !", () => {
            const result = checkAutomatic(["item f(): int = {", "    if ? { fail; }", "    return 1;", "};"]);

            expectTypeRejection(result, "R47");
        });

        it("rejects with R47 when checking a call of a function with ! without try", () => {
            const result = checkAutomatic([...mayFail, "val n = mayFail(1);"]);

            expectTypeRejection(result, "R47");
        });

        it("rejects with R47 when checking a try on a function without !", () => {
            const result = checkAutomatic(["item f(): int = {", "    return 1;", "};", "val n = try f();"]);

            expectTypeRejection(result, "R47");
        });

        it("rejects with R47 when checking a try in a function without !", () => {
            const result = checkAutomatic([...mayFail, "item g(): int = {", "    return try mayFail(1);", "};"]);

            expectTypeRejection(result, "R47");
        });

        it("rejects with R47 when checking a try in a closure body", () => {
            const result = checkAutomatic([...mayFail, "val f = (count: int) => try mayFail(count);"]);

            expectTypeRejection(result, "R47");
        });

        it("rejects with R47 when checking a try in an index", () => {
            const result = checkAutomatic([...mayFail, "val l = List(1, 2);", "val view = items(l);", "val n = view[try mayFail(0)];"]);

            expectTypeRejection(result, "R47");
        });

        it("rejects the type when checking a return at the top level", () => {
            const result = checkAutomatic(["if ? {", "    return;", "}"]);

            expect(result).toMatchObject({ accepted: false, law: "types", line: 2 });
        });

        it("rejects the type when checking a return in the middle of the body with the wrong type", () => {
            const result = checkAutomatic(["item f(): int = {", "    if ? {", "        return;", "    }", "    return 1;", "};"]);

            expect(result).toMatchObject({ accepted: false, law: "types", line: 3 });
        });

        it("rejects the type when checking a function with a result that returns only inside a branch", () => {
            const result = checkAutomatic(["item f(): int = {", "    if ? {", "        return 1;", "    }", "};"]);

            expect(result).toMatchObject({ accepted: false, law: "types", message: expect.stringContaining("must return int") });
        });
    });
});
