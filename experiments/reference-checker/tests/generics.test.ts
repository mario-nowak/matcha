import { describe, expect, it } from "vitest";
import { checkProgram, type Law, type Verdict } from "../src/checker.ts";
import { parseProgram } from "../src/parser.ts";

const prelude = [
    "item Point = structure { x: int; y: int; };",
    "item Pair = structure { start: *Point; end: *Point; };",
    "item first<T: Copyable>(items: []T): T -> items[_].* = {",
    "    return items[0];",
    "};",
    "item keep<T>(list: &List<T> -> value.*, ^value: T): unit = {",
    "    append(list.*, value);",
    "};",
];

function checkSource(lines: string[]): Verdict {
    return checkProgram(parseProgram([...prelude, ...lines].join("\n")));
}

function expectRejection(result: Verdict, law: Law, line: number): void {
    expect(result).toMatchObject({ accepted: false, law, line: line + prelude.length });
}

describe("generics", () => {
    it("accepts a write to the list when checking first with a plain type", () => {
        const result = checkSource(["var points = List(Point { x = 1, y = 1 });", "val chosen = first(items(points));", "append(points, Point { x = 2, y = 2 });", "val x = chosen.x;"]);

        expect(result).toEqual({ accepted: true });
    });

    it("accepts an append to the list when checking first with a reference type, whose result points past the list", () => {
        const result = checkSource(["var left = Point { x = 1, y = 1 };", "var pointers = List(*left);", "val chosen = first(items(pointers));", "append(pointers, *left);", "val x = chosen.*.x;"]);

        expect(result).toEqual({ accepted: true });
    });

    it("rejects with L2 when checking a write to the target of the element that first with a reference type returned", () => {
        const result = checkSource(["var left = Point { x = 1, y = 1 };", "var pointers = List(*left);", "val chosen = first(items(pointers));", "left.x = 5;", "val x = chosen.*.x;"]);

        expectRejection(result, "L2 stable reader", 4);
    });

    it("rejects with L2 when checking a write to a target of the structure that first returned", () => {
        const result = checkSource(["var left = Point { x = 1, y = 1 };", "var pairs = List(Pair { start = *left, end = *left });", "val chosen = first(items(pairs));", "left.x = 5;", "val x = chosen.start.*.x;"]);

        expectRejection(result, "L2 stable reader", 4);
    });

    it("rejects with L5 when checking a generic body that copies a value of a type parameter without Copyable", () => {
        const result = checkProgram(parseProgram(["item firstAny<T>(items: []T): T -> items[_].* = {", "    return items[0];", "};"].join("\n")));

        expect(result).toMatchObject({ accepted: false, law: "L5 one owner" });
    });

    it("rejects with the type rule R35 when checking a call of first with a moving type", () => {
        const result = checkSource(["var boxes = List(Box(1));", "val chosen = first(items(boxes));"]);

        expect(result).toMatchObject({ accepted: false, law: "types" });
    });

    it("rejects with the type rule R21 when checking a generic result without an arrow", () => {
        const result = checkProgram(parseProgram(["item firstNoArrow<T: Copyable>(items: []T): T = {", "    return items[0];", "};"].join("\n")));

        expect(result).toMatchObject({ accepted: false, law: "types" });
    });

    it("rejects with L2 when checking a write to the target that keep stored with a reference type", () => {
        const result = checkSource(["var left = Point { x = 1, y = 1 };", "var right = Point { x = 2, y = 2 };", "var pointers = List(*right);", "val stored = *left;", "keep(&pointers, ^stored);", "left.x = 5;", "val view = items(pointers);", "val x = view[0].*.x;"]);

        expectRejection(result, "L2 stable reader", 6);
    });

    it("rejects with L2 when checking a write to the target of a reference inside a box that keep stored", () => {
        const result = checkSource(["var left = 1;", "var right = 2;", "var boxes = List(Box(*right));", "val boxed = Box(*left);", "keep(&boxes, ^boxed);", "left = 5;", "val view = items(boxes);", "val x = view[0].*.*;"]);

        expectRejection(result, "L2 stable reader", 6);
    });
});
