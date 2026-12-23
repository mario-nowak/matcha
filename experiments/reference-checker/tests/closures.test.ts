import { describe, expect, it } from "vitest";
import { checkProgram, type Law, type Verdict } from "../src/checker.ts";
import { parseProgram } from "../src/parser.ts";

function checkSource(lines: string[]): Verdict {
    return checkProgram(parseProgram(lines.join("\n")));
}

function expectRejection(result: Verdict, law: Law, line: number): void {
    expect(result).toMatchObject({ accepted: false, law, line });
}

describe("closures", () => {
    it("accepts a later use of the captured name when checking a closure whose last call comes before it", () => {
        const result = checkSource(["var total = 0;", "var addToTotal = (amount: int) => { total = total + amount; };", "addToTotal(5);", "addToTotal(1);", "total = 0;"]);

        expect(result).toEqual({ accepted: true });
    });

    it("rejects with L1 when checking a write to a name that a writing closure captures and calls later", () => {
        const result = checkSource(["var total = 0;", "var addToTotal = (amount: int) => { total = total + amount; };", "addToTotal(5);", "total = 0;", "addToTotal(1);"]);

        expectRejection(result, "L1 exclusive writer", 4);
    });

    it("rejects with L2 when checking a write to a name that a reading closure captures and calls later", () => {
        const result = checkSource(["var limit = 3;", "val isSmall = (value: int) => value + limit;", "limit = 4;", "val x = isSmall(1);"]);

        expectRejection(result, "L2 stable reader", 3);
    });

    it("rejects with L4 when checking a call of a writing closure that is a val", () => {
        const result = checkSource(["var total = 0;", "val addToTotal = (amount: int) => { total = total + amount; };", "addToTotal(5);"]);

        expectRejection(result, "L4 write permission", 3);
    });

    it("accepts a call through the parameter when checking a writing closure passed with &", () => {
        const result = checkSource(["item runTwice(action: &(int) => unit): unit = {", "    action(1);", "    action(2);", "};", "var total = 0;", "var addToTotal = (amount: int) => { total = total + amount; };", "runTwice(&addToTotal);", "total = 0;"]);

        expect(result).toEqual({ accepted: true });
    });

    it("rejects with the type rule R32 when checking a writing closure passed with *", () => {
        const result = checkSource(["item runTwice(action: *(int) => unit): unit = {", "    action(1);", "};", "var total = 0;", "var addToTotal = (amount: int) => { total = total + amount; };", "runTwice(*addToTotal);"]);

        expect(result).toMatchObject({ accepted: false, law: "types" });
    });

    it("rejects with L3 when checking a closure that captures a block local and is called after the block", () => {
        const result = checkSource(["var start = 0;", "var reader = () => start;", "{", "    val inner = 1;", "    reader = () => inner;", "}", "val x = reader();"]);

        expectRejection(result, "L3 no dangling", 6);
    });

    it("rejects with L5 when checking a use of a value that a closure moved in", () => {
        const result = checkSource(["val boxed = Box(1);", "val readBox = [^boxed] () => boxed.*;", "val x = boxed.*;"]);

        expectRejection(result, "L5 one owner", 3);
    });

    it("rejects with L2 when checking a write to a captured name while a call result points into it", () => {
        const result = checkSource(["var total = 0;", "val getTotal = () => *total;", "val reader = getTotal();", "total = 1;", "val x = reader.*;"]);

        expectRejection(result, "L2 stable reader", 4);
    });

    it("rejects with L6 when checking a closure that stores a new reference into a captured name", () => {
        const result = checkSource(["var first = 1;", "var second = 2;", "var reader = *first;", "var retarget = () => { reader = *second; };", "retarget();"]);

        expectRejection(result, "L6 honest signature", 4);
    });

    it("rejects with L3 when checking a closure that returns a reference to its own local", () => {
        const result = checkSource(["val leak = () => { val local = 1; return *local; };", "val x = leak();"]);

        expectRejection(result, "L3 no dangling", 1);
    });

    it("rejects with L5 when checking a closure body that moves a captured value out", () => {
        const result = checkSource(["var boxed = Box(1);", "var take = (n: int) => { var stolen = boxed; };", "take(1);"]);

        expectRejection(result, "L5 one owner", 2);
    });

    it("rejects with L5 when checking a call of an owning closure after it was moved", () => {
        const result = checkSource(["var values = List(0);", "var keepValues = [^values] (n: int) => { };", "var moved = keepValues;", "keepValues(0);"]);

        expectRejection(result, "L5 one owner", 4);
    });

    it("rejects with L5 when checking a function that copies a closure out of a write reference parameter", () => {
        const result = checkSource(["item keepCopy(action: &(int) => unit): unit = {", "    var copy = action.*;", "};"]);

        expect(result).toMatchObject({ accepted: false, law: "L5 one owner" });
    });

    it("rejects with the type rule when checking an assignment of an owning closure to a name of a closure type that owns nothing", () => {
        const result = checkSource(["var plain = () => 1;", "var boxed = Box(0);", "var owning = [^boxed] () => 1;", "plain = owning;"]);

        expect(result).toMatchObject({ accepted: false, law: "types", line: 4 });
    });
});
