#!/usr/bin/env bash
# Installs the operators of <chart-dir>/ci/cluster.yaml in file order:
# Helm entries (name, repo, version, namespace) with helm, URL entries
# (name, url) with kubectl. Without the file nothing is installed.
set -euo pipefail

if [[ $# -ne 1 ]]; then
  echo "usage: $0 <chart-dir>" >&2
  exit 2
fi

file="$1/ci/cluster.yaml"
[[ -f $file ]] || exit 0
count=$(yq '(.operators // []) | length' "$file")

field() { yq ".operators[$1].$2 // \"\"" "$file"; }

# Check every entry first, so a broken file installs nothing
for ((i = 0; i < count; i++)); do
  name=$(field "$i" name)
  missing=
  if [[ -z $name ]]; then
    missing=" name"
  elif [[ -z $(field "$i" url) ]]; then
    for key in repo version namespace; do
      [[ -n $(field "$i" "$key") ]] || missing+=" $key"
    done
  fi
  if [[ -n $missing ]]; then
    echo "$file: operator '${name:-#$i}' needs url, or repo, version and namespace (missing:$missing)" >&2
    exit 1
  fi
done

for ((i = 0; i < count; i++)); do
  name=$(field "$i" name)
  url=$(field "$i" url)
  echo "Installing $name"
  if [[ -n $url ]]; then
    kubectl apply --server-side -f "$url"
    kubectl wait --for=condition=Established crd --all --timeout=120s
  else
    helm upgrade --install "$name" "$name" --repo "$(field "$i" repo)" \
      --version "$(field "$i" version)" --namespace "$(field "$i" namespace)" \
      --create-namespace --wait --wait-for-jobs
  fi
done
