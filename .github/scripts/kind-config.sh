#!/usr/bin/env bash
# Prints a kind cluster config whose API server enforces the Pod Security
# level of <chart-dir>/ci/cluster.yaml (`podSecurity`, default restricted)
# for every namespace except kube-system, local-path-storage and the
# operator namespaces. The admission config is written to <out-dir>.
set -euo pipefail

if [[ $# -ne 2 ]]; then
  echo "usage: $0 <chart-dir> <out-dir>" >&2
  exit 2
fi

file="$1/ci/cluster.yaml"
level=restricted
namespaces=(kube-system local-path-storage)
if [[ -f $file ]]; then
  level=$(yq '.podSecurity // "restricted"' "$file")
  mapfile -t -O 2 namespaces < <(yq '(.operators // [])[] | select(.namespace) | .namespace' "$file")
fi
if [[ $level != restricted && $level != baseline ]]; then
  echo "$file: podSecurity must be restricted or baseline, got '$level'" >&2
  exit 1
fi

mkdir -p "$2"
out=$(realpath "$2")
exempt=$(IFS=,; echo "${namespaces[*]}")

cat >"$out/admission.yaml" <<EOF
apiVersion: apiserver.config.k8s.io/v1
kind: AdmissionConfiguration
plugins:
  - name: PodSecurity
    configuration:
      apiVersion: pod-security.admission.config.k8s.io/v1
      kind: PodSecurityConfiguration
      defaults:
        enforce: $level
        enforce-version: latest
        warn: $level
        warn-version: latest
      exemptions:
        namespaces: [${exempt//,/, }]
EOF

# kind renders kubeadm v1beta3 below Kubernetes 1.36 and v1beta4 from 1.36;
# a patch only applies to the config with the same apiVersion.
cat <<EOF
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
nodes:
  - role: control-plane
    extraMounts:
      - hostPath: $out
        containerPath: /etc/kubernetes/policies
        readOnly: true
    kubeadmConfigPatches:
      - |
        apiVersion: kubeadm.k8s.io/v1beta3
        kind: ClusterConfiguration
        apiServer:
          extraArgs:
            admission-control-config-file: /etc/kubernetes/policies/admission.yaml
          extraVolumes:
            - name: policies
              hostPath: /etc/kubernetes/policies
              mountPath: /etc/kubernetes/policies
              readOnly: true
              pathType: Directory
      - |
        apiVersion: kubeadm.k8s.io/v1beta4
        kind: ClusterConfiguration
        apiServer:
          extraArgs:
            - name: admission-control-config-file
              value: /etc/kubernetes/policies/admission.yaml
          extraVolumes:
            - name: policies
              hostPath: /etc/kubernetes/policies
              mountPath: /etc/kubernetes/policies
              readOnly: true
              pathType: Directory
EOF
