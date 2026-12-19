import { describe, expect, it } from "vitest";
import { checkProgram, type CheckResult } from "../src/checker.ts";
import { parseProgram } from "../src/parser.ts";

function checkSource(lines: string[]): CheckResult {
    return checkProgram(parseProgram(lines.join("\n")));
}

function expectRejection(result: CheckResult, rule: string, line: number): void {
    expect(result).toMatchObject({ accepted: false, rule, line });
}

describe("checker", () => {
    it("accepts a write to the owner when checking a program whose read reference has its last use before", () => {
        const result = checkSource(["var cursor = 0;", "val reader = *cursor;", "val x = reader.*;", "cursor = 1;"]);

        expect(result).toEqual({ accepted: true });
    });

    it("rejects with R8 when checking a write to the owner while a read reference is used later", () => {
        const result = checkSource(["var cursor = 0;", "val reader = *cursor;", "cursor = 1;", "val x = reader.*;"]);

        expectRejection(result, "R8", 3);
    });

    it("rejects with R9 when checking a read of the owner while a write reference is used later", () => {
        const result = checkSource(["var cursor = 0;", "val writer = &cursor;", "val x = cursor;", "writer.* = 2;"]);

        expectRejection(result, "R9", 3);
    });

    it("rejects with R10 when checking a reference into a block local that is used after the block", () => {
        const result = checkSource(["var cursor = 0;", "var reader = *cursor;", "{", "    val inner = 1;", "    reader = *inner;", "}", "val x = reader.*;"]);

        expectRejection(result, "R10", 7);
    });

    it("accepts a reborrow when checking a program whose write reference is idle during the reborrow", () => {
        const result = checkSource(["var cursor = 0;", "val writer = &cursor;", "val reborrow = &writer.*;", "reborrow.* = 1;", "writer.* = 2;"]);

        expect(result).toEqual({ accepted: true });
    });

    it("rejects with R9 when checking a use of the write reference while its reborrow is used later", () => {
        const result = checkSource(["var cursor = 0;", "val writer = &cursor;", "val reborrow = &writer.*;", "writer.* = 2;", "reborrow.* = 1;"]);

        expectRejection(result, "R9", 4);
    });

    it("rejects with R8 when checking a write to the owner while a chained reference reaches it", () => {
        const result = checkSource(["var cursor = 0;", "val direct = *cursor;", "val chained = *direct;", "cursor = 1;", "val x = chained.*.*;"]);

        expectRejection(result, "R8", 4);
    });

    it("accepts a write to the first reference when checking a copy that points at the same target", () => {
        const result = checkSource(["var cursor = 0;", "var direct = *cursor;", "val copied = direct;", "var other = 1;", "direct = *other;", "val x = copied.*;"]);

        expect(result).toEqual({ accepted: true });
    });

    it("rejects with R4 when checking a use of a write reference after it was moved", () => {
        const result = checkSource(["var cursor = 0;", "val first = &cursor;", "val second = first;", "first.* = 1;"]);

        expectRejection(result, "R4", 4);
    });

    it("rejects with R2 when checking a write reference to a val", () => {
        const result = checkSource(["val cursor = 0;", "val writer = &cursor;"]);

        expectRejection(result, "R2", 2);
    });

    it("rejects with R8 when checking a write through a reference while a reader of that reference is used later", () => {
        const result = checkSource(["var target = 1;", "var writer = &target;", "val reader = *writer;", "writer.* = 3;", "val x = reader.*.*;"]);

        expectRejection(result, "R8", 4);
    });

    it("accepts a write to the old target when checking a reassigned reference", () => {
        const result = checkSource(["var first = 1;", "var second = 2;", "var reader = *first;", "reader = *second;", "first = 5;", "val x = reader.*;"]);

        expect(result).toEqual({ accepted: true });
    });

    it("rejects with R9 when checking a read of the owner on the right side of a write through its write reference", () => {
        const result = checkSource(["var target = 0;", "val writer = &target;", "writer.* = target;"]);

        expectRejection(result, "R9", 3);
    });

    it("rejects with R8 when checking a move of a write reference while a reader of it is used later", () => {
        const result = checkSource(["var target = 0;", "val writer = &target;", "val reader = *writer;", "val moved = writer;", "val x = reader.*.*;"]);

        expectRejection(result, "R8", 4);
    });

    it("rejects with R2 when checking a write reference taken through a read reference", () => {
        const result = checkSource(["var target = 1;", "var writer = &target;", "var reader = *writer;", "var stolen = &reader.*.*;"]);

        expectRejection(result, "R2", 4);
    });

    it("rejects with R8 when checking a write to a target whose reader is read later through references created afterwards", () => {
        const result = checkSource(["var target = 1;", "var first = *target;", "target = 2;", "var second = *first;", "var x = second.*.*;"]);

        expectRejection(result, "R8", 3);
    });

    it("rejects with R3 when checking a move of a write reference out of a place behind a reference", () => {
        const result = checkSource(["var cursor = 0;", "var writer = &cursor;", "val holder = *writer;", "val stolen = holder.*;"]);

        expectRejection(result, "R3", 4);
    });

    it("rejects with R8 when checking a write to a target that a reference may point at after a branch", () => {
        const result = checkSource(["var first = 1;", "var second = 2;", "var reader = *first;", "if ? {", "    reader = *second;", "}", "first = 3;", "val x = reader.*;"]);

        expectRejection(result, "R8", 7);
    });

    it("accepts a write to the old target when checking a reference that both branches point elsewhere", () => {
        const result = checkSource(["var first = 1;", "var second = 2;", "var reader = *first;", "if ? {", "    reader = *second;", "} else {", "    reader = *second;", "}", "first = 3;", "val x = reader.*;"]);

        expect(result).toEqual({ accepted: true });
    });

    it("rejects with R8 when checking a write in a loop whose next iteration reads through the reference", () => {
        const result = checkSource(["var target = 1;", "val reader = *target;", "while ? {", "    val x = reader.*;", "    target = 2;", "}"]);

        expectRejection(result, "R8", 5);
    });

    it("rejects with R10 when checking a reference into a loop local that is used after the loop", () => {
        const result = checkSource(["var target = 1;", "var reader = *target;", "while ? {", "    val inner = 2;", "    reader = *inner;", "}", "val x = reader.*;"]);

        expectRejection(result, "R10", 7);
    });

    it("rejects with R10 when checking a reference into a loop local that the next iteration uses", () => {
        const result = checkSource(["var target = 1;", "var reader = *target;", "while ? {", "    val x = reader.*;", "    val inner = 2;", "    reader = *inner;", "}"]);

        expectRejection(result, "R10", 4);
    });

    it("rejects with R4 when checking a use of a write reference that one branch moved", () => {
        const result = checkSource(["var target = 0;", "val writer = &target;", "if ? {", "    val moved = writer;", "}", "writer.* = 1;"]);

        expectRejection(result, "R4", 6);
    });

    it("rejects with R4 when checking a move of a write reference inside a loop", () => {
        const result = checkSource(["var target = 0;", "val writer = &target;", "while ? {", "    val moved = writer;", "}"]);

        expectRejection(result, "R4", 4);
    });

    it("rejects with R9 when checking a structure literal that reads a place after borrowing it for an earlier field", () => {
        const result = checkSource(["item Lever = moving structure { handle: &int; spare: int; };", "var target = 1;", "var lever = Lever { handle = &target, spare = target };"]);

        expectRejection(result, "R9", 3);
    });

    it("rejects with R9 when checking an assignment of a structure whose new value points into the old one", () => {
        const result = checkSource(["item Lever = moving structure { handle: &int; spare: int; };", "var target = 0;", "var lever = Lever { handle = &target, spare = 1 };", "lever = Lever { handle = &lever.spare, spare = 2 };"]);

        expectRejection(result, "R9", 4);
    });
});
