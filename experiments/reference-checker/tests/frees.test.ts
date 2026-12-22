import { describe, expect, it } from "vitest";
import { checkProgram, type Law, type Verdict } from "../src/checker.ts";
import { parseProgram } from "../src/parser.ts";

// Line numbers in the tests count from the first line after the mode line.
function checkAutomatic(lines: string[]): Verdict {
    return checkProgram(parseProgram(lines.join("\n")));
}

function checkExplicit(lines: string[]): Verdict {
    const result = checkProgram(parseProgram(["explicit frees;", ...lines].join("\n")));

    return result.accepted ? result : { ...result, line: result.line - 1 };
}

function expectRejection(result: Verdict, law: Law, line: number): void {
    expect(result).toMatchObject({ accepted: false, law, line });
}

function expectTypeRejection(result: Verdict, rule: string): void {
    expect(result).toMatchObject({ accepted: false, law: "types", message: expect.stringContaining(`${rule}:`) });
}

describe("frees", () => {
    describe("files", () => {
        it("accepts the file when checking a program that closes it on every path", () => {
            const result = checkAutomatic(["val f = open();", "val n = size(f);", "if ? {", "    close(f);", "} else {", "    close(f);", "}"]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects with L7 when checking a program that never closes a file", () => {
            const result = checkAutomatic(["val f = open();", "val n = size(f);"]);

            expectRejection(result, "L7 nothing forgotten", 2);
        });

        it("rejects with L7 when checking a block that closes a file on one path only", () => {
            const result = checkAutomatic(["{", "    val f = open();", "    if ? {", "        close(f);", "    }", "}"]);

            expectRejection(result, "L7 nothing forgotten", 6);
        });

        it("rejects with L5 when checking a read of a file after it was closed", () => {
            const result = checkAutomatic(["val f = open();", "close(f);", "val n = size(f);"]);

            expectRejection(result, "L5 one owner", 3);
        });

        it("accepts a new file in the name when checking an assignment after the old file was closed", () => {
            const result = checkAutomatic(["var f = open();", "close(f);", "f = open();", "close(f);"]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects with L7 when checking an assignment over an open file", () => {
            const result = checkAutomatic(["var f = open();", "f = open();", "close(f);"]);

            expectRejection(result, "L7 nothing forgotten", 2);
        });

        it("rejects with L7 when checking an assignment over a file behind a write reference", () => {
            const result = checkAutomatic(["var f = open();", "val writer = &f;", "writer.* = open();", "close(f);"]);

            expectRejection(result, "L7 nothing forgotten", 3);
        });

        it("rejects with L7 when checking an expression statement that drops a new file", () => {
            const result = checkAutomatic(["open();"]);

            expectRejection(result, "L7 nothing forgotten", 1);
        });

        it("rejects with L2 when checking a close while a read reference into the file is in use", () => {
            const result = checkAutomatic(["val f = open();", "val reader = *f;", "close(f);", "val n = size(reader.*);"]);

            expectRejection(result, "L2 stable reader", 3);
        });

        it("rejects with L7 when checking a function that takes a file with ^ and never closes it", () => {
            const result = checkAutomatic(["item measure(^f: File): int = {", "    return size(f);", "};"]);

            expectRejection(result, "L7 nothing forgotten", 2);
        });

        it("rejects with L4 when checking a closure that closes a captured file", () => {
            const result = checkAutomatic(["val f = open();", "val finish = () => {", "    close(f);", "};", "close(f);"]);

            expectRejection(result, "L4 write permission", 2);
        });

        it("rejects with the type rule R39 when checking a free of a file", () => {
            const result = checkAutomatic(["val f = open();", "free(f);"]);

            expectTypeRejection(result, "R39");
        });

        it("rejects with the type rule R39 when checking a close of a value that is not a file", () => {
            const result = checkAutomatic(["val b = Box(1);", "close(b);"]);

            expectTypeRejection(result, "R39");
        });

        it("rejects with the type rule R40 when checking a structure with a file field", () => {
            const result = checkAutomatic(["item Log = moving structure { output: File; };"]);

            expectTypeRejection(result, "R40");
        });

        it("rejects with the type rule R40 when checking a file inside a box", () => {
            const result = checkAutomatic(["val boxed = Box(open());"]);

            expectTypeRejection(result, "R40");
        });

        it("rejects with the type rule R40 when checking a closure that captures a file with ^", () => {
            const result = checkAutomatic(["val f = open();", "val measure = [^f] () => 1;"]);

            expectTypeRejection(result, "R40");
        });

        it("rejects with the type rule R40 when checking a generic call that gives a type parameter a file", () => {
            const result = checkAutomatic(["item keep<T>(^value: T): T -> value.* = {", "    return value;", "};", "val f = open();", "val kept = keep(^f);", "close(kept);"]);

            expectTypeRejection(result, "R40");
        });
    });

    describe("memory", () => {
        it("accepts a box that is never freed when checking a program without explicit frees", () => {
            const result = checkAutomatic(["var b = Box(1);", "b = Box(2);", "val x = b.*;"]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects with L7 when checking a program with explicit frees that never frees a box", () => {
            const result = checkExplicit(["val b = Box(1);", "val x = b.*;"]);

            expectRejection(result, "L7 nothing forgotten", 2);
        });

        it("accepts the box when checking a program with explicit frees that frees it", () => {
            const result = checkExplicit(["val b = Box(1);", "val x = b.*;", "free(b);"]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects with L7 when checking a free on one path only and explicit frees", () => {
            const result = checkExplicit(["val b = Box(1);", "if ? {", "    free(b);", "}"]);

            expectRejection(result, "L7 nothing forgotten", 2);
        });

        it("rejects with L5 when checking a use of a box after it was freed", () => {
            const result = checkExplicit(["val b = Box(1);", "free(b);", "val x = b.*;"]);

            expectRejection(result, "L5 one owner", 3);
        });

        it("rejects with L2 when checking a free while a read reference into the box is in use", () => {
            const result = checkExplicit(["val b = Box(1);", "val reader = *b.*;", "free(b);", "val x = reader.*;"]);

            expectRejection(result, "L2 stable reader", 3);
        });

        it("rejects with L7 when checking an assignment over a box and explicit frees", () => {
            const result = checkExplicit(["var b = Box(1);", "b = Box(2);", "free(b);"]);

            expectRejection(result, "L7 nothing forgotten", 2);
        });

        it("accepts both boxes when checking a replace whose old value is freed", () => {
            const result = checkExplicit(["var b = Box(1);", "val old = replace(&b, Box(2));", "free(old);", "free(b);"]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects with L7 when checking a replace whose old value is dropped and explicit frees", () => {
            const result = checkExplicit(["var b = Box(1);", "replace(&b, Box(2));", "free(b);"]);

            expectRejection(result, "L7 nothing forgotten", 2);
        });

        it("rejects with L4 when checking a replace of a val", () => {
            const result = checkAutomatic(["val b = Box(1);", "val old = replace(&b, Box(2));"]);

            expectRejection(result, "L4 write permission", 2);
        });

        it("rejects with L2 when checking a replace while a read reference into the old value is in use", () => {
            const result = checkAutomatic(["var b = Box(1);", "val reader = *b.*;", "val old = replace(&b, Box(2));", "val x = reader.*;"]);

            expectRejection(result, "L2 stable reader", 3);
        });

        it("rejects with L7 when checking a call result that a statement drops and explicit frees", () => {
            const result = checkExplicit(["item make(): Box<int> = {", "    return Box(1);", "};", "make();"]);

            expectRejection(result, "L7 nothing forgotten", 4);
        });

        it("accepts the dropped result when checking a call result that a statement drops without explicit frees", () => {
            const result = checkAutomatic(["item make(): Box<int> = {", "    return Box(1);", "};", "make();"]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects with L7 when checking a function that takes a box with ^ and never frees it and explicit frees", () => {
            const result = checkExplicit(["item take(^owned: Box<int>): unit = {", "};"]);

            expectRejection(result, "L7 nothing forgotten", 2);
        });

        it("rejects with L7 when checking a closure that never frees its box parameter and explicit frees", () => {
            const result = checkExplicit(["val count = (owned: Box<int>) => {", "    return 1;", "};"]);

            expectRejection(result, "L7 nothing forgotten", 3);
        });

        it("rejects with L7 when checking a value of an unmarked type parameter that is never consumed and explicit frees", () => {
            const result = checkExplicit(["item forget<T>(^value: T): unit = {", "};"]);

            expectRejection(result, "L7 nothing forgotten", 2);
        });
    });

    describe("defer", () => {
        it("accepts a read after the defer when checking a deferred free at the end of the program", () => {
            const result = checkExplicit(["val b = Box(1);", "defer free(b);", "val x = b.*;"]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects with L5 when checking a use after the block whose deferred free ran at its end", () => {
            const result = checkExplicit(["val b = Box(1);", "{", "    defer free(b);", "}", "val x = b.*;"]);

            expectRejection(result, "L5 one owner", 5);
        });

        it("accepts the result when checking a function whose deferred free runs after the return value is evaluated", () => {
            const result = checkExplicit(["item unbox(^owned: Box<int>): int = {", "    defer free(owned);", "    return owned.*;", "};"]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects with L5 when checking a function that returns a value that a deferred free frees", () => {
            const result = checkExplicit(["item passOn(^owned: Box<int>): Box<int> = {", "    defer free(owned);", "    return owned;", "};"]);

            expectRejection(result, "L5 one owner", 2);
        });

        it("rejects with L2 when checking a deferred close while a reference into the file is used after the block", () => {
            const result = checkAutomatic(["val outer = open();", "var reader = *outer;", "{", "    val f = open();", "    defer close(f);", "    reader = *f;", "}", "val n = size(reader.*);", "close(outer);"]);

            expectRejection(result, "L2 stable reader", 5);
        });
    });

    describe("drain", () => {
        it("accepts each file when checking a drain loop that closes it in every iteration", () => {
            const result = checkAutomatic(["val files = List(open(), open());", "for f in drain(files) {", "    val n = size(f);", "    close(f);", "}"]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects with L7 when checking a drain loop that does not close its binding", () => {
            const result = checkAutomatic(["val files = List(open(), open());", "for f in drain(files) {", "    val n = size(f);", "}"]);

            expectRejection(result, "L7 nothing forgotten", 4);
        });

        it("rejects with L7 when checking a list of files that is never drained", () => {
            const result = checkAutomatic(["val files = List(open(), open());"]);

            expectRejection(result, "L7 nothing forgotten", 1);
        });

        it("accepts each box when checking a drain loop with a deferred free and explicit frees", () => {
            const result = checkExplicit(["val boxes = List(Box(1), Box(2));", "for b in drain(boxes) {", "    defer free(b);", "    val x = b.*;", "}"]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects with L5 when checking a use of the list after a drain loop", () => {
            const result = checkExplicit(["val boxes = List(Box(1), Box(2));", "for b in drain(boxes) {", "    free(b);", "}", "val again = boxes;"]);

            expectRejection(result, "L5 one owner", 5);
        });

        it("rejects with L2 when checking a write to a value that an element of a drained list still points into", () => {
            const result = checkAutomatic(["var x = 1;", "val readers = List(*x);", "for reader in drain(readers) {", "    x = 2;", "    val y = reader.*;", "}"]);

            expectRejection(result, "L2 stable reader", 4);
        });

        it("rejects with the type rule R41 when checking a drain of a value that is not a list", () => {
            const result = checkAutomatic(["val b = Box(1);", "for x in drain(b) {", "}"]);

            expectTypeRejection(result, "R41");
        });
    });

    describe("found by fuzzing", () => {
        it("rejects with L7 when checking a closure body that overwrites a box it owns", () => {
            const result = checkExplicit(["var boxed = Box(0);", "var keep = [^boxed] (n: int) => { boxed = Box(2); return n; };", "val result = keep(0);", "free(keep);"]);

            expectRejection(result, "L7 nothing forgotten", 2);
        });
    });
});
