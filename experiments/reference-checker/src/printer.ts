import { formatType, type Arrow, type Expression, type FunctionDeclaration, type Place, type Program, type Statement } from "./ast.ts";

export function formatPlace(place: Place): string {
    switch (place.kind) {
        case "name":
            return place.name;
        case "dereference":
            return `${formatPlace(place.of)}.*`;
        case "field":
            return `${formatPlace(place.of)}.${place.field}`;
        case "index":
            return `${formatPlace(place.of)}[${formatExpression(place.index)}]`;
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
        case "box":
            return `Box(${formatExpression(expression.value)})`;
        case "list":
            return `List(${expression.elements.map(formatExpression).join(", ")})`;
        case "items":
            return `${expression.access === "read" ? "items" : "mutableItems"}(${formatPlace(expression.place)})`;
        case "closure":
            return formatClosure(expression);
        case "call":
            return `${expression.callee}(${expression.arguments.map((argument) => (argument.moved ? "^" : "") + formatExpression(argument.value)).join(", ")})`;
    }
}

function formatClosure(expression: Extract<Expression, { kind: "closure" }>): string {
    const moves = expression.moves.length > 0 ? `[${expression.moves.map((name) => `^${name}`).join(", ")}] ` : "";
    const parameters = `(${expression.parameters.map((parameter) => `${parameter.name}: ${formatType(parameter.type)}`).join(", ")})`;
    if (expression.body.length === 0 && expression.result) {
        return `${moves}${parameters} => ${formatExpression(expression.result)}`;
    }
    const lines: string[] = [];
    formatStatements(expression.body, "    ", lines);
    if (expression.result) {
        lines.push(`    return ${formatExpression(expression.result)};`);
    }

    return `${moves}${parameters} => { ${lines.map((line) => line.trim()).join(" ")} }`;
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
            case "expression":
                lines.push(`${indent}${formatExpression(statement.value)};`);
                break;
            case "append":
                lines.push(`${indent}append(${formatPlace(statement.list)}, ${formatExpression(statement.value)});`);
                break;
            case "for":
                lines.push(`${indent}for ${statement.binding} in ${formatExpression(statement.iterable)} {`);
                formatStatements(statement.body, `${indent}    `, lines);
                lines.push(`${indent}}`);
                break;
        }
    }
}

export function formatArrows(arrows: Arrow[]): string {
    if (arrows.length === 0) {
        return "";
    }
    if (arrows.every((arrow) => arrow.field === null)) {
        return ` -> ${arrows.map((arrow) => arrow.path).join(", ")}`;
    }

    return ` { ${arrows.map((arrow) => `${arrow.field} -> ${arrow.path}`).join(", ")} }`;
}

function formatFunction(declaration: FunctionDeclaration, lines: string[]): void {
    const parameters = declaration.parameters.map((parameter) => `${parameter.owned ? "^" : ""}${parameter.name}: ${formatType(parameter.type)}${formatArrows(parameter.arrows)}`);
    const typeParameters = declaration.typeParameters.length === 0 ? "" : `<${declaration.typeParameters.map((parameter) => (parameter.copyable ? `${parameter.name}: Copyable` : parameter.name)).join(", ")}>`;
    lines.push(`item ${declaration.name}${typeParameters}(${parameters.join(", ")}): ${formatType(declaration.resultType)}${formatArrows(declaration.resultArrows)} = {`);
    formatStatements(declaration.body, "    ", lines);
    if (declaration.result) {
        lines.push(`    return ${formatExpression(declaration.result)};`);
    }
    lines.push("};");
}

export function formatProgram(program: Program): string {
    const lines: string[] = [];
    for (const structure of program.structures) {
        const fields = structure.fields.map((field) => `${field.name}: ${formatType(field.type)};`).join(" ");
        lines.push(`item ${structure.name} = ${structure.moving ? "moving " : ""}structure { ${fields} };`);
    }
    for (const declaration of program.functions) {
        formatFunction(declaration, lines);
    }
    formatStatements(program.body, "", lines);

    return lines.join("\n");
}
