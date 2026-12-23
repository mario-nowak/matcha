import { intType, isSameType, substituteType, type Access, type Arrow, type Expression, type FunctionDeclaration, type Place, type Statement, type Type } from "./ast.ts";
import { isMovingType, type Functions, type NameInfo, type Structures } from "./types.ts";
import { findCapturedPlaces } from "./captures.ts";
import { createPathTools, formatPath, getAccess, getFollowingStep, getPointedType, isOpaque, isPointer, isUnknown, leavesValue, parsePath, type Path, type PathTools, type PointerType, type TypedPath } from "./paths.ts";

// The basic operations of the model. A statement becomes several of them, with a temporary such as `%3` for each value.
export type Operation =
    // `into` gets a new reference to `place`.
    | { kind: "borrow"; into: Path; access: Access; place: Path }
    // `into` gets a copy of the value in `place`.
    | { kind: "copy"; into: Path; place: Path }
    // `into` gets the value in `place`, and `place` is empty afterwards.
    | { kind: "move"; into: Path; place: Path }
    // `into` gets the value in `place`, which gets a new value next, or belongs to a list that a loop empties.
    | { kind: "take"; into: Path; place: Path }
    // The value in the temporary `from` goes into `place`.
    // - "fill": the place has no value yet, or its value was taken out before.
    // - "assign": the old value is dropped.
    // - "add": the old values stay next to the new one, as in a list.
    | { kind: "store"; place: Path; from: Path; mode: "fill" | "assign" | "add" }
    // The value in the temporary `from` goes into a new hidden place of the owner, and `into` gets a reference to it.
    | { kind: "create"; into: Path; access: Access; owner: Path; cell: string; from: Path }
    // `into` now holds a complete new value that may own memory or a file.
    | { kind: "make"; into: Path }
    // The value in the temporary is freed or closed.
    | { kind: "release"; from: Path }
    // The call before may have failed. Then the statement ends here, and the function leaves through an error.
    | { kind: "attempt" }
    // `into` gets a closure that holds every reference in the temporaries.
    | { kind: "bundle"; into: Path; parts: string[] }
    // A call gives new references to its result and to places behind its arguments. Each one is a borrow through an
    // argument: for `-> stock.*.count`, the result is a borrow of `%1.*.count`, where `%1` holds the argument.
    // `mixed`: folded places behind the arguments. The function sees each of them as one place, so it may move a reference
    // from one of the caller's places to another one.
    | { kind: "call"; into: Path; arguments: string[]; results: CallReference[]; stores: CallReference[]; mixed: Path[]; canFail: boolean }
    // The function returns to its caller. `result` holds the value, and `promises` say where its references may point.
    // Without a result, the function failed.
    | { kind: "leave"; result: string | null; promises: SignaturePromise[] }
    // The names end with their block. `emptied`: a loop has taken every element out of this list.
    | { kind: "end"; names: string[]; emptied?: string }
    // A branch or a merge.
    | { kind: "junction" };

// The reference that a call puts into `into`. It borrows one of `sources`, and the signature does not say which one.
// `names`: paths in the calling code that name the place `into` for sure.
// `copied`: places that hold a reference which `into` may get as it is.
export type CallReference = { into: Path; names: Path[]; access: Access; sources: Path[]; copied: Path[] };
// What a signature allows: the reference in `holder` may point into the places. `isNew`: no old target is allowed.
// `isFromCaptures`: it may also point at everything that the captured names reach.
// `isForNewPlaces`: `holder` owns hidden places, and the promise counts for the references in the new ones.
export type SignaturePromise = { holder: Path; allowed: Path[]; isNew: boolean; isFromCaptures: boolean; isForNewPlaces: boolean };

export type Step = { operation: Operation; line: number; successors: number[] };
type ClosureExpression = Extract<Expression, { kind: "closure" }>;
// A closure in the program, with the names it captures and the type of its result.
export type ClosureBody = { expression: ClosureExpression; captured: Set<string>; resultType: Type };

// `names` holds the types of the names and of the temporaries. `closures`: the closures that the body creates.
export type Graph = { closures: ClosureBody[]; steps: Step[]; entry: number; names: Map<string, NameInfo>; paths: PathTools };
export type TypeInfo = { names: Map<string, NameInfo>; structures: Structures; functions: Functions };

