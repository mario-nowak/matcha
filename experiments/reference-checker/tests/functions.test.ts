import { describe, expect, it } from "vitest";
import { checkProgram, type Law, type Verdict } from "../src/checker.ts";
import { parseProgram } from "../src/parser.ts";

const structures = [
    "item Point = structure { x: int; y: int; };",
    "item PointPair[start, end] = structure { start: *Point -> start; end: *Point -> end; };",
    "item Selection[place] = structure { target: *Point -> place; };",
];

function checkSource(lines: string[]): Verdict {
    return checkProgram(parseProgram([...structures, ...lines].join("\n")));
}

function expectRejection(result: Verdict, law: Law, line: number): void {
    expect(result).toMatchObject({ accepted: false, law, line: line + structures.length });
}

const getX = ["item getX(point: *Point): *int -> point.*.x = {", "    return *point.*.x;", "};"];
const getRightmost = ["item getRightmost(first: *Point, second: *Point): *Point -> first.*, second.* = {", "    return first;", "};"];
const select = ["item select[place](selection: &Selection[place], point: *Point -> place): unit = {", "    selection.*.target = point;", "};"];

describe("functions", () => {
    it("accepts a write to another field when checking a call whose result points into one field", () => {
        const result = checkSource([...getX, "var cursor = Point { x = 1, y = 2 };", "val reader = getX(*cursor);", "cursor.y = 3;", "val x = reader.*;"]);

        expect(result).toEqual({ accepted: true });
    });

    it("rejects with L2 when checking a write to the field that the call result points into", () => {
        const result = checkSource([...getX, "var cursor = Point { x = 1, y = 2 };", "val reader = getX(*cursor);", "cursor.x = 3;", "val x = reader.*;"]);

        expectRejection(result, "L2 stable reader", 6);
    });

    it("rejects with L2 when checking a write to either argument of a call that may return either", () => {
        const result = checkSource([...getRightmost, "var left = Point { x = 1, y = 1 };", "var right = Point { x = 2, y = 2 };", "val chosen = getRightmost(*left, *right);", "right.x = 0;", "val x = chosen.*.x;"]);

        expectRejection(result, "L2 stable reader", 7);
    });

    it("rejects with L2 when checking a write to the old target after a call that may store a new target", () => {
        const result = checkSource([...select, "var left = Point { x = 1, y = 1 };", "var right = Point { x = 2, y = 2 };", "var chosen = Selection { target = *left };", "select(&chosen, *right);", "left.x = 4;", "val x = chosen.target.*.x;"]);

        expectRejection(result, "L2 stable reader", 8);
    });

    it("rejects with L2 when checking a write to the old target after a call that stores a new target on one path only", () => {
        const result = checkSource([
            "item maybeSelect[place](selection: &Selection[place], point: *Point -> place): unit = {",
            "    if ? {",
            "        selection.*.target = point;",
            "    }",
            "};",
            "var left = Point { x = 1, y = 1 };",
            "var right = Point { x = 2, y = 2 };",
            "var chosen = Selection { target = *left };",
            "maybeSelect(&chosen, *right);",
            "left.x = 4;",
            "val x = chosen.target.*.x;",
        ]);

        expectRejection(result, "L2 stable reader", 10);
    });

    it("rejects with L2 when checking a write to the new target of a field that a call replaced", () => {
        const result = checkSource([...select, "var left = Point { x = 1, y = 1 };", "var right = Point { x = 2, y = 2 };", "var chosen = Selection { target = *left };", "select(&chosen, *right);", "right.x = 4;", "val x = chosen.target.*.x;"]);

        expectRejection(result, "L2 stable reader", 8);
    });

    it("rejects with L3 when checking a function that returns a reference to its own local", () => {
        const result = checkSource(["item leak(point: *Point): *int -> point.*.x = {", "    val local = 1;", "    return *local;", "};"]);

        expectRejection(result, "L3 no dangling", 3);
    });

    it("rejects with L6 when checking a function that returns a reference into an argument its arrow does not name", () => {
        const result = checkSource(["item getFirst(first: *Point, second: *Point): *Point -> first.* = {", "    return second;", "};"]);

        expectRejection(result, "L6 honest signature", 2);
    });

    it("rejects with L6 when checking a function that stores a reference behind a write reference that has no name in common with it", () => {
        const result = checkSource(["item store(selection: &Selection, point: *Point): unit = {", "    selection.*.target = point;", "};"]);

        expectRejection(result, "L6 honest signature", 3);
    });

    it("rejects with L1 when checking a call that passes one place with & and with *", () => {
        const result = checkSource(["item copyX(target: &Point, source: *Point): unit = {", "    target.*.x = source.*.x;", "};", "var left = Point { x = 1, y = 1 };", "copyX(&left, *left);"]);

        expectRejection(result, "L1 exclusive writer", 5);
    });

    it("accepts a reused write reference when checking calls that reborrow it explicitly", () => {
        const result = checkSource(["item moveRight(point: &Point): unit = {", "    point.*.x = point.*.x + 1;", "};", "var left = Point { x = 1, y = 1 };", "val writer = &left;", "moveRight(&writer.*);", "moveRight(writer);"]);

        expect(result).toEqual({ accepted: true });
    });

    it("rejects with L5 when checking a use of a write reference after passing it to a call", () => {
        const result = checkSource(["item moveRight(point: &Point): unit = {", "    point.*.x = point.*.x + 1;", "};", "var left = Point { x = 1, y = 1 };", "val writer = &left;", "moveRight(writer);", "writer.*.x = 0;"]);

        expectRejection(result, "L5 one owner", 7);
    });

    it("rejects with the type rule R21 when checking a function that returns a reference without an arrow", () => {
        const result = checkSource(["item getAny(point: *Point): *Point = {", "    return point;", "};"]);

        expect(result).toMatchObject({ accepted: false, law: "types" });
    });

    it("rejects with L2 when checking a write to a place that a later call reads through its argument", () => {
        const result = checkSource(["item readStart(pair: *PointPair): int = {", "    return pair.*.start.*.x;", "};", "var point = Point { x = 0, y = 0 };", "var both = PointPair { start = *point, end = *point };", "point.x = 1;", "val x = readStart(*both);"]);

        expectRejection(result, "L2 stable reader", 6);
    });
});
