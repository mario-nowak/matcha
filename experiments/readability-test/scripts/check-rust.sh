#!/usr/bin/env bash
# Checks one Rust program for a writing task: first whether rustc accepts it, then whether the task's tests pass.
# Usage: check-rust.sh [--round 2] <file.rs> [task number]. Works from any folder.
# Round 1 (the default) uses the tests in writing/rust-tests, and `--round 2` uses those in writing-v2/rust-tests.
# Without a task number, the script takes it from the file name, such as `task3.rs` or `task3-attempt2.rs`.
# Without either, it only compiles the file on its own.
# The writer's file is included into rust-tests/taskN_test.rs with `include!`, so it holds items only:
# no inner attributes such as `#![allow(...)]`. A `main` function is allowed and ignored.
# Exits with 0 only if rustc accepts the program and every test passes.
set -euo pipefail
usage="usage: check-rust.sh [--round 2] <file.rs> [task number]"
writing_dir="writing"
if [ "${1:-}" = "--round" ]; then
    case "${2:-}" in
        1) writing_dir="writing" ;;
        2) writing_dir="writing-v2" ;;
        *) echo "$usage" >&2; exit 2 ;;
    esac
    shift 2
fi
if [ $# -lt 1 ] || [ $# -gt 2 ]; then
    echo "$usage" >&2
    exit 2
fi
file="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
task="${2:-}"
if [ -z "$task" ] && [[ "$(basename "$file")" =~ ^task([1-9]) ]]; then
    task="${BASH_REMATCH[1]}"
fi
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tests_dir="$script_dir/../$writing_dir/rust-tests"
build_dir="$(mktemp -d)"
trap 'rm -rf "$build_dir"' EXIT
rustc_flags=(--edition 2024 -A dead_code --out-dir "$build_dir")

if [ -z "$task" ]; then
    if rustc "${rustc_flags[@]}" --crate-type lib "$file" 2>"$build_dir/rustc.txt"; then
        echo "rustc: accepted (no task number, so no tests ran)"
        cat "$build_dir/rustc.txt"
        exit 0
    fi
    echo "rustc: rejected"
    cat "$build_dir/rustc.txt"
    exit 1
fi

test_file="$tests_dir/task${task}_test.rs"
if [ ! -f "$test_file" ]; then
    echo "no test file for task $task: $test_file" >&2
    exit 2
fi

# Step 1: the writer's code with the task's support code, without the tests.
if ! WRITER_FILE="$file" rustc "${rustc_flags[@]}" --crate-type lib --crate-name writer "$test_file" 2>"$build_dir/rustc.txt"; then
    echo "rustc: rejected"
    cat "$build_dir/rustc.txt"
    exit 1
fi
echo "rustc: accepted"
cat "$build_dir/rustc.txt"

# Step 2: the same code with the task's tests.
if ! WRITER_FILE="$file" rustc "${rustc_flags[@]}" --test --crate-name task_tests "$test_file" 2>"$build_dir/tests.txt"; then
    echo "tests: do not compile, so the names, types or lifetimes of the program do not fit what the task asks for"
    cat "$build_dir/tests.txt"
    exit 1
fi
if "$build_dir/task_tests" --test-threads=1 >"$build_dir/run.txt" 2>&1; then
    echo "tests: passed"
    grep -E '^test ' "$build_dir/run.txt" || true
    exit 0
fi
echo "tests: failed"
cat "$build_dir/run.txt"
exit 1
