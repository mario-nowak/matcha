const std = @import("std");
const semantic_analysis = @import("semantic_analysis");
const expect = @import("testing").expect;
const setupNameResolverFixture = @import("testing").setupNameResolverFixture;

pub const MainFunctionFinder = struct {
    pub const findMainFunction = struct {
        test "finds the main function after other items" {
            const source =
                \\item helper(): int = 1;
                \\item main(): unit = unit;
            ;
            var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
            defer arena.deinit();
            const fixture = try setupNameResolverFixture(&arena, source);
            const resolved_program = try fixture.resolver.resolveProgram(&fixture.program);
            var main_function_finder = semantic_analysis.MainFunctionFinder.init(fixture.diagnostic_store);

            const symbol_id = try main_function_finder.findMainFunction(&resolved_program);

            try expect(symbol_id).toMatch(resolved_program.symbol_id_by_node_id.get(fixture.program.modules[0].items[1].id).?);
        }

        test "rejects a program without a main function" {
            const source = "item helper(): int = 1;";
            var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
            defer arena.deinit();
            const fixture = try setupNameResolverFixture(&arena, source);
            const resolved_program = try fixture.resolver.resolveProgram(&fixture.program);
            var main_function_finder = semantic_analysis.MainFunctionFinder.init(fixture.diagnostic_store);

            const result = main_function_finder.findMainFunction(&resolved_program);

            try expect(result).toBeError(error.DiagnosticsEmitted);
            try expect(fixture.diagnostic_store.items()).toMatch(.{
                .{ .message = "the program has no 'main' function, expected 'item main(): unit'" },
            });
        }

        test "rejects a main item with another signature or kind" {
            inline for (.{
                "item main(count: int): unit = unit;",
                "item main(): int = 1;",
                "item main = structure { count: int; };",
            }) |source| {
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupNameResolverFixture(&arena, source);
                const resolved_program = try fixture.resolver.resolveProgram(&fixture.program);
                var main_function_finder = semantic_analysis.MainFunctionFinder.init(fixture.diagnostic_store);

                const result = main_function_finder.findMainFunction(&resolved_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "'main' must be a function without parameters that returns unit" },
                });
            }
        }
    };
};
