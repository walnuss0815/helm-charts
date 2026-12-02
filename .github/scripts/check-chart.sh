#!/usr/bin/env bash
# Static checks of one chart, no cluster needed: for every ci/*-values.yaml
# the Helm 3 vs Helm 4 render diff and kubeconform for each version in
# KUBERNETES_VERSIONS; the values schema if the chart has one; helm-unittest
# if the chart has tests. HELM4 defaults to `helm`; without HELM3 the diff
# is skipped.
set -euo pipefail

if [[ $# -ne 1 ]]; then
  echo "usage: $0 <chart-dir>" >&2
  exit 2
fi
: "${KUBERNETES_VERSIONS:?set KUBERNETES_VERSIONS to the Kubernetes versions to check, e.g. \"1.35.0 1.36.0 1.37.0\"}"

root=$(realpath "$(dirname "${BASH_SOURCE[0]}")/../..")
chart=$(realpath "$1")
helm4=${HELM4:-helm}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
# One schema download per URL for all ci files instead of one per render
mkdir "$tmp/schemas"

fail() { echo "FAIL ${chart#"$root"/}: $*" >&2; exit 1; }
# Secret values may be random (genSelfSignedCert in ci files) and must not
# reach the log, so the diff compares them masked
mask() { yq 'with(select(.kind == "Secret"); .data[] |= "masked" | .stringData[] |= "masked")' "$1"; }

while IFS='=' read -r name url; do
  "$helm4" repo add "$name" "$url" >/dev/null
done < <(yq '.chart-repos[]' "$root/ct.yaml")
if [[ $(yq '.dependencies // [] | length' "$chart/Chart.yaml") -gt 0 ]]; then
  "$helm4" dependency build "$chart" >/dev/null || fail "helm dependency build"
fi

[[ -n ${HELM3:-} ]] || echo "notice: HELM3 is not set, skipping the Helm 3 vs Helm 4 diff" >&2
shopt -s nullglob
files=("$chart"/ci/*-values.yaml)
[[ ${#files[@]} -gt 0 ]] || files=("$chart/values.yaml")
for f in "${files[@]}"; do
  ci=${f#"$chart"/}
  "$helm4" template ci "$chart" -f "$f" >"$tmp/helm4.yaml" || fail "$ci: helm template"
  if [[ -n ${HELM3:-} ]]; then
    "$HELM3" template ci "$chart" -f "$f" >"$tmp/helm3.yaml" || fail "$ci: helm template (Helm 3)"
    { mask "$tmp/helm3.yaml" >"$tmp/helm3.masked" && mask "$tmp/helm4.yaml" >"$tmp/helm4.masked"; } ||
      fail "$ci: yq cannot read the rendered manifests"
    diff -u "$tmp/helm3.masked" "$tmp/helm4.masked" >&2 ||
      fail "$ci: Helm 3 and Helm 4 render differently"
  fi
  for v in $KUBERNETES_VERSIONS; do
    kubeconform -strict -summary -cache "$tmp/schemas" -kubernetes-version "$v" \
      -schema-location default \
      -schema-location 'https://raw.githubusercontent.com/datreeio/CRDs-catalog/main/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json' \
      "$tmp/helm4.yaml" >&2 || fail "$ci: kubeconform $v"
  done
done

if [[ -f $chart/values.schema.json ]]; then
  # helm schema reads .schema.yaml from the working directory
  (cd "$root" && "$helm4" schema -f "$chart/values.yaml" -o "$tmp/values.schema.json") ||
    fail "helm schema"
  diff -u "$chart/values.schema.json" "$tmp/values.schema.json" >&2 ||
    fail "values.schema.json is out of date: regenerate it with \`helm schema -f ${chart#"$root"/}/values.yaml -o ${chart#"$root"/}/values.schema.json\` from the repository root"
  jq -e '[paths(objects and .additionalProperties == false and (has("properties") | not))] == []' \
    "$chart/values.schema.json" >/dev/null ||
    fail "values.schema.json closes an empty map: open it with \`# @schema additionalProperties: true; skipProperties\`"
fi

if [[ -d $chart/tests ]]; then
  "$helm4" unittest "$chart" || fail "helm unittest"
fi
