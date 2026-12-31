pub const SemanticAnalyzer = @import("semantic_analyzer.zig").SemanticAnalyzer;
pub const MainFunctionFinder = @import("main_function_finder.zig").MainFunctionFinder;
pub const AnalyzedProgram = @import("analyzed_program.zig").AnalyzedProgram;
pub const name_resolution = @import("name_resolution");
pub const type_checking = @import("type_checking");
pub const control_flow_validation = @import("control_flow_validation");
