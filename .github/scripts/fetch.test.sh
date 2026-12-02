#!/usr/bin/env bash
# Self-check for fetch.sh, using file:// URLs instead of a server.
set -euo pipefail

script=$(realpath "$(dirname "${BASH_SOURCE[0]}")/fetch.sh")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/release"
echo payload >"$tmp/release/tool.tar.gz"
echo other >"$tmp/release/other.tar.gz"
(cd "$tmp/release" && sha256sum other.tar.gz tool.tar.gz >SUMS)
sed 's/^[0-9a-f]\{8\}/00000000/' "$tmp/release/SUMS" >"$tmp/release/BAD"
grep -v ' tool.tar.gz$' "$tmp/release/SUMS" >"$tmp/release/NONE"

check() { [[ $2 == "$3" ]] || { echo "FAIL $1: got '$2', want '$3'" >&2; exit 1; }; }
status() { local rc=0; bash "$script" "$@" >/dev/null 2>&1 || rc=$?; echo "$rc"; }
url=file://$tmp/release

check ok "$(status "$url/tool.tar.gz" "$url/SUMS" "$tmp/ok")" 0
check ok-content "$(cat "$tmp/ok/tool.tar.gz")" payload
check bad-sum "$(status "$url/tool.tar.gz" "$url/BAD" "$tmp/bad")" 1
check no-sum "$(status "$url/tool.tar.gz" "$url/NONE" "$tmp/none")" 1
check usage "$(status)" 2

echo "ok"
