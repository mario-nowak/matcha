const std = @import("std");
const expect = @import("testing").expect;
const setupStructureTypeRendererFixture = @import("testing").setupStructureTypeRendererFixture;

pub const StructureTypeRenderer = struct {
    pub const renderStructureTypeDefinitions = struct {
        test "renders each field with its llvm type in definition order" {
            const source =
                \\item Label = structure { text: string; };
                \\item Node = structure { value: int; name: string; label: Label; };
            ;
            var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
            defer arena.deinit();
            const fixture = try setupStructureTypeRendererFixture(&arena, source);

            const rendered = try fixture.structure_type_renderer.renderStructureTypeDefinitions(&fixture.lowered_program);

            try expect(rendered).toMatch("%matcha.module.main.structure.Label = type { %matcha.compiler_module.builtin.type.string }\n%matcha.module.main.structure.Node = type { i64, %matcha.compiler_module.builtin.type.string, ptr }");
        }

        test "omits fields without a runtime representation" {
            const source =
                \\item Record = structure { erased: unit; value: int; label: string; };
            ;
            var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
            defer arena.deinit();
            const fixture = try setupStructureTypeRendererFixture(&arena, source);

            const rendered = try fixture.structure_type_renderer.renderStructureTypeDefinitions(&fixture.lowered_program);

            try expect(rendered).toMatch("%matcha.module.main.structure.Record = type { i64, %matcha.compiler_module.builtin.type.string }");
        }

        test "renders nothing for a structure without runtime fields" {
            const source =
                \\item Empty = structure { value: unit; };
            ;
            var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
            defer arena.deinit();
            const fixture = try setupStructureTypeRendererFixture(&arena, source);

            const rendered = try fixture.structure_type_renderer.renderStructureTypeDefinitions(&fixture.lowered_program);

            try expect(rendered).toMatch("");
        }

        test "separates structure definitions with a newline" {
            const source =
                \\item First = structure { value: int; };
                \\item Empty = structure { value: unit; };
                \\item Second = structure { value: int; };
            ;
            var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
            defer arena.deinit();
            const fixture = try setupStructureTypeRendererFixture(&arena, source);

            const rendered = try fixture.structure_type_renderer.renderStructureTypeDefinitions(&fixture.lowered_program);

            try expect(rendered).toMatch(
                \\%matcha.module.main.structure.First = type { i64 }
                \\%matcha.module.main.structure.Second = type { i64 }
            );
        }
    };
};
