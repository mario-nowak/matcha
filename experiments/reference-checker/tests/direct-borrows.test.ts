import { describe, expect, it } from "vitest";
import { checkProgram, type Law, type Verdict } from "../src/checker.ts";
import { parseProgram } from "../src/parser.ts";

// Slice 18 (R57): a borrow in the code takes only `keep` loans on the holders on its way, like a call result (R52).
// The tests in "the holder stays safe" and "reborrows" cover the soundness argument in RULES.md ("Why R57 is sound").

const prelude = [
    "item Stock = structure { count: int; total: int; };",
    "item countOf(stock: &Stock): &int -> stock.*.count = { return &stock.*.count; };",
    "item poke(other: &Stock): unit = { other.*.count = 9; };",
    "item pokeThrough(outer: &&Stock): unit = { outer.*.*.count = 9; };",
    "item pass(given: &int): &int -> given.* = { return &given.*; };",
    "item Bag = moving structure { values: List<int>; count: int; };",
    "item Shape[place] = union { Circle: int, Spot: *int -> place };",
    "item Figure[place] = structure { shape: Shape[place]; count: int; };",
];

function checkSource(lines: string[]): Verdict {
    return checkProgram(parseProgram([...prelude, ...lines].join("\n")));
}

function expectRejection(result: Verdict, law: Law, line: number): void {
    expect(result).toMatchObject({ accepted: false, law, line: line + prelude.length });
}

const depotLines = ["var depot = Stock { count = 1, total = 2 };", "val keeper = &depot;"];

