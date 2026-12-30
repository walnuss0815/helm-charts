#!/usr/bin/env bash
# Checks that the release-please config and manifest cover every chart. Run it
# from the repository root.
set -euo pipefail

config=release-please-config.json
manifest=.release-please-manifest.json

check() { [[ $2 == "$3" ]] || { echo "FAIL $1: got '$2', want '$3'" >&2; exit 1; }; }

charts=$(printf '%s\n' charts/*/ | jq -Rnc '[inputs | rtrimstr("/")] | sort')
check "packages in $config" "$(jq -c '.packages | keys' "$config")" "$charts"
check "charts in $manifest" "$(jq -c keys "$manifest")" "$charts"

for dir in charts/*/; do
  path=${dir%/}
  check "exclude-paths of $path" \
    "$(jq -c --arg p "$path" '.packages[$p]["exclude-paths"]' "$config")" \
    "[\"$path/ci\",\"$path/tests\"]"
  released=$(jq -r --arg p "$path" '.[$p]' "$manifest")
  # 0.0.0 marks a new chart without a release
  [[ $released == 0.0.0 ]] ||
    check "manifest version of $path" "$released" "$(yq .version "$path/Chart.yaml")"
done

for type in chore fix feat; do
  jq -e --arg t "$type" '.["changelog-sections"] | any(.type == $t and .hidden != true)' "$config" >/dev/null ||
    { echo "FAIL changelog section $type is missing or hidden: image updates would no longer be released" >&2; exit 1; }
done

echo "ok"
