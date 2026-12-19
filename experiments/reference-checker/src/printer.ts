import type { Expression, Place, Program, Statement } from "./ast.ts";

export function formatPlace(place: Place): string {
    return place.kind === "name" ? place.name : `${formatPlace(place.of)}.*`;
}

export function formatExpression(expression: Expression): string {
    switch (expression.kind) {
        case "literal":
            return String(expression.value);
        case "add":
            return `${formatExpression(expression.left)} + ${formatExpression(expression.right)}`;
        case "place":
            return formatPlace(expression.place);
        case "borrow":
            return (expression.access === "read" ? "*" : "&") + formatPlace(expression.place);
    }
}

function formatStatements(statements: Statement[], indent: string, lines: string[]): void {
    for (const statement of statements) {
        switch (statement.kind) {
            case "declare":
                lines.push(`${indent}${statement.mutable ? "var" : "val"} ${statement.name} = ${formatExpression(statement.value)};`);
                break;
            case "assign":
                lines.push(`${indent}${formatPlace(statement.target)} = ${formatExpression(statement.value)};`);
                break;
            case "block":
                lines.push(`${indent}{`);
                formatStatements(statement.body, `${indent}    `, lines);
                lines.push(`${indent}}`);
                break;
            case "if":
                lines.push(`${indent}if ? {`);
                formatStatements(statement.then, `${indent}    `, lines);
                if (statement.otherwise) {
                    lines.push(`${indent}} else {`);
                    formatStatements(statement.otherwise, `${indent}    `, lines);
                }
                lines.push(`${indent}}`);
                break;
            case "while":
                lines.push(`${indent}while ? {`);
                formatStatements(statement.body, `${indent}    `, lines);
                lines.push(`${indent}}`);
                break;
        }
    }
}

export function formatProgram(program: Program): string {
    const lines: string[] = [];
    formatStatements(program.body, "", lines);

    return lines.join("\n");
}
