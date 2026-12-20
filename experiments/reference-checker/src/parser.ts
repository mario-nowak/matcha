import type { Argument, Arrow, Expression, FunctionDeclaration, Parameter, Place, Program, Statement, StructureDeclaration, Type, TypeParameter } from "./ast.ts";

type Token = { text: string; kind: "identifier" | "number" | "symbol" | "end"; line: number };

const keywords = new Set(["val", "var", "if", "else", "while", "item", "structure", "moving", "return", "for", "in"]);
const symbols = new Set(["=", ";", "{", "}", "+", "*", "&", ".", "(", ")", "?", ":", ",", "^", "<", ">", "[", "]"]);

function tokenize(source: string): Token[] {
    const tokens: Token[] = [];
    let line = 1;
    let index = 0;
    while (index < source.length) {
        const character = source[index] as string;
        if (character === "\n") {
            line += 1;
            index += 1;
        } else if (/\s/.test(character)) {
            index += 1;
        } else if (source.startsWith("//", index)) {
            while (index < source.length && source[index] !== "\n") {
                index += 1;
            }
        } else if (/[0-9]/.test(character)) {
            const start = index;
            while (index < source.length && /[0-9]/.test(source[index] as string)) {
                index += 1;
            }
            tokens.push({ text: source.slice(start, index), kind: "number", line });
        } else if (/[A-Za-z_]/.test(character)) {
            const start = index;
            while (index < source.length && /[A-Za-z0-9_]/.test(source[index] as string)) {
                index += 1;
            }
            tokens.push({ text: source.slice(start, index), kind: "identifier", line });
        } else if (source.startsWith("->", index) || source.startsWith("=>", index)) {
            tokens.push({ text: source.slice(index, index + 2), kind: "symbol", line });
            index += 2;
        } else if (symbols.has(character)) {
            tokens.push({ text: character, kind: "symbol", line });
            index += 1;
        } else {
            throw new Error(`line ${line}: unexpected character '${character}'`);
        }
    }
    tokens.push({ text: "", kind: "end", line });

    return tokens;
}

