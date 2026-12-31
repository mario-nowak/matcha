const symbols = @import("symbols");
const typing = @import("typing");
const type_checking = @import("type_checking");

pub const AnalyzedProgram = struct {
    resolved_program: symbols.ResolvedProgram,
    main_function_symbol_id: symbols.SymbolId,
    type_store: typing.TypeStore,
    type_id_by_symbol_id: typing.TypeIdBySymbolId,
    type_id_by_node_id: typing.TypeIdByNodeId,
    member_access_by_node_id: typing.MemberAccessByNodeId,
    union_case_index_by_pattern_id: typing.UnionCaseIndexByPatternId,

    pub fn init(
        resolved_program: symbols.ResolvedProgram,
        type_check_result: type_checking.TypeCheckResult,
        main_function_symbol_id: symbols.SymbolId,
    ) @This() {
        return .{
            .resolved_program = resolved_program,
            .main_function_symbol_id = main_function_symbol_id,
            .type_store = type_check_result.type_store,
            .type_id_by_symbol_id = type_check_result.type_id_by_symbol_id,
            .type_id_by_node_id = type_check_result.type_id_by_node_id,
            .member_access_by_node_id = type_check_result.member_access_by_node_id,
            .union_case_index_by_pattern_id = type_check_result.union_case_index_by_pattern_id,
        };
    }
};
