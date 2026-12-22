import { describe, expect, it } from "vitest";
import { checkProgram, type Law, type Verdict } from "../src/checker.ts";
import { parseProgram } from "../src/parser.ts";

const structures = ["item Point = structure { x: int; y: int; };"];

function checkSource(lines: string[]): Verdict {
    return checkProgram(parseProgram([...structures, ...lines].join("\n")));
}

function expectRejection(result: Verdict, law: Law, line: number): void {
    expect(result).toMatchObject({ accepted: false, law, line: line + structures.length });
}

describe("lists and slices", () => {
    it("accepts an append when checking a slice whose last use comes before it", () => {
        const result = checkSource(["var points = List(Point { x = 1, y = 1 });", "val view = items(points);", "val x = view[0].x;", "append(points, Point { x = 2, y = 2 });"]);

        expect(result).toEqual({ accepted: true });
    });

    it("rejects with L2 when checking an append while a slice of the list is in use", () => {
        const result = checkSource(["var points = List(Point { x = 1, y = 1 });", "val view = items(points);", "append(points, Point { x = 2, y = 2 });", "val x = view[0].x;"]);

        expectRejection(result, "L2 stable reader", 3);
    });

    it("rejects with L2 when checking a write to one element while a reference to another element is in use", () => {
        const result = checkSource(["var points = List(Point { x = 1, y = 1 }, Point { x = 2, y = 2 });", "val view = items(points);", "val second = *view[1];", "val writable = mutableItems(points);", "writable[0].x = 5;", "val x = second.*.x;"]);

        expectRejection(result, "L2 stable reader", 4);
    });

    it("accepts writes through the binding when checking a for loop over a write slice", () => {
        const result = checkSource(["var points = List(Point { x = 1, y = 1 });", "for point in mutableItems(points) {", "    point.*.x = point.*.x + 1;", "}", "append(points, Point { x = 3, y = 3 });"]);

        expect(result).toEqual({ accepted: true });
    });

    it("rejects with L1 when checking an append inside a for loop over the same list", () => {
        const result = checkSource(["var points = List(Point { x = 1, y = 1 });", "for point in mutableItems(points) {", "    append(points, Point { x = 2, y = 2 });", "}"]);

        expectRejection(result, "L1 exclusive writer", 3);
    });

    it("rejects with L4 when checking a write through a read slice", () => {
        const result = checkSource(["var points = List(Point { x = 1, y = 1 });", "val view = items(points);", "view[0].x = 5;"]);

        expectRejection(result, "L4 write permission", 3);
    });

    it("rejects with L5 when checking a use of a list after it was moved", () => {
        const result = checkSource(["val points = List(1, 2);", "val moved = points;", "val view = items(points);"]);

        expectRejection(result, "L5 one owner", 3);
    });

    it("accepts a reference into an element when checking a function that returns the first element of a slice", () => {
        const result = checkSource(["item first(values: []Point): *Point -> values[_] = {", "    return *values[0];", "};", "var points = List(Point { x = 1, y = 1 });", "val chosen = first(items(points));", "val x = chosen.*.x;"]);

        expect(result).toEqual({ accepted: true });
    });

    it("rejects with L2 when checking an append while a call result points into the list", () => {
        const result = checkSource(["item first(values: []Point): *Point -> values[_] = {", "    return *values[0];", "};", "var points = List(Point { x = 1, y = 1 });", "val chosen = first(items(points));", "append(points, Point { x = 2, y = 2 });", "val x = chosen.*.x;"]);

        expectRejection(result, "L2 stable reader", 6);
    });
});
