import { formatType, type Expression, type Place, type Program, type Statement } from "./ast.ts";

export function formatPlace(place: Place): string {
    switch (place.kind) {
        case "name":
            return place.name;
        case "dereference":
            return `${formatPlace(place.of)}.*`;
        case "field":
            return `${formatPlace(place.of)}.${place.field}`;
    }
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
        case "structure":
            return `${expression.typeName} { ${expression.fields.map((field) => `${field.name} = ${formatExpression(field.value)}`).join(", ")} }`;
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
    for (const structure of program.structures) {
        const fields = structure.fields.map((field) => `${field.name}: ${formatType(field.type)};`).join(" ");
        lines.push(`item ${structure.name} = ${structure.moving ? "moving " : ""}structure { ${fields} };`);
    }
    formatStatements(program.body, "", lines);

    return lines.join("\n");
}
