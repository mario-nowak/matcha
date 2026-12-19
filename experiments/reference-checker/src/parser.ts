import type { Expression, Place, Program, Statement, StructureDeclaration, Type } from "./ast.ts";

type Token = { text: string; kind: "identifier" | "number" | "symbol" | "end"; line: number };

const keywords = new Set(["val", "var", "if", "else", "while", "item", "structure", "moving"]);
const symbols = new Set(["=", ";", "{", "}", "+", "*", "&", ".", "(", ")", "?", ":", ","]);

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
        while (isSymbol(".")) {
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
        if (isSymbol("(")) {
            next();
            const inner = parseExpression();
            expectSymbol(")");

            return inner;
        }
        if (token.kind === "identifier" && peekAfter().kind === "symbol" && peekAfter().text === "{") {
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
        const name = expectIdentifier().text;

        return name === "int" ? { kind: "int" } : { kind: "structure", name };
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

    const structures: StructureDeclaration[] = [];
    const body: Statement[] = [];
    while (peek().kind !== "end") {
        if (isKeyword("item")) {
            structures.push(parseStructureDeclaration());
        } else {
            body.push(parseStatement());
        }
    }

    return { structures, body };
}
