#!/usr/bin/env bash
# Self-check for is-breaking.sh, run in a throwaway git repo.
set -euo pipefail

script=$(realpath "$(dirname "${BASH_SOURCE[0]}")/is-breaking.sh")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
git init -q
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=commit.gpgsign GIT_CONFIG_VALUE_0=false

# change <name> <message>: a commit touching the chart
change() {
  mkdir -p "charts/$1"
  echo "$2" >>"charts/$1/file"
  git add . && git commit -q -m "$2"
}
# status <args...>: exit code of is-breaking.sh
status() { local rc=0; bash "$script" "$@" >/dev/null 2>&1 || rc=$?; echo "$rc"; }
check() { [[ $2 == "$3" ]] || { echo "FAIL $1: got '$2', want '$3'" >&2; exit 1; }; }

for c in a b c d; do change "$c" "chore($c): add"; done
base=$(git rev-parse HEAD)

change a "feat(a)!: x"
change c "fix(c): x

BREAKING CHANGE: y"
change d "fix(d): x"
change d "feat(d): x"

check bang "$(status charts/a "$base..HEAD")" 0
check footer "$(status charts/c "$base..HEAD")" 0
check plain "$(status charts/d "$base..HEAD")" 1
check other-chart "$(status charts/b "$base..HEAD")" 1
check usage "$(status)" 2
# A git error must not read as "not breaking"
check git-error "$(status charts/a "no-such-tag..HEAD")" 2

echo "ok"
