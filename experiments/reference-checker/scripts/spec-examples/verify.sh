#!/bin/zsh
# Checks every example in docs/feature-designs/value-semantics/reference-rules.md with the prototype.
# Each example starts with a verdict comment. The script fails if a verdict, line or rule differs.
# Usage: scripts/spec-examples/verify.sh [path to the spec]
export _ZO_DOCTOR=0
here=${0:A:h}
project=${here:h:h}
spec=${1:-${project:h:h}/docs/feature-designs/value-semantics/reference-rules.md}
out=$(mktemp -d)
source ~/.nvm/nvm.sh >/dev/null
cd $project
nvm use >/dev/null
node $here/extract.mjs "$spec" $out
# Eight examples run at the same time. Each one writes its own file, so the order stays the same.
print -l $out/*.mt | xargs -P 8 -n 1 sh -c '{ echo "== $(basename $0) $(head -1 $0)"; node scripts/check.ts $0 2>&1 | grep -v "^interpreter: no violation\$"; } > $0.result'
cat $out/*.mt.result > $out/results.txt
node $here/compare.mjs $out
