const std = @import("std");
const ast = @import("ast");
const analyzed_program_module = @import("analyzed_program.zig");
const name_resolution = @import("name_resolution");
const type_checking = @import("type_checking");
const control_flow_validation = @import("control_flow_validation");

pub const SemanticAnalyzer = struct {
    name_resolver: name_resolution.NameResolver,
    node_type_analyzer: type_checking.NodeTypeAnalyzer,
    control_flow_validator: control_flow_validation.ControlFlowValidator,

    pub fn init(
        name_resolver: name_resolution.NameResolver,
        node_type_analyzer: type_checking.NodeTypeAnalyzer,
        control_flow_validator: control_flow_validation.ControlFlowValidator,
    ) @This() {
        return .{
            .name_resolver = name_resolver,
            .node_type_analyzer = node_type_analyzer,
            .control_flow_validator = control_flow_validator,
        };
    }

    pub fn analyzeProgram(self: *@This(), program: *const ast.Program) !analyzed_program_module.AnalyzedProgram {
        const exit_behavior_by_node_id = try self.control_flow_validator.validateProgram(program);
        const resolved_program = try self.name_resolver.resolveProgram(program);
        const type_check_result = try self.node_type_analyzer.analyzeProgram(&resolved_program, exit_behavior_by_node_id);

        return analyzed_program_module.AnalyzedProgram.init(resolved_program, type_check_result);
    }
};
