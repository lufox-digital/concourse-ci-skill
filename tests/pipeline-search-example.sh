#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# SPDX-FileCopyrightText: Lufox Digital GmbH
#
# Runs the example of references/best-practices.md, section "Which pipelines use
# a variable, a key or a repository?", against a stub of fly: a hit in each part
# of a pipeline, no hit, a pipeline that cannot be read, and instance variables
# with quotes and backslashes.
#
# $SEARCH is expanded by the example, not by the sed and grep calls here.
# shellcheck disable=SC2016
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
DOC="$ROOT/skills/concourse-ci/references/best-practices.md"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
fail=0
check() {
  local name=$1 got=$2 want=$3
  if [[ "$got" == "$want" ]]; then
    echo "ok   $name"
  else
    echo "FAIL $name: expected [$want], got [$got]"
    fail=1
  fi
}

# The first bash block after the heading, without its two placeholders.
awk '/^### /{on=($0 ~ /Which pipelines use a variable/)} on && /^```$/{exit} on && code{print} on && /^```bash$/{code=1}' "$DOC" > "$work/example.sh"
sed -i -e 's/^TARGET=<target> WORD=<part of the name>.*/TARGET=ci WORD=$SEARCH/' "$work/example.sh"
check "the example is found" "$(grep -c '^TARGET=ci WORD=\$SEARCH$' "$work/example.sh")" "1"

mkdir -p "$work/bin"
cat > "$work/bin/fly" <<'STUB'
#!/usr/bin/env bash
case "$*" in
  "-t ci pipelines --all --json")
    cat <<'JSON'
[{"team_name":"main","name":"hits"},
 {"team_name":"shop","name":"clean"},
 {"team_name":"shop","name":"gone"},
 {"team_name":"shop","name":"inst","instance_vars":{"branch":"quote\"back\\slash","nr":7}}]
JSON
    ;;
  "-t ci get-pipeline --team main -p hits --json")
    cat <<'JSON'
{"resources":[{"name":"repo","source":{"private_key":"((gitlab.DEPLOY_KEY))"}},{"name":"img","source":{}}],
 "jobs":[{"name":"build","plan":[{"task":"t","params":{"K":"((gitlab.deploy_key))"}}]}],
 "resource_types":[{"name":"rt","source":{"key":"((gitlab.DEPLOY_KEY))"}}],
 "var_sources":[{"name":"vs","config":{"k":"DEPLOY_KEY-in-clear"}}]}
JSON
    ;;
  "-t ci get-pipeline --team shop -p clean --json") echo '{"resources":[{"name":"repo","source":{}}],"jobs":[]}' ;;
  '-t ci get-pipeline --team shop -p inst/branch:"quote\"back\\slash",nr:7 --json') echo '{"resources":[{"name":"r2","source":{"k":"((gitlab.DEPLOY_KEY))"}}]}' ;;
  *) echo "error: $*" >&2; exit 1 ;;
esac
STUB
chmod +x "$work/bin/fly"

out=$(PATH="$work/bin:$PATH" SEARCH=Deploy_Key bash "$work/example.sh")
line() { grep -F -- "$1" <<<"$out" || true; }
check "a hit names the resource, job, resource type and var source" "$(line main/hits)" \
  "read main/hits: repo, job build, resource type rt, var source vs"
check "no hit" "$(line shop/clean)" "read shop/clean: no use"
check "a pipeline that cannot be read" "$(line shop/gone)" "NOT READ shop/gone"
check "instance variables with quotes and backslashes" "$(line shop/inst)" \
  'read shop/inst/branch:"quote\"back\\slash",nr:7: r2'
check "one line for each pipeline" "$(wc -l <<<"$out" | tr -d ' ')" "4"
check "no value is printed" "$(line in-clear)" ""

exit "$fail"
