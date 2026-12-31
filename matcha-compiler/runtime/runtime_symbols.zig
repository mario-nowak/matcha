// The runtime exports its functions under these names, so the compiler and the runtime share one spelling.
// The helpers build every name from `<kind>.<name>` pairs, as the IR naming plan describes.
const builtin_module = "matcha.compiler_module.builtin";
const runtime_module = "matcha.compiler_module.runtime";

fn builtinFunction(comptime name: []const u8) []const u8 {
    return builtin_module ++ ".function." ++ name;
}

fn runtimeFunction(comptime name: []const u8) []const u8 {
    return runtime_module ++ ".function." ++ name;
}

pub const builtin_print_int_function_name = builtinFunction("printInt");
pub const builtin_print_string_function_name = builtinFunction("printString");
pub const runtime_panic_index_out_of_bounds_function_name = runtimeFunction("panicIndexOutOfBounds");
pub const runtime_panic_range_out_of_bounds_function_name = runtimeFunction("panicRangeOutOfBounds");
pub const runtime_panic_division_by_zero_function_name = runtimeFunction("panicDivisionByZero");
pub const runtime_panic_integer_overflow_function_name = runtimeFunction("panicIntegerOverflow");
