# chisel

![Version: 0.3.0](https://img.shields.io/badge/Version-0.3.0-informational?style=flat-square) ![Type: application](https://img.shields.io/badge/Type-application-informational?style=flat-square) ![AppVersion: 1.12.1](https://img.shields.io/badge/AppVersion-1.12.1-informational?style=flat-square)

Chisel client that opens reverse TCP tunnels from a remote server into the cluster

## Maintainers

| Name | Email | Url |
| ---- | ------ | --- |
| walnuss0815 | <walnuss0815@gmail.com> | <https://github.com/walnuss0815> |

The Chisel client opens a reverse tunnel to a remote Chisel server and
forwards the ports of that server to hosts in the cluster. The chart has
no Service, Ingress or HTTPRoute.

## Values

### General

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| replicaCount | int | `1` | Number of pod replicas |
| image.repository | string | `"jpillora/chisel"` | Container image repository |
| image.pullPolicy | string | `"IfNotPresent"` | Image pull policy |
| image.tag | string | `""` | Image tag. Defaults to the chart's `appVersion` if not set |
| imagePullSecrets | list | `[]` | Secrets for pulling images from a private registry |
| nameOverride | string | `""` | Override the chart name |
| fullnameOverride | string | `""` | Override the full resource name |
| serviceAccount.create | bool | `true` | Specifies whether a service account should be created |
| serviceAccount.automount | bool | `false` | Automatically mount the service account's API credentials. The Chisel client does not need access to the Kubernetes API |
| serviceAccount.annotations | object | `{}` | Annotations to add to the service account |
| serviceAccount.name | string | `""` | Name of the service account to use. If not set and `create` is `true`, a name is generated using the fullname template |
| podAnnotations | object | `{}` | Annotations to add to the pod |
| podLabels | object | `{}` | Labels to add to the pod |

### Application

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| server | object | `{"auth":{"secretKeyRef":{"key":"","name":""},"value":""},"fingerprint":"","host":"","port":8000}` | Remote Chisel server connection configuration |
| server.host | string | `""` | IP address or domain name of a remote server running Chisel. Required |
| server.port | int | `8000` | Port Chisel is using on the remote server |
| server.fingerprint | string | `""` | Fingerprint of the server's public key (44 characters, ends with `=`), passed as `--fingerprint`. Strongly recommended: if empty, the client accepts any server |
| server.auth | object | `{"secretKeyRef":{"key":"","name":""},"value":""}` | Authentication string for the Chisel remote server |
| server.auth.value | string | `""` | Plain-text value, stored in a chart-managed Secret and referenced through `secretKeyRef`, never written into the pod spec. Ignored if `secretKeyRef.name` is set. Prefer `secretKeyRef`. The form is `<user>:<pass>` |
| server.auth.secretKeyRef.name | string | `""` | Name of an existing Secret |
| server.auth.secretKeyRef.key | string | `""` | Key within the Secret. Required if `name` is set |
| rules | list | `[]` | Reverse port-forwarding rules, at least one required. Each maps a port on the chisel server to a host and port in the cluster, e.g. `{local: {port: 80}, remote: {host: traefik.traefik.svc, port: 80}}`. `local.interface` defaults to `0.0.0.0`, `protocol` to `tcp` |

### Security

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| podSecurityContext | object | `{"runAsGroup":65532,"runAsNonRoot":true,"runAsUser":65532,"seccompProfile":{"type":"RuntimeDefault"}}` | Pod-level security context. The image runs as root; the chart runs it as UID 65532 instead. Helm merges maps: set a key to `null` to remove it, or the whole value to `null` |
| securityContext | object | `{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]},"readOnlyRootFilesystem":true,"runAsGroup":65532,"runAsNonRoot":true,"runAsUser":65532}` | Container-level security context. The client only opens network connections and writes no files, so the root filesystem is read-only |

### Resources

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| resources | object | `{"limits":{"memory":"128Mi"},"requests":{"cpu":"10m","memory":"32Mi"}}` | CPU and memory requests and the memory limit of the container. Raise the limit for many concurrent tunnelled connections. Set `limits` to `null` to remove the memory limit |
| livenessProbe | object | `{}` | Liveness probe configuration. Empty (`{}`) disables the probe |
| readinessProbe | object | `{}` | Readiness probe configuration. Empty (`{}`) disables the probe |

### Environment

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| env | object | `{}` | Additional environment variables as a map of variable name to a value, or to a Kubernetes `valueFrom` object, e.g. `MY_SECRET: {secretKeyRef: {name: my-secret, key: my-key}}` |
| envFrom | list | `[]` | Additional environment variables from ConfigMaps or Secrets, using the Kubernetes `envFrom` list syntax |

### Storage

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| volumes | list | `[]` | Additional volumes, using the Kubernetes `volumes` syntax |
| volumeMounts | list | `[]` | Additional volume mounts, using the Kubernetes `volumeMounts` syntax |

### Scheduling

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| nodeSelector | object | `{}` | Node labels for pod assignment |
| tolerations | list | `[]` | Tolerations for pod assignment |
| affinity | object | `{}` | Affinity rules for pod assignment |

### Extras

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| extraManifests | list | `[]` | Extra Kubernetes manifests to deploy alongside the chart. Each entry is a string or a map and is rendered with `tpl` |
