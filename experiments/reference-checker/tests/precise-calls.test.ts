import { describe, expect, it } from "vitest";
import { checkProgram, type Law, type Verdict } from "../src/checker.ts";
import { parseProgram } from "../src/parser.ts";

const prelude = [
    "item Stock = structure { count: int; total: int; };",
    "item Shelf = moving structure { slot: &int; };",
    "item reserve(stock: &Stock, amount: int): &int -> stock.*.count = {",
    "    stock.*.total = stock.*.total + amount;",
    "    return &stock.*.count;",
    "};",
    "item stash(rack: &Shelf { slot -> source.*.total }, source: &Stock): unit = {",
    "    rack.*.slot = &source.*.total;",
    "};",
    "item put(bin: &Shelf { slot -> value.* }, value: &int): unit = {",
    "    bin.*.slot = value;",
    "};",
    "item pass<T>(^passed: T): T -> passed.* = {",
    "    return passed;",
    "};",
    "item keep<T>(list: &List<T> -> kept.*, ^kept: T): unit = {",
    "    append(list.*, kept);",
    "};",
    "item pair(first: &int, second: *int): unit = {",
    "};",
];

function checkSource(lines: string[]): Verdict {
    return checkProgram(parseProgram([...prelude, ...lines].join("\n")));
}

function checkExplicitSource(lines: string[]): Verdict {
    return checkProgram(parseProgram(["explicit frees;", ...prelude, ...lines].join("\n")));
}

function expectRejection(result: Verdict, law: Law, line: number, offset = prelude.length): void {
    expect(result).toMatchObject({ accepted: false, law, line: line + offset });
}

// Pair 09 of the second reading test, in experiments/readability-test/reading-v2/09.mt.
const readingPair09 = [
    "item Stock = moving structure { counts: List<int>; total: int; };",
    "item reserve(stock: &Stock, amount: int): &int -> stock.*.counts = {",
    "    append(stock.*.counts, amount);",
    "    stock.*.total = stock.*.total + amount;",
    "    val slots = mutableItems(stock.*.counts);",
    "    return &slots[0];",
    "};",
    "item restock(shelf: &Stock, extra: int): unit = {",
    "    for count in mutableItems(shelf.*.counts) {",
    "        count.* = count.* + extra;",
    "    }",
    "    shelf.*.total = shelf.*.total + extra;",
    "};",
    "var depot = Stock { counts = List(4, 2), total = 6 };",
    "var spare = Stock { counts = List(1), total = 1 };",
    "val keeper = &depot;",
    "restock(&keeper.*, 1);",
    "val held = reserve(&keeper.*, 3);",
    "held.* = held.* + 1;",
    "val other = reserve(&spare, 2);",
    "other.* = held.* + other.*;",
    "var tally = other.*;",
    "while ? {",
    "    tally = tally + spare.total;",
    "}",
    "restock(&spare, tally);",
    "keeper.*.total = tally;",
    "if ? {",
    "    held.* = tally;",
    "}",
    "restock(keeper, 0);",
];

// Pair 01 of the second reading test, up to its marked call, in experiments/readability-test/reading-v2/01.mt.
const readingPair01 = [
    "item Point = structure { x: int; y: int; };",
    "item Body = structure { position: Point; velocity: Point; };",
    "item steer(body: &Body, goal: *Point, limit: int): &Point -> body.*.velocity = {",
    "    if ? {",
    "        body.*.velocity.x = goal.*.x + body.*.position.x;",
    "    }",
    "    if ? {",
    "        body.*.velocity.y = limit;",
    "    }",
    "    return &body.*.velocity;",
    "};",
    "var ship = Body { position = Point { x = 0, y = 0 }, velocity = Point { x = 1, y = 1 } };",
    "var beacon = Point { x = 9, y = 9 };",
    "var cap = 3;",
    "val pilot = &ship;",
    "val push = steer(&pilot.*, *beacon, cap);",
];

