#!/usr/bin/env bash
# Self-check for publish.sh, run in a throwaway git repo with a local origin.
# gh and helm push are stubs, so nothing leaves the machine.
set -euo pipefail

script=$(realpath "$(dirname "${BASH_SOURCE[0]}")/publish.sh")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=commit.gpgsign GIT_CONFIG_VALUE_0=false

REAL_HELM=$(command -v helm)
export REAL_HELM LOG=$tmp/log ASSETS=$tmp/assets FAIL=""
export GH_TOKEN=unused GITHUB_REPOSITORY=owner/repo OCI_REPOSITORY=oci://registry.invalid/repo
mkdir "$tmp/bin" "$ASSETS"
cat >"$tmp/bin/gh" <<'EOF'
#!/usr/bin/env bash
echo "gh $*" >>"$LOG"
[[ -z $FAIL || $* != *"$FAIL"* ]] || exit 1
cp "$4" "$ASSETS/"
EOF
cat >"$tmp/bin/helm" <<'EOF'
#!/usr/bin/env bash
[[ $1 == push ]] || exec "$REAL_HELM" "$@"
echo "helm $*" >>"$LOG"
EOF
chmod +x "$tmp/bin/gh" "$tmp/bin/helm"
export PATH="$tmp/bin:$PATH"

check() { [[ $2 == "$3" ]] || { echo "FAIL $1: got '$2', want '$3'" >&2; exit 1; }; }
# chart <name> <version> [tag]: a chart, tagged if a tag is given
chart() {
  mkdir -p "charts/$1"
  printf 'apiVersion: v2\nname: %s\nversion: %s\n' "$1" "$2" >"charts/$1/Chart.yaml"
  git add . && git commit -q -m "chore($1): add"
  if [[ -n ${3:-} ]]; then git tag "$3"; fi
}
# run <name> <exit code>: runs publish.sh with an empty log
run() {
  local rc=0
  : >"$LOG"
  bash "$script" >"$tmp/out" 2>&1 || rc=$?
  [[ $rc == "$2" ]] || { cat "$tmp/out" >&2; check "$1 exit code" "$rc" "$2"; }
}
# The logged calls, without the temporary directory of the package
calls() { sed -E 's# /[^ ]*/# #' "$LOG"; }
index() { git -C "$tmp/origin.git" show gh-pages:index.yaml | yq -o=json | jq -cS "$1"; }
commits() { git -C "$tmp/origin.git" rev-list --count gh-pages; }

git init -q --bare "$tmp/origin.git"
git init -q -b gh-pages "$tmp/pages"
cd "$tmp/pages"
echo '<html></html>' >index.html
cat >index.yaml <<'EOF'
apiVersion: v1
entries:
  a:
    - apiVersion: v2
      created: "2025-01-01T00:00:00Z"
      digest: ca978112ca1bbdcafac231b39a23dc4da786eff8147c4e72b9807785afee48bb
      name: a
      urls:
        - https://example.com/a-1.0.0.tgz
      version: 1.0.0
generated: "2025-01-01T00:00:00Z"
EOF
git add . && git commit -q -m "pages"
git push -q "$tmp/origin.git" gh-pages

git init -q -b main "$tmp/repo"
cd "$tmp/repo"
git remote add origin "$tmp/origin.git"
chart a 1.0.0 a-1.0.0
chart a-b 1.0.0 a-b-1.0.0
chart bad 1.0.0 bad-1.0.0
chart fresh 0.1.0
chart late 1.0.0 late-1.0.0
echo late >charts/late/added.txt
git add . && git commit -q -m "fix(late): x"

entry_a=$(index .entries.a)

# A failing chart does not stop the others
FAIL=bad-1.0.0 run first 1
check first-calls "$(calls)" "gh release upload a-b-1.0.0 a-b-1.0.0.tgz --clobber
helm push a-b-1.0.0.tgz $OCI_REPOSITORY
gh release upload bad-1.0.0 bad-1.0.0.tgz --clobber
gh release upload late-1.0.0 late-1.0.0.tgz --clobber
helm push late-1.0.0.tgz $OCI_REPOSITORY"
check first-error "$(grep '^::error::' "$tmp/out")" "::error::bad-1.0.0 was not published"
check first-index "$(index '.entries | keys')" '["a","a-b","late"]'
check a-unchanged "$(index .entries.a)" "$entry_a"
check a-b-url "$(index '.entries["a-b"][0].urls')" \
  '["https://github.com/owner/repo/releases/download/a-b-1.0.0/a-b-1.0.0.tgz"]'
check a-b-digest "$(index '.entries["a-b"][0].digest')" "\"$(sha256sum "$ASSETS/a-b-1.0.0.tgz" | cut -d' ' -f1)\""
check late-files "$(tar -tzf "$ASSETS/late-1.0.0.tgz")" late/Chart.yaml
check index.html "$(git -C "$tmp/origin.git" show gh-pages:index.html)" '<html></html>'
check first-commits "$(commits)" 2
check commit "$(git -C "$tmp/origin.git" log -1 --format='%an: %s' gh-pages)" "github-actions[bot]: Update index.yaml"

# A rerun publishes only what is missing
run second 0
check second-calls "$(calls)" "gh release upload bad-1.0.0 bad-1.0.0.tgz --clobber
helm push bad-1.0.0.tgz $OCI_REPOSITORY"
check second-index "$(index '.entries | map_values(length)')" '{"a":1,"a-b":1,"bad":1,"late":1}'
check second-commits "$(commits)" 3

# Nothing is missing
run third 0
check third-calls "$(calls)" ""
check third-commits "$(commits)" 3

check worktrees "$(git worktree list | wc -l)" 1

echo "ok"
