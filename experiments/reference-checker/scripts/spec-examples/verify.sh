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
for f in $out/*.mt; do
  echo "== ${f:t} $(head -1 $f)"
  npm run -s check -- $f 2>&1 | grep -v '^interpreter: no violation$'
done > $out/results.txt
node $here/compare.mjs $out
