const DiagnosticSpan = @import("diagnostic_span.zig").DiagnosticSpan;

pub const DiagnosticSeverity = enum {
    @"error",
};

pub const Diagnostic = struct {
    severity: DiagnosticSeverity,
    message: []const u8,
    span: DiagnosticSpan,
    notes: []const DiagnosticNote = &.{},
};

pub const DiagnosticNote = struct {
    message: []const u8,
    span: DiagnosticSpan,

    pub fn fromToken(token: anytype, message: []const u8) @This() {
        return .{ .message = message, .span = DiagnosticSpan.fromToken(token) };
    }
};