describe("precise call results", () => {
    it("accepts pair 09 of the reading test when checking a write through the reborrowed reference to a field that the arrow does not name", () => {
        const result = checkProgram(parseProgram(readingPair09.join("\n")));

        expect(result).toEqual({ accepted: true });
    });

    it("accepts a write through the reborrowed reference to another field when checking a call whose arrow names one field", () => {
        const result = checkSource(["var depot = Stock { count = 1, total = 6 };", "val keeper = &depot;", "val held = reserve(&keeper.*, 3);", "keeper.*.total = 5;", "held.* = 4;"]);

        expect(result).toEqual({ accepted: true });
    });

    it("accepts a write through the reborrowed reference to another field when checking pair 01 of the reading test", () => {
        const result = checkProgram(parseProgram([...readingPair01, "pilot.*.position.x = 7;", "val probe = push.*.x;"].join("\n")));

        expect(result).toEqual({ accepted: true });
    });

    it("rejects with L1 when checking pair 01 of the reading test and a write through the reborrowed reference to the field that the arrow names", () => {
        const result = checkProgram(parseProgram([...readingPair01, "pilot.*.velocity.y = 7;", "val probe = push.*.x;"].join("\n")));

        expectRejection(result, "L1 exclusive writer", 17, 0);
    });

    it("accepts the write when checking pair 01 of the reading test and a direct write to another field while the result keeps the reborrowed reference in use", () => {
        const result = checkProgram(parseProgram([...readingPair01, "ship.position = Point { x = 9, y = 9 };", "val probe = push.*.x;"].join("\n")));

        expect(result).toEqual({ accepted: true });
    });

    it("rejects with L1 when checking a write through the reborrowed reference to the field that the arrow names", () => {
        const result = checkSource(["var depot = Stock { count = 1, total = 6 };", "val keeper = &depot;", "val held = reserve(&keeper.*, 3);", "keeper.*.count = 5;", "held.* = 4;"]);

        expectRejection(result, "L1 exclusive writer", 4);
    });

    it("rejects with L1 when checking a read of the whole value through the reborrowed reference while the result is in use", () => {
        const result = checkSource(["var depot = Stock { count = 1, total = 6 };", "val keeper = &depot;", "val held = reserve(&keeper.*, 3);", "val copy = *keeper.*;", "held.* = 4;"]);

        expectRejection(result, "L1 exclusive writer", 4);
    });

    it("accepts the write when checking a direct write to another field while the result keeps the reborrowed reference in use", () => {
        const result = checkSource(["var depot = Stock { count = 1, total = 6 };", "val keeper = &depot;", "val held = reserve(&keeper.*, 3);", "depot.total = 5;", "held.* = 4;"]);

        expect(result).toEqual({ accepted: true });
    });

    it("accepts a direct write to another field when checking a call with a borrow of the value itself", () => {
        const result = checkSource(["var depot = Stock { count = 1, total = 6 };", "val held = reserve(&depot, 3);", "depot.total = 5;", "held.* = 4;"]);

        expect(result).toEqual({ accepted: true });
    });

    it("rejects with L1 when checking a free of the whole value while the result is in use", () => {
        const result = checkExplicitSource(["var depot = Stock { count = 1, total = 6 };", "val held = reserve(&depot, 3);", "free(depot);", "held.* = 4;"]);

        expectRejection(result, "L1 exclusive writer", 3, prelude.length + 1);
    });

    it("rejects with L3 when checking a result that is used after the block of the value it points into ends", () => {
        const result = checkSource(["var spot = 0;", "var held = &spot;", "{", "    var depot = Stock { count = 1, total = 6 };", "    val keeper = &depot;", "    held = reserve(&keeper.*, 3);", "}", "held.* = 4;"]);

        expectRejection(result, "L3 no dangling", 7);
    });

    it("accepts a result that is used after the block of the reborrowed reference ends when checking a call whose arrow names one field", () => {
        const result = checkSource(["var depot = Stock { count = 1, total = 6 };", "var spot = 0;", "var held = &spot;", "{", "    val keeper = &depot;", "    held = reserve(&keeper.*, 3);", "}", "held.* = 4;"]);

        expect(result).toEqual({ accepted: true });
    });

    it("accepts a new target for the reborrowed reference when checking a call whose result is still in use", () => {
        const result = checkSource([
            "var depot = Stock { count = 1, total = 6 };",
            "var spare = Stock { count = 1, total = 6 };",
            "var keeper = &depot;",
            "val held = reserve(&keeper.*, 3);",
            "keeper = &spare;",
            "keeper.*.count = 2;",
            "held.* = 4;",
        ]);

        expect(result).toEqual({ accepted: true });
    });

    it("rejects with L1 when checking a move of the reborrowed reference while the result is in use", () => {
        const result = checkSource(["var depot = Stock { count = 1, total = 6 };", "val keeper = &depot;", "val held = reserve(&keeper.*, 3);", "val moved = keeper;", "moved.*.count = 2;", "held.* = 4;"]);

        expectRejection(result, "L1 exclusive writer", 4);
    });

    it("accepts a later argument that reads another field when checking a call result passed to an outer call", () => {
        const result = checkSource(["var depot = Stock { count = 1, total = 6 };", "val keeper = &depot;", "pair(reserve(&keeper.*, 3), *keeper.*.total);"]);

        expect(result).toEqual({ accepted: true });
    });

    it("rejects with L1 when checking a later argument that reads the field that the inner call result points into", () => {
        const result = checkSource(["var depot = Stock { count = 1, total = 6 };", "val keeper = &depot;", "pair(reserve(&keeper.*, 3), *keeper.*.count);"]);

        expectRejection(result, "L1 exclusive writer", 3);
    });

    it("accepts a write through the reborrowed reference to another field when checking a call that stores a reference through a parameter arrow", () => {
        const result = checkSource(["var depot = Stock { count = 1, total = 6 };", "var spot = 0;", "var shelf = Shelf { slot = &spot };", "val keeper = &depot;", "stash(&shelf, &keeper.*);", "keeper.*.count = 5;", "shelf.slot.* = 2;"]);

        expect(result).toEqual({ accepted: true });
    });

    it("rejects with L1 when checking a write to the field that a stored reference points into while its holder is in use", () => {
        const result = checkSource(["var depot = Stock { count = 1, total = 6 };", "var spot = 0;", "var shelf = Shelf { slot = &spot };", "val keeper = &depot;", "stash(&shelf, &keeper.*);", "keeper.*.total = 5;", "shelf.slot.* = 2;"]);

        expectRejection(result, "L1 exclusive writer", 6);
    });

    it("accepts a write to another field when checking a call that stores a moved write reference through a parameter arrow", () => {
        const result = checkSource([
            "var depot = Stock { count = 1, total = 6 };",
            "var spot = 0;",
            "var shelf = Shelf { slot = &spot };",
            "val keeper = &depot;",
            "val writer = &keeper.*.total;",
            "put(&shelf, writer);",
            "keeper.*.count = 5;",
            "shelf.slot.* = 2;",
        ]);

        expect(result).toEqual({ accepted: true });
    });

    it("rejects with L1 when checking a write to the target of a moved write reference that a call stored through a parameter arrow", () => {
        const result = checkSource([
            "var depot = Stock { count = 1, total = 6 };",
            "var spot = 0;",
            "var shelf = Shelf { slot = &spot };",
            "val keeper = &depot;",
            "val writer = &keeper.*.total;",
            "put(&shelf, writer);",
            "keeper.*.total = 5;",
            "shelf.slot.* = 2;",
        ]);

        expectRejection(result, "L1 exclusive writer", 7);
    });

    it("rejects with L1 when checking a write through a reference whose reborrow a call stored through a parameter arrow", () => {
        const result = checkSource(["var depot = Stock { count = 1, total = 6 };", "var spot = 0;", "var shelf = Shelf { slot = &spot };", "val writer = &depot.total;", "put(&shelf, &writer.*);", "writer.* = 5;", "shelf.slot.* = 2;"]);

        expectRejection(result, "L1 exclusive writer", 6);
    });

    it("rejects with L5 when checking a use of a write reference that a call stored through a parameter arrow", () => {
        const result = checkSource(["var depot = Stock { count = 1, total = 6 };", "var spot = 0;", "var shelf = Shelf { slot = &spot };", "val writer = &depot.total;", "put(&shelf, writer);", "writer.* = 5;", "shelf.slot.* = 2;"]);

        expectRejection(result, "L5 one owner", 6);
    });

    it("accepts a write to another field when checking a generic call whose type argument is a write reference", () => {
        const result = checkSource(["var depot = Stock { count = 1, total = 6 };", "val keeper = &depot;", "val writer = &keeper.*.total;", "val result = pass(^writer);", "keeper.*.count = 5;", "result.* = 2;"]);

        expect(result).toEqual({ accepted: true });
    });

    it("rejects with L1 when checking a write to the target of a generic result whose type argument is a write reference", () => {
        const result = checkSource(["var depot = Stock { count = 1, total = 6 };", "val keeper = &depot;", "val writer = &keeper.*.total;", "val result = pass(^writer);", "keeper.*.total = 5;", "result.* = 2;"]);

        expectRejection(result, "L1 exclusive writer", 5);
    });

    it("accepts a write to another field when checking a generic call that stores a write reference into a list", () => {
        const result = checkSource([
            "var depot = Stock { count = 1, total = 6 };",
            "var spot = 0;",
            "var writers = List(&spot);",
            "val keeper = &depot;",
            "val writer = &keeper.*.total;",
            "keep(&writers, ^writer);",
            "keeper.*.count = 5;",
            "val view = mutableItems(writers);",
            "view[1].* = 2;",
        ]);

        expect(result).toEqual({ accepted: true });
    });

    it("rejects with L1 when checking a write to the target of a write reference that a generic call stored into a list", () => {
        const result = checkSource([
            "var depot = Stock { count = 1, total = 6 };",
            "var spot = 0;",
            "var writers = List(&spot);",
            "val keeper = &depot;",
            "val writer = &keeper.*.total;",
            "keep(&writers, ^writer);",
            "keeper.*.total = 5;",
            "val view = mutableItems(writers);",
            "view[1].* = 2;",
        ]);

        expectRejection(result, "L1 exclusive writer", 7);
    });
});
