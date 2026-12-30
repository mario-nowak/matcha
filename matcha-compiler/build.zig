const std = @import("std");

// Although this function looks imperative, it does not perform the build
// directly and instead it mutates the build graph (`b`) that will be then
// executed by an external runner. The functions in `std.Build` implement a DSL
// for defining build steps and express dependencies between them, allowing the
// build runner to parallelize the build automatically (and the cache system to
// know when a step doesn't need to be re-run).
pub fn build(b: *std.Build) void {
    // Standard target options allow the person running `zig build` to choose
    // what target to build for. Here we do not override the defaults, which
    // means any target is allowed, and the default is native. Other options
    // for restricting supported target set are available.
    const target = b.standardTargetOptions(.{});
    // Standard optimization options allow the person running `zig build` to select
    // between debug, safe, fast, and small. Here we do not
    // set a preferred release mode, allowing the user to decide how to optimize.
    const optimize = b.standardOptimizeOption(.{});
    const clap = b.dependency("clap", .{});
    const test_filters = b.option(
        []const []const u8,
        "test-filter",
        "Only run tests whose names match the filter",
    ) orelse &.{};
    const build_options = b.addOptions();
    build_options.addOption([]const u8, "version", "0.3.0");
    // It's also possible to define more custom flags to toggle optional features
    // of this build script using `b.option()`. All defined flags (including
    // target and optimize options) will be listed when running `zig build --help`
    // in this directory.

    const sources_module = b.addModule("sources", .{
        .root_source_file = b.path("src/compiler/sources/root.zig"),
        .target = target,
    });

    const diagnostics_module = b.addModule("diagnostics", .{
        .root_source_file = b.path("src/compiler/diagnostics/root.zig"),
        .target = target,
        .imports = &.{
            .{ .name = "sources", .module = sources_module },
        },
    });

    const lexing_module = b.addModule("lexing", .{
        .root_source_file = b.path("src/compiler/lexing/root.zig"),
        .target = target,
        .imports = &.{
            .{ .name = "sources", .module = sources_module },
            .{ .name = "diagnostics", .module = diagnostics_module },
        },
    });

    const type_expressions_module = b.addModule("type_expressions", .{
        .root_source_file = b.path("src/compiler/type_expressions/root.zig"),
        .target = target,
        .imports = &.{
            .{ .name = "lexing", .module = lexing_module },
        },
    });

    const ast_module = b.addModule("ast", .{
        .root_source_file = b.path("src/compiler/ast/root.zig"),
        .target = target,
        .imports = &.{
            .{ .name = "sources", .module = sources_module },
            .{ .name = "lexing", .module = lexing_module },
            .{ .name = "type_expressions", .module = type_expressions_module },
        },
    });

    const parsing_module = b.addModule("parsing", .{
        .root_source_file = b.path("src/compiler/parsing/root.zig"),
        .target = target,
        .imports = &.{
            .{ .name = "lexing", .module = lexing_module },
            .{ .name = "ast", .module = ast_module },
            .{ .name = "type_expressions", .module = type_expressions_module },
            .{ .name = "diagnostics", .module = diagnostics_module },
        },
    });

    const loading_module = b.addModule("loading", .{
        .root_source_file = b.path("src/compiler/loading/root.zig"),
        .target = target,
        .imports = &.{
            .{ .name = "ast", .module = ast_module },
            .{ .name = "lexing", .module = lexing_module },
            .{ .name = "parsing", .module = parsing_module },
            .{ .name = "diagnostics", .module = diagnostics_module },
            .{ .name = "sources", .module = sources_module },
        },
    });

    const symbols_module = b.addModule("symbols", .{
        .root_source_file = b.path("src/compiler/symbols/root.zig"),
        .target = target,
        .imports = &.{
            .{ .name = "lexing", .module = lexing_module },
            .{ .name = "ast", .module = ast_module },
        },
    });

    const typing_module = b.addModule("typing", .{
        .root_source_file = b.path("src/compiler/typing/root.zig"),
        .target = target,
        .imports = &.{
            .{ .name = "symbols", .module = symbols_module },
            .{ .name = "ast", .module = ast_module },
        },
    });

    const name_resolution_module = b.createModule(.{
        .root_source_file = b.path("src/compiler/semantic_analysis/name_resolution/root.zig"),
        .target = target,
        .imports = &.{
            .{ .name = "ast", .module = ast_module },
            .{ .name = "diagnostics", .module = diagnostics_module },
            .{ .name = "lexing", .module = lexing_module },
            .{ .name = "symbols", .module = symbols_module },
            .{ .name = "type_expressions", .module = type_expressions_module },
        },
    });

    const control_flow_validation_module = b.createModule(.{
        .root_source_file = b.path("src/compiler/semantic_analysis/control_flow/root.zig"),
        .target = target,
        .imports = &.{
            .{ .name = "ast", .module = ast_module },
            .{ .name = "diagnostics", .module = diagnostics_module },
            .{ .name = "lexing", .module = lexing_module },
            .{ .name = "type_expressions", .module = type_expressions_module },
        },
    });

    const type_checking_module = b.createModule(.{
        .root_source_file = b.path("src/compiler/semantic_analysis/type_checking/root.zig"),
        .target = target,
        .imports = &.{
            .{ .name = "ast", .module = ast_module },
            .{ .name = "diagnostics", .module = diagnostics_module },
            .{ .name = "lexing", .module = lexing_module },
            .{ .name = "symbols", .module = symbols_module },
            .{ .name = "typing", .module = typing_module },
            .{ .name = "control_flow_validation", .module = control_flow_validation_module },
        },
    });

    const runtime_representation_module = b.createModule(.{
        .root_source_file = b.path("src/compiler/semantic_analysis/runtime_representation/root.zig"),
        .target = target,
        .imports = &.{
            .{ .name = "ast", .module = ast_module },
            .{ .name = "typing", .module = typing_module },
            .{ .name = "type_checking", .module = type_checking_module },
        },
    });

    const semantic_analysis_module = b.addModule("semantic_analysis", .{
        .root_source_file = b.path("src/compiler/semantic_analysis/root.zig"),
        .target = target,
        .imports = &.{
            .{ .name = "ast", .module = ast_module },
            .{ .name = "symbols", .module = symbols_module },
            .{ .name = "typing", .module = typing_module },
            .{ .name = "name_resolution", .module = name_resolution_module },
            .{ .name = "control_flow_validation", .module = control_flow_validation_module },
            .{ .name = "type_checking", .module = type_checking_module },
            .{ .name = "runtime_representation", .module = runtime_representation_module },
        },
    });

    const program_lowering_module = b.addModule("program_lowering", .{
        .root_source_file = b.path("src/compiler/program_lowering/root.zig"),
        .target = target,
        .imports = &.{
            .{ .name = "ast", .module = ast_module },
            .{ .name = "diagnostics", .module = diagnostics_module },
            .{ .name = "lexing", .module = lexing_module },
            .{ .name = "semantic_analysis", .module = semantic_analysis_module },
            .{ .name = "symbols", .module = symbols_module },
            .{ .name = "typing", .module = typing_module },
        },
    });

    const runtime_symbols_module = b.createModule(.{
        .root_source_file = b.path("src/compiler/llvm_codegen/runtime_symbols.zig"),
        .target = target,
    });

    const lowering_module = b.createModule(.{
        .root_source_file = b.path("src/compiler/llvm_codegen/lowering/root.zig"),
        .target = target,
        .imports = &.{
            .{ .name = "sources", .module = sources_module },
            .{ .name = "ast", .module = ast_module },
            .{ .name = "semantic_analysis", .module = semantic_analysis_module },
            .{ .name = "symbols", .module = symbols_module },
            .{ .name = "typing", .module = typing_module },
            .{ .name = "runtime_symbols", .module = runtime_symbols_module },
        },
    });

    const emission_module = b.createModule(.{
        .root_source_file = b.path("src/compiler/llvm_codegen/emission/root.zig"),
        .target = target,
        .imports = &.{
            .{ .name = "lexing", .module = lexing_module },
            .{ .name = "sources", .module = sources_module },
            .{ .name = "ast", .module = ast_module },
            .{ .name = "lowering", .module = lowering_module },
            .{ .name = "symbols", .module = symbols_module },
            .{ .name = "typing", .module = typing_module },
            .{ .name = "runtime_symbols", .module = runtime_symbols_module },
        },
    });

    const rendering_module = b.createModule(.{
        .root_source_file = b.path("src/compiler/llvm_codegen/rendering/root.zig"),
        .target = target,
        .imports = &.{
            .{ .name = "ast", .module = ast_module },
            .{ .name = "emission", .module = emission_module },
            .{ .name = "lowering", .module = lowering_module },
            .{ .name = "symbols", .module = symbols_module },
            .{ .name = "typing", .module = typing_module },
            .{ .name = "runtime_symbols", .module = runtime_symbols_module },
        },
    });

    const llvm_codegen_module = b.addModule("llvm_codegen", .{
        .root_source_file = b.path("src/compiler/llvm_codegen/root.zig"),
        .target = target,
        .imports = &.{
            .{ .name = "ast", .module = ast_module },
            .{ .name = "lowering", .module = lowering_module },
            .{ .name = "emission", .module = emission_module },
            .{ .name = "rendering", .module = rendering_module },
            .{ .name = "symbols", .module = symbols_module },
            .{ .name = "typing", .module = typing_module },
            .{ .name = "runtime_symbols", .module = runtime_symbols_module },
            .{ .name = "semantic_analysis", .module = semantic_analysis_module },
        },
    });
    const llvm_ir_rendering_module = b.addModule("llvm_ir_rendering", .{
        .root_source_file = b.path("src/compiler/llvm_ir_rendering/root.zig"),
        .target = target,
        .imports = &.{
            .{ .name = "ast", .module = ast_module },
            .{ .name = "llvm_codegen", .module = llvm_codegen_module },
            .{ .name = "program_lowering", .module = program_lowering_module },
            .{ .name = "runtime_symbols", .module = runtime_symbols_module },
            .{ .name = "semantic_analysis", .module = semantic_analysis_module },
            .{ .name = "sources", .module = sources_module },
            .{ .name = "symbols", .module = symbols_module },
            .{ .name = "typing", .module = typing_module },
        },
    });

    const compiler_module = b.addModule("compiler", .{
        .root_source_file = b.path("src/compiler/root.zig"),
        .target = target,
        .imports = &.{
            .{ .name = "lexing", .module = lexing_module },
            .{ .name = "ast", .module = ast_module },
            .{ .name = "type_expressions", .module = type_expressions_module },
            .{ .name = "loading", .module = loading_module },
            .{ .name = "parsing", .module = parsing_module },
            .{ .name = "sources", .module = sources_module },
            .{ .name = "diagnostics", .module = diagnostics_module },
            .{ .name = "typing", .module = typing_module },
            .{ .name = "runtime_symbols", .module = runtime_symbols_module },
            .{ .name = "semantic_analysis", .module = semantic_analysis_module },
            .{ .name = "program_lowering", .module = program_lowering_module },
            .{ .name = "llvm_codegen", .module = llvm_codegen_module },
            .{ .name = "llvm_ir_rendering", .module = llvm_ir_rendering_module },
        },
    });

    const toolchain_module = b.addModule("toolchain", .{
        .root_source_file = b.path("src/toolchain/root.zig"),
        .target = target,
        .imports = &.{
            .{ .name = "compiler", .module = compiler_module },
        },
    });

    const testing_module = b.createModule(.{
        .root_source_file = b.path("src/compiler/testing/root.zig"),
        .target = target,
        .imports = &.{
            .{ .name = "ast", .module = ast_module },
            .{ .name = "lexing", .module = lexing_module },
            .{ .name = "loading", .module = loading_module },
            .{ .name = "parsing", .module = parsing_module },
            .{ .name = "symbols", .module = symbols_module },
            .{ .name = "sources", .module = sources_module },
            .{ .name = "diagnostics", .module = diagnostics_module },
            .{ .name = "semantic_analysis", .module = semantic_analysis_module },
            .{ .name = "program_lowering", .module = program_lowering_module },
            .{ .name = "llvm_codegen", .module = llvm_codegen_module },
        },
    });

    const matcha_tests_module = b.createModule(.{
        .root_source_file = b.path("src/compiler/tests.zig"),
        .target = target,
        .imports = &.{
            .{ .name = "testing", .module = testing_module },
            .{ .name = "compiler", .module = compiler_module },
            .{ .name = "lexing", .module = lexing_module },
            .{ .name = "ast", .module = ast_module },
            .{ .name = "type_expressions", .module = type_expressions_module },
            .{ .name = "loading", .module = loading_module },
            .{ .name = "parsing", .module = parsing_module },
            .{ .name = "sources", .module = sources_module },
            .{ .name = "diagnostics", .module = diagnostics_module },
            .{ .name = "symbols", .module = symbols_module },
            .{ .name = "typing", .module = typing_module },
            .{ .name = "runtime_symbols", .module = runtime_symbols_module },
            .{ .name = "semantic_analysis", .module = semantic_analysis_module },
            .{ .name = "program_lowering", .module = program_lowering_module },
            .{ .name = "llvm_codegen", .module = llvm_codegen_module },
        },
    });

    // This creates a module, which represents a collection of source files alongside
    // some compilation options, such as optimization mode and linked system libraries.
    // Zig modules are the preferred way of making Zig code available to consumers.
    // addModule defines a module that we intend to make available for importing
    // to our consumers. We must give it a name because a Zig package can expose
    // multiple modules and consumers will need to be able to specify which
    // module they want to access.
    const matcha_module = b.addModule("matcha", .{
        // The root source file is the "entry point" of this module. Users of
        // this module will only be able to access public declarations contained
        // in this file, which means that if you have declarations that you
        // intend to expose to consumers that were defined in other files part
        // of this module, you will have to make sure to re-export them from
        // the root file.
        .root_source_file = b.path("src/root.zig"),
        // Later on we'll use this module as the root module of a test executable
        // which requires us to specify a target.
        .target = target,
        .imports = &.{
            .{ .name = "compiler", .module = compiler_module },
            .{ .name = "toolchain", .module = toolchain_module },
        },
    });

    const cli_module = b.createModule(.{
        .root_source_file = b.path("src/cli/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "matcha", .module = matcha_module },
            .{ .name = "clap", .module = clap.module("clap") },
        },
    });
    cli_module.addOptions("build_options", build_options);

    // Here we define an executable. An executable needs to have a root module
    // which needs to expose a `main` function. While we could add a main function
    // to the module defined above, it's sometimes preferable to split business
    // business logic and the CLI into two separate modules.
    //
    // If your goal is to create a Zig library for others to use, consider if
    // it might benefit from also exposing a CLI tool. A parser library for a
    // data serialization format could also bundle a CLI syntax checker, for example.
    //
    // If instead your goal is to create an executable, consider if users might
    // be interested in also being able to embed the core functionality of your
    // program in their own executable in order to avoid the overhead involved in
    // subprocessing your CLI tool.
    //
    // If neither case applies to you, feel free to delete the declaration you
    // don't need and to put everything under a single module.
    const exe_root_module = b.createModule(.{
        // b.createModule defines a new module just like b.addModule but,
        // unlike b.addModule, it does not expose the module to consumers of
        // this package, which is why in this case we don't have to give it a name.
        .root_source_file = b.path("src/main.zig"),
        // Target and optimization levels must be explicitly wired in when
        // defining an executable or library (in the root module), and you
        // can also hardcode a specific target for an executable or library
        // definition if desireable (e.g. firmware for embedded devices).
        .target = target,
        .optimize = optimize,
        // List of modules available for import in source files part of the
        // root module.
        .imports = &.{
            // Here "matcha" is the name you will use in your source code to
            // import this module (e.g. `@import("matcha")`). The name is
            // repeated because you are allowed to rename your imports, which
            // can be extremely useful in case of collisions (which can happen
            // importing modules from different packages).
            .{ .name = "matcha", .module = matcha_module },
            .{ .name = "cli", .module = cli_module },
            .{ .name = "clap", .module = clap.module("clap") },
        },
    });
    exe_root_module.addOptions("build_options", build_options);

    const exe = b.addExecutable(.{
        .name = "matcha",
        .root_module = exe_root_module,
    });

    const exe_check = b.addExecutable(.{
        .name = "matcha",
        .root_module = exe_root_module,
    });

    const runtime_root_module = b.createModule(.{
        .root_source_file = b.path("runtime/matcha_runtime.zig"),
        .target = target,
        // Every compiled Matcha program links this library, so its mode does not follow the compiler's mode.
        .optimize = .safe,
        // `startProcess` needs libc on Linux to read the environment it forwards to the child process.
        .link_libc = true,
        .imports = &.{
            .{ .name = "runtime_symbols", .module = runtime_symbols_module },
        },
    });
    const runtime = b.addLibrary(.{
        .name = "matcha_runtime",
        .root_module = runtime_root_module,
        .linkage = .static,
    });
    // Compiled programs link this library with clang, not Zig, so Zig's compiler_rt is not linked for them. Optimized
    // builds call into it, for example `__zig_probe_stack` for large stack frames on x86_64 Linux.
    runtime.bundle_compiler_rt = true;
    b.installArtifact(runtime);

    const plain_runtime = b.addLibrary(.{
        .name = "matcha_plain_runtime",
        .root_module = b.createModule(.{
            .root_source_file = b.path("runtime/plain_runtime.zig"),
            .target = target,
            .optimize = .safe,
            .link_libc = true,
            .imports = &.{
                .{ .name = "runtime_symbols", .module = runtime_symbols_module },
            },
        }),
        .linkage = .static,
    });
    plain_runtime.bundle_compiler_rt = true;
    b.installArtifact(plain_runtime);

    // This declares intent for the executable to be installed into the
    // install prefix when running `zig build` (i.e. when executing the default
    // step). By default the install prefix is `zig-out/` but can be overridden
    // by passing `--prefix` or `-p`.
    b.installArtifact(exe);

    // A dedicated check step lets ZLS run fast compile diagnostics without
    // installing the executable first.
    const check_step = b.step("check", "Check if the app compiles");
    check_step.dependOn(&exe_check.step);

    // This creates a top level step. Top level steps have a name and can be
    // invoked by name when running `zig build` (e.g. `zig build run`).
    // This will evaluate the `run` step rather than the default step.
    // For a top level step to actually do something, it must depend on other
    // steps (e.g. a Run step, as we will see in a moment).
    const run_step = b.step("run", "Run the app");

    // This creates a RunArtifact step in the build graph. A RunArtifact step
    // invokes an executable compiled by Zig. Steps will only be executed by the
    // runner if invoked directly by the user (in the case of top level steps)
    // or if another step depends on it, so it's up to you to define when and
    // how this Run step will be executed. In our case we want to run it when
    // the user runs `zig build run`, so we create a dependency link.
    const run_cmd = b.addRunArtifact(exe);
    run_step.dependOn(&run_cmd.step);

    // By making the run step depend on the default step, it will be run from the
    // installation directory rather than directly from within the cache directory.
    run_cmd.step.dependOn(b.getInstallStep());

    // This allows the user to pass arguments to the application in the build
    // command itself, like this: `zig build run -- arg1 arg2 etc`
    run_cmd.addPassthruArgs();

    // Creates an executable that will run `test` blocks from the provided module.
    // Here `mod` needs to define a target, which is why earlier we made sure to
    // set the releative field.
    //
    // The unit test module must be the root module of the test executable:
    // `test` blocks in non-root modules are never analyzed, so routing the
    // tests through an intermediate root module silently drops them.
    const mod_tests = b.addTest(.{
        .root_module = matcha_tests_module,
        .filters = test_filters,
    });

    // A run step that will run the test executable.
    const run_mod_tests = b.addRunArtifact(mod_tests);

    // Creates an executable that will run `test` blocks from the executable's
    // root module. Note that test executables only test one module at a time,
    // hence why we have to create two separate ones.
    const exe_tests = b.addTest(.{
        .root_module = exe.root_module,
        .filters = test_filters,
    });

    // A run step that will run the second test executable.
    const run_exe_tests = b.addRunArtifact(exe_tests);

    // The CLI tests live in the cli module, which the executable only imports.
    // They need their own test executable with that module as root.
    const cli_tests = b.addTest(.{
        .root_module = cli_module,
        .filters = test_filters,
    });
    const run_cli_tests = b.addRunArtifact(cli_tests);

    // Compiling the tests without running them makes `check` report errors in code
    // that only the tests reference so far.
    check_step.dependOn(&mod_tests.step);
    check_step.dependOn(&exe_tests.step);
    check_step.dependOn(&cli_tests.step);

    const unit_test_step = b.step("unit-test", "Run compiler unit tests");
    unit_test_step.dependOn(&run_mod_tests.step);
    unit_test_step.dependOn(&run_exe_tests.step);
    unit_test_step.dependOn(&run_cli_tests.step);

    // The e2e tests exercise the installed matcha binary, so their run step
    // depends on the install step and receives the binary location as a build
    // option instead of assuming an install prefix.
    const e2e_options = b.addOptions();
    e2e_options.addOptionPathUntracked("matcha_binary_path", .{
        .relative = .{ .base = .install_bin, .sub_path = "matcha" },
    });
    const use_next_path = b.option(bool, "next", "Run every end-to-end test with --next") orelse false;
    e2e_options.addOption(bool, "use_next_path", use_next_path);
    const e2e_tests_module = b.createModule(.{
        .root_source_file = b.path("tests/e2e/tests.zig"),
        .target = target,
    });
    e2e_tests_module.addOptions("e2e_options", e2e_options);
    const e2e_tests = b.addTest(.{
        .root_module = e2e_tests_module,
        .filters = test_filters,
    });
    const run_e2e_tests = b.addRunArtifact(e2e_tests);
    run_e2e_tests.setCwd(b.path("."));
    run_e2e_tests.step.dependOn(b.getInstallStep());
    // The run step cannot see that the e2e tests depend on the content of the
    // installed compiler, so it must not be cached on the test binary alone.
    run_e2e_tests.has_side_effects = true;
    const e2e_step = b.step("e2e", "Run end-to-end tests");
    e2e_step.dependOn(&run_e2e_tests.step);

    // A top level step for running all tests. dependOn can be called multiple
    // times and since the run steps do not depend on one another, this will
    // make them run in parallel.
    const test_step = b.step("test", "Run all tests");
    test_step.dependOn(unit_test_step);
    test_step.dependOn(e2e_step);

    // Just like flags, top level steps are also listed in the `--help` menu.
    //
    // The Zig build system is entirely implemented in userland, which means
    // that it cannot hook into private compiler APIs. All compilation work
    // orchestrated by the build system will result in other Zig compiler
    // subcommands being invoked with the right flags defined. You can observe
    // these invocations when one fails (or you pass a flag to increase
    // verbosity) to validate assumptions and diagnose problems.
    //
    // Lastly, the Zig build system is relatively simple and self-contained,
    // and reading its source code will allow you to master it.
}
