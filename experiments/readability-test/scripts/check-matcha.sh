#!/usr/bin/env bash
# Checks one Matcha program: the reference checker's verdict, then the interpreter on every path of `?` choices.
# Usage: check-matcha.sh <file.mt>. Works from any folder. Exits with 0 only if both find no error.
set -euo pipefail
if [ $# -ne 1 ]; then
    echo "usage: check-matcha.sh <file.mt>" >&2
    exit 2
fi
file="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
checker_dir="$script_dir/../../reference-checker"
# nvm prints to stdout and can fail on unset variables, so load it quietly and without `set -u`.
set +u
export NVM_DIR="${NVM_DIR:-$HOME/.nvm}"
# shellcheck disable=SC1091
source "$NVM_DIR/nvm.sh" >/dev/null 2>&1
nvm use "$(cat "$checker_dir/.nvmrc")" >/dev/null 2>&1
set -u
exec node --no-warnings "$script_dir/check-matcha.mts" "$file"
