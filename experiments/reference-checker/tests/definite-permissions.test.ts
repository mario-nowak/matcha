import { describe, expect, it } from "vitest";
import { checkProgram, type Verdict } from "../src/checker.ts";
import { interpret } from "../src/interpreter.ts";
import { parseProgram } from "../src/parser.ts";

// R58: a reference may go around the loans of a holder only if that is safe on every path.
// R59: a place that stands for many values cannot hold two related write references.

function checkSource(lines: string[]): Verdict {
    return checkProgram(parseProgram(lines.join("\n")));
}

function findViolations(lines: string[], choices: boolean[]): string[] {
    return interpret(parseProgram(lines.join("\n")), choices).violations.map((violation) => violation.kind);
}

const writers = ["var x = 1;", "var y = 2;", "var z = 3;", "var r = &x;", "var w = &y;", "var m = &z;"];

describe("definite permissions at a merge (R58)", () => {
    const crossed = [...writers, "if ? {", "    m = &r.*;", "    w = &m.*;", "    m = &z;", "} else {", "    w = &x;", "    r = &w.*;", "}"];

    it("rejects with L1 when checking a write around a reference and the link between them was replaced in one branch", () => {
        const lines = [...crossed, "r.* = 2;", "w.* = 3;"];

        const result = checkSource(lines);

        expect(result).toMatchObject({ accepted: false, law: "L1 exclusive writer", line: 15 });
        expect(findViolations(lines, [true])).toEqual(["unique-alias"]);
    });

    it("accepts the program when checking the same branches and only one of the references is used after them", () => {
        const result = checkSource([...crossed, "r.* = 2;"]);

        expect(result).toEqual({ accepted: true });
    });

    it("rejects with L1 when checking a reference that is rebuilt from its own child in one branch", () => {
        const lines = [...writers, "if ? {", "    r = &w.*;", "    m = &r.*;", "    r = &m.*;", "} else {", "    w = &r.*;", "}", "w.* = 2;", "r.* = 3;"];

        const result = checkSource(lines);

        expect(result).toMatchObject({ accepted: false, law: "L1 exclusive writer", line: 14 });
        expect(findViolations(lines, [true])).toEqual(["unique-alias"]);
    });

    it("rejects with L1 when checking an overwrite of a tree and a reference into the tree is still in use", () => {
        const lines = [
            "item Tree = moving union { Leaf: int, Branch: Box<Fork> };",
            "item Fork = moving structure { left: Tree; right: Tree; };",
            "var a = Tree.Branch(Box(Fork { left = Tree.Leaf(1), right = Tree.Leaf(2) }));",
            "var b = Tree.Leaf(3);",
            "var c = Tree.Leaf(6);",
            "var r = &a;",
            "var w = &b;",
            "var m = &c;",
            "if ? {",
            "    m = &r.*;",
            "    match &m.* {",
            "        Leaf(n) => { }",
            "        Branch(fork) => { w = &fork.*.*.left; }",
            "    }",
            "    m = &c;",
            "} else {",
            "    w = &a;",
            "    r = &w.*;",
            "}",
            "r.* = Tree.Leaf(4);",
            "w.* = Tree.Leaf(5);",
        ];

        const result = checkSource(lines);

        expect(result).toMatchObject({ accepted: false, law: "L1 exclusive writer", line: 20 });
        expect(findViolations(lines, [true])).toEqual(["use-after-free"]);
    });

    it("accepts the program when checking a reference that comes from a different holder in each branch", () => {
        const lines = [...writers, "if ? {", "    m = &r.*;", "} else {", "    m = &w.*;", "}", "m.* = 1;", "r.* = 2;", "w.* = 3;"];

        const result = checkSource(lines);

        expect(result).toEqual({ accepted: true });
        expect([...findViolations(lines, [true]), ...findViolations(lines, [false])]).toEqual([]);
    });

    it("accepts the program when checking a link that was replaced and there is no merge", () => {
        const result = checkSource([...writers, "m = &r.*;", "w = &m.*;", "m = &z;", "w.* = 2;", "r.* = 3;"]);

        expect(result).toEqual({ accepted: true });
    });
});

describe("related write references in one summary (R59)", () => {
    const list = ["var x = 1;", "var y = 2;", "var z = 3;", "var l = List(&x, &y);", "val s = mutableItems(l);"];

    it("rejects with L1 when checking a list element that is reached through another element", () => {
        const lines = [...list, "s[1] = &s[0].*;", "s[0].* = 2;", "s[1].* = 3;"];

        const result = checkSource(lines);

        expect(result).toMatchObject({ accepted: false, law: "L1 exclusive writer", line: 7 });
        expect(findViolations(lines, [])).toEqual(["unique-alias"]);
    });

    it("rejects with L1 when checking the same store through a name", () => {
        const lines = [...list, "val c = &s[0].*;", "s[1] = c;", "s[0].* = 2;", "s[1].* = 3;"];

        const result = checkSource(lines);

        expect(result).toMatchObject({ accepted: false, law: "L1 exclusive writer", line: 8 });
        expect(findViolations(lines, [])).toEqual(["unique-alias"]);
    });

    it("accepts the program when checking a list element with a reference to another place", () => {
        const result = checkSource([...list, "s[1] = &z;", "s[0].* = 2;", "s[1].* = 3;"]);

        expect(result).toEqual({ accepted: true });
    });

    // Strict: the element replaces its own source, so no two related references are left. The checker cannot see that.
    it("rejects with L1 when checking an element that gets a reborrow of itself", () => {
        const lines = [...list, "s[0] = &s[0].*;", "s[0].* = 2;"];

        const result = checkSource(lines);

        expect(result).toMatchObject({ accepted: false, law: "L1 exclusive writer", line: 7 });
        expect(findViolations(lines, [])).toEqual([]);
    });
});