// The places that an arrow names, as paths that start at the parameter. In an arrow, `.*` follows a reference or a slice,
// and enters a box. At the end, on a structure, it means everything that the references in it reach, through any number
// of references.
// The paths are folded, because the body knows the places behind a parameter only in folded form. So the caller must
// count every place that the fold stands for.
// `holder`: the type that the last step follows.
type ArrowTarget = TypedPath & { holder: Type };

function expandArrow(arrow: Arrow, declaration: FunctionDeclaration, paths: PathTools): ArrowTarget[] {
    const [root, ...steps] = parsePath(arrow.path) as [string, ...string[]];
    const parameter = declaration.parameters.find(({ name }) => name === root) as FunctionDeclaration["parameters"][number];
    const fold = (path: Path): Path => paths.foldSteps(parameter.type, path);
    const reached = new Map<string, ArrowTarget>();
    const visitReached = ({ path, type }: TypedPath): void => {
        for (const inner of paths.listInnerReferences(type)) {
            const holder = inner.type as PointerType;
            const target = { path: fold([...path, ...inner.path, getFollowingStep(holder)]), type: getPointedType(holder), holder };
            if (!reached.has(formatPath(target.path))) {
                reached.set(formatPath(target.path), target);
                visitReached(target);
            }
        }
    };
    // A new place is always a hidden one. The fields of the owner are old places.
    if (arrow.fresh) {
        const owner = paths.getTypeAt(parameter.type, steps);

        return paths.listHiddenPlaces(owner).map((hidden) => ({ path: [root, ...steps, ...hidden], type: paths.getTypeAt(owner, hidden), holder: parameter.type }));
    }
    let current: ArrowTarget = { path: [], type: parameter.type, holder: parameter.type };
    for (const step of steps) {
        const { path, type } = current;
        if (step === "*" && type.kind === "structure") {
            visitReached(current);

            return [...reached.values()].map((target) => ({ ...target, path: [root, ...target.path] }));
        }
        const actualStep = step !== "*" ? step : isPointer(type) ? getFollowingStep(type) : "box";
        current = { path: fold([...path, actualStep]), type: paths.getTypeAt(type, [actualStep]), holder: type };
    }

    return [{ ...current, path: [root, ...current.path] }];
}

// The arrows for the reference at `relative` inside a value.
const selectArrows = (arrows: Arrow[], relative: Path): Arrow[] => arrows.filter(({ field }) => field === null || relative[0] === field);

// Every reference that the signature speaks about: those in the result, and those behind write reference parameters.
type SignatureReference = { parameter: string | null; relative: Path; type: PointerType; arrows: Arrow[] };

function listSignatureReferences(declaration: FunctionDeclaration, paths: PathTools): SignatureReference[] {
    // The references behind a write reference parameter that the function can change, at any depth.
    const listBehind = (parameter: FunctionDeclaration["parameters"][number]): SignatureReference[] => {
        const target = getPointedType(parameter.type as PointerType);
        // `{ name -> text.* }` on a `&Node` covers the `name` of every `Node` further on, but nothing behind it.
        const isField = (relative: Path, field: string): boolean =>
            relative.some((step, index) => step === field && !leavesValue(relative.slice(index)) && isSameType(paths.getTypeAt(target, relative.slice(0, index)), target));
        const found = new Map<string, SignatureReference>();
        const visit = (path: Path, type: Type): void => {
            for (const inner of paths.listInnerReferences(type)) {
                const pointer = inner.type as PointerType;
                const holder = paths.foldSteps(parameter.type, [...path, ...inner.path]);
                if (found.has(formatPath(holder))) {
                    continue;
                }
                const relative = holder.slice(1);
                found.set(formatPath(holder), { parameter: parameter.name, relative, type: pointer, arrows: parameter.arrows.filter(({ field }) => field === null || isField(relative, field)) });
                if (!isOpaque(pointer) && getAccess(pointer) === "write") {
                    visit([...holder, getFollowingStep(pointer)], getPointedType(pointer));
                }
            }
        };
        visit(["*"], target);

        return [...found.values()].filter(({ arrows }) => arrows.length > 0);
    };

    return [
        ...paths.listInnerReferences(declaration.resultType).map((inner) => ({ parameter: null, relative: inner.path, type: inner.type as PointerType, arrows: selectArrows(declaration.resultArrows, inner.path) })),
        ...declaration.parameters.flatMap((parameter) => (parameter.type.kind === "reference" && parameter.type.access === "write" && parameter.arrows.length > 0 ? listBehind(parameter) : [])),
    ];
}

