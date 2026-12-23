import { describe, expect, it } from "vitest";
import { checkProgram, type Law, type Verdict } from "../src/checker.ts";
import { parseProgram } from "../src/parser.ts";

const structures = ["item Point = structure { x: int; y: int; };", "item Shape[place] = union { Circle: int, Spot: *Point -> place };", "item Owned = moving union { Empty: int, Boxed: Box<int> };"];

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

describe("unions", () => {
    describe("match", () => {
        it("accepts the payload when checking a match that reads each case", () => {
            const result = checkAutomatic(["val point = Point { x = 1, y = 2 };", "val shape = Shape.Spot(*point);", "match shape {", "    Circle(radius) => {", "        val r = radius.*;", "    }", "    Spot(spot) => {", "        val x = spot.*.*.x;", "    }", "}"]);

            expect(result).toEqual({ accepted: true });
        });

        it("accepts the write when checking a match with & that writes the payload", () => {
            const result = checkAutomatic(["var shape = Shape.Circle(1);", "match &shape {", "    Circle(radius) => {", "        radius.* = 2;", "    }", "    Spot(spot) => {", "    }", "}", "val copy = shape;"]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects with L4 when checking a match with & on a val", () => {
            const result = checkAutomatic(["val shape = Shape.Circle(1);", "match &shape {", "    Circle(radius) => {", "        radius.* = 2;", "    }", "    Spot(spot) => {", "    }", "}"]);

            expectRejection(result, "L4 write permission", 6);
        });

        it("rejects with L2 when checking an assignment to the union while a binding is in use", () => {
            const result = checkAutomatic(["var shape = Shape.Circle(1);", "match shape {", "    Circle(radius) => {", "        shape = Shape.Circle(2);", "        val r = radius.*;", "    }", "    Spot(spot) => {", "    }", "}"]);

            expectRejection(result, "L2 stable reader", 4);
        });

        it("rejects with L1 when checking an assignment to the union while a binding of a match with & is in use", () => {
            const result = checkAutomatic(["var shape = Shape.Circle(1);", "match &shape {", "    Circle(radius) => {", "        shape = Shape.Circle(2);", "        radius.* = 3;", "    }", "    Spot(spot) => {", "    }", "}"]);

            expectRejection(result, "L1 exclusive writer", 4);
        });

        it("accepts the assignment when checking an assignment to the union after the last use of the binding", () => {
            const result = checkAutomatic(["var shape = Shape.Circle(1);", "match shape {", "    Circle(radius) => {", "        val r = radius.*;", "        shape = Shape.Circle(r + 1);", "    }", "    Spot(spot) => {", "    }", "}"]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects with L1 when checking an assignment to the union while a reference that left the arm is in use", () => {
            const result = checkAutomatic([
                "var shape = Shape.Circle(1);",
                "var other = 0;",
                "var kept = &other;",
                "match &shape {",
                "    Circle(radius) => {",
                "        kept = radius;",
                "    }",
                "    Spot(spot) => {",
                "    }",
                "}",
                "shape = Shape.Circle(2);",
                "kept.* = 3;",
            ]);

            expectRejection(result, "L1 exclusive writer", 11);
        });

        it("rejects with L2 when checking a write to the point that a payload reference points at", () => {
            const result = checkAutomatic(["var point = Point { x = 1, y = 2 };", "val shape = Shape.Spot(*point);", "point.x = 3;", "match shape {", "    Circle(radius) => {", "    }", "    Spot(spot) => {", "        val x = spot.*.*.x;", "    }", "}"]);

            expectRejection(result, "L2 stable reader", 3);
        });

        it("rejects with L2 when checking a call result that points into the payload while the union is reassigned", () => {
            const result = checkAutomatic([
                "item pick(shape: *Shape, fallback: *int): *int -> shape.*, fallback.* = {",
                "    match shape.* {",
                "        Circle(radius) => {",
                "            return radius;",
                "        }",
                "        Spot(spot) => {",
                "        }",
                "    }",
                "    return fallback;",
                "};",
                "var current = Shape.Circle(1);",
                "val other = 0;",
                "val chosen = pick(*current, *other);",
                "current = Shape.Circle(2);",
                "val r = chosen.*;",
            ]);

            expectRejection(result, "L2 stable reader", 14);
        });

        it("rejects with L6 when checking a return of a binding from a union the arrows do not name", () => {
            const result = checkAutomatic([
                "item pick(shape: *Shape, fallback: *int): *int -> fallback.* = {",
                "    match shape.* {",
                "        Circle(radius) => {",
                "            return radius;",
                "        }",
                "        Spot(spot) => {",
                "        }",
                "    }",
                "    return fallback;",
                "};",
            ]);

            expectRejection(result, "L6 honest signature", 4);
        });
    });

    describe("owners", () => {
        it("rejects with L7 when checking a union with a box payload that is never freed", () => {
            const result = checkExplicit(["val owned = Owned.Boxed(Box(1));"]);

            expectRejection(result, "L7 nothing forgotten", 1);
        });

        it("accepts the union when checking a free of a union with a box payload", () => {
            const result = checkExplicit(["val owned = Owned.Boxed(Box(1));", "match owned {", "    Empty(n) => {", "    }", "    Boxed(b) => {", "        val v = b.*.*;", "    }", "}", "free(owned);"]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects with L7 when checking an assignment over a union that may own a box", () => {
            const result = checkExplicit(["var owned = Owned.Boxed(Box(1));", "owned = Owned.Empty(0);", "free(owned);"]);

            expectRejection(result, "L7 nothing forgotten", 2);
        });

        it("accepts the assignment when checking an assignment over a union with a box payload in automatic mode", () => {
            const result = checkAutomatic(["var owned = Owned.Boxed(Box(1));", "owned = Owned.Empty(0);"]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects with L2 when checking a free of the union while a binding is in use", () => {
            const result = checkExplicit(["val owned = Owned.Boxed(Box(1));", "match owned {", "    Empty(n) => {", "        free(owned);", "        val v = n.*;", "    }", "    Boxed(b) => {", "        free(owned);", "    }", "}"]);

            expectRejection(result, "L2 stable reader", 4);
        });

        it("rejects with L5 when checking a use of a moving union after it was moved", () => {
            const result = checkAutomatic(["val owned = Owned.Empty(1);", "val moved = owned;", "val again = owned;"]);

            expectRejection(result, "L5 one owner", 3);
        });
    });

    describe("type rules", () => {
        it("rejects with R50 when checking a match without an arm for one case", () => {
            const result = checkAutomatic(["val shape = Shape.Circle(1);", "match shape {", "    Circle(radius) => {", "    }", "}"]);

            expectTypeRejection(result, "R50");
        });

        it("rejects with R50 when checking a match with two arms for one case", () => {
            const result = checkAutomatic(["val shape = Shape.Circle(1);", "match shape {", "    Circle(first) => {", "    }", "    Circle(second) => {", "    }", "    Spot(spot) => {", "    }", "}"]);

            expectTypeRejection(result, "R50");
        });

        it("rejects with R50 when checking a match with an arm for an unknown case", () => {
            const result = checkAutomatic(["val shape = Shape.Circle(1);", "match shape {", "    Circle(radius) => {", "    }", "    Spot(spot) => {", "    }", "    Square(side) => {", "    }", "}"]);

            expectTypeRejection(result, "R50");
        });

        it("rejects the type when checking a use of a binding after its arm", () => {
            const result = checkAutomatic(["val shape = Shape.Circle(1);", "match shape {", "    Circle(radius) => {", "    }", "    Spot(spot) => {", "    }", "}", "val r = radius.*;"]);

            expect(result).toMatchObject({ accepted: false, law: "types", line: 8, message: expect.stringContaining("unknown name 'radius'") });
        });

        it("rejects with R49 when checking a direct access to the payload of a case", () => {
            const result = checkAutomatic(["var shape = Shape.Circle(1);", "shape.Circle = 2;"]);

            expectTypeRejection(result, "R49");
        });

        it("rejects with R49 when checking a borrow of the payload of a case", () => {
            const result = checkAutomatic(["var shape = Shape.Circle(1);", "val radius = *shape.Circle;"]);

            expectTypeRejection(result, "R49");
        });

        it("rejects with R49 when checking a variant whose payload has the wrong type", () => {
            const result = checkAutomatic(["val shape = Shape.Circle(Point { x = 1, y = 2 });"]);

            expectTypeRejection(result, "R49");
        });

        it("rejects with R49 when checking a structure literal of a union", () => {
            const result = checkAutomatic(["val shape = Shape { Circle = 1 };"]);

            expectTypeRejection(result, "R49");
        });

        it("rejects with R49 when checking a union with a moving case that is not a moving union", () => {
            const result = checkAutomatic(["item Loose = union { Boxed: Box<int>, Empty: int };"]);

            expectTypeRejection(result, "R49");
        });

        it("rejects with R40 when checking a union with a File case", () => {
            const result = checkAutomatic(["item Handle = moving union { Open: File, Closed: int };"]);

            expectTypeRejection(result, "R40");
        });

        it("rejects the type when checking a match on a value that is not a union", () => {
            const result = checkAutomatic(["val point = Point { x = 1, y = 2 };", "match point {", "    x(value) => {", "    }", "}"]);

            expect(result).toMatchObject({ accepted: false, law: "types", message: expect.stringContaining("match needs a union") });
        });
    });

    it("accepts the program when checking an arm that reads through the binding of a case that is never active", () => {
        const result = checkAutomatic(["var s = Shape.Circle(1);", "match s {", "    Circle(c) => {", "    }", "    Spot(p) => {", "        val q = p.*.*;", "    }", "}"]);

        expect(result).toEqual({ accepted: true });
    });

    it("accepts the program when checking an arm that copies the binding of a case that is never active and reads through the copy", () => {
        const result = checkAutomatic(["var s = Shape.Circle(0);", "match s {", "    Circle(c) => {", "    }", "    Spot(p) => {", "        val copy = p.*;", "        val x = copy.*.x;", "    }", "}"]);

        expect(result).toEqual({ accepted: true });
    });
});
