#!/usr/bin/env bash
# Publishes every chart whose version is tagged but missing in the gh-pages
# index: as an asset of its GitHub release, to the OCI registry and, last, in
# the index, so a rerun repairs a partial failure. Run it from the repository
# root.
set -euo pipefail

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"; git worktree prune' EXIT
pages=$tmp/pages
index=$tmp/index
mkdir "$index"

git fetch -q origin gh-pages
git worktree add -q --detach "$pages" FETCH_HEAD

# publish <dir> <tag>: packages the tagged state of the chart, not that of HEAD.
# Chained, because `set -e` has no effect in a function called from `if`
publish() {
  local work=$tmp/work/$2
  local package=$work/$2.tgz
  mkdir -p "$work" &&
    git archive "refs/tags/$2" "$1" | tar -x -C "$work" &&
    helm package --dependency-update --destination "$work" "$work/$1" &&
    gh release upload "$2" "$package" --clobber &&
    helm push "$package" "$OCI_REPOSITORY" &&
    mkdir "$index/$2" &&
    mv "$package" "$index/$2/"
}

failed=0
published=0
for dir in charts/*/; do
  dir=${dir%/}
  name=$(yq .name "$dir/Chart.yaml")
  version=$(yq .version "$dir/Chart.yaml")
  tag=$name-$version
  git rev-parse -q --verify "refs/tags/$tag" >/dev/null || continue
  indexed=$(name=$name version=$version \
    yq '[.entries[strenv(name)][] | select(.version == strenv(version))] | length' "$pages/index.yaml")
  [[ $indexed == 0 ]] || continue

  if publish "$dir" "$tag"; then
    published=1
  else
    echo "::error::$tag was not published"
    failed=1
  fi
done

if [[ $published == 1 ]]; then
  # The directory of each package is its tag, which completes the URL
  helm repo index "$index" --merge "$pages/index.yaml" \
    --url "https://github.com/$GITHUB_REPOSITORY/releases/download"
  cp "$index/index.yaml" "$pages/index.yaml"
  git -C "$pages" add index.yaml
  GIT_AUTHOR_NAME="github-actions[bot]" \
    GIT_AUTHOR_EMAIL="41898282+github-actions[bot]@users.noreply.github.com" \
    GIT_COMMITTER_NAME="github-actions[bot]" \
    GIT_COMMITTER_EMAIL="41898282+github-actions[bot]@users.noreply.github.com" \
    git -C "$pages" commit -q -m "Update index.yaml"
  # From the checkout itself, whose credentials may not apply to the worktree
  git push -q origin "$(git -C "$pages" rev-parse HEAD):refs/heads/gh-pages"
fi

exit "$failed"
