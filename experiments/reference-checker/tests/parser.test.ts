import { describe, expect, it } from "vitest";
import { parseProgram } from "../src/parser.ts";
import { formatProgram } from "../src/printer.ts";

describe("parser", () => {
    it("returns the same text when printing a parsed program", () => {
        const source = ["var cursor = 1;", "val reader = *cursor;", "val writer = &cursor;", "writer.* = reader.* + 2;", "{", "    val inner = 3;", "}"].join("\n");

        const printed = formatProgram(parseProgram(source));

        expect(printed).toBe(source);
    });

    it("returns the same text when printing a parsed program with branches and loops", () => {
        const source = ["var cursor = 1;", "if ? {", "    cursor = 2;", "} else {", "    val x = 3;", "}", "while ? {", "    if ? {", "        cursor = 4;", "    }", "}"].join("\n");

        const printed = formatProgram(parseProgram(source));

        expect(printed).toBe(source);
    });

    it("records the line of each statement when parsing a program with comments", () => {
        const source = ["// a comment", "var cursor = 1;", "", "cursor = 2; // trailing"].join("\n");

        const program = parseProgram(source);

        expect(program.body.map((statement) => statement.line)).toEqual([2, 4]);
    });
});