describe("direct borrows keep their path (R57)", () => {
    describe("a borrow through a holder", () => {
        it("accepts a write through the holder to another field when checking a direct borrow of one field", () => {
            const result = checkSource([...depotLines, "val held = &keeper.*.count;", "keeper.*.total = 5;", "held.* = 3;"]);

            expect(result).toEqual({ accepted: true });
        });

        it("accepts a write through the holder to another field when checking the same borrow through a helper function", () => {
            const result = checkSource([...depotLines, "val held = countOf(&keeper.*);", "keeper.*.total = 5;", "held.* = 3;"]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects with L1 when checking a write through the holder to the borrowed field while the borrow is in use", () => {
            const result = checkSource([...depotLines, "val held = &keeper.*.count;", "keeper.*.count = 5;", "held.* = 3;"]);

            expectRejection(result, "L1 exclusive writer", 4);
        });

        it("rejects with L1 when checking a read of the whole value through the holder while the borrow is in use", () => {
            const result = checkSource([...depotLines, "val held = &keeper.*.count;", "val copy = keeper.*;", "held.* = 3;"]);

            expectRejection(result, "L1 exclusive writer", 4);
        });

        it("accepts the write when checking a direct write to another field while the borrow keeps the holder in use", () => {
            const result = checkSource([...depotLines, "val held = &keeper.*.count;", "depot.total = 5;", "held.* = 3;"]);

            expect(result).toEqual({ accepted: true });
        });

        it("accepts a write through the holder to another field when checking a read borrow through a write reference", () => {
            const result = checkSource([...depotLines, "val seen = *keeper.*.count;", "keeper.*.total = 5;", "val v = seen.*;"]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects with L2 when checking a write through the holder to the field of a read borrow that is still in use", () => {
            const result = checkSource([...depotLines, "val seen = *keeper.*.count;", "keeper.*.count = 5;", "val v = seen.*;"]);

            expectRejection(result, "L2 stable reader", 4);
        });
    });

    describe("the holder stays safe", () => {
        it("accepts a write to the new target when checking a holder that gets a new value while the borrow is in use", () => {
            const result = checkSource([
                "var depot = Stock { count = 1, total = 2 };",
                "var spare = Stock { count = 1, total = 2 };",
                "var keeper = &depot;",
                "val held = &keeper.*.count;",
                "keeper = &spare;",
                "keeper.*.count = 7;",
                "held.* = 3;",
            ]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects with L1 when checking a holder that is moved into another name while the borrow is in use", () => {
            const result = checkSource([...depotLines, "val held = &keeper.*.count;", "val moved = keeper;", "moved.*.total = 7;", "held.* = 3;"]);

            expectRejection(result, "L1 exclusive writer", 4);
        });

        it("rejects with L1 when checking a holder that is moved into a call while the borrow is in use", () => {
            const result = checkSource([...depotLines, "val held = &keeper.*.count;", "poke(keeper);", "held.* = 3;"]);

            expectRejection(result, "L1 exclusive writer", 4);
        });

        it("rejects with L1 when checking a borrow of the holder itself that is passed to a call while the borrow is in use", () => {
            const result = checkSource(["var depot = Stock { count = 1, total = 2 };", "var keeper = &depot;", "val held = &keeper.*.count;", "pokeThrough(&keeper);", "held.* = 3;"]);

            expectRejection(result, "L1 exclusive writer", 4);
        });

        it("rejects with L1 when checking a holder that replace() takes out while the borrow is in use", () => {
            const result = checkSource([
                "var depot = Stock { count = 1, total = 2 };",
                "var spare = Stock { count = 1, total = 2 };",
                "var keeper = &depot;",
                "val held = &keeper.*.count;",
                "val old = replace(&keeper, &spare);",
                "poke(old);",
                "held.* = 3;",
            ]);

            expectRejection(result, "L1 exclusive writer", 5);
        });

        it("rejects with L1 when checking a holder that is moved into a call while a call result reached through it is in use", () => {
            const result = checkSource([...depotLines, "val held = countOf(&keeper.*);", "poke(keeper);", "held.* = 3;"]);

            expectRejection(result, "L1 exclusive writer", 4);
        });

        it("rejects with L1 when checking a borrow of the holder itself that is passed to a call while a call result reached through it is in use", () => {
            const result = checkSource(["var depot = Stock { count = 1, total = 2 };", "var keeper = &depot;", "val held = countOf(&keeper.*);", "pokeThrough(&keeper);", "held.* = 3;"]);

            expectRejection(result, "L1 exclusive writer", 4);
        });

        it("rejects with L1 when checking a holder that replace() takes out while a call result reached through it is in use", () => {
            const result = checkSource([
                "var depot = Stock { count = 1, total = 2 };",
                "var spare = Stock { count = 1, total = 2 };",
                "var keeper = &depot;",
                "val held = countOf(&keeper.*);",
                "val old = replace(&keeper, &spare);",
                "poke(old);",
                "held.* = 3;",
            ]);

            expectRejection(result, "L1 exclusive writer", 5);
        });

        it("rejects with L1 when checking a closure that captures through the holder to the borrowed field while the borrow is in use", () => {
            const result = checkSource(["var depot = Stock { count = 1, total = 2 };", "var keeper = &depot;", "val held = &keeper.*.count;", "var bump = () => { poke(&keeper.*); };", "bump();", "held.* = 3;"]);

            expectRejection(result, "L1 exclusive writer", 4);
        });

        it("rejects with L3 when checking a borrow that is used after the block of its target ends", () => {
            const result = checkSource(["var spot = 0;", "var held = &spot;", "{", "    var depot = Stock { count = 1, total = 2 };", "    val keeper = &depot;", "    held = &keeper.*.count;", "}", "held.* = 3;"]);

            expectRejection(result, "L3 no dangling", 7);
        });

        it("accepts a borrow that is used after the block of the holder ends when checking a target outside the block", () => {
            const result = checkSource(["var depot = Stock { count = 1, total = 2 };", "var spot = 0;", "var held = &spot;", "{", "    val keeper = &depot;", "    held = &keeper.*.count;", "}", "held.* = 3;"]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects with L1 when checking a reborrow through the holder that is passed to a call while the borrow is in use", () => {
            const result = checkSource([...depotLines, "val held = &keeper.*.count;", "poke(&keeper.*);", "held.* = 3;"]);

            expectRejection(result, "L1 exclusive writer", 4);
        });

        it("accepts a new value for a read reference when checking a read borrow through it that is still in use", () => {
            const result = checkSource(["var x = 1;", "var y = 2;", "var reader = *x;", "val inner = *reader.*;", "reader = *y;", "val v = inner.*;"]);

            expect(result).toEqual({ accepted: true });
        });

        it("accepts a write through the holder to the borrowed field when checking a borrow that was moved into a call before", () => {
            const result = checkSource([...depotLines, "val held = &keeper.*.count;", "val moved = pass(held);", "keeper.*.count = 4;"]);

            expect(result).toEqual({ accepted: true });
        });
    });

    describe("reborrows", () => {
        it("accepts a use of the reference when checking a reborrow that is no longer in use", () => {
            const result = checkSource(["var x = 1;", "val writer = &x;", "val again = &writer.*;", "again.* = 2;", "writer.* = 3;"]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects with L1 when checking a write through the reference while its reborrow is in use", () => {
            const result = checkSource(["var x = 1;", "val writer = &x;", "val again = &writer.*;", "writer.* = 3;", "again.* = 2;"]);

            expectRejection(result, "L1 exclusive writer", 4);
        });

        it("rejects with L1 when checking a read borrow of the reference itself while its reborrow is in use", () => {
            const result = checkSource(["var x = 1;", "var writer = &x;", "val again = &writer.*;", "val peek = *writer;", "again.* = 2;", "val v = peek.*.*;"]);

            expectRejection(result, "L1 exclusive writer", 4);
        });

        it("rejects with L1 when checking a holder that gets a reborrow of its own borrow while both are in use", () => {
            const result = checkSource(["var x = 1;", "var keeper = &x;", "val held = &keeper.*;", "keeper = &held.*;", "held.* = 3;", "keeper.* = 2;"]);

            expectRejection(result, "L1 exclusive writer", 5);
        });

        it("rejects with L1 when checking a holder that gets a call result from its own borrow while both are in use", () => {
            const result = checkSource(["var x = 1;", "var keeper = &x;", "val held = pass(&keeper.*);", "keeper = pass(&held.*);", "held.* = 3;", "keeper.* = 2;"]);

            expectRejection(result, "L1 exclusive writer", 5);
        });

        it("rejects with L1 when checking two names that are reborrowed from each other on different paths", () => {
            const result = checkSource(["var x = 1;", "var y = 1;", "var keeper = &x;", "var held = &y;", "if ? {", "    held = &keeper.*;", "} else {", "    keeper = &held.*;", "}", "held.* = 3;", "keeper.* = 2;"]);

            expectRejection(result, "L1 exclusive writer", 10);
        });
    });

    describe("items, match and for", () => {
        it("accepts a write through the holder to another field when checking a slice of a list field behind a write reference", () => {
            const result = checkSource(["var bag = Bag { values = List(1, 2), count = 0 };", "val keeper = &bag;", "val reader = items(keeper.*.values);", "keeper.*.count = 1;", "val v = reader[0];"]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects with L2 when checking an append through the holder while a slice of the list is in use", () => {
            const result = checkSource(["var bag = Bag { values = List(1, 2), count = 0 };", "val keeper = &bag;", "val reader = items(keeper.*.values);", "append(keeper.*.values, 3);", "val v = reader[0];"]);

            expectRejection(result, "L2 stable reader", 4);
        });

        it("accepts a write through the holder to another field when checking a match binding behind a write reference", () => {
            const result = checkSource([
                "var figure = Figure { shape = Shape.Circle(5), count = 0 };",
                "val keeper = &figure;",
                "match keeper.*.shape {",
                "    Circle(radius) => {",
                "        keeper.*.count = 1;",
                "        val seen = radius.*;",
                "    }",
                "    Spot(spot) => {",
                "        val seen2 = spot.*.*;",
                "    }",
                "}",
            ]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects with L2 when checking a write through the holder to the matched union while a binding is in use", () => {
            const result = checkSource([
                "var figure = Figure { shape = Shape.Circle(5), count = 0 };",
                "val keeper = &figure;",
                "match keeper.*.shape {",
                "    Circle(radius) => {",
                "        keeper.*.shape = Shape.Circle(1);",
                "        val seen = radius.*;",
                "    }",
                "    Spot(spot) => {",
                "        val seen2 = spot.*.*;",
                "    }",
                "}",
            ]);

            expectRejection(result, "L2 stable reader", 5);
        });

        it("accepts a use after the loop when checking a for binding that is kept in a name", () => {
            const result = checkSource(["var numbers = List(1, 2);", "var zero = 0;", "var kept = *zero;", "for number in items(numbers) {", "    kept = number;", "}", "val v = kept.*;"]);

            expect(result).toEqual({ accepted: true });
        });

        it("accepts a write after the loop when checking a for binding of a write slice that is kept in a name", () => {
            const result = checkSource(["var numbers = List(1, 2);", "var zero = 0;", "var kept = &zero;", "for number in mutableItems(numbers) {", "    kept = number;", "}", "kept.* = 5;"]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects with L2 when checking an append after the loop while a kept for binding is in use", () => {
            const result = checkSource(["var numbers = List(1, 2);", "var zero = 0;", "var kept = *zero;", "for number in items(numbers) {", "    kept = number;", "}", "append(numbers, 3);", "val v = kept.*;"]);

            expectRejection(result, "L2 stable reader", 7);
        });
    });
});
