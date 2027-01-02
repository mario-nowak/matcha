pub const DiagnosticNote = @import("diagnostic.zig").DiagnosticNote;
pub const DiagnosticSpan = @import("diagnostic_span.zig").DiagnosticSpan;
pub const Diagnostic = @import("diagnostic.zig").Diagnostic;
pub const DiagnosticSeverity = @import("diagnostic.zig").DiagnosticSeverity;
pub const DiagnosticStore = @import("diagnostic_store.zig").DiagnosticStore;
pub const DiagnosticRenderer = @import("diagnostic_renderer.zig").DiagnosticRenderer;
pub const renderStderr = @import("diagnostic_renderer.zig").renderStderr;
pub const CompileError = @import("compile_error.zig").CompileError;