// The folded places behind a parameter that hold references and that the function may write.
function listMixedPlaces(parameter: { type: Type }, paths: PathTools): Path[] {
    const mixed = new Map<string, Path>();
    const visited = new Set<string>();
    const visit = (path: Path, type: Type, canWrite: boolean): void => {
        if (visited.has(`${canWrite} ${formatPath(path)}`)) {
            return;
        }
        visited.add(`${canWrite} ${formatPath(path)}`);
        for (const inner of paths.listInnerReferences(type)) {
            const holder = inner.type as PointerType;
            const holderPath = paths.foldSteps(parameter.type, [...path, ...inner.path]);
            if (canWrite && leavesValue(holderPath) && holderPath.some((step) => step.startsWith("~*"))) {
                mixed.set(formatPath(holderPath), holderPath);
            }
            const target = paths.foldSteps(parameter.type, [...holderPath, getFollowingStep(holder)]);
            visit(target, getPointedType(holder), getAccess(holder) === "write" && (canWrite || path.length === 0));
        }
    };
    visit([], parameter.type, false);

    return [...mixed.values()];
}

// The places that an arrow target stands for at a call. For `.*` on a value of `T`, these are the targets of the references
// in it, as the actual type of `T` shows them.
function listTargets(target: ArrowTarget, actualHolder: Type, paths: PathTools): TypedPath[] {
    if (target.holder.kind !== "parameter") {
        return [target];
    }

    return paths.listInnerReferences(actualHolder).map((inner) => {
        const pointer = inner.type as PointerType;

        return { path: [...target.path.slice(0, -1), ...inner.path, getFollowingStep(pointer)], type: getPointedType(pointer) };
    });
}

// The paths from which a new reference of the type may come, for a place that an arrow names.
function listSources({ path, type }: TypedPath, pointer: PointerType, paths: PathTools): Path[] {
    if (isOpaque(pointer)) {
        return [path];
    }
    const wanted = getPointedType(pointer);
    // Behind a closure, any place of the wanted type may be meant.
    if (isUnknown(type)) {
        return [[...path.slice(0, -1), paths.getReachStep(wanted)]];
    }

    return paths.listInnerPlacesOfType(type, wanted).map((inner) => [...path, ...inner]);
}

// The names that a list of statements declares, at any depth.
function listDeclaredNames(statements: Statement[]): string[] {
    return statements.flatMap((statement) => {
        switch (statement.kind) {
            case "declare":
                return [statement.name];
            case "for":
                return [statement.binding, `@for${statement.id}`, ...listDeclaredNames(statement.body)];
            case "block":
            case "while":
                return listDeclaredNames(statement.body);
            case "if":
                return listDeclaredNames([...statement.then, ...(statement.otherwise ?? [])]);
            case "match":
                return statement.arms.flatMap((arm) => [arm.binding, ...listDeclaredNames(arm.body)]);
            default:
                return [];
        }
    });
}

