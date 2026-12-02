#!/usr/bin/env bash
# Downloads <url> into <dir> and checks it against the line for its file
# name in <checksums-url>, the release's own sha256 checksum file.
set -euo pipefail

if [[ $# -ne 3 ]]; then
  echo "usage: $0 <url> <checksums-url> <dir>" >&2
  exit 2
fi

file=${1##*/}
mkdir -p "$3"
curl -fsSLo "$3/$file" "$1"
sum=$(curl -fsSL "$2" | awk -v f="$file" '$2 == f || $2 == "*" f')
if [[ -z $sum ]]; then
  echo "$2 has no checksum for $file" >&2
  exit 1
fi
(cd "$3" && sha256sum --check --quiet - <<<"$sum")
