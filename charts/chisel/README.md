# chisel

![Version: 1.0.1](https://img.shields.io/badge/Version-1.0.1-informational?style=flat-square) ![Type: application](https://img.shields.io/badge/Type-application-informational?style=flat-square) ![AppVersion: 1.12.1](https://img.shields.io/badge/AppVersion-1.12.1-informational?style=flat-square)

Chisel client that opens reverse TCP tunnels from a remote server into the cluster

**Homepage:** <https://github.com/jpillora/chisel>

## Maintainers

| Name | Email | URL |
| ---- | ------ | --- |
| walnuss0815 | <walnuss0815@gmail.com> | <https://github.com/walnuss0815> |

## Source Code

* <https://github.com/jpillora/chisel>
* <https://github.com/walnuss0815/helm-charts/tree/main/charts/chisel>

The Chisel client opens a reverse tunnel to a remote Chisel server and
forwards the ports of that server to hosts in the cluster. The chart has
no Service, Ingress or HTTPRoute.

The client retries a lost connection forever and never exits on its own, and
it opens no port. There is nothing to probe, so the chart sets no probes and a
tunnel that hangs is not restarted. Always set `server.fingerprint`: without it
the client accepts any server key.

## Prerequisites

None. The chart needs no operator or CRDs.

## Value shapes

### Secret settings

A secret setting has the keys `value` and `secretKeyRef` (`name` and `key`). The first one that is set wins:

1. `secretKeyRef.name`: the chart reads the key `secretKeyRef.key` of your Secret. `key` is required, `name` and `key` are rendered with `tpl`.
2. `value`: plain text, stored in a Secret the chart manages and referenced through `secretKeyRef`. It is never written into the pod spec.

If none is set, the variable is not set. Prefer `secretKeyRef`: a `value` is stored in the Helm release.

### Probes

`livenessProbe`, `readinessProbe` and `startupProbe` (where the chart has them) take a Kubernetes probe object and are documented once as a whole. `null` disables a probe; an empty object (`{}`) does not, because Helm merges it into the default. Helm merges maps, so a probe type in your values is added to the default one: set the default type to `null` to replace it.

### Resources

`resources` takes the Kubernetes `resources` object. The defaults set requests and limits, with a CPU limit of whole cores (at least `1`). Set a key to `null` to remove it.

### Security contexts

`podSecurityContext` and `securityContext` take the Kubernetes security context objects. The defaults run as a non-root user with all capabilities dropped and the `RuntimeDefault` seccomp profile. Helm merges maps: set a key to `null` to remove it, or the whole value to `null`.

## Values

### General

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| replicaCount | int | `1` | Number of pod replicas. Must be `1`: a chisel server accepts each reverse port from one client only |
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

### Security

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| podSecurityContext | object | `{"runAsGroup":65532,"runAsNonRoot":true,"runAsUser":65532,"seccompProfile":{"type":"RuntimeDefault"}}` | Pod-level security context. The image runs as root; the chart runs it as UID 65532 instead. Helm merges maps: set a key to `null` to remove it, or the whole value to `null`. See [Value shapes](#value-shapes) |
| securityContext | object | `{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]},"readOnlyRootFilesystem":true,"runAsGroup":65532,"runAsNonRoot":true,"runAsUser":65532}` | Container-level security context. The client only opens network connections and writes no files (verified with a read-only root filesystem and no writable volume), so the root filesystem is read-only. See [Value shapes](#value-shapes) |

### Resources

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| resources | object | `{"limits":{"cpu":"1","memory":"128Mi"},"requests":{"cpu":"10m","memory":"32Mi"}}` | CPU and memory requests and limits of the container. Measured with the image under these security settings (`docker stats`, one reverse rule, a 64 MiB file downloaded through the tunnel): 3 MiB idle, 28 MiB with 60 parallel downloads, 104 MiB with 300, which also use one full core. Raise the limits for more concurrent connections. The CPU limit is a whole core, because the Go runtime (1.25 or newer) sizes its threads (`GOMAXPROCS`) from the CPU limit. See [Value shapes](#value-shapes) |
| livenessProbe | object | `{}` | Liveness probe configuration. `null` disables the probe. The client opens no port and the image has no shell, so there is nothing to probe. See [Value shapes](#value-shapes) |
| readinessProbe | object | `{}` | Readiness probe configuration. `null` disables the probe. The client opens no port and the image has no shell, so there is nothing to probe. See [Value shapes](#value-shapes) |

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
| topologySpreadConstraints | list | `[]` | Topology spread constraints for pod assignment |
| priorityClassName | string | `""` | Priority class name of the pod |
| terminationGracePeriodSeconds | int | `30` | Seconds the pod gets to shut down before it is killed |

### Extras

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| initContainers | list | `[]` | Additional init containers, using the Kubernetes `initContainers` syntax. The list is rendered with `tpl` |
| extraManifests | list | `[]` | Extra Kubernetes manifests to deploy alongside the chart. Each entry is a string or a map and is rendered with `tpl` |

### Application

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| server.host | string | `""` | IP address or domain name of a remote server running Chisel. Required |
| server.port | int | `8000` | Port Chisel is using on the remote server |
| server.fingerprint | string | `""` | Fingerprint of the server's public key (44 characters, ends with `=`), passed as `--fingerprint`. Strongly recommended: if empty, the client accepts any server key and a man in the middle can impersonate the server |
| server.auth | object | not set | Authentication string for the Chisel server in the form `<user>:<pass>`, exposed to the client as `AUTH`. Changing it restarts the pod. Optional if the server does not require authentication. See [Value shapes](#value-shapes) |
| rules | list | `[]` | Reverse port-forwarding rules, at least one required. Each maps a port on the chisel server to a host and port in the cluster, e.g. `{local: {port: 80}, remote: {host: traefik.traefik.svc, port: 80}}`. `local.interface` defaults to `0.0.0.0`, `protocol` (`tcp` or `udp`) to `tcp` |

## Upgrading to v1.0.0

No key was removed or renamed. The values are now validated by `values.schema.json`: rendering fails for unknown keys and for wrong types, for example `server.port: "8000"` (use `8000`) or a leftover key of the Helm starter such as `service`. Quote numbers in string fields.

Behaviour changes:

- `replicaCount` above `1` fails rendering. A chisel server accepts each reverse port from one client only, so a second pod could never connect.
- The Deployment uses the `Recreate` strategy, so the old pod stops before the new one starts. Before, the new pod started while the old one still held the ports.
- `resources.limits.cpu` is `1`. There was no CPU limit before.
- The pod sets `automountServiceAccountToken` from `serviceAccount.automount` (default `false`). With `serviceAccount.create: false` the pod no longer mounts the token of the `default` service account.
- Every entry of `rules` is validated: `local.port`, `remote.host` and `remote.port` are required and `protocol` must be `tcp` or `udp`. Before, a missing key failed with a template error or rendered a wrong argument.
- The notes warn if `server.fingerprint` is empty.
- New keys: `topologySpreadConstraints`, `priorityClassName`, `terminationGracePeriodSeconds` and `initContainers`.