export function parseProgram(source: string): Program {
    const tokens = tokenize(source);
    let position = 0;
    let loopCount = 0;

    const peek = (): Token => tokens[position] as Token;
    const peekAfter = (): Token => (tokens[position + 1] ?? tokens[tokens.length - 1]) as Token;
    const next = (): Token => tokens[position++] as Token;
    const isSymbol = (text: string): boolean => peek().kind === "symbol" && peek().text === text;
    const expectSymbol = (text: string): Token => {
        const token = next();
        if (token.kind !== "symbol" || token.text !== text) {
            throw new Error(`line ${token.line}: expected '${text}', found '${token.text}'`);
        }

        return token;
    };
    const expectIdentifier = (): Token => {
        const token = next();
        if (token.kind !== "identifier" || keywords.has(token.text)) {
            throw new Error(`line ${token.line}: expected a name, found '${token.text}'`);
        }

        return token;
    };

    const parsePlace = (): Place => {
        let place: Place = { kind: "name", name: expectIdentifier().text };
        while (isSymbol(".") || isSymbol("[")) {
            if (isSymbol("[")) {
                next();
                const index = parseExpression();
                expectSymbol("]");
                place = { kind: "index", of: place, index };
                continue;
            }
            next();
            if (isSymbol("*")) {
                next();
                place = { kind: "dereference", of: place };
            } else {
                place = { kind: "field", of: place, field: expectIdentifier().text };
            }
        }

        return place;
    };

    const parseTerm = (): Expression => {
        const token = peek();
        if (token.kind === "number") {
            next();

            return { kind: "literal", value: Number(token.text) };
        }
        if (isSymbol("*") || isSymbol("&")) {
            next();

            return { kind: "borrow", access: token.text === "*" ? "read" : "write", place: parsePlace() };
        }
        if (isClosureStart()) {
            return parseClosure();
        }
        if (isSymbol("(")) {
            next();
            const inner = parseExpression();
            expectSymbol(")");

            return inner;
        }
        if (token.kind === "identifier" && token.text === "List" && peekAfter().kind === "symbol" && peekAfter().text === "(") {
            next();
            expectSymbol("(");
            const elements: Expression[] = [];
            while (!isSymbol(")")) {
                elements.push(parseExpression());
                if (!isSymbol(")")) {
                    expectSymbol(",");
                }
            }
            expectSymbol(")");

            return { kind: "list", elements };
        }
        if (token.kind === "identifier" && (token.text === "items" || token.text === "mutableItems") && peekAfter().kind === "symbol" && peekAfter().text === "(") {
            next();
            expectSymbol("(");
            const place = parsePlace();
            expectSymbol(")");

            return { kind: "items", access: token.text === "items" ? "read" : "write", place };
        }
        if (token.kind === "identifier" && token.text === "Box" && peekAfter().kind === "symbol" && peekAfter().text === "(") {
            next();
            expectSymbol("(");
            const value = parseExpression();
            expectSymbol(")");

            return { kind: "box", value };
        }
        if (token.kind === "identifier" && peekAfter().kind === "symbol" && peekAfter().text === "(") {
            const callee = expectIdentifier().text;
            expectSymbol("(");
            const callArguments: Argument[] = [];
            while (!isSymbol(")")) {
                const moved = isSymbol("^");
                if (moved) {
                    next();
                }
                callArguments.push({ moved, value: parseExpression() });
                if (!isSymbol(")")) {
                    expectSymbol(",");
                }
            }
            expectSymbol(")");

            return { kind: "call", callee, arguments: callArguments };
        }
        // A structure literal starts with a type name, which is capitalized: `Point { ... }`.
        if (token.kind === "identifier" && /^[A-Z]/.test(token.text) && peekAfter().kind === "symbol" && peekAfter().text === "{") {
            const typeName = expectIdentifier().text;
            expectSymbol("{");
            const fields: { name: string; value: Expression }[] = [];
            while (!isSymbol("}")) {
                const name = expectIdentifier().text;
                expectSymbol("=");
                fields.push({ name, value: parseExpression() });
                if (!isSymbol("}")) {
                    expectSymbol(",");
                }
            }
            expectSymbol("}");

            return { kind: "structure", typeName, fields };
        }

        return { kind: "place", place: parsePlace() };
    };

    // `[^a] (x: int) => ...` or `(x: int) => ...` or `() => ...`. A plain `(` starts a grouped expression.
    const isClosureStart = (): boolean => {
        if (isSymbol("[")) {
            return true;
        }
        if (!isSymbol("(")) {
            return false;
        }
        const after = peekAfter();
        const second = tokens[position + 2];

        return (after.kind === "symbol" && after.text === ")") || (after.kind === "identifier" && second?.kind === "symbol" && second.text === ":");
    };

    const parseClosure = (): Expression => {
        const start = peek();
        const moves: string[] = [];
        if (isSymbol("[")) {
            next();
            while (!isSymbol("]")) {
                expectSymbol("^");
                moves.push(expectIdentifier().text);
                if (!isSymbol("]")) {
                    expectSymbol(",");
                }
            }
            expectSymbol("]");
        }
        expectSymbol("(");
        const parameters: { name: string; type: Type }[] = [];
        while (!isSymbol(")")) {
            const name = expectIdentifier().text;
            expectSymbol(":");
            parameters.push({ name, type: parseType() });
            if (!isSymbol(")")) {
                expectSymbol(",");
            }
        }
        expectSymbol(")");
        expectSymbol("=>");
        if (!isSymbol("{")) {
            const result = parseExpression();

            return { kind: "closure", moves, parameters, body: [], result, line: start.line, endLine: start.line };
        }
        expectSymbol("{");
        const body: Statement[] = [];
        let result: Expression | null = null;
        while (!isSymbol("}")) {
            if (isKeyword("return")) {
                next();
                result = parseExpression();
                expectSymbol(";");
                break;
            }
            body.push(parseStatement());
        }
        const end = expectSymbol("}");

        return { kind: "closure", moves, parameters, body, result, line: start.line, endLine: end.line };
    };

    const parseExpression = (): Expression => {
        let expression = parseTerm();
        while (isSymbol("+")) {
            next();
            expression = { kind: "add", left: expression, right: parseTerm() };
        }

        return expression;
    };

    const isKeyword = (text: string): boolean => peek().kind === "identifier" && peek().text === text;

    const parseBody = (): { body: Statement[]; endLine: number } => {
        const start = expectSymbol("{");
        const body: Statement[] = [];
        while (!isSymbol("}")) {
            if (peek().kind === "end") {
                throw new Error(`line ${start.line}: block is not closed`);
            }
            body.push(parseStatement());
        }

        return { body, endLine: expectSymbol("}").line };
    };

    const parseStatement = (): Statement => {
        const token = peek();
        if (isSymbol("{")) {
            const { body, endLine } = parseBody();

            return { kind: "block", body, line: token.line, endLine };
        }
        if (isKeyword("if")) {
            next();
            expectSymbol("?");
            const then = parseBody();
            if (!isKeyword("else")) {
                return { kind: "if", then: then.body, otherwise: null, line: token.line, thenEndLine: then.endLine, otherwiseEndLine: then.endLine };
            }
            next();
            const otherwise = parseBody();

            return { kind: "if", then: then.body, otherwise: otherwise.body, line: token.line, thenEndLine: then.endLine, otherwiseEndLine: otherwise.endLine };
        }
        if (isKeyword("while")) {
            next();
            expectSymbol("?");
            const { body, endLine } = parseBody();

            return { kind: "while", body, line: token.line, endLine };
        }
        if (token.kind === "identifier" && token.text === "append" && peekAfter().kind === "symbol" && peekAfter().text === "(") {
            next();
            expectSymbol("(");
            const list = parsePlace();
            expectSymbol(",");
            const value = parseExpression();
            expectSymbol(")");
            expectSymbol(";");

            return { kind: "append", list, value, line: token.line };
        }
        if (isKeyword("for")) {
            next();
            const binding = expectIdentifier().text;
            if (!isKeyword("in")) {
                throw new Error(`line ${token.line}: expected 'in'`);
            }
            next();
            const iterable = parseExpression();
            const { body, endLine } = parseBody();

            loopCount += 1;

            return { kind: "for", binding, iterable, body, line: token.line, endLine, id: loopCount };
        }
        if (token.kind === "identifier" && peekAfter().kind === "symbol" && peekAfter().text === "(") {
            const value = parseExpression();
            expectSymbol(";");

            return { kind: "expression", value, line: token.line };
        }
        if (isKeyword("val") || isKeyword("var")) {
            next();
            const name = expectIdentifier().text;
            expectSymbol("=");
            const value = parseExpression();
            expectSymbol(";");

            return { kind: "declare", mutable: token.text === "var", name, value, line: token.line };
        }
        const target = parsePlace();
        expectSymbol("=");
        const value = parseExpression();
        expectSymbol(";");

        return { kind: "assign", target, value, line: token.line };
    };

    const parseType = (): Type => {
        if (isSymbol("*") || isSymbol("&")) {
            const access = next().text === "*" ? "read" : "write";

            return { kind: "reference", access, target: parseType() };
        }
        if (isSymbol("(")) {
            next();
            const parameters: Type[] = [];
            while (!isSymbol(")")) {
                parameters.push(parseType());
                if (!isSymbol(")")) {
                    expectSymbol(",");
                }
            }
            expectSymbol(")");
            expectSymbol("=>");

            return { kind: "function", parameters, result: parseType(), writes: false, owns: false };
        }
        if (isSymbol("[")) {
            next();
            const access = isSymbol("&") ? "write" : "read";
            if (access === "write") {
                next();
            }
            expectSymbol("]");

            return { kind: "slice", access, element: parseType() };
        }
        const name = expectIdentifier().text;
        if (name === "int" || name === "unit") {
            return { kind: name };
        }
        if (name === "Box" || name === "List") {
            expectSymbol("<");
            const target = parseType();
            expectSymbol(">");

            return name === "Box" ? { kind: "box", target } : { kind: "list", element: target };
        }

        return { kind: "structure", name };
    };

    const parseStructureDeclaration = (): StructureDeclaration => {
        const start = next();
        const name = expectIdentifier().text;
        expectSymbol("=");
        const moving = isKeyword("moving");
        if (moving) {
            next();
        }
        if (!isKeyword("structure")) {
            throw new Error(`line ${start.line}: expected 'structure'`);
        }
        next();
        expectSymbol("{");
        const fields: { name: string; type: Type }[] = [];
        while (!isSymbol("}")) {
            const fieldName = expectIdentifier().text;
            expectSymbol(":");
            fields.push({ name: fieldName, type: parseType() });
            expectSymbol(";");
        }
        expectSymbol("}");
        expectSymbol(";");

        return { name, moving, fields, line: start.line };
    };

    const formatPathOf = (place: Place): string => {
        switch (place.kind) {
            case "name":
                return place.name;
            case "dereference":
                return `${formatPathOf(place.of)}.*`;
            case "field":
                return `${formatPathOf(place.of)}.${place.field}`;
            case "index":
                // In an arrow, `items[_]` follows the slice to its elements, like `.*` follows a reference.
                return `${formatPathOf(place.of)}.*`;
        }
    };

    // `-> path, path` or `{ field -> path, field -> path }`.
    const parseArrows = (): Arrow[] => {
        const arrows: Arrow[] = [];
        if (isSymbol("->")) {
            next();
            arrows.push({ field: null, path: formatPathOf(parsePlace()) });
            while (isSymbol(",") && peekAfter().kind === "identifier" && !(tokens[position + 2]?.kind === "symbol" && tokens[position + 2]?.text === ":")) {
                next();
                arrows.push({ field: null, path: formatPathOf(parsePlace()) });
            }
        } else if (isSymbol("{")) {
            next();
            while (!isSymbol("}")) {
                const field = expectIdentifier().text;
                expectSymbol("->");
                arrows.push({ field, path: formatPathOf(parsePlace()) });
                if (!isSymbol("}")) {
                    expectSymbol(",");
                }
            }
            expectSymbol("}");
        }

        return arrows;
    };

    const parseFunctionDeclaration = (start: Token, name: string): FunctionDeclaration => {
        // `<T, U: Copyable>`. The type pass turns uses of `T` in the signature and body into type parameters.
        const typeParameters: TypeParameter[] = [];
        if (isSymbol("<")) {
            next();
            while (!isSymbol(">")) {
                const parameterName = expectIdentifier().text;
                let copyable = false;
                if (isSymbol(":")) {
                    next();
                    if (expectIdentifier().text !== "Copyable") {
                        throw new Error(`line ${start.line}: the only constraint is 'Copyable'`);
                    }
                    copyable = true;
                }
                typeParameters.push({ name: parameterName, copyable });
                if (!isSymbol(">")) {
                    expectSymbol(",");
                }
            }
            expectSymbol(">");
        }
        expectSymbol("(");
        const parameters: Parameter[] = [];
        while (!isSymbol(")")) {
            const owned = isSymbol("^");
            if (owned) {
                next();
            }
            const parameterName = expectIdentifier().text;
            expectSymbol(":");
            const type = parseType();
            parameters.push({ name: parameterName, owned, type, arrows: parseArrows() });
            if (!isSymbol(")")) {
                expectSymbol(",");
            }
        }
        expectSymbol(")");
        expectSymbol(":");
        const resultType = parseType();
        const resultArrows = parseArrows();
        expectSymbol("=");
        expectSymbol("{");
        const body: Statement[] = [];
        let result: Expression | null = null;
        let resultLine = 0;
        while (!isSymbol("}")) {
            if (isKeyword("return")) {
                resultLine = next().line;
                result = parseExpression();
                expectSymbol(";");
                break;
            }
            body.push(parseStatement());
        }
        const end = expectSymbol("}");
        expectSymbol(";");

        return { name, typeParameters, parameters, resultType, resultArrows, body, result, line: start.line, resultLine, endLine: end.line };
    };

    const structures: StructureDeclaration[] = [];
    const functions: FunctionDeclaration[] = [];
    const body: Statement[] = [];
    while (peek().kind !== "end") {
        if (isKeyword("item") && (tokens[position + 2]?.text === "(" || tokens[position + 2]?.text === "<")) {
            const start = next();
            functions.push(parseFunctionDeclaration(start, expectIdentifier().text));
        } else if (isKeyword("item")) {
            structures.push(parseStructureDeclaration());
        } else {
            body.push(parseStatement());
        }
    }

    return { structures, functions, body };
}
