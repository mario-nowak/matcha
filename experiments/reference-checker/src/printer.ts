import { formatType, type Arrow, type Expression, type FunctionDeclaration, type Place, type Program, type Statement } from "./ast.ts";
import { hiddenField } from "./parser.ts";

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
            return `${expression.typeName} { ${expression.fields.filter(({ name }) => name !== hiddenField).map((field) => `${field.name} = ${formatExpression(field.value)}`).join(", ")} }`;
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
        case "open":
            return "open()";
        case "size":
            return `size(${formatPlace(expression.place)})`;
        case "replace":
            return `replace(&${formatPlace(expression.place)}, ${formatExpression(expression.value)})`;
        // These two stand only in places that the parser adds. The generator uses `create` for a call of the library function.
        case "hidden":
            return "";
        case "create":
            return `${expression.access === "read" ? "create" : "createMutable"}(*${formatPlace(expression.owner)}, ${formatExpression(expression.value)})`;
        case "variant":
            return `${expression.typeName}.${expression.caseName}(${formatExpression(expression.value)})`;
        case "try":
            return `try ${formatExpression(expression.call)}`;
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
                lines.push(`${indent}for ${statement.binding} in ${statement.drain ? `drain(${formatExpression(statement.iterable)})` : formatExpression(statement.iterable)} {`);
                formatStatements(statement.body, `${indent}    `, lines);
                lines.push(`${indent}}`);
                break;
            case "free":
            case "close":
                lines.push(`${indent}${statement.kind}(${statement.name});`);
                break;
            case "defer":
                lines.push(`${indent}${statement.onError ? "errdefer" : "defer"} ${statement.statement.kind}(${statement.statement.name});`);
                break;
            case "return":
                lines.push(`${indent}return${statement.value ? ` ${formatExpression(statement.value)}` : ""};`);
                break;
            case "fail":
                lines.push(`${indent}fail;`);
                break;
            case "match":
                lines.push(`${indent}match ${statement.access === "write" ? "&" : ""}${formatPlace(statement.place)} {`);
                for (const arm of statement.arms) {
                    lines.push(`${indent}    ${arm.caseName}(${arm.binding}) => {`);
                    formatStatements(arm.body, `${indent}        `, lines);
                    lines.push(`${indent}    }`);
                }
                lines.push(`${indent}}`);
                break;
        }
    }
}

export function formatArrows(arrows: Arrow[]): string {
    if (arrows.length === 0) {
        return "";
    }
    const formatTarget = (arrow: Arrow): string => `${arrow.fresh ? "new " : ""}${arrow.path}`;
    if (arrows.every((arrow) => arrow.field === null)) {
        return ` -> ${arrows.map(formatTarget).join(", ")}`;
    }

    return ` { ${arrows.map((arrow) => `${arrow.field} -> ${formatTarget(arrow)}`).join(", ")} }`;
}

function formatFunction(declaration: FunctionDeclaration, lines: string[]): void {
    if (declaration.trusted) {
        lines.push(`trusted item ${formatSignature(declaration)};`);

        return;
    }
    lines.push(`item ${formatSignature(declaration)} = {`);
    formatStatements(declaration.body, "    ", lines);
    if (declaration.result) {
        lines.push(`    return ${formatExpression(declaration.result)};`);
    }
    lines.push("};");
}

function formatSignature(declaration: FunctionDeclaration): string {
    const parameters = declaration.parameters.map((parameter) => `${parameter.owned ? "^" : ""}${parameter.name}: ${formatType(parameter.type)}${formatArrows(parameter.arrows)}`);
    const typeParameters = declaration.typeParameters.length === 0 ? "" : `<${declaration.typeParameters.map((parameter) => (parameter.copyable ? `${parameter.name}: Copyable` : parameter.name)).join(", ")}>`;

    return `${declaration.name}${typeParameters}(${parameters.join(", ")}): ${formatType(declaration.resultType)}${formatArrows(declaration.resultArrows)}${declaration.fallible ? " !" : ""}`;
}

export function formatProgram(program: Program): string {
    const lines: string[] = program.explicitFrees ? ["explicit frees;"] : [];
    for (const structure of program.structures) {
        const shown = structure.fields.filter(({ name }) => name !== hiddenField);
        const fields = structure.union ? shown.map((field) => `${field.name}: ${formatType(field.type)}`).join(", ") : shown.map((field) => `${field.name}: ${formatType(field.type)};`).join(" ");
        lines.push(`item ${structure.name} = ${structure.moving ? "moving " : ""}${structure.union ? "union" : "structure"} { ${fields} };`);
    }
    for (const declaration of program.functions) {
        formatFunction(declaration, lines);
    }
    formatStatements(program.body, "", lines);

    return lines.join("\n");
}