// Turns a program body, or the body of `declaration`, into a graph of basic operations.
// The graph is built from the end to the start, so each step knows the steps after it.
// `captured`: the names that the body captured, if it is the body of a closure.
export function buildOperations(body: Statement[], declaration: FunctionDeclaration | null, types: TypeInfo, captured?: Set<string>): Graph {
    const steps: Step[] = [];
    let temporaryCount = 0;
    const addStep = (operation: Operation, line: number, successors: number[]): number => {
        steps.push({ operation, line, successors });

        return steps.length - 1;
    };
    const names = new Map(types.names);
    const paths = createPathTools(names, types.structures, captured);
    const closures: ClosureBody[] = [];
    const createTemporary = (type: Type): string => {
        temporaryCount += 1;
        const name = `%${temporaryCount}`;
        names.set(name, { type, mutable: true, line: 0 });

        return name;
    };

    const toPath = (place: Place): Path => {
        switch (place.kind) {
            case "name":
                return [place.name];
            case "field":
                return [...toPath(place.of), place.field];
            case "index":
                return [...toPath(place.of), "[_]"];
            case "dereference": {
                const holder = toPath(place.of);

                return [...holder, paths.getPathType(holder).kind === "box" ? "box" : "*"];
            }
        }
    };
    // The operations that evaluate the indexes in a place.
    const listIndexOperations = (place: Place): Operation[] => {
        if (place.kind === "name") {
            return [];
        }

        return [...listIndexOperations(place.of), ...(place.kind === "index" ? listOperations(place.index, [createTemporary(intType)]) : [])];
    };

    const listCallOperations = (expression: Extract<Expression, { kind: "call" }>, into: Path): Operation[] => {
        const callee = types.functions.get(expression.callee);
        if (!callee) {
            return listClosureCallOperations(expression, into);
        }
        if (callee.trusted) {
            return listTrustedCallOperations(expression, callee, into);
        }
        const typeArguments = expression.typeArguments ?? new Map<string, Type>();
        const getActualType = (type: Type): Type => substituteType(type, typeArguments);
        const temporaries = new Map(callee.parameters.map((parameter) => [parameter.name, createTemporary(getActualType(parameter.type))]));
        const getTemporary = (parameter: string): string => temporaries.get(parameter) as string;
        // The place that an argument such as `&cursor` was written with.
        const borrowedPlaces = new Map(
            callee.parameters.flatMap((parameter, index) => {
                const value = expression.arguments[index]?.value;

                return value?.kind === "borrow" ? [[parameter.name, toPath(value.place)] as const] : [];
            }),
        );
        const toArgument = ([root, ...steps]: Path): Path => [getTemporary(root as string), ...steps];
        // What the function may have stored in new places. The caller can reach such a place through the result or
        // through a stored reference, so only the types that these lead to matter.
        const reachedTypes = [callee.resultType, ...callee.parameters.map((parameter) => parameter.type)].flatMap(paths.listReachedTypes);
        const inNewPlaces = callee.parameters.flatMap((parameter) =>
            parameter.type.kind !== "reference" || parameter.arrows.length === 0
                ? []
                : paths.listHiddenPlaces(parameter.type.target).flatMap((owner) =>
                      reachedTypes.flatMap((type) => paths.listInnerReferences(type).map((inner) => ({ parameter: parameter.name, relative: [...owner, paths.getCellStep("any", getActualType(type)), ...inner.path], type: inner.type as PointerType, arrows: selectArrows(parameter.arrows, owner) }))),
                  ),
        );
        const references = [...listSignatureReferences(callee, paths), ...inNewPlaces].flatMap(({ parameter, relative, type: declaredType, arrows }) => {
            const targets = arrows.flatMap((arrow) => expandArrow(arrow, callee, paths));

            // A value of `T` can hold several references, as the type shows that this call gives `T`.
            return paths.listInnerReferences(getActualType(declaredType)).map((inner) => {
                const type = inner.type as PointerType;
                const steps = [...relative, ...inner.path];
                // The function can only hand on a whole `T`. So a reference in the result was at the same position before.
                const [handedOn, others] = [targets.filter(({ holder }) => holder.kind === "parameter" && isSameType(holder, declaredType)), targets.filter(({ holder }) => holder.kind !== "parameter" || !isSameType(holder, declaredType))];

                return {
                    isResult: parameter === null,
                    into: parameter === null ? [...into, ...steps] : [getTemporary(parameter), "*", ...steps],
                    names: borrowedPlaces.has(parameter ?? "") ? [[...(borrowedPlaces.get(parameter ?? "") as Path), ...steps]] : [],
                    access: type.kind === "function" && !type.writes ? ("read" as const) : getAccess(type),
                    copied: handedOn.map(({ path }) => toArgument([...path.slice(0, -1), ...inner.path])),
                    sources: others.flatMap((target) => listTargets(target, getActualType(target.holder), paths)).flatMap((place) => listSources({ path: place.path, type: getActualType(place.type) }, type, paths)).map(toArgument),
                };
            });
        });

        return [
            ...expression.arguments.flatMap((argument, index) => listOperations(argument.value, [getTemporary((callee.parameters[index] as FunctionDeclaration["parameters"][number]).name)])),
            {
                kind: "call",
                into,
                arguments: [...temporaries.values()],
                results: references.filter(({ isResult }) => isResult),
                stores: references.filter(({ isResult }) => !isResult),
                mixed: callee.parameters.flatMap((parameter) => listMixedPlaces(parameter, paths).map((path) => [getTemporary(parameter.name), ...path])),
                canFail: callee.fallible,
            },
        ];
    };

    // The checker knows what a trusted function does: it puts its value into a new hidden place of the owner.
    const listTrustedCallOperations = (expression: Extract<Expression, { kind: "call" }>, callee: FunctionDeclaration, into: Path): Operation[] => {
        const temporaries = callee.parameters.map((parameter) => createTemporary(substituteType(parameter.type, expression.typeArguments ?? new Map())));
        const ownerIndex = callee.parameters.findIndex(({ name }) => callee.resultArrows[0]?.path === `${name}.*`);
        const owner = [temporaries[ownerIndex] as string, "*"];
        const from = [temporaries[1 - ownerIndex] as string];
        const access = getAccess(callee.resultType as PointerType);

        return [
            ...expression.arguments.flatMap((argument, index) => listOperations(argument.value, [temporaries[index] as string])),
            ...paths.listHiddenPlaces(paths.getPathType(owner)).map((hidden): Operation => ({ kind: "create", into, access, owner: [...owner, ...hidden], cell: paths.getCellStep(String(expression.id), paths.getPathType(from)), from })),
        ];
    };

    // A closure call is a call with the closure as a hidden last argument: `&action` if it writes, else `*action`.
    // Its result may point at everything that the closure reaches, and into the values that were moved into it.
    const listClosureCallOperations = (expression: Extract<Expression, { kind: "call" }>, into: Path): Operation[] => {
        const nameType = paths.getPathType([expression.callee]);
        const place = nameType.kind === "reference" ? [expression.callee, "*"] : [expression.callee];
        const closureType = paths.getPathType(place) as Extract<Type, { kind: "function" }>;
        // Through a write reference, the closure may write, even if its written type does not say so.
        const access: Access = closureType.writes || (nameType.kind === "reference" && nameType.access === "write") ? "write" : "read";
        const closure = createTemporary({ kind: "reference", access, target: closureType });
        const passed = expression.arguments.map((argument, index) => ({ value: argument.value, type: closureType.parameters[index] as Type, temporary: createTemporary(closureType.parameters[index] as Type) }));

        return [
            ...passed.flatMap(({ value, temporary }) => listOperations(value, [temporary])),
            { kind: "borrow", into: [closure], access, place },
            {
                kind: "call",
                into,
                arguments: [closure, ...passed.map(({ temporary }) => temporary)],
                results: paths.listInnerReferences(closureType.result).map((inner) => {
                    const type = inner.type as PointerType;
                    const reached = [closure, "*", isOpaque(type) ? "?" : paths.getReachStep(getPointedType(type))];

                    return {
                        into: [...into, ...inner.path],
                        names: [],
                        access: type.kind === "function" && !type.writes ? "read" : getAccess(type),
                        copied: [],
                        sources: [reached, ...(closureType.owns ? [[closure, "*", "^own"]] : [])],
                    };
                }),
                stores: [],
                mixed: passed.flatMap(({ type, temporary }) => listMixedPlaces({ type }, paths).map((path) => [temporary, ...path])),
                canFail: false,
            },
        ];
    };

    // A closure borrows each place that it captures, and moves in the names after `^`.
    const listClosureOperations = (expression: ClosureExpression, into: Path): Operation[] => {
        const inner = new Set([...expression.parameters.map((parameter) => parameter.name), ...listDeclaredNames(expression.body)]);
        const isOuter = (name: string): boolean => names.has(name) && !inner.has(name) && !types.functions.has(name);
        const writesWhenCalled = (name: string): boolean => {
            const type = names.get(name)?.type;

            return (type?.kind === "function" && type.writes) || (type?.kind === "reference" && type.access === "write" && type.target.kind === "function");
        };
        const captures = [...findCapturedPlaces(expression, isOuter, writesWhenCalled)].map(([text, mode]) => {
            const [root, ...steps] = parsePath(text) as [string, ...string[]];
            const place = steps.reduce((path: Path, step) => [...path, step === "*" && paths.getPathType(path).kind === "box" ? "box" : step], [root]);
            const type = paths.getPathType(place);

            return { place, mode, type };
        });
        const closureType = paths.getPathType(into);
        closures.push({ expression, captured: new Set(captures.map(({ place }) => place[0] as string)), resultType: closureType.kind === "function" ? closureType.result : { kind: "unit" } });
        const parts = captures.map(({ place, mode, type }) => {
            const part = createTemporary(mode === "move" ? type : { kind: "reference", access: mode, target: type });
            const operation: Operation = mode === "move" ? { kind: isMovingType(type, types.structures) ? "move" : "copy", into: [part], place } : { kind: "borrow", into: [part], access: mode, place };

            return { part, operation };
        });

        return [...parts.map(({ operation }) => operation), { kind: "bundle", into, parts: parts.map(({ part }) => part) }];
    };

    // Lists the operations that put the value of the expression into `into`, in evaluation order.
    // A number needs no operation: it holds no reference, and nothing can conflict with it.
    const listOperations = (expression: Expression, into: Path): Operation[] => {
        switch (expression.kind) {
            case "literal":
                return [];
            case "add":
                return [expression.left, expression.right].flatMap((operand) => listOperations(operand, [createTemporary(intType)]));
            case "place": {
                const place = toPath(expression.place);
                const type = paths.getPathType(place);

                return [...listIndexOperations(expression.place), { kind: isMovingType(type, types.structures) ? "move" : "copy", into, place }];
            }
            case "borrow":
                return [...listIndexOperations(expression.place), { kind: "borrow", into, access: expression.access, place: toPath(expression.place) }];
            // A slice is a reference to the elements of a list.
            case "items":
                return [...listIndexOperations(expression.place), { kind: "borrow", into, access: expression.access, place: [...toPath(expression.place), "_"] }];
            case "box":
                return [...listOperations(expression.value, [...into, "box"]), { kind: "make", into }];
            // Each element goes into the same place `_`, next to the elements before it.
            case "list":
                return [
                    ...expression.elements.flatMap((element): Operation[] => {
                        const from = [createTemporary(paths.getPathType([...into, "_"]))];

                        return [...listOperations(element, from), { kind: "store", place: [...into, "_"], from, mode: "add" }];
                    }),
                    { kind: "make", into },
                ];
            case "replace": {
                const place = toPath(expression.place);
                const from = [createTemporary(paths.getPathType(place))];

                return [...listOperations(expression.value, from), ...listIndexOperations(expression.place), { kind: "take", into, place }, { kind: "store", place, from, mode: "fill" }];
            }
            case "structure":
                return [...expression.fields.flatMap((field) => listOperations(field.value, [...into, field.name])), { kind: "make", into }];
            case "variant":
                return [...listOperations(expression.value, [...into, expression.caseName]), { kind: "make", into }];
            case "call":
                return listCallOperations(expression, into);
            // If the call fails, there is no result. So the result counts as made only after the attempt.
            case "try":
                return [...listCallOperations(expression.call, into), { kind: "attempt" }, { kind: "make", into }];
            case "open":
            case "hidden":
                return [{ kind: "make", into }];
            case "create":
                throw new Error("internal: a new place outside a trusted function");
            case "size": {
                const place = toPath(expression.place);

                return [...listIndexOperations(expression.place), { kind: "borrow", into: [createTemporary({ kind: "reference", access: "read", target: paths.getPathType(place) })], access: "read", place }];
            }
            case "closure":
                return listClosureOperations(expression, into);
        }
    };

    const getDroppedType = (statement: Extract<Statement, { kind: "expression" }>): Type =>
        statement.value.kind === "call" ? (types.functions.get(statement.value.callee)?.resultType ?? { kind: "unit" }) : (statement.valueType ?? { kind: "unit" });

    // What an exit from a point inside a block ends there: the names of the block, and the statements deferred so far.
    type Frame = { names: string[]; deferred: Extract<Statement, { kind: "defer" }>[] };

    const listTemporaries = (operations: Operation[]): string[] => {
        const roots = operations.flatMap((operation) => {
            switch (operation.kind) {
                case "store":
                    return [operation.from[0], operation.place[0]];
                case "release":
                    return [operation.from[0]];
                case "create":
                    return [operation.into[0], operation.from[0]];
                default:
                    return "into" in operation ? [operation.into[0]] : [];
            }
        });

        return [...new Set(roots as string[])].filter((name) => name.startsWith("%"));
    };

    // `frames`: the blocks around the operations, from the outer one to the inner one. An error leaves all of them.
    const addOperations = (operations: Operation[], line: number, next: number, frames: Frame[]): number =>
        operations.reduceRight((successor, operation, index) => {
            if (operation.kind !== "attempt") {
                return addStep(operation, line, [successor]);
            }
            // The values that the statement has made so far are lost.
            const lost = listTemporaries(operations.slice(0, index));
            const failure = addStep({ kind: "end", names: lost }, line, [buildExit("error", frames, line, null)]);

            return addStep(operation, line, [successor, failure]);
        }, next);

    // `free` and `close` take the whole value out of the name, like a move.
    const buildRelease = (statement: Extract<Statement, { kind: "free" | "close" }>, next: number): number => {
        const from = [createTemporary(paths.getPathType([statement.name]))];

        return addOperations([{ kind: "move", into: from, place: [statement.name] }, { kind: "release", from }], statement.line, next, []);
    };

    // Deferred statements run in reverse order, before the names of the block end. `errdefer` runs only on an error.
    const buildBlockEnd = (kind: "normal" | "error", { names: ended, deferred }: Frame, line: number, next: number): number =>
        deferred.filter((statement) => kind === "error" || !statement.onError).reduce((successor, { statement }) => buildRelease(statement, successor), addStep({ kind: "end", names: ended }, line, [next]));

    // Leaves every block, from the inner one to the outer one. `result`: the temporary with the value of a `return`.
    const buildExit = (kind: "normal" | "error", frames: Frame[], line: number, result: string | null): number =>
        frames.reduce((next, frame) => buildBlockEnd(kind, frame, line, next), declaration ? addStep({ kind: "leave", result, promises: listPromises(result) }, line, []) : addStep({ kind: "junction" }, line, []));

    const listPromises = (result: string | null): SignaturePromise[] => {
        const signature = declaration as FunctionDeclaration;
        const listAllowed = (arrows: Arrow[]): Path[] => arrows.flatMap((arrow) => expandArrow(arrow, signature, paths)).map((place) => place.path);
        const references = listSignatureReferences(signature, paths)
            .filter(({ parameter }) => parameter !== null || result !== null)
            .map(({ parameter, relative, arrows }) => ({
                holder: parameter === null ? [result as string, ...relative] : [parameter, "*", ...relative],
                allowed: listAllowed(arrows),
                isNew: parameter === null,
                isFromCaptures: parameter === null && captured !== undefined,
                isForNewPlaces: false,
            }));
        const newPlaces = signature.parameters.flatMap((parameter) =>
            parameter.type.kind === "reference" ? paths.listHiddenPlaces(parameter.type.target).map((owner) => ({ holder: [parameter.name, "*", ...owner], allowed: listAllowed(selectArrows(parameter.arrows, owner)), isNew: false, isFromCaptures: false, isForNewPlaces: true })) : [],
        );

        return [...references, ...newPlaces];
    };

    // `outer`: the blocks around this one. `first`: names that the block has before its first statement.
    // `buildEnd` builds the normal end of the block.
    const buildScope = (statements: Statement[], outer: Frame[], first: string[], buildEnd: (frame: Frame) => number): number => {
        const frame: Frame = { names: [...first], deferred: [] };
        const before = statements.map((statement) => {
            const snapshot: Frame = { names: [...frame.names], deferred: [...frame.deferred] };
            if (statement.kind === "declare") {
                frame.names.push(statement.name);
            } else if (statement.kind === "defer") {
                frame.deferred.push(statement);
            }

            return snapshot;
        });

        return statements.reduceRight((next, statement, index) => (statement.kind === "defer" ? next : buildStatement(statement, next, [...outer, before[index] as Frame])), buildEnd(frame));
    };
    const buildBlock = (statements: Statement[], endLine: number, next: number, outer: Frame[], first: string[] = []): number =>
        buildScope(statements, outer, first, (frame) => buildBlockEnd("normal", frame, endLine, next));

    // A `return` evaluates the value, leaves every block, and gives the value to the caller.
    const buildReturn = (value: Expression | null, line: number, frames: Frame[]): number => {
        const result = createTemporary((declaration as FunctionDeclaration).resultType);

        return addOperations(value ? listOperations(value, [result]) : [], line, buildExit("normal", frames, line, result), frames);
    };

    const buildStatement = (statement: Statement, next: number, frames: Frame[]): number => {
        switch (statement.kind) {
            case "declare": {
                const { type } = types.names.get(statement.name) as NameInfo;
                const from = [createTemporary(type)];

                return addOperations([...listOperations(statement.value, from), { kind: "store", place: [statement.name], from, mode: "fill" }], statement.line, next, frames);
            }
            case "assign": {
                const place = toPath(statement.target);
                const from = [createTemporary(paths.getPathType(place))];

                return addOperations([...listOperations(statement.value, from), ...listIndexOperations(statement.target), { kind: "store", place, from, mode: "assign" }], statement.line, next, frames);
            }
            // The list may move its elements to a larger buffer. So `append` is a store into the place of all elements.
            case "append": {
                const place = [...toPath(statement.list), "_"];
                const from = [createTemporary(paths.getPathType(place))];

                return addOperations([...listOperations(statement.value, from), ...listIndexOperations(statement.list), { kind: "store", place, from, mode: "add" }], statement.line, next, frames);
            }
            // The loop keeps the slice or the list in a hidden name. Each iteration borrows an element, or takes one out.
            case "for": {
                const hidden = `@for${statement.id}`;
                const iterableType = paths.getPathType([hidden]);
                const from = [createTemporary(iterableType)];
                const element = [createTemporary(paths.getPathType([statement.binding]))];
                const bind: Operation = statement.drain
                    ? { kind: "take", into: element, place: [hidden, "_"] }
                    : { kind: "borrow", into: element, access: getAccess(iterableType as PointerType), place: [hidden, "[_]"] };
                const end = addStep({ kind: "end", names: [hidden], ...(statement.drain ? { emptied: hidden } : {}) }, statement.endLine, [next]);
                const head = addStep({ kind: "junction" }, statement.line, []);
                const body = buildBlock(statement.body, statement.endLine, head, [...frames, { names: [hidden], deferred: [] }], [statement.binding]);
                (steps[head] as Step).successors = [addOperations([bind, { kind: "store", place: [statement.binding], from: element, mode: "fill" }], statement.line, body, frames), end];

                return addOperations([...listOperations(statement.iterable, from), { kind: "store", place: [hidden], from, mode: "fill" }], statement.line, head, frames);
            }
            case "expression": {
                const dropped = createTemporary(getDroppedType(statement));

                return addOperations([...listOperations(statement.value, [dropped]), { kind: "end", names: [dropped] }], statement.line, next, frames);
            }
            case "block":
                return buildBlock(statement.body, statement.endLine, next, frames);
            case "if": {
                const then = buildBlock(statement.then, statement.thenEndLine, next, frames);
                const otherwise = statement.otherwise ? buildBlock(statement.otherwise, statement.otherwiseEndLine, next, frames) : next;

                return addStep({ kind: "junction" }, statement.line, [then, otherwise]);
            }
            case "while": {
                const head = addStep({ kind: "junction" }, statement.line, []);
                (steps[head] as Step).successors = [buildBlock(statement.body, statement.endLine, head, frames), next];

                return head;
            }
            // Each arm borrows the payload of its case. Every arm is possible.
            case "match": {
                const place = toPath(statement.place);
                const arms = statement.arms.map((arm) => {
                    const bindingType = paths.getPathType([arm.binding]);
                    const from = [createTemporary(bindingType)];
                    const body = buildBlock(arm.body, arm.endLine, next, frames, [arm.binding]);

                    return addOperations([{ kind: "borrow", into: from, access: statement.access, place: [...place, arm.caseName] }, { kind: "store", place: [arm.binding], from, mode: "fill" }], arm.line, body, frames);
                });

                return addOperations(listIndexOperations(statement.place), statement.line, addStep({ kind: "junction" }, statement.line, arms), frames);
            }
            case "return":
                return buildReturn(statement.value, statement.line, frames);
            case "fail":
                return buildExit("error", frames, statement.line, null);
            case "free":
            case "close":
                return buildRelease(statement, next);
            case "defer":
                throw new Error("internal: a `defer` belongs to the end of its block");
        }
    };

    const lastLine = body.reduce((line, statement) => Math.max(line, statement.line), 0);
    if (!declaration) {
        const entry = buildScope(body, [], [], (frame) => buildExit("normal", [frame], lastLine, null));

        return { entry, steps, names, paths, closures };
    }
    const entry = buildScope(body, [], declaration.parameters.map((parameter) => parameter.name), (frame) => buildReturn(declaration.result, declaration.result ? declaration.resultLine : declaration.endLine, [frame]));

    return { entry, steps, names, paths, closures };
}
