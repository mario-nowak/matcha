import { describe, expect, it } from "vitest";
import { checkProgram, type Law, type Verdict } from "../src/checker.ts";
import { parseProgram } from "../src/parser.ts";

const structures = ["item Point = structure { x: int; y: int; };", "item Holder = moving structure { inner: Box<int>; };"];

function checkSource(lines: string[]): Verdict {
    return checkProgram(parseProgram([...structures, ...lines].join("\n")));
}

function expectRejection(result: Verdict, law: Law, line: number): void {
    expect(result).toMatchObject({ accepted: false, law, line: line + structures.length });
}

describe("boxes", () => {
    it("accepts reads and writes through a box when checking a box that is a var", () => {
        const result = checkSource(["var boxed = Box(Point { x = 1, y = 2 });", "boxed.*.x = 3;", "val x = boxed.*.y;"]);

        expect(result).toEqual({ accepted: true });
    });

    it("rejects with L4 when checking a write into a box that is a val", () => {
        const result = checkSource(["val boxed = Box(Point { x = 1, y = 2 });", "boxed.*.x = 3;"]);

        expectRejection(result, "L4 write permission", 2);
    });

    it("rejects with L2 when checking a move of a box while a reference into its value is in use", () => {
        const result = checkSource(["val boxed = Box(Point { x = 1, y = 2 });", "val reader = *boxed.*;", "val moved = boxed;", "val x = reader.*.x;"]);

        expectRejection(result, "L2 stable reader", 3);
    });

    it("rejects with L5 when checking a use of a box after it was moved", () => {
        const result = checkSource(["val boxed = Box(1);", "val moved = boxed;", "val x = boxed.*;"]);

        expectRejection(result, "L5 one owner", 3);
    });

    it("rejects with L3 when checking a reference into a box value that is used after the box's block", () => {
        const result = checkSource(["var start = 0;", "var reader = *start;", "{", "    val boxed = Box(1);", "    reader = *boxed.*;", "}", "val x = reader.*;"]);

        expectRejection(result, "L3 no dangling", 6);
    });

    it("rejects with L2 when checking a new box assigned while a reference into the old value is in use", () => {
        const result = checkSource(["var boxed = Box(1);", "val reader = *boxed.*;", "boxed = Box(2);", "val x = reader.*;"]);

        expectRejection(result, "L2 stable reader", 3);
    });

    it("rejects with L5 when checking a use of a box after passing it to a ^ parameter", () => {
        const result = checkSource(["item consume(^taken: Box<int>): unit = {", "};", "val boxed = Box(1);", "consume(^boxed);", "val x = boxed.*;"]);

        expectRejection(result, "L5 one owner", 5);
    });

    it("accepts the returned box when checking a function that gives its ^ box back", () => {
        const result = checkSource(["item passOn(^taken: Box<int>): Box<int> = {", "    return taken;", "};", "val boxed = Box(1);", "val back = passOn(^boxed);", "val x = back.*;"]);

        expect(result).toEqual({ accepted: true });
    });

    it("rejects with L5 when checking a move of a box out of a field", () => {
        const result = checkSource(["val holder = Holder { inner = Box(1) };", "val stolen = holder.inner;"]);

        expectRejection(result, "L5 one owner", 2);
    });

    it("rejects with the type rule R18 when checking a plain structure with a box field", () => {
        const result = checkProgram(parseProgram(["item Bad = structure { inner: Box<int>; };"].join("\n")));

        expect(result).toMatchObject({ accepted: false, law: "types" });
    });
});
