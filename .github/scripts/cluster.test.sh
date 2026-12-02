#!/usr/bin/env bash
# Self-check for kind-config.sh and install-operators.sh, with helm and
# kubectl replaced by stubs that only record their arguments.
set -euo pipefail

dir=$(dirname "${BASH_SOURCE[0]}")
kind_config=$(realpath "$dir/kind-config.sh")
install=$(realpath "$dir/install-operators.sh")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

mkdir "$tmp/bin"
for t in helm kubectl; do
  cat >"$tmp/bin/$t" <<EOF
#!/usr/bin/env bash
echo "$t \$*" >>"$tmp/calls"
EOF
  chmod +x "$tmp/bin/$t"
done
export PATH="$tmp/bin:$PATH"

# chart <name> [cluster.yaml content]
chart() {
  mkdir -p "$tmp/$1/ci"
  if [[ $# -gt 1 ]]; then printf '%s\n' "$2" >"$tmp/$1/ci/cluster.yaml"; fi
}
calls() { cat "$tmp/calls" 2>/dev/null || true; }
check() { [[ $2 == "$3" ]] || { echo "FAIL $1: got '$2', want '$3'" >&2; exit 1; }; }
admission() { yq -o=json -I=0 ".plugins[0].configuration.$2" "$tmp/out-$1/admission.yaml"; }

# no-file: no ci/cluster.yaml means restricted and no operators
chart nofile
bash "$kind_config" "$tmp/nofile" "$tmp/out-nofile" >"$tmp/kind-nofile.yaml"
check no-file-enforce "$(admission nofile defaults.enforce)" '"restricted"'
check no-file-warn "$(admission nofile defaults.warn)" '"restricted"'
check no-file-exempt "$(admission nofile exemptions.namespaces)" '["kube-system","local-path-storage"]'
bash "$install" "$tmp/nofile"
check no-file-calls "$(calls)" ""

# baseline: level, exemptions, mount and install order
chart base 'podSecurity: baseline
operators:
  - name: cloudnative-pg
    repo: https://cloudnative-pg.github.io/charts
    version: 0.29.2
    namespace: cnpg-system
  - name: gateway-api
    url: https://github.com/kubernetes-sigs/gateway-api/releases/download/v1.7.0/standard-install.yaml
    optional: true'
bash "$kind_config" "$tmp/base" "$tmp/out-base" >"$tmp/kind-base.yaml"
check baseline-enforce "$(admission base defaults.enforce)" '"baseline"'
check baseline-warn "$(admission base defaults.warn)" '"baseline"'
check baseline-versions "$(admission base 'defaults["enforce-version"]') $(admission base 'defaults["warn-version"]')" '"latest" "latest"'
check baseline-exempt "$(admission base exemptions.namespaces)" '["kube-system","local-path-storage","cnpg-system"]'
check baseline-kind "$(yq '.kind + " " + .apiVersion' "$tmp/kind-base.yaml")" "Cluster kind.x-k8s.io/v1alpha4"
check baseline-mount "$(yq '.nodes[0].extraMounts[0].hostPath' "$tmp/kind-base.yaml")" "$tmp/out-base"
check baseline-mount-path "$(yq '.nodes[0].extraMounts[0].containerPath' "$tmp/kind-base.yaml")" "/etc/kubernetes/policies"
grep -q 'admission-control-config-file' "$tmp/kind-base.yaml" || { echo "FAIL baseline-flag: no API server flag" >&2; exit 1; }
bash "$install" "$tmp/base"
check baseline-calls "$(calls)" "helm upgrade --install cloudnative-pg cloudnative-pg --repo https://cloudnative-pg.github.io/charts --version 0.29.2 --namespace cnpg-system --create-namespace --wait --wait-for-jobs
kubectl apply --server-side -f https://github.com/kubernetes-sigs/gateway-api/releases/download/v1.7.0/standard-install.yaml
kubectl wait --for=condition=Established crd --all --timeout=120s"

# bad-level: an unknown level fails instead of falling back
chart badlevel 'podSecurity: privileged'
rc=0
bash "$kind_config" "$tmp/badlevel" "$tmp/out-badlevel" >/dev/null 2>"$tmp/err" || rc=$?
check bad-level-rc "$([[ $rc -ne 0 ]] && echo failed)" failed
grep -q podSecurity "$tmp/err" || { echo "FAIL bad-level-message: $(cat "$tmp/err")" >&2; exit 1; }

# bad-entry: an incomplete entry fails before anything is installed
valid='  - name: cloudnative-pg
    repo: https://cloudnative-pg.github.io/charts
    version: 0.29.2
    namespace: cnpg-system'
chart noshape "operators:
  - name: broken
$valid"
chart noversion "operators:
  - name: half
    repo: https://example.com/charts
    namespace: half
$valid"
for c in noshape:broken noversion:half; do
  : >"$tmp/calls"
  rc=0
  bash "$install" "$tmp/${c%%:*}" 2>"$tmp/err" || rc=$?
  check "bad-entry-rc-${c%%:*}" "$([[ $rc -ne 0 ]] && echo failed)" failed
  grep -q "${c##*:}" "$tmp/err" || { echo "FAIL bad-entry-message-${c%%:*}: $(cat "$tmp/err")" >&2; exit 1; }
  check "bad-entry-calls-${c%%:*}" "$(calls)" ""
done

echo "ok"
