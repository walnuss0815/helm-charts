#!/usr/bin/env bash
# Exits 0 if a commit in <rev-range> touching <chart-dir> is a breaking
# change (`!:` or a `BREAKING CHANGE` footer), 1 if none is, 2 on misuse.
# CI skips the upgrade test for breaking charts. release-please finds breaking
# changes itself, with its own parser.
set -euo pipefail

if [[ $# -ne 2 ]]; then
  echo "usage: $0 <chart-dir> <rev-range>" >&2
  exit 2
fi

if ! messages=$(git log --format=%B "$2" -- "$1"); then
  echo "$0: cannot read the commits of $1 in $2" >&2
  exit 2
fi
# A here-string, not a pipe: grep -q may stop early on long logs
grep -qE 'BREAKING CHANGE|!:' <<<"$messages"
