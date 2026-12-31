const std = @import("std");
const expect = @import("testing").expect;
const getMainBlock = @import("testing").getMainBlock;
const setupNodeTypeAnalyzerFixture = @import("testing").setupNodeTypeAnalyzerFixture;

pub const NodeTypeAnalyzer = struct {
    pub const analyzeProgram = struct {
        pub const unions = struct {
            pub const definitions = struct {
                test "creates a union type with one payload type per case" {
                    const source =
                        \\item Result = union { None, Some: i64 };
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                    const resolved_program = fixture.resolved_program;
                    const union_definition_node = resolved_program.program.modules[0].items[0];
                    const union_symbol_id = resolved_program.symbol_id_by_node_id.get(union_definition_node.id) orelse unreachable;

                    const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    const union_type_id = result.type_id_by_symbol_id.get(union_symbol_id) orelse unreachable;
                    try expect(result.type_store.getType(union_type_id)).toMatch(.{ .@"union" = .{ .cases = .{
                        .{ .type_id = result.type_store.unit_type_id },
                        .{ .type_id = result.type_store.getIntegerTypeId(.i64) },
                    } } });
                }

                test "creates a constructor type per case that points back to its union and case index" {
                    const source =
                        \\item Result = union { None, Some: i64 };
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                    const union_symbol_id = fixture.resolved_program.symbol_id_by_node_id.get(fixture.resolved_program.program.modules[0].items[0].id) orelse unreachable;

                    const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    const union_type_id = result.type_id_by_symbol_id.get(union_symbol_id) orelse unreachable;
                    const union_type = result.type_store.getType(union_type_id).@"union";
                    try expect(result.type_store.getType(union_type.cases[0].constructor_type_id)).toMatch(.{
                        .union_constructor = .{ .union_type_id = union_type_id, .case_index = 0 },
                    });
                    try expect(result.type_store.getType(union_type.cases[1].constructor_type_id)).toMatch(.{
                        .union_constructor = .{ .union_type_id = union_type_id, .case_index = 1 },
                    });
                }

                test "resolves a case payload that references a structure defined later" {
                    const source =
                        \\item Event = union { Click: Point };
                        \\item Point = structure { x: i64; y: i64; };
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                    const module = fixture.resolved_program.program.modules[0];
                    const union_symbol_id = fixture.resolved_program.symbol_id_by_node_id.get(module.items[0].id) orelse unreachable;
                    const structure_symbol_id = fixture.resolved_program.symbol_id_by_node_id.get(module.items[1].id) orelse unreachable;

                    const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    const union_type_id = result.type_id_by_symbol_id.get(union_symbol_id) orelse unreachable;
                    const structure_type_id = result.type_id_by_symbol_id.get(structure_symbol_id) orelse unreachable;
                    try expect(result.type_store.getType(union_type_id)).toMatch(.{ .@"union" = .{ .cases = .{
                        .{ .type_id = structure_type_id },
                    } } });
                }
            };

            pub const qualified_cases = struct {
                test "types a unit case as the union when it is not called" {
                    const source =
                        \\item Result = union { None, Some: i64 };
                        \\item main(): unit = {
                        \\    val result = Result.None;
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                    const resolved_program = fixture.resolved_program;
                    const module = resolved_program.program.modules[0];
                    const union_definition_node = module.items[0];
                    const union_symbol_id = resolved_program.symbol_id_by_node_id.get(union_definition_node.id) orelse unreachable;
                    const result_binding_node = getMainBlock(&module).statements[0];
                    const result_symbol_id = resolved_program.symbol_id_by_node_id.get(result_binding_node.id) orelse unreachable;
                    const union_case_node = result_binding_node.kind.binding_declaration.value;

                    const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    const union_type_id = result.type_id_by_symbol_id.get(union_symbol_id) orelse unreachable;
                    const result_type_id = result.type_id_by_symbol_id.get(result_symbol_id) orelse unreachable;
                    try expect(result_type_id).toMatch(union_type_id);
                    const union_case_node_type_id = result.type_id_by_node_id.get(union_case_node.id) orelse unreachable;
                    try expect(union_case_node_type_id).toMatch(union_type_id);
                }

                test "records a base case access with the case index when a unit case is not called" {
                    const source =
                        \\item Result = union { Some: i64, None };
                        \\item main(): unit = {
                        \\    val result = Result.None;
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                    const union_case_node = getMainBlock(&fixture.resolved_program.program.modules[0]).statements[0].kind.binding_declaration.value;

                    const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    try expect(result.member_access_by_node_id.get(union_case_node.id).?).toMatch(.{ .union_type_base_case_access = .{ .case_index = 1 } });
                }

                test "rejects an assignment to a unit case" {
                    const source =
                        \\item Result = union { Some: i64, None };
                        \\item main(): unit = {
                        \\    Result.None = Result.None;
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                    const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    try expect(result).toBeError(error.DiagnosticsEmitted);
                    try expect(fixture.diagnostic_store.items()).toMatch(.{
                        .{ .message = "cannot assign to a union case" },
                    });
                }

                test "types a unit case construction as the union" {
                    const source =
                        \\item Result = union { None, Some: i64 };
                        \\item main(): unit = {
                        \\    val result = Result.None(unit);
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                    const resolved_program = fixture.resolved_program;
                    const module = resolved_program.program.modules[0];
                    const union_definition_node = module.items[0];
                    const union_symbol_id = resolved_program.symbol_id_by_node_id.get(union_definition_node.id) orelse unreachable;
                    const result_binding_node = getMainBlock(&module).statements[0];
                    const result_symbol_id = resolved_program.symbol_id_by_node_id.get(result_binding_node.id) orelse unreachable;
                    const union_case_node = result_binding_node.kind.binding_declaration.value;

                    const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program) catch |err| switch (err) {
                        error.DiagnosticsEmitted => {
                            std.debug.print("error: {s}\n", .{fixture.diagnostic_store.items()[0].message});
                            return err;
                        },
                        else => unreachable,
                    };

                    const union_type_id = result.type_id_by_symbol_id.get(union_symbol_id) orelse unreachable;
                    const result_type_id = result.type_id_by_symbol_id.get(result_symbol_id) orelse unreachable;
                    try expect(result_type_id).toMatch(union_type_id);
                    const union_case_node_type_id = result.type_id_by_node_id.get(union_case_node.id) orelse unreachable;
                    try expect(union_case_node_type_id).toMatch(union_type_id);
                }

                test "types a payload case construction as the union" {
                    const source =
                        \\item Result = union { None, Some: i64 };
                        \\item main(): unit = {
                        \\    val result = Result.Some(3);
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                    const resolved_program = fixture.resolved_program;
                    const module = resolved_program.program.modules[0];
                    const union_definition_node = module.items[0];
                    const union_symbol_id = resolved_program.symbol_id_by_node_id.get(union_definition_node.id) orelse unreachable;
                    const result_binding_node = getMainBlock(&module).statements[0];
                    const result_symbol_id = resolved_program.symbol_id_by_node_id.get(result_binding_node.id) orelse unreachable;
                    const union_case_node = result_binding_node.kind.binding_declaration.value;

                    const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    const union_type_id = result.type_id_by_symbol_id.get(union_symbol_id) orelse unreachable;
                    const result_type_id = result.type_id_by_symbol_id.get(result_symbol_id) orelse unreachable;
                    try expect(result_type_id).toMatch(union_type_id);
                    const union_case_node_type_id = result.type_id_by_node_id.get(union_case_node.id) orelse unreachable;
                    try expect(union_case_node_type_id).toMatch(union_type_id);
                }

                test "rejects a union type when it is used as a value" {
                    const source =
                        \\item Result = union { None, Some: i64 };
                        \\item main(): unit = {
                        \\    val result = Result;
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                    const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    try expect(result).toBeError(error.DiagnosticsEmitted);
                    try expect(fixture.diagnostic_store.items()).toMatch(.{
                        .{ .message = "'Result' is a type and cannot be used as a value" },
                    });
                }

                test "rejects a payload case when it is not called" {
                    const source =
                        \\item Result = union { None, Some: i64 };
                        \\item main(): unit = {
                        \\    val result = Result.Some;
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                    const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    try expect(result).toBeError(error.DiagnosticsEmitted);
                    try expect(fixture.diagnostic_store.items()).toMatch(.{
                        .{ .message = "union constructors can only be called" },
                    });
                }

                test "rejects a payload case construction when it has no argument" {
                    const source =
                        \\item Result = union { None, Some: i64 };
                        \\item main(): unit = {
                        \\    val result = Result.Some();
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                    const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    try expect(result).toBeError(error.DiagnosticsEmitted);
                    try expect(fixture.diagnostic_store.items()).toMatch(.{
                        .{ .message = "union construction expects 1 argument, found 0" },
                    });
                }

                test "rejects a unit case construction when it has no argument" {
                    const source =
                        \\item Result = union { None, Some: i64 };
                        \\item main(): unit = {
                        \\    val result = Result.None();
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                    const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    try expect(result).toBeError(error.DiagnosticsEmitted);
                    try expect(fixture.diagnostic_store.items()).toMatch(.{
                        .{ .message = "union construction expects 1 argument, found 0" },
                    });
                }

                test "rejects a payload case construction when the argument does not match the payload type" {
                    const source =
                        \\item Result = union { None, Some: i64 };
                        \\item main(): unit = {
                        \\    val result = Result.Some(true);
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                    const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    try expect(result).toBeError(error.DiagnosticsEmitted);
                    try expect(fixture.diagnostic_store.items()).toMatch(.{
                        .{ .message = "union construction expects i64, found boolean" },
                    });
                }

                test "rejects a unit case construction when the argument is not unit" {
                    const source =
                        \\item Result = union { None, Some: i64 };
                        \\item main(): unit = {
                        \\    val result = Result.None(true);
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                    const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    try expect(result).toBeError(error.DiagnosticsEmitted);
                    try expect(fixture.diagnostic_store.items()).toMatch(.{
                        .{ .message = "union construction expects unit, found boolean" },
                    });
                }

                test "types the callee of a payload case construction as the case constructor" {
                    const source =
                        \\item Result = union { None, Some: i64 };
                        \\item main(): unit = {
                        \\    val result = Result.Some(3);
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                    const module = fixture.resolved_program.program.modules[0];
                    const union_symbol_id = fixture.resolved_program.symbol_id_by_node_id.get(module.items[0].id) orelse unreachable;
                    const callee_node = getMainBlock(&module).statements[0].kind.binding_declaration.value.kind.call_expression.callee;

                    const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    const union_type_id = result.type_id_by_symbol_id.get(union_symbol_id) orelse unreachable;
                    const union_type = result.type_store.getType(union_type_id).@"union";
                    const callee_type_id = result.type_id_by_node_id.get(callee_node.id) orelse unreachable;
                    try expect(callee_type_id).toMatch(union_type.cases[1].constructor_type_id);
                }

                test "rejects a member when the union has no case or function with that name" {
                    const source =
                        \\item Result = union { None, Some: i64 };
                        \\item main(): unit = {
                        \\    val result = Result.Nope;
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                    const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    try expect(result).toBeError(error.DiagnosticsEmitted);
                    try expect(fixture.diagnostic_store.items()).toMatch(.{
                        .{ .message = "no function or case named 'Nope' exists on union type 'Result'" },
                    });
                }

                test "rejects a payload case when it reaches the callee through an if branch" {
                    const source =
                        \\item Result = union { None, Some: i64 };
                        \\item main(): unit = {
                        \\    val result = (if true { Result.Some } else { Result.Some })(1);
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                    const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    try expect(result).toBeError(error.DiagnosticsEmitted);
                    try expect(fixture.diagnostic_store.items()).toMatch(.{
                        .{ .message = "union constructors can only be called" },
                    });
                }
            };

            pub const implicit_cases = struct {
                test "types a unit case construction as the union" {
                    const source =
                        \\item Result = union { None, Some: i64 };
                        \\item main(): unit = {
                        \\    val result: Result = .None(unit);
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                    const resolved_program = fixture.resolved_program;
                    const module = resolved_program.program.modules[0];
                    const union_definition_node = module.items[0];
                    const union_symbol_id = resolved_program.symbol_id_by_node_id.get(union_definition_node.id) orelse unreachable;
                    const result_binding_node = getMainBlock(&module).statements[0];
                    const result_symbol_id = resolved_program.symbol_id_by_node_id.get(result_binding_node.id) orelse unreachable;
                    const union_case_node = result_binding_node.kind.binding_declaration.value;

                    const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program) catch |err| switch (err) {
                        error.DiagnosticsEmitted => {
                            std.debug.print("error: {s}\n", .{fixture.diagnostic_store.items()[0].message});
                            return err;
                        },
                        else => unreachable,
                    };

                    const union_type_id = result.type_id_by_symbol_id.get(union_symbol_id) orelse unreachable;
                    const result_type_id = result.type_id_by_symbol_id.get(result_symbol_id) orelse unreachable;
                    try expect(result_type_id).toMatch(union_type_id);
                    const union_case_node_type_id = result.type_id_by_node_id.get(union_case_node.id) orelse unreachable;
                    try expect(union_case_node_type_id).toMatch(union_type_id);
                }

                test "types a unit case as the union when it is not called" {
                    const source =
                        \\item Result = union { None, Some: i64 };
                        \\item main(): unit = {
                        \\    val result: Result = .None;
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                    const resolved_program = fixture.resolved_program;
                    const module = resolved_program.program.modules[0];
                    const union_definition_node = module.items[0];
                    const union_symbol_id = resolved_program.symbol_id_by_node_id.get(union_definition_node.id) orelse unreachable;
                    const result_binding_node = getMainBlock(&module).statements[0];
                    const result_symbol_id = resolved_program.symbol_id_by_node_id.get(result_binding_node.id) orelse unreachable;
                    const union_case_node = result_binding_node.kind.binding_declaration.value;

                    const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    const union_type_id = result.type_id_by_symbol_id.get(union_symbol_id) orelse unreachable;
                    const result_type_id = result.type_id_by_symbol_id.get(result_symbol_id) orelse unreachable;
                    try expect(result_type_id).toMatch(union_type_id);
                    const union_case_node_type_id = result.type_id_by_node_id.get(union_case_node.id) orelse unreachable;
                    try expect(union_case_node_type_id).toMatch(union_type_id);
                }

                test "records a base case access with the case index when a unit case is not called" {
                    const source =
                        \\item Result = union { Some: i64, None };
                        \\item main(): unit = {
                        \\    val result: Result = .None;
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                    const union_case_node = getMainBlock(&fixture.resolved_program.program.modules[0]).statements[0].kind.binding_declaration.value;

                    const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    try expect(result.member_access_by_node_id.get(union_case_node.id).?).toMatch(.{ .union_type_base_case_access = .{ .case_index = 1 } });
                }

                test "types a payload case construction as the union" {
                    const source =
                        \\item Result = union { None, Some: i64 };
                        \\item main(): unit = {
                        \\    val result: Result = .Some(3);
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                    const resolved_program = fixture.resolved_program;
                    const module = resolved_program.program.modules[0];
                    const union_definition_node = module.items[0];
                    const union_symbol_id = resolved_program.symbol_id_by_node_id.get(union_definition_node.id) orelse unreachable;
                    const result_binding_node = getMainBlock(&module).statements[0];
                    const result_symbol_id = resolved_program.symbol_id_by_node_id.get(result_binding_node.id) orelse unreachable;
                    const union_case_node = result_binding_node.kind.binding_declaration.value;

                    const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    const union_type_id = result.type_id_by_symbol_id.get(union_symbol_id) orelse unreachable;
                    const result_type_id = result.type_id_by_symbol_id.get(result_symbol_id) orelse unreachable;
                    try expect(result_type_id).toMatch(union_type_id);
                    const union_case_node_type_id = result.type_id_by_node_id.get(union_case_node.id) orelse unreachable;
                    try expect(union_case_node_type_id).toMatch(union_type_id);
                }

                test "rejects a payload case when it is not called" {
                    const source =
                        \\item Result = union { None, Some: i64 };
                        \\item main(): unit = {
                        \\    val result: Result = .Some;
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                    const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    try expect(result).toBeError(error.DiagnosticsEmitted);
                    try expect(fixture.diagnostic_store.items()).toMatch(.{
                        .{ .message = "union constructors can only be called" },
                    });
                }

                test "rejects a payload case construction when it has no argument" {
                    const source =
                        \\item Result = union { None, Some: i64 };
                        \\item main(): unit = {
                        \\    val result: Result = .Some();
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                    const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    try expect(result).toBeError(error.DiagnosticsEmitted);
                    try expect(fixture.diagnostic_store.items()).toMatch(.{
                        .{ .message = "union construction expects 1 argument, found 0" },
                    });
                }

                test "rejects a unit case construction when it has no argument" {
                    const source =
                        \\item Result = union { None, Some: i64 };
                        \\item main(): unit = {
                        \\    val result: Result = .None();
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                    const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    try expect(result).toBeError(error.DiagnosticsEmitted);
                    try expect(fixture.diagnostic_store.items()).toMatch(.{
                        .{ .message = "union construction expects 1 argument, found 0" },
                    });
                }

                test "rejects a payload case construction when the argument does not match the payload type" {
                    const source =
                        \\item Result = union { None, Some: i64 };
                        \\item main(): unit = {
                        \\    val result: Result = .Some(true);
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                    const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    try expect(result).toBeError(error.DiagnosticsEmitted);
                    try expect(fixture.diagnostic_store.items()).toMatch(.{
                        .{ .message = "union construction expects i64, found boolean" },
                    });
                }

                test "rejects a unit case construction when the argument is not unit" {
                    const source =
                        \\item Result = union { None, Some: i64 };
                        \\item main(): unit = {
                        \\    val result: Result = .None(true);
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                    const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    try expect(result).toBeError(error.DiagnosticsEmitted);
                    try expect(fixture.diagnostic_store.items()).toMatch(.{
                        .{ .message = "union construction expects unit, found boolean" },
                    });
                }

                test "rejects a member when the union has no case or function with that name" {
                    const source =
                        \\item Result = union { None, Some: i64 };
                        \\item main(): unit = {
                        \\    val result: Result = .Nope;
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                    const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    try expect(result).toBeError(error.DiagnosticsEmitted);
                    try expect(fixture.diagnostic_store.items()).toMatch(.{
                        .{ .message = "no function or case named 'Nope' exists on union type 'Result'" },
                    });
                }
            };

            pub const expected_types = struct {
                test "resolves an implicit case against the parameter type when it is an argument" {
                    const source =
                        \\item Result = union {
                        \\    Some: i64,
                        \\};
                        \\item asValue(result: Result): i64 = 1;
                        \\item main(): unit = {
                        \\    var result = asValue(.Some(1));
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                    const result_symbol_id = fixture.resolved_program.symbol_id_by_node_id.get(getMainBlock(&fixture.resolved_program.program.modules[0]).statements[0].id) orelse unreachable;

                    const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    const result_type_id = result.type_id_by_symbol_id.get(result_symbol_id) orelse unreachable;
                    try expect(result_type_id).toMatch(result.type_store.getIntegerTypeId(.i64));
                }

                test "resolves an implicit case against the return type when it is a function body" {
                    const source =
                        \\item Result = union { None, Some: i64 };
                        \\item make(): Result = .Some(1);
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                    const module = fixture.resolved_program.program.modules[0];
                    const union_symbol_id = fixture.resolved_program.symbol_id_by_node_id.get(module.items[0].id) orelse unreachable;
                    const body_node = module.items[1].kind.item_definition.definition.function.body_expression;

                    const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    const union_type_id = result.type_id_by_symbol_id.get(union_symbol_id) orelse unreachable;
                    const body_type_id = result.type_id_by_node_id.get(body_node.id) orelse unreachable;
                    try expect(body_type_id).toMatch(union_type_id);
                }

                test "resolves an implicit case against the return type when it is a return value" {
                    const source =
                        \\item Result = union { None, Some: i64 };
                        \\item make(): Result = { return .None; };
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                    const module = fixture.resolved_program.program.modules[0];
                    const union_symbol_id = fixture.resolved_program.symbol_id_by_node_id.get(module.items[0].id) orelse unreachable;
                    const body_node = module.items[1].kind.item_definition.definition.function.body_expression;
                    const return_value_node = body_node.kind.block.statements[0].kind.return_statement.value orelse unreachable;

                    const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    const union_type_id = result.type_id_by_symbol_id.get(union_symbol_id) orelse unreachable;
                    const return_value_type_id = result.type_id_by_node_id.get(return_value_node.id) orelse unreachable;
                    try expect(return_value_type_id).toMatch(union_type_id);
                }

                test "resolves implicit cases against the expected type when they are if branches" {
                    const source =
                        \\item Result = union { None, Some: i64 };
                        \\item main(): unit = {
                        \\    val result: Result = if true { .Some(1) } else { .None };
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                    const module = fixture.resolved_program.program.modules[0];
                    const union_symbol_id = fixture.resolved_program.symbol_id_by_node_id.get(module.items[0].id) orelse unreachable;
                    const if_node = getMainBlock(&module).statements[0].kind.binding_declaration.value;

                    const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    const union_type_id = result.type_id_by_symbol_id.get(union_symbol_id) orelse unreachable;
                    const if_type_id = result.type_id_by_node_id.get(if_node.id) orelse unreachable;
                    try expect(if_type_id).toMatch(union_type_id);
                }

                test "resolves an implicit case against the expected type when it is a block result" {
                    const source =
                        \\item Result = union { None, Some: i64 };
                        \\item main(): unit = {
                        \\    val result: Result = { .None };
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                    const module = fixture.resolved_program.program.modules[0];
                    const union_symbol_id = fixture.resolved_program.symbol_id_by_node_id.get(module.items[0].id) orelse unreachable;
                    const block_node = getMainBlock(&module).statements[0].kind.binding_declaration.value;

                    const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    const union_type_id = result.type_id_by_symbol_id.get(union_symbol_id) orelse unreachable;
                    const block_type_id = result.type_id_by_node_id.get(block_node.id) orelse unreachable;
                    try expect(block_type_id).toMatch(union_type_id);
                }

                test "resolves an implicit case against the binding type when it is assigned" {
                    const source =
                        \\item Result = union { None, Some: i64 };
                        \\item main(): unit = {
                        \\    var result: Result = .None;
                        \\    result = .Some(2);
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                    const module = fixture.resolved_program.program.modules[0];
                    const union_symbol_id = fixture.resolved_program.symbol_id_by_node_id.get(module.items[0].id) orelse unreachable;
                    const assigned_value_node = getMainBlock(&module).statements[1].kind.assignment_statement.value;

                    const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    const union_type_id = result.type_id_by_symbol_id.get(union_symbol_id) orelse unreachable;
                    const assigned_value_type_id = result.type_id_by_node_id.get(assigned_value_node.id) orelse unreachable;
                    try expect(assigned_value_type_id).toMatch(union_type_id);
                }

                test "resolves an implicit case against the payload type when it is a construction argument" {
                    const source =
                        \\item Inner = union { None, Some: i64 };
                        \\item Outer = union { Wrap: Inner };
                        \\item main(): unit = {
                        \\    val outer = Outer.Wrap(.Some(1));
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                    const module = fixture.resolved_program.program.modules[0];
                    const inner_symbol_id = fixture.resolved_program.symbol_id_by_node_id.get(module.items[0].id) orelse unreachable;
                    const outer_symbol_id = fixture.resolved_program.symbol_id_by_node_id.get(module.items[1].id) orelse unreachable;
                    const outer_binding_symbol_id = fixture.resolved_program.symbol_id_by_node_id.get(getMainBlock(&module).statements[0].id) orelse unreachable;
                    const argument_node = &getMainBlock(&module).statements[0].kind.binding_declaration.value.kind.call_expression.arguments[0];

                    const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    const inner_type_id = result.type_id_by_symbol_id.get(inner_symbol_id) orelse unreachable;
                    const outer_type_id = result.type_id_by_symbol_id.get(outer_symbol_id) orelse unreachable;
                    try expect(result.type_id_by_symbol_id.get(outer_binding_symbol_id) orelse unreachable).toMatch(outer_type_id);
                    try expect(result.type_id_by_node_id.get(argument_node.id) orelse unreachable).toMatch(inner_type_id);
                }

                test "resolves an anonymous structure literal against the payload type when it is a construction argument" {
                    const source =
                        \\item Point = structure { x: i64; y: i64; };
                        \\item Event = union { Click: Point };
                        \\item main(): unit = {
                        \\    val event: Event = .Click(.{ x = 1, y = 2 });
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                    const module = fixture.resolved_program.program.modules[0];
                    const structure_symbol_id = fixture.resolved_program.symbol_id_by_node_id.get(module.items[0].id) orelse unreachable;
                    const argument_node = &getMainBlock(&module).statements[0].kind.binding_declaration.value.kind.call_expression.arguments[0];

                    const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    const structure_type_id = result.type_id_by_symbol_id.get(structure_symbol_id) orelse unreachable;
                    try expect(result.type_id_by_node_id.get(argument_node.id) orelse unreachable).toMatch(structure_type_id);
                }

                test "resolves implicit cases against the element type when they are array elements" {
                    const source =
                        \\item Result = union { None, Some: i64 };
                        \\item main(): unit = {
                        \\    val results: [2]Result = [.Some(1), .None];
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                    const module = fixture.resolved_program.program.modules[0];
                    const union_symbol_id = fixture.resolved_program.symbol_id_by_node_id.get(module.items[0].id) orelse unreachable;
                    const element_nodes = getMainBlock(&module).statements[0].kind.binding_declaration.value.kind.array_literal.elements;

                    const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    const union_type_id = result.type_id_by_symbol_id.get(union_symbol_id) orelse unreachable;
                    try expect(.{
                        result.type_id_by_node_id.get(element_nodes[0].id) orelse unreachable,
                        result.type_id_by_node_id.get(element_nodes[1].id) orelse unreachable,
                    }).toMatch(.{ union_type_id, union_type_id });
                }

                test "resolves an implicit case against the first element type when the array has no expected type" {
                    const source =
                        \\item Result = union { None, Some: i64 };
                        \\item main(): unit = {
                        \\    val results = [Result.Some(1), .None];
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                    const module = fixture.resolved_program.program.modules[0];
                    const union_symbol_id = fixture.resolved_program.symbol_id_by_node_id.get(module.items[0].id) orelse unreachable;
                    const implicit_case_node = &getMainBlock(&module).statements[0].kind.binding_declaration.value.kind.array_literal.elements[1];

                    const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    const union_type_id = result.type_id_by_symbol_id.get(union_symbol_id) orelse unreachable;
                    try expect(result.type_id_by_node_id.get(implicit_case_node.id) orelse unreachable).toMatch(union_type_id);
                }

                test "resolves an implicit case against the first arm type when the match has no expected type" {
                    const source =
                        \\item Result = union { None, Some: i64 };
                        \\item main(): unit = {
                        \\    val result = match 1 {
                        \\        1 => Result.None,
                        \\        2 => .Some(1),
                        \\        else => Result.None,
                        \\    };
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                    const module = fixture.resolved_program.program.modules[0];
                    const union_symbol_id = fixture.resolved_program.symbol_id_by_node_id.get(module.items[0].id) orelse unreachable;
                    const implicit_case_node = getMainBlock(&module).statements[0].kind.binding_declaration.value.kind.match_expression.arms[1].body_expression;

                    const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    const union_type_id = result.type_id_by_symbol_id.get(union_symbol_id) orelse unreachable;
                    try expect(result.type_id_by_node_id.get(implicit_case_node.id) orelse unreachable).toMatch(union_type_id);
                }

                test "resolves an implicit case against the first arm type when it is the else arm" {
                    const source =
                        \\item Result = union { None, Some: i64 };
                        \\item main(): unit = {
                        \\    val result = match 1 {
                        \\        1 => Result.None,
                        \\        else => .Some(1),
                        \\    };
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                    const module = fixture.resolved_program.program.modules[0];
                    const union_symbol_id = fixture.resolved_program.symbol_id_by_node_id.get(module.items[0].id) orelse unreachable;
                    const else_arm_node = getMainBlock(&module).statements[0].kind.binding_declaration.value.kind.match_expression.else_arm_expression orelse unreachable;

                    const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    const union_type_id = result.type_id_by_symbol_id.get(union_symbol_id) orelse unreachable;
                    try expect(result.type_id_by_node_id.get(else_arm_node.id) orelse unreachable).toMatch(union_type_id);
                }

                test "resolves an implicit case against the then branch type when it is the else branch" {
                    const source =
                        \\item Result = union { None, Some: i64 };
                        \\item main(): unit = {
                        \\    val result = if true { Result.None } else { .Some(1) };
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                    const module = fixture.resolved_program.program.modules[0];
                    const union_symbol_id = fixture.resolved_program.symbol_id_by_node_id.get(module.items[0].id) orelse unreachable;
                    const else_block_node = getMainBlock(&module).statements[0].kind.binding_declaration.value.kind.if_expression.else_block;

                    const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    const union_type_id = result.type_id_by_symbol_id.get(union_symbol_id) orelse unreachable;
                    try expect(result.type_id_by_node_id.get(else_block_node.id) orelse unreachable).toMatch(union_type_id);
                }

                test "rejects an implicit case when it is the first element of an array without an expected type" {
                    const source =
                        \\item Result = union { None, Some: i64 };
                        \\item main(): unit = {
                        \\    val results = [.None, Result.Some(1)];
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                    const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    try expect(result).toBeError(error.DiagnosticsEmitted);
                    try expect(fixture.diagnostic_store.items()).toMatch(.{
                        .{ .message = "cannot infer the type of an implicit member expression without an expected type" },
                    });
                }

                test "rejects a compound assignment when the target is a union and the value is an implicit case" {
                    const source =
                        \\item Result = union { None, Some: i64 };
                        \\item main(): unit = {
                        \\    var result = Result.None;
                        \\    result += .Some(1);
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                    const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    try expect(result).toBeError(error.DiagnosticsEmitted);
                    try expect(fixture.diagnostic_store.items()).toMatch(.{
                        .{ .message = "no binary operator rules exist for left operand type Result" },
                    });
                }

                test "rejects an implicit case when the expected type is not a union" {
                    const source =
                        \\item Result = union { None, Some: i64 };
                        \\item main(): unit = {
                        \\    val result: i64 = .Some(1);
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                    const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    try expect(result).toBeError(error.DiagnosticsEmitted);
                    try expect(fixture.diagnostic_store.items()).toMatch(.{
                        .{ .message = "implicit member expressions can only be used when the expected type is a union, found 'i64'" },
                    });
                }
            };

            pub const static_functions = struct {
                test "records a type function access with its union and function" {
                    const source =
                        \\item Result = union {
                        \\    None,
                        \\    Some: i64,
                        \\    item fromNumber(number: i64): Result = .Some(number);
                        \\};
                        \\item main(): unit = {
                        \\    val result = Result.fromNumber(1);
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                    const union_symbol_id = fixture.resolved_program.symbol_id_by_node_id.get(fixture.resolved_program.program.modules[0].items[0].id) orelse unreachable;
                    const from_number_symbol_id = fixture.resolved_program.symbol_table.getSymbol(union_symbol_id).kind.@"union".function_symbol_ids[0];
                    const callee = getMainBlock(&fixture.resolved_program.program.modules[0]).statements[0].kind.binding_declaration.value.kind.call_expression.callee;

                    const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    try expect(result.member_access_by_node_id.get(callee.id) orelse unreachable).toMatch(.{ .type_function_access = .{ .owner_symbol_id = union_symbol_id, .function_symbol_id = from_number_symbol_id } });
                }

                test "records a type function access with its union and function when it is an implicit member" {
                    const source =
                        \\item Result = union {
                        \\    None,
                        \\    Some: i64,
                        \\    item fromNumber(number: i64): Result = .Some(number);
                        \\};
                        \\item main(): unit = {
                        \\    val result: Result = .fromNumber(1);
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                    const union_symbol_id = fixture.resolved_program.symbol_id_by_node_id.get(fixture.resolved_program.program.modules[0].items[0].id) orelse unreachable;
                    const from_number_symbol_id = fixture.resolved_program.symbol_table.getSymbol(union_symbol_id).kind.@"union".function_symbol_ids[0];
                    const callee = getMainBlock(&fixture.resolved_program.program.modules[0]).statements[0].kind.binding_declaration.value.kind.call_expression.callee;

                    const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    try expect(result.member_access_by_node_id.get(callee.id) orelse unreachable).toMatch(.{ .type_function_access = .{ .owner_symbol_id = union_symbol_id, .function_symbol_id = from_number_symbol_id } });
                }

                test "types a qualified static function call as the return type when the function returns the union" {
                    const source =
                        \\item Result = union {
                        \\    None,
                        \\    Some: i64,
                        \\    item fromFlag(value: boolean): Result = .Some(if value { 1 } else { 0 });
                        \\};
                        \\item main(): unit = {
                        \\    val result = Result.fromFlag(true);
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                    const union_symbol_id = fixture.resolved_program.symbol_id_by_node_id.get(fixture.resolved_program.program.modules[0].items[0].id) orelse unreachable;
                    const result_symbol_id = fixture.resolved_program.symbol_id_by_node_id.get(getMainBlock(&fixture.resolved_program.program.modules[0]).statements[0].id) orelse unreachable;

                    const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    const union_type_id = result.type_id_by_symbol_id.get(union_symbol_id) orelse unreachable;
                    const result_type_id = result.type_id_by_symbol_id.get(result_symbol_id) orelse unreachable;
                    try expect(result_type_id).toMatch(union_type_id);
                }

                test "resolves an implicit member to a static function of the expected union" {
                    const source =
                        \\item Result = union {
                        \\    None,
                        \\    Some: i64,
                        \\    item fromFlag(value: boolean): Result = .Some(if value { 1 } else { 0 });
                        \\};
                        \\item main(): unit = {
                        \\    val result: Result = .fromFlag(true);
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                    const union_symbol_id = fixture.resolved_program.symbol_id_by_node_id.get(fixture.resolved_program.program.modules[0].items[0].id) orelse unreachable;
                    const result_symbol_id = fixture.resolved_program.symbol_id_by_node_id.get(getMainBlock(&fixture.resolved_program.program.modules[0]).statements[0].id) orelse unreachable;

                    const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    const union_type_id = result.type_id_by_symbol_id.get(union_symbol_id) orelse unreachable;
                    const result_type_id = result.type_id_by_symbol_id.get(result_symbol_id) orelse unreachable;
                    try expect(result_type_id).toMatch(union_type_id);
                }

                test "types a qualified static function call as the return type when the function returns another type" {
                    const source =
                        \\item Result = union {
                        \\    None,
                        \\    Some: i64,
                        \\    item getValue(): i64 = 1;
                        \\};
                        \\item main(): unit = {
                        \\    val result = Result.getValue();
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                    const result_symbol_id = fixture.resolved_program.symbol_id_by_node_id.get(getMainBlock(&fixture.resolved_program.program.modules[0]).statements[0].id) orelse unreachable;

                    const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    const result_type_id = result.type_id_by_symbol_id.get(result_symbol_id) orelse unreachable;
                    try expect(result_type_id).toMatch(result.type_store.getIntegerTypeId(.i64));
                }

                test "reports a mismatch at the declaration when an implicit static function does not return the expected union" {
                    const source =
                        \\item Result = union {
                        \\    None,
                        \\    Some: i64,
                        \\    item getValue(): i64 = 1;
                        \\};
                        \\item main(): unit = {
                        \\    val result: Result = .getValue();
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                    const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    try expect(result).toBeError(error.DiagnosticsEmitted);
                    try expect(fixture.diagnostic_store.items()).toMatch(.{
                        .{ .severity = .@"error", .message = "declaration 'result' expects Result, found i64" },
                    });
                }

                test "rejects an implicit static function when it is not called" {
                    const source =
                        \\item Result = union {
                        \\    None,
                        \\    Some: i64,
                        \\    item fromFlag(value: boolean): Result = .Some(if value { 1 } else { 0 });
                        \\};
                        \\item main(): unit = {
                        \\    val result: Result = .fromFlag;
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                    const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    try expect(result).toBeError(error.DiagnosticsEmitted);
                    try expect(fixture.diagnostic_store.items()).toMatch(.{
                        .{ .message = "functions can only be called; function values are not supported yet" },
                    });
                }
            };

            pub const instance_methods = struct {
                test "records a method access with its union and function" {
                    const source =
                        \\item Result = union {
                        \\    None,
                        \\    Some: i64,
                        \\
                        \\    item getSelf(self: Result): Result = self;
                        \\};
                        \\item main(): unit = {
                        \\    val result = Result.Some(3).getSelf();
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                    const union_symbol_id = fixture.resolved_program.symbol_id_by_node_id.get(fixture.resolved_program.program.modules[0].items[0].id) orelse unreachable;
                    const get_self_symbol_id = fixture.resolved_program.symbol_table.getSymbol(union_symbol_id).kind.@"union".function_symbol_ids[0];
                    const callee = getMainBlock(&fixture.resolved_program.program.modules[0]).statements[0].kind.binding_declaration.value.kind.call_expression.callee;

                    const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    try expect(result.member_access_by_node_id.get(callee.id) orelse unreachable).toMatch(.{ .instance_method_access = .{ .owner_symbol_id = union_symbol_id, .function_symbol_id = get_self_symbol_id } });
                }

                test "types an instance method call on a constructed union as the method return type" {
                    const source =
                        \\item Result = union {
                        \\    None,
                        \\    Some: i64,
                        \\
                        \\    item getSelf(self: Result): Result = self;
                        \\};
                        \\item main(): unit = {
                        \\    val result = Result.Some(3).getSelf();
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                    const union_symbol_id = fixture.resolved_program.symbol_id_by_node_id.get(fixture.resolved_program.program.modules[0].items[0].id) orelse unreachable;
                    const result_symbol_id = fixture.resolved_program.symbol_id_by_node_id.get(getMainBlock(&fixture.resolved_program.program.modules[0]).statements[0].id) orelse unreachable;

                    const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    const union_type_id = result.type_id_by_symbol_id.get(union_symbol_id) orelse unreachable;
                    const result_type_id = result.type_id_by_symbol_id.get(result_symbol_id) orelse unreachable;
                    try expect(result_type_id).toMatch(union_type_id);
                }

                test "rejects an implicit case when it is the receiver of a method call" {
                    const source =
                        \\item Result = union {
                        \\    None,
                        \\    Some: i64,
                        \\
                        \\    item getSelf(self: Result): Result = self;
                        \\};
                        \\item main(): unit = {
                        \\    val result: Result = .Some(3).getSelf();
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                    const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    try expect(result).toBeError(error.DiagnosticsEmitted);
                    try expect(fixture.diagnostic_store.items()).toMatch(.{
                        .{ .severity = .@"error", .message = "cannot infer the type of an implicit member expression without an expected type" },
                    });
                }

                test "rejects an instance method call on a union when the receiver parameter has another type" {
                    const source =
                        \\item Result = union {
                        \\    None,
                        \\    Some: i64,
                        \\
                        \\    item getSelf(self: i64): i64 = self;
                        \\};
                        \\item main(): unit = {
                        \\    val result = Result.Some(3).getSelf();
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                    const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    try expect(result).toBeError(error.DiagnosticsEmitted);
                    try expect(fixture.diagnostic_store.items()).toMatch(.{
                        .{ .severity = .@"error", .message = "instance method receiver expects i64, found Result" },
                    });
                }

                test "rejects a member access on a union value when no member has that name" {
                    const source =
                        \\item Result = union {
                        \\    None,
                        \\    Some: i64,
                        \\};
                        \\item main(): unit = {
                        \\    val result = Result.Some(3).nonExistentFunction();
                        \\};
                    ;
                    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                    defer arena.deinit();
                    const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                    const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                    try expect(result).toBeError(error.DiagnosticsEmitted);
                    try expect(fixture.diagnostic_store.items()).toMatch(.{
                        .{ .severity = .@"error", .message = "type 'Result' has no member named 'nonExistentFunction'" },
                    });
                }
            };
        };

        pub const literals = struct {
            test "types the unit literal as unit" {
                const source =
                    \\item main(): unit = {
                    \\    val value = unit;
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                const unit_literal = getMainBlock(&fixture.resolved_program.program.modules[0]).statements[0].kind.binding_declaration.value;

                const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result.type_store.getType(result.type_id_by_node_id.get(unit_literal.id).?)).toMatch(.unit);
            }
        };

        pub const binary_expressions = struct {
            test "types unit equality as a boolean" {
                const source =
                    \\item main(): unit = {
                    \\    val same = unit == unit;
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                const binary_expression = getMainBlock(&fixture.resolved_program.program.modules[0]).statements[0].kind.binding_declaration.value;

                const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result.type_store.getType(result.type_id_by_node_id.get(binary_expression.id).?)).toMatch(.boolean);
            }

            test "types array equality as a boolean" {
                const source =
                    \\item main(): unit = {
                    \\    val same = [1] == [1];
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                const binary_expression = getMainBlock(&fixture.resolved_program.program.modules[0]).statements[0].kind.binding_declaration.value;

                const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result.type_store.getType(result.type_id_by_node_id.get(binary_expression.id).?)).toMatch(.boolean);
            }

            test "rejects array equality when the element types differ" {
                const source =
                    \\item main(): unit = {
                    \\    val same = [1] == [true];
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "binary operator '==' expects right operand of type [1]i64, found [1]boolean" },
                });
            }

            test "resolves an anonymous structure literal against the left operand type when it is the right operand of an equality" {
                const source =
                    \\item Point = structure { x: i64; };
                    \\item main(): unit = {
                    \\    val point = Point { x = 1 };
                    \\    val same = point == .{ x = 1 };
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                const module = fixture.resolved_program.program.modules[0];
                const structure_symbol_id = fixture.resolved_program.symbol_id_by_node_id.get(module.items[0].id) orelse unreachable;
                const right_operand = getMainBlock(&module).statements[1].kind.binding_declaration.value.kind.binary_expression.right;

                const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                const structure_type_id = result.type_id_by_symbol_id.get(structure_symbol_id) orelse unreachable;
                try expect(result.type_id_by_node_id.get(right_operand.id) orelse unreachable).toMatch(structure_type_id);
            }
        };

        pub const functions = struct {
            test "types a parameter reference in a function body as the parameter type" {
                const source =
                    \\item identity(value: i64): i64 = value;
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                const body_expression = fixture.resolved_program.program.modules[0].items[0].kind.item_definition.definition.function.body_expression;

                const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result.type_store.getType(result.type_id_by_node_id.get(body_expression.id).?)).toMatch(.{ .integer = .i64 });
            }

            test "types array parameters and returns in a function signature as arrays" {
                const source =
                    \\item identity(values: [3]i64): [3]i64 = values;
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                const function_symbol_id = fixture.resolved_program.symbol_id_by_node_id.get(fixture.resolved_program.program.modules[0].items[0].id).?;

                const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                const array_type_id = result.type_store.getArrayType(.{ .element_type_id = result.type_store.getIntegerTypeId(.i64), .length = 3 }).?;
                try expect(result.type_store.getType(result.type_id_by_symbol_id.get(function_symbol_id).?)).toMatch(.{ .function = .{ .parameter_type_ids = .{array_type_id}, .return_type_id = array_type_id } });
            }
        };

        pub const if_expressions = struct {
            test "takes the else branch type when the then branch returns from the function" {
                const source =
                    \\item clamp(number: i64): i64 = {
                    \\    val clamped = if number > 9 {
                    \\        return 9;
                    \\    } else {
                    \\        number
                    \\    };
                    \\    return clamped;
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                const if_node = fixture.resolved_program.program.modules[0].items[0].kind.item_definition.definition.function.body_expression.kind.block.statements[0].kind.binding_declaration.value;

                const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result.type_store.getType(result.type_id_by_node_id.get(if_node.id).?)).toMatch(.{ .integer = .i64 });
            }

            test "takes the then branch type when the else branch returns from the function" {
                const source =
                    \\item clamp(number: i64): i64 = {
                    \\    val clamped = if number <= 9 {
                    \\        number
                    \\    } else {
                    \\        return 9;
                    \\    };
                    \\    return clamped;
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                const if_node = fixture.resolved_program.program.modules[0].items[0].kind.item_definition.definition.function.body_expression.kind.block.statements[0].kind.binding_declaration.value;

                const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result.type_store.getType(result.type_id_by_node_id.get(if_node.id).?)).toMatch(.{ .integer = .i64 });
            }
        };

        pub const match_expressions = struct {
            test "rejects a duplicate negative integer arm" {
                const source =
                    \\item main(): unit = {
                    \\    val name = match 0 {
                    \\        -1 => true,
                    \\        -1 => true,
                    \\        else => true,
                    \\    };
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "duplicate integer match arm for value -1" },
                });
            }

            test "rejects a case pattern when the subject is an integer" {
                const source =
                    \\item main(): unit = {
                    \\    val name = match 0 {
                    \\        .Some(value) => true,
                    \\        else => true,
                    \\    };
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "integer match arms must use integer or byte literals" },
                });
            }

            test "rejects a unit subject" {
                const source =
                    \\item main(): unit = {
                    \\    val name = match unit {
                    \\        else => true,
                    \\    };
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "match subject must be boolean, integer, or union, found unit" },
                });
            }

            test "rejects an integer pattern when the subject is a boolean" {
                const source =
                    \\item main(): unit = {
                    \\    val name = match true {
                    \\        1 => true,
                    \\        else => true,
                    \\    };
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "boolean match arms must use boolean literals" },
                });
            }

            test "rejects arms that produce different types" {
                const source =
                    \\item main(): unit = {
                    \\    val name = match 1 {
                    \\        1 => true,
                    \\        2 => 2,
                    \\        else => true,
                    \\    };
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "match arms must all produce the same type, expected boolean, found i64" },
                });
            }

            test "rejects an else arm that produces a different type than the arms" {
                const source =
                    \\item main(): unit = {
                    \\    val name = match 1 {
                    \\        1 => true,
                    \\        else => 2,
                    \\    };
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "match else arm must produce the same type as other arms, expected boolean, found i64" },
                });
            }

            test "takes the type of the other arms when an arm returns from the function" {
                const source =
                    \\item parse(text: boolean): i64 = {
                    \\    val number = match text {
                    \\        true => {
                    \\            return -1;
                    \\        },
                    \\        false => 2,
                    \\    };
                    \\    return number;
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                const match_node = fixture.resolved_program.program.modules[0].items[0].kind.item_definition.definition.function.body_expression.kind.block.statements[0].kind.binding_declaration.value;

                const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result.type_store.getType(result.type_id_by_node_id.get(match_node.id).?)).toMatch(.{ .integer = .i64 });
            }

            test "takes the type of the arms when the else arm returns from the function" {
                const source =
                    \\item parse(text: boolean): i64 = {
                    \\    val number = match text {
                    \\        true => 1,
                    \\        else => {
                    \\            return -1;
                    \\        },
                    \\    };
                    \\    return number;
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                const match_node = fixture.resolved_program.program.modules[0].items[0].kind.item_definition.definition.function.body_expression.kind.block.statements[0].kind.binding_declaration.value;

                const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result.type_store.getType(result.type_id_by_node_id.get(match_node.id).?)).toMatch(.{ .integer = .i64 });
            }

            test "rejects arms that produce different types when another arm returns from the function" {
                const source =
                    \\item parse(number: i64): i64 = {
                    \\    val result = match number {
                    \\        0 => {
                    \\            return -1;
                    \\        },
                    \\        1 => true,
                    \\        else => 2,
                    \\    };
                    \\    return result;
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "match else arm must produce the same type as other arms, expected boolean, found i64" },
                });
            }

            test "rejects a match without an else arm when the patterns do not cover every value" {
                const source =
                    \\item main(): unit = {
                    \\    val name = match 1 {
                    \\        1 => true,
                    \\    };
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "match expression is not exhaustive" },
                });
            }

            test "rejects a boolean match with only a false arm" {
                const source =
                    \\item main(): unit = {
                    \\    val name = match true {
                    \\        false => true,
                    \\    };
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "match expression is not exhaustive" },
                });
            }

            test "rejects an else arm when the arms already cover true and false" {
                const source =
                    \\item main(): unit = {
                    \\    val name = match true {
                    \\        true => true,
                    \\        false => true,
                    \\        else => true,
                    \\    };
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "else arm is unreachable because the match arms already cover every value" },
                });
            }
        };

        pub const union_match_expressions = struct {
            test "types a match that covers every union case as the arm type" {
                const source =
                    \\item Result = union { None, Some: i64 };
                    \\item main(): unit = {
                    \\    val result: Result = .Some(1);
                    \\    val number = match result {
                    \\        .None => 0,
                    \\        .Some => 1,
                    \\    };
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                const match_node = getMainBlock(&fixture.resolved_program.program.modules[0]).statements[1].kind.binding_declaration.value;

                const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result.type_store.getType(result.type_id_by_node_id.get(match_node.id).?)).toMatch(.{ .integer = .i64 });
            }

            test "takes the type of the other arms when a case arm returns from the function" {
                const source =
                    \\item Result = union { Ok: i64, Error: boolean };
                    \\item unwrap(result: Result): i64 = {
                    \\    val number = match result {
                    \\        .Error => {
                    \\            return -1;
                    \\        },
                    \\        .Ok(number) => number,
                    \\    };
                    \\    return number;
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                const match_node = fixture.resolved_program.program.modules[0].items[1].kind.item_definition.definition.function.body_expression.kind.block.statements[0].kind.binding_declaration.value;

                const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result.type_store.getType(result.type_id_by_node_id.get(match_node.id).?)).toMatch(.{ .integer = .i64 });
            }

            test "accepts a qualified case pattern that names the subject union" {
                const source =
                    \\item Result = union { None, Some: i64 };
                    \\item main(): unit = {
                    \\    val result: Result = .Some(1);
                    \\    val number = match result {
                    \\        Result.None => 0,
                    \\        Result.Some => 1,
                    \\    };
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                const match_node = getMainBlock(&fixture.resolved_program.program.modules[0]).statements[1].kind.binding_declaration.value;

                const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result.type_store.getType(result.type_id_by_node_id.get(match_node.id).?)).toMatch(.{ .integer = .i64 });
            }

            test "accepts a match that misses a union case when it has an else arm" {
                const source =
                    \\item Result = union { None, Some: i64 };
                    \\item main(): unit = {
                    \\    val result: Result = .Some(1);
                    \\    val number = match result {
                    \\        .Some => 1,
                    \\        else => 0,
                    \\    };
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                const match_node = getMainBlock(&fixture.resolved_program.program.modules[0]).statements[1].kind.binding_declaration.value;

                const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result.type_store.getType(result.type_id_by_node_id.get(match_node.id).?)).toMatch(.{ .integer = .i64 });
            }

            test "records the declared case index of each case pattern when the arms list the cases in reverse order" {
                const source =
                    \\item Result = union { None, Some: i64 };
                    \\item main(): unit = {
                    \\    val result: Result = .Some(1);
                    \\    val number = match result {
                    \\        .Some => 1,
                    \\        .None => 0,
                    \\    };
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                const match_arms = getMainBlock(&fixture.resolved_program.program.modules[0]).statements[1].kind.binding_declaration.value.kind.match_expression.arms;

                const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result.union_case_index_by_pattern_id.get(match_arms[0].pattern.id).?).toMatch(1);
                try expect(result.union_case_index_by_pattern_id.get(match_arms[1].pattern.id).?).toMatch(0);
            }

            test "records the case index of a qualified case pattern with a payload binding" {
                const source =
                    \\item Result = union { None, Some: i64 };
                    \\item main(): unit = {
                    \\    val result: Result = .Some(1);
                    \\    val number = match result {
                    \\        Result.Some(value) => value,
                    \\        else => 0,
                    \\    };
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                const match_arms = getMainBlock(&fixture.resolved_program.program.modules[0]).statements[1].kind.binding_declaration.value.kind.match_expression.arms;

                const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result.union_case_index_by_pattern_id.get(match_arms[0].pattern.id).?).toMatch(1);
            }

            test "types a payload binding as the payload type of its case" {
                const source =
                    \\item Result = union { None, Some: i64 };
                    \\item main(): unit = {
                    \\    val result: Result = .Some(1);
                    \\    val number = match result {
                    \\        .None => 0,
                    \\        .Some(value) => value,
                    \\    };
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                const match_node = getMainBlock(&fixture.resolved_program.program.modules[0]).statements[1].kind.binding_declaration.value;
                const payload_binding = match_node.kind.match_expression.arms[1].pattern.kind.case.binding.?;
                const payload_binding_symbol_id = fixture.resolved_program.symbol_id_by_node_id.get(payload_binding.id).?;

                const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result.type_store.getType(result.type_id_by_symbol_id.get(payload_binding_symbol_id).?)).toMatch(.{ .integer = .i64 });
            }

            test "types a payload binding of a unit case as unit" {
                const source =
                    \\item Result = union { None, Some: i64 };
                    \\item main(): unit = {
                    \\    val result: Result = .Some(1);
                    \\    val number = match result {
                    \\        .None(nothing) => 0,
                    \\        .Some => 1,
                    \\    };
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                const match_node = getMainBlock(&fixture.resolved_program.program.modules[0]).statements[1].kind.binding_declaration.value;
                const payload_binding = match_node.kind.match_expression.arms[0].pattern.kind.case.binding.?;
                const payload_binding_symbol_id = fixture.resolved_program.symbol_id_by_node_id.get(payload_binding.id).?;

                const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result.type_store.getType(result.type_id_by_symbol_id.get(payload_binding_symbol_id).?)).toMatch(.unit);
            }

            test "names the missing case when a match misses one union case without an else arm" {
                const source =
                    \\item Result = union { None, Some: i64 };
                    \\item main(): unit = {
                    \\    val result: Result = .Some(1);
                    \\    val number = match result {
                    \\        .Some => 1,
                    \\    };
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "match expression is not exhaustive, missing case: 'None'" },
                });
            }

            test "rejects a second arm for the same union case" {
                const source =
                    \\item Result = union { None, Some: i64 };
                    \\item main(): unit = {
                    \\    val result: Result = .Some(1);
                    \\    val number = match result {
                    \\        .Some => 1,
                    \\        .Some(value) => value,
                    \\        .None => 0,
                    \\    };
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "duplicate match arm for case 'Some'" },
                });
            }

            test "rejects a case name that the union does not have" {
                const source =
                    \\item Result = union { None, Some: i64 };
                    \\item main(): unit = {
                    \\    val result: Result = .Some(1);
                    \\    val number = match result {
                    \\        .Other => 1,
                    \\        else => 0,
                    \\    };
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "no case named 'Other' exists on union type 'Result'" },
                });
            }

            test "rejects a qualifier that names another union" {
                const source =
                    \\item Result = union { None, Some: i64 };
                    \\item Other = union { None };
                    \\item main(): unit = {
                    \\    val result: Result = .Some(1);
                    \\    val number = match result {
                    \\        Other.None => 0,
                    \\        else => 1,
                    \\    };
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "case pattern qualifier 'Other' does not match the subject type 'Result'" },
                });
            }

            test "rejects an integer pattern when the subject is a union" {
                const source =
                    \\item Result = union { None, Some: i64 };
                    \\item main(): unit = {
                    \\    val result: Result = .Some(1);
                    \\    val number = match result {
                    \\        1 => 1,
                    \\        else => 0,
                    \\    };
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "union match arms must use case patterns" },
                });
            }

            test "names every missing case when a match misses two union cases without an else arm" {
                const source =
                    \\item Direction = union { North, East, South };
                    \\item main(): unit = {
                    \\    val direction: Direction = .North;
                    \\    val number = match direction {
                    \\        .North => 1,
                    \\    };
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "match expression is not exhaustive, missing cases: 'East', 'South'" },
                });
            }

            test "rejects an else arm when the arms already cover every union case" {
                const source =
                    \\item Result = union { None, Some: i64 };
                    \\item main(): unit = {
                    \\    val result: Result = .Some(1);
                    \\    val number = match result {
                    \\        .None => 0,
                    \\        .Some => 1,
                    \\        else => 2,
                    \\    };
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "else arm is unreachable because the match arms already cover every value" },
                });
            }
        };

        pub const subjectless_match_expressions = struct {
            test "rejects an integer condition" {
                const source =
                    \\item main(): unit = {
                    \\    val name = match {
                    \\        1 => true,
                    \\        else => true,
                    \\    };
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "subjectless match arm condition must be boolean, found i64" },
                });
            }

            test "rejects arms that produce different types" {
                const source =
                    \\item main(): unit = {
                    \\    val name = match {
                    \\        true => true,
                    \\        false => 2,
                    \\        else => true,
                    \\    };
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "match arms must all produce the same type, expected boolean, found i64" },
                });
            }

            test "rejects an else arm that produces a different type than the arms" {
                const source =
                    \\item main(): unit = {
                    \\    val name = match {
                    \\        true => true,
                    \\        else => 2,
                    \\    };
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "match else arm must produce the same type as other arms, expected boolean, found i64" },
                });
            }

            test "takes the type of the other arms when an arm returns from the function" {
                const source =
                    \\item clamp(number: i64): i64 = {
                    \\    val clamped = match {
                    \\        number > 9 => {
                    \\            return 9;
                    \\        },
                    \\        else => number,
                    \\    };
                    \\    return clamped;
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                const match_node = fixture.resolved_program.program.modules[0].items[0].kind.item_definition.definition.function.body_expression.kind.block.statements[0].kind.binding_declaration.value;

                const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result.type_store.getType(result.type_id_by_node_id.get(match_node.id).?)).toMatch(.{ .integer = .i64 });
            }

            test "rejects a match without an else arm" {
                const source =
                    \\item main(): unit = {
                    \\    val name = match {
                    \\        true => true,
                    \\        false => true,
                    \\    };
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "match expression is not exhaustive" },
                });
            }
        };

        pub const structures = struct {
            test "records a field access with its field index" {
                const source =
                    \\item Point = structure { x: i64; y: i64; };
                    \\item main(): unit = {
                    \\    val point = Point { x = 1, y = 2 };
                    \\    val y = point.y;
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                const member_expression = getMainBlock(&fixture.resolved_program.program.modules[0]).statements[1].kind.binding_declaration.value;

                const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result.member_access_by_node_id.get(member_expression.id).?).toMatch(.{ .structure_instance_field_access = .{ .field_index = 1 } });
            }

            test "types a field access as the field type" {
                const source =
                    \\item Named = structure { name: boolean; };
                    \\item main(): unit = {
                    \\    val named = Named { name = true };
                    \\    val name = named.name;
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                const member_expression = getMainBlock(&fixture.resolved_program.program.modules[0]).statements[1].kind.binding_declaration.value;

                const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result.type_store.getType(result.type_id_by_node_id.get(member_expression.id).?)).toMatch(.boolean);
            }

            test "records a type function access with its structure and function" {
                const source =
                    \\item Point = structure {
                    \\    x: i64;
                    \\
                    \\    item origin(): Point = Point { x = 0 };
                    \\};
                    \\item main(): unit = {
                    \\    val point = Point.origin();
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                const point_symbol_id = fixture.resolved_program.symbol_id_by_node_id.get(fixture.resolved_program.program.modules[0].items[0].id).?;
                const origin_symbol_id = fixture.resolved_program.symbol_table.getSymbol(point_symbol_id).kind.structure.function_symbol_ids[0];
                const callee = getMainBlock(&fixture.resolved_program.program.modules[0]).statements[0].kind.binding_declaration.value.kind.call_expression.callee;

                const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result.member_access_by_node_id.get(callee.id).?).toMatch(.{ .type_function_access = .{ .owner_symbol_id = point_symbol_id, .function_symbol_id = origin_symbol_id } });
            }

            test "records a method access with its structure and function" {
                const source =
                    \\item Point = structure {
                    \\    x: i64;
                    \\
                    \\    item moved(self: Point): Point = self;
                    \\};
                    \\item main(): unit = {
                    \\    val point = Point { x = 1 };
                    \\    val moved = point.moved();
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                const point_symbol_id = fixture.resolved_program.symbol_id_by_node_id.get(fixture.resolved_program.program.modules[0].items[0].id).?;
                const moved_symbol_id = fixture.resolved_program.symbol_table.getSymbol(point_symbol_id).kind.structure.function_symbol_ids[0];
                const callee = getMainBlock(&fixture.resolved_program.program.modules[0]).statements[1].kind.binding_declaration.value.kind.call_expression.callee;

                const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result.member_access_by_node_id.get(callee.id).?).toMatch(.{ .instance_method_access = .{ .owner_symbol_id = point_symbol_id, .function_symbol_id = moved_symbol_id } });
            }

            test "types a method callee without its receiver parameter" {
                const source =
                    \\item Point = structure {
                    \\    x: i64;
                    \\
                    \\    item shifted(self: Point, offset: i64): Point = self;
                    \\};
                    \\item main(): unit = {
                    \\    val point = Point { x = 1 };
                    \\    val shifted = point.shifted(1);
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                const callee = getMainBlock(&fixture.resolved_program.program.modules[0]).statements[1].kind.binding_declaration.value.kind.call_expression.callee;

                const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result.type_store.getType(result.type_id_by_node_id.get(callee.id).?)).toMatch(.{ .function = .{ .parameter_type_ids = .{result.type_store.getIntegerTypeId(.i64)} } });
            }

            test "reports a missing field at the literal when an anonymous structure literal is empty" {
                const source =
                    \\item Point = structure { x: i64; };
                    \\item main(): unit = {
                    \\    val point: Point = .{};
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try std.testing.expectError(error.DiagnosticsEmitted, result);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "missing field 'x' in construction of 'Point'", .span = .{ .line = 3, .column = 24 } },
                });
            }

            test "reports a missing field at the literal when a qualified structure literal is empty" {
                const source =
                    \\item Point = structure { x: i64; };
                    \\item main(): unit = {
                    \\    val point = Point {};
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try std.testing.expectError(error.DiagnosticsEmitted, result);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "missing field 'x' in construction of 'Point'", .span = .{ .line = 3, .column = 17 } },
                });
            }

            test "reports a non-structure expected type at the literal when an anonymous structure literal is empty" {
                const source =
                    \\item main(): unit = {
                    \\    val number: i64 = .{};
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try std.testing.expectError(error.DiagnosticsEmitted, result);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "expected a structure type for this literal, found i64", .span = .{ .line = 2, .column = 23 } },
                });
            }
        };

        pub const arrays = struct {
            test "records the length of an array as an array field access" {
                const source =
                    \\item main(): unit = {
                    \\    val numbers = [1, 2];
                    \\    val length = numbers.length;
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                const member_expression = getMainBlock(&fixture.resolved_program.program.modules[0]).statements[1].kind.binding_declaration.value;

                const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result.member_access_by_node_id.get(member_expression.id).?).toMatch(.{ .length_access = {} });
            }

            test "types the length of an array as an integer" {
                const source =
                    \\item main(): unit = {
                    \\    val numbers = [1, 2];
                    \\    val length = numbers.length;
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                const member_expression = getMainBlock(&fixture.resolved_program.program.modules[0]).statements[1].kind.binding_declaration.value;

                const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result.type_store.getType(result.type_id_by_node_id.get(member_expression.id).?)).toMatch(.{ .integer = .i64 });
            }

            test "rejects an empty array literal when the expected type is an integer" {
                const source =
                    \\item main(): unit = {
                    \\    val x: i64 = [];
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "empty array literal requires an array type, found i64" },
                });
            }

            test "types an empty array literal as the first arm type when it is the else arm of a match" {
                const source =
                    \\item getNumbers(): [0]i64 = [];
                    \\item main(): unit = {
                    \\    val numbers = match 1 {
                    \\        1 => getNumbers(),
                    \\        else => [],
                    \\    };
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                const else_arm_node = getMainBlock(&fixture.resolved_program.program.modules[0]).statements[0].kind.binding_declaration.value.kind.match_expression.else_arm_expression orelse unreachable;

                const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result.type_store.getType(result.type_id_by_node_id.get(else_arm_node.id) orelse unreachable)).toMatch(.{ .array = .{ .element_type_id = result.type_store.getIntegerTypeId(.i64), .length = 0 } });
            }

            test "types an empty array literal as the then branch type when it is the else branch of an if" {
                const source =
                    \\item getNumbers(): [0]i64 = [];
                    \\item main(): unit = {
                    \\    val numbers = if true { getNumbers() } else { [] };
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                const else_block_node = getMainBlock(&fixture.resolved_program.program.modules[0]).statements[0].kind.binding_declaration.value.kind.if_expression.else_block;

                const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result.type_store.getType(result.type_id_by_node_id.get(else_block_node.id) orelse unreachable)).toMatch(.{ .array = .{ .element_type_id = result.type_store.getIntegerTypeId(.i64), .length = 0 } });
            }

            test "rejects an array literal when its length differs from the declared length" {
                const source =
                    \\item main(): unit = {
                    \\    val numbers: [4]i64 = [1, 2, 3];
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "declaration 'numbers' expects [4]i64, found [3]i64" },
                });
            }
        };

        pub const written_places = struct {
            test "rejects a write to a field when the structure is in a val" {
                const source =
                    \\item Point = structure { x: i64; };
                    \\item main(): unit = {
                    \\    val point = Point { x = 1 };
                    \\    point.x = 2;
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "cannot assign to immutable binding 'point'" },
                });
            }

            test "rejects a write to an element when the array is in a val" {
                const source =
                    \\item main(): unit = {
                    \\    val numbers = [1, 2];
                    \\    numbers[0] = 3;
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "cannot assign to immutable binding 'numbers'" },
                });
            }

            test "rejects a write to a nested part when the outermost value is in a val" {
                const source =
                    \\item Point = structure { x: i64; };
                    \\item main(): unit = {
                    \\    val points = [Point { x = 1 }];
                    \\    points[0].x = 2;
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "cannot assign to immutable binding 'points'" },
                });
            }

            test "rejects a write to a field of a parameter" {
                const source =
                    \\item Point = structure { x: i64; item move(self: Point): unit = { self.x = 2; }; };
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "cannot assign to immutable binding 'self'" },
                });
            }
        };

        pub const infinite_types = struct {
            test "rejects a structure that contains itself" {
                const source =
                    \\item Node = structure { next: Node; };
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "type 'Node' contains itself, so its size would be infinite" },
                });
            }

            test "rejects a union that contains itself through another type" {
                const source =
                    \\item Tree = union { Leaf, Branch: Children };
                    \\item Children = structure { pair: [2]Tree; };
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "type 'Tree' contains itself, so its size would be infinite" },
                });
            }
        };

        pub const never_type = struct {
            test "gives a loop the type never when no leave targets it" {
                const source =
                    \\item spin(): unit = {
                    \\    loop {
                    \\        val value = 1;
                    \\    }
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                const loop = fixture.resolved_program.program.modules[0].items[0].kind.item_definition.definition.function.body_expression.kind.block.statements[0];

                const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result.type_id_by_node_id.get(loop.id).?).toMatch(result.type_store.never_type_id);
            }

            test "gives a loop the type unit when a leave targets it" {
                const source =
                    \\item stop(): unit = {
                    \\    loop {
                    \\        leave;
                    \\    }
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                const loop = fixture.resolved_program.program.modules[0].items[0].kind.item_definition.definition.function.body_expression.kind.block.statements[0];

                const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result.type_id_by_node_id.get(loop.id).?).toMatch(result.type_store.unit_type_id);
            }

            test "gives a loop the type never when only a nested loop has a leave" {
                const source =
                    \\item spin(): unit = {
                    \\    loop {
                    \\        while true {
                    \\            leave;
                    \\        }
                    \\    }
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                const loop = fixture.resolved_program.program.modules[0].items[0].kind.item_definition.definition.function.body_expression.kind.block.statements[0];

                const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result.type_id_by_node_id.get(loop.id).?).toMatch(result.type_store.never_type_id);
            }

            test "gives a match the type of the other arms when one arm leaves the loop" {
                const source =
                    \\item search(): unit = {
                    \\    loop {
                    \\        val found = match 1 {
                    \\            1 => { leave; },
                    \\            else => 2,
                    \\        };
                    \\    }
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                const match_expression = fixture.resolved_program.program.modules[0].items[0].kind.item_definition.definition.function.body_expression.kind.block.statements[0].kind.loop.body_block.kind.block.statements[0].kind.binding_declaration.value;

                const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result.type_id_by_node_id.get(match_expression.id).?).toMatch(result.type_store.getIntegerTypeId(.i64));
            }

            test "gives a match without a subject the type of the other arms when one arm continues the loop" {
                const source =
                    \\item search(): unit = {
                    \\    loop {
                    \\        val found = match {
                    \\            true => { continue; },
                    \\            else => 2,
                    \\        };
                    \\    }
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                const match_expression = fixture.resolved_program.program.modules[0].items[0].kind.item_definition.definition.function.body_expression.kind.block.statements[0].kind.loop.body_block.kind.block.statements[0].kind.binding_declaration.value;

                const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result.type_id_by_node_id.get(match_expression.id).?).toMatch(result.type_store.getIntegerTypeId(.i64));
            }

            test "gives an if expression the type never when both branches return" {
                const source =
                    \\item pick(first: boolean): i64 = if first { return 1; } else { return 2; };
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                const if_expression = fixture.resolved_program.program.modules[0].items[0].kind.item_definition.definition.function.body_expression;

                const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result.type_id_by_node_id.get(if_expression.id).?).toMatch(result.type_store.never_type_id);
            }

            test "gives an and expression the type boolean when its right side returns" {
                const source =
                    \\item check(first: boolean): boolean = first and { return true; };
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                const and_expression = fixture.resolved_program.program.modules[0].items[0].kind.item_definition.definition.function.body_expression;

                const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result.type_id_by_node_id.get(and_expression.id).?).toMatch(result.type_store.boolean_type_id);
            }

            test "gives a call the type of the function when an argument returns" {
                const source =
                    \\item same(value: i64): i64 = same({ return value; });
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                const call = fixture.resolved_program.program.modules[0].items[0].kind.item_definition.definition.function.body_expression;

                const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result.type_id_by_node_id.get(call.id).?).toMatch(result.type_store.getIntegerTypeId(.i64));
            }

            test "gives a call of a function that returns never the type never" {
                const source =
                    \\item spin(): never = spin();
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                const call = fixture.resolved_program.program.modules[0].items[0].kind.item_definition.definition.function.body_expression;

                const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result.type_id_by_node_id.get(call.id).?).toMatch(result.type_store.never_type_id);
            }

            test "gives a binding its declared type when the value returns" {
                const source =
                    \\item f(): i64 = {
                    \\    val count: i64 = { return 1; };
                    \\    count + 1
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                const binding = fixture.resolved_program.program.modules[0].items[0].kind.item_definition.definition.function.body_expression.kind.block.statements[0];
                const binding_symbol_id = fixture.resolved_program.symbol_id_by_node_id.get(binding.id).?;
                try expect(result.type_id_by_symbol_id.get(binding_symbol_id).?).toMatch(result.type_store.getIntegerTypeId(.i64));
            }

            test "takes the element type from the first element that has a value" {
                const source =
                    \\item f(): i64 = {
                    \\    val counts = [{ return 1; }, 2];
                    \\    counts[1]
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                const array_literal = fixture.resolved_program.program.modules[0].items[0].kind.item_definition.definition.function.body_expression.kind.block.statements[0].kind.binding_declaration.value;
                const array_type_id = result.type_id_by_node_id.get(array_literal.id).?;
                try expect(result.type_store.getType(array_type_id).array).toMatch(.{
                    .element_type_id = result.type_store.getIntegerTypeId(.i64),
                    .length = 2,
                });
            }

            test "rejects a function with a path that returns no value" {
                const source =
                    \\item pick(first: boolean): i64 = {
                    \\    if first { return 1; }
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "not all control-flow paths in this function return a value", .span = .{ .line = 1, .column = 6 } },
                });
            }

            test "rejects a function when a leave exits a loop whose body returns" {
                const source =
                    \\item pick(stop: boolean): i64 = {
                    \\    loop {
                    \\        if stop { leave; }
                    \\        return 1;
                    \\    }
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "not all control-flow paths in this function return a value", .span = .{ .line = 1, .column = 6 } },
                });
            }

            test "rejects a function that returns never but can reach its end" {
                const source =
                    \\item stop(): never = {
                    \\    val value = 1;
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "function declared to return never can reach its end", .span = .{ .line = 1, .column = 6 } },
                });
            }
        };

        pub const integer_types = struct {
            test "gives a literal the expected type" {
                const source =
                    \\item f(): u8 = 200;
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                const node = fixture.resolved_program.program.modules[0].items[0].kind.item_definition.definition.function.body_expression;

                const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result.type_store.getType(result.type_id_by_node_id.get(node.id).?)).toMatch(.{ .integer = .u8 });
            }

            test "gives both literals of a sum the expected type" {
                const source =
                    \\item f(): u16 = 200 + 100;
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                const node = fixture.resolved_program.program.modules[0].items[0].kind.item_definition.definition.function.body_expression.kind.binary_expression.left;

                const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result.type_store.getType(result.type_id_by_node_id.get(node.id).?)).toMatch(.{ .integer = .u16 });
            }

            test "gives a literal on the left side the type of the right side" {
                const source =
                    \\item f(count: u8): boolean = 1 < count;
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                const node = fixture.resolved_program.program.modules[0].items[0].kind.item_definition.definition.function.body_expression.kind.binary_expression.left;

                const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result.type_store.getType(result.type_id_by_node_id.get(node.id).?)).toMatch(.{ .integer = .u8 });
            }

            test "gives a negated literal the expected type" {
                const source =
                    \\item f(): i8 = -128;
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                const node = fixture.resolved_program.program.modules[0].items[0].kind.item_definition.definition.function.body_expression;

                const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result.type_store.getType(result.type_id_by_node_id.get(node.id).?)).toMatch(.{ .integer = .i8 });
            }

            test "accepts the smallest and the largest value of every integer type" {
                const source =
                    \\item main(): unit = {
                    \\    val i8_values: [2]i8 = [-128, 127];
                    \\    val i16_values: [2]i16 = [-32768, 32767];
                    \\    val i32_values: [2]i32 = [-2147483648, 2147483647];
                    \\    val i64_values: [2]i64 = [-9223372036854775808, 9223372036854775807];
                    \\    val u8_values: [2]u8 = [0, 255];
                    \\    val u16_values: [2]u16 = [0, 65535];
                    \\    val u32_values: [2]u32 = [0, 4294967295];
                    \\    val u64_values: [2]u64 = [0, 18446744073709551615];
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                _ = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(fixture.diagnostic_store.items().len).toMatch(0);
            }

            test "rejects a literal that is too large for the expected type" {
                const source =
                    \\item f(): u8 = 256;
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "integer literal 256 does not fit u8, the range is 0 to 255", .span = .{ .line = 1, .column = 16 } },
                });
            }

            test "rejects a negated literal for a type without a sign" {
                const source =
                    \\item f(): u32 = -1;
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "integer literal -1 does not fit u32, the range is 0 to 4294967295" },
                });
            }

            test "rejects a large literal without an expected type" {
                const source =
                    \\item main(): unit = { val count = 9223372036854775808; };
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "integer literal 9223372036854775808 does not fit i64, the range is -9223372036854775808 to 9223372036854775807" },
                });
            }

            test "rejects a pattern that does not fit the subject" {
                const source =
                    \\item f(byte: u8): boolean = match byte { 256 => true, else => false };
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "integer literal 256 does not fit u8, the range is 0 to 255" },
                });
            }

            test "rejects operands of two integer types" {
                const source =
                    \\item f(byte: u8, count: i64): i64 = count + byte;
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "binary operator '+' expects right operand of type i64, found u8" },
                });
            }

            test "rejects a value of a smaller integer type" {
                const source =
                    \\item f(byte: u8): i64 = byte;
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "function declared to return i64 cannot fall through with a value of type u8" },
                });
            }

            test "rejects the negation of a type without a sign" {
                const source =
                    \\item f(byte: u8): u8 = -byte;
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "unary operator '-' is not supported for operand type u8" },
                });
            }

            test "accepts an index of any integer type" {
                const source =
                    \\item f(values: [3]i64, byte: u8, small: i16): i64 = values[byte] + values[small];
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                _ = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(fixture.diagnostic_store.items().len).toMatch(0);
            }
        };

        pub const byte_literals = struct {
            test "gives a byte literal and the number next to it the type u8" {
                const source =
                    \\item next(): u8 = 1 + 'a';
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                const sum = fixture.resolved_program.program.modules[0].items[0].kind.item_definition.definition.function.body_expression.kind.binary_expression;

                const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result.type_id_by_node_id.get(sum.left.id).?).toMatch(result.type_store.getIntegerTypeId(.u8));
                try expect(result.type_id_by_node_id.get(sum.right.id).?).toMatch(result.type_store.getIntegerTypeId(.u8));
            }

            test "rejects a byte literal where another integer type is expected" {
                const source =
                    \\item main(): unit = { val count: i64 = 'a'; };
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "declaration 'count' expects i64, found u8" },
                });
            }

            test "rejects a byte pattern for another integer type" {
                const source =
                    \\item check(count: i64): boolean = match count { 'a' => true, else => false };
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "a byte literal has the type u8, but the match subject has the type i64" },
                });
            }

            test "rejects a byte pattern and a number pattern for the same value" {
                const source =
                    \\item check(byte: u8): i64 = match byte { 'a' => 1, 97 => 2, else => 3 };
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "duplicate integer match arm for value 97" },
                });
            }

            test "rejects a byte pattern for a boolean" {
                const source =
                    \\item check(flag: boolean): i64 = match flag { 'a' => 1, else => 3 };
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "boolean match arms must use boolean literals" },
                });
            }
        };

        pub const references = struct {
            test "gives a reference the access of its sign and the type of its target" {
                const source =
                    \\item main(): unit = {
                    \\    var count: u8 = 1;
                    \\    val writer = &count;
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                const main_block = getMainBlock(&fixture.resolved_program.program.modules[0]);

                const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                const reference = main_block.statements[1].kind.binding_declaration.value;
                try expect(result.type_store.getType(result.type_id_by_node_id.get(reference.id).?)).toMatch(.{ .reference = .{
                    .access = .write,
                    .target_type_id = result.type_store.getIntegerTypeId(.u8),
                } });
            }

            test "rejects a write reference to an immutable binding" {
                const source =
                    \\item main(): unit = { val count = 1; val writer = &count; };
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "cannot take a write reference to immutable binding 'count'" },
                });
            }

            test "rejects a write through a read reference" {
                const source =
                    \\item reset(count: *i64): unit = { count.* = 0; };
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "cannot write through a reference of type *i64, because it is read-only" },
                });
            }

            test "rejects a write reference through a read reference" {
                const source =
                    \\item Counter = structure { count: i64; item increase(self: &Counter): unit = { self.*.count += 1; }; };
                    \\item reset(counter: *Counter): unit = { val writer = &counter.*.count; };
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "cannot write through a reference of type *Counter, because it is read-only" },
                });
            }

            test "rejects a reference to a value without a place" {
                const source =
                    \\item main(): unit = { val reader = *5; };
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "a reference needs a place, such as a variable, a field or an element" },
                });
            }

            test "rejects a member behind a reference that is not followed" {
                const source =
                    \\item Counter = structure { count: i64; item increase(self: &Counter): unit = { self.*.count += 1; }; };
                    \\item read(counter: *Counter): i64 = counter.count;
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "'count' is behind a reference of type *Counter, write '.*.count'" },
                });
            }

            test "rejects a read reference where a write reference is expected" {
                const source =
                    \\item reset(count: &i64): unit = { count.* = 0; };
                    \\item main(): unit = { var count = 1; reset(*count); };
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "function argument expects &i64, found *i64" },
                });
            }

            test "rejects following a value that is no reference" {
                const source =
                    \\item main(): unit = { val count = 1; val copied = count.*; };
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "'.*' needs a reference, found i64" },
                });
            }

            test "rejects a method that writes to an immutable receiver" {
                const source =
                    \\item Counter = structure { count: i64; item increase(self: &Counter): unit = { self.*.count += 1; }; };
                    \\item main(): unit = { val counter = Counter { count = 1 }; counter.increase(); };
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "cannot take a write reference to immutable binding 'counter'" },
                });
            }

            test "rejects a method that writes to a temporary receiver" {
                const source =
                    \\item Counter = structure { count: i64; item increase(self: &Counter): unit = { self.*.count += 1; }; };
                    \\item create(): Counter = Counter { count = 1 };
                    \\item main(): unit = { create().increase(); };
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "cannot take a write reference to a temporary value" },
                });
            }

            test "rejects a reference to a local reference" {
                const source =
                    \\item main(): unit = { val count = 1; val reader = *count; val second = *reader; };
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "a reference to a reference is not supported yet" },
                });
            }

            test "rejects an array of references" {
                const source =
                    \\item main(): unit = { val count = 1; val readers = [*count]; };
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "an array cannot hold references yet" },
                });
            }
        };

        pub const slice_parts = struct {
            test "gives a part of a slice the type of the slice" {
                const source =
                    \\item cut(values: []i64, start: u8, end: i32): []i64 = values[start..end];
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                const slice_expression = fixture.resolved_program.program.modules[0].items[0].kind.item_definition.definition.function.body_expression;

                const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                const type_id = result.type_id_by_node_id.get(slice_expression.id).?;
                try expect(result.type_store.getType(type_id)).toMatch(.{ .slice = .{ .element_type_id = result.type_store.getIntegerTypeId(.i64) } });
            }

            test "rejects a part of an array" {
                const source =
                    \\item main(): unit = { val numbers = [1, 2, 3]; val part = numbers[0..2]; };
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "taking a part of an array is not supported yet, only a part of a slice" },
                });
            }

            test "rejects a part of a number" {
                const source =
                    \\item main(): unit = { val number = 5; val part = number[0..2]; };
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "cannot take a part of a value of type i64" },
                });
            }

            test "rejects a range that does not start with an integer" {
                const source =
                    \\item cut(text: []u8): []u8 = text[true..];
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "index must be an integer, found boolean" },
                });
            }

            test "rejects an assignment to a part of a slice" {
                const source =
                    \\item main(): unit = { var text = "abc"; text[0..1] = "x"; };
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "invalid assignment target" },
                });
            }
        };

        pub const slices = struct {
            test "gives a string literal the type of a slice of bytes" {
                const source =
                    \\item name(): []u8 = "Matcha";
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);
                const literal = fixture.resolved_program.program.modules[0].items[0].kind.item_definition.definition.function.body_expression;

                const result = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                const type_id = result.type_id_by_node_id.get(literal.id).?;
                try expect(result.type_store.getType(type_id)).toMatch(.{ .slice = .{ .element_type_id = result.type_store.getIntegerTypeId(.u8) } });
            }

            test "accepts the length, an element and a loop over a slice" {
                const source =
                    \\item sum(values: []i64): i64 = {
                    \\    var total = values.length + values[0];
                    \\    for value in values { total += value; }
                    \\    total
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                _ = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(fixture.diagnostic_store.items().len).toMatch(0);
            }

            test "accepts a structure that contains a slice of itself" {
                const source =
                    \\item Node = structure { children: []Node; };
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                _ = try fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(fixture.diagnostic_store.items().len).toMatch(0);
            }

            test "rejects a write through a slice" {
                const source =
                    \\item main(): unit = {
                    \\    var name = "Matcha";
                    \\    name[0] = 109;
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "cannot write through a slice of type []u8, because it is read-only" },
                });
            }

            test "rejects a write to a field of an element of a slice" {
                const source =
                    \\item Point = structure { x: i64; };
                    \\item move(points: []Point): unit = {
                    \\    var local_points = points;
                    \\    local_points[0].x = 1;
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "cannot write through a slice of type []Point, because it is read-only" },
                });
            }

            test "rejects a write to the length of a slice" {
                const source =
                    \\item main(): unit = {
                    \\    var name = "Matcha";
                    \\    name.length = 1;
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "cannot assign to read-only member 'length'" },
                });
            }

            test "rejects an array where a slice is expected" {
                const source =
                    \\item main(): unit = {
                    \\    val values: []i64 = [1, 2];
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNodeTypeAnalyzerFixture(&arena, source);

                const result = fixture.node_type_analyzer.analyzeProgram(&fixture.resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "declaration 'values' expects []i64, found [2]i64" },
                });
            }
        };
    };
};
