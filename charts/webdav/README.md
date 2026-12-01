# webdav

![Version: 1.1.1](https://img.shields.io/badge/Version-1.1.1-informational?style=flat-square) ![Type: application](https://img.shields.io/badge/Type-application-informational?style=flat-square) ![AppVersion: v5.17.3](https://img.shields.io/badge/AppVersion-v5.17.3-informational?style=flat-square)

WebDAV server (hacdias/webdav) with a persistent data volume

## Maintainers

| Name | Email | Url |
| ---- | ------ | --- |
| walnuss0815 | <walnuss0815@gmail.com> | <https://github.com/walnuss0815> |

WebDAV server that serves a persistent data volume. The handbrake-web and
paperless-ngx charts use it as a subchart to expose their volumes.

## Values

### General

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| replicaCount | int | `1` | Number of pod replicas |
| image.repository | string | `"hacdias/webdav"` | Container image repository |
| image.pullPolicy | string | `"IfNotPresent"` | Image pull policy |
| image.tag | string | `""` | Image tag. Defaults to the chart's `appVersion` if not set |
| imagePullSecrets | list | `[]` | Secrets for pulling images from a private registry |
| nameOverride | string | `""` | Override the chart name |
| fullnameOverride | string | `""` | Override the full resource name |
| serviceAccount.create | bool | `true` | Specifies whether a service account should be created |
| serviceAccount.automount | bool | `false` | Automatically mount the service account's API credentials. WebDAV does not need access to the Kubernetes API |
| serviceAccount.annotations | object | `{}` | Annotations to add to the service account |
| serviceAccount.name | string | `""` | Name of the service account to use. If not set and `create` is `true`, a name is generated using the fullname template |
| podAnnotations | object | `{}` | Annotations to add to the pod |
| podLabels | object | `{}` | Labels to add to the pod |

### Application

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| user.username.value | string | `""` | Plain-text value, stored in a chart-managed Secret and referenced through `secretKeyRef`, never written into the pod spec. Ignored if `secretKeyRef.name` is set. Prefer `secretKeyRef`. Exposed to the server as `USER_USERNAME`, required while `config.users` references `{env}USER_USERNAME` |
| user.username.secretKeyRef.name | string | `""` | Name of an existing Secret |
| user.username.secretKeyRef.key | string | `""` | Key within the Secret. Required if `name` is set |
| user.password.value | string | `""` | Plain-text value, stored in a chart-managed Secret and referenced through `secretKeyRef`, never written into the pod spec. Ignored if `secretKeyRef.name` is set. Prefer `secretKeyRef`. Exposed to the server as `USER_PASSWORD`, required while `config.users` references `{env}USER_PASSWORD` |
| user.password.secretKeyRef.name | string | `""` | Name of an existing Secret |
| user.password.secretKeyRef.key | string | `""` | Key within the Secret. Required if `name` is set |
| config | object | `{"behindProxy":true,"cors":{"enabled":false},"debug":false,"directory":"/data","log":{"format":"json"},"noSniff":false,"permissions":"CRUD","port":6060,"users":[{"password":"{env}USER_PASSWORD","username":"{env}USER_USERNAME"}]}` | WebDAV server configuration, rendered as the server's `config.yml`. `config.port` is the container's listen port |

### Security

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| podSecurityContext | object | `{"fsGroup":1000,"fsGroupChangePolicy":"OnRootMismatch"}` | Pod-level security context. Runs as UID and GID `1000`; `fsGroup` makes the data volume writable for that user. Helm merges maps: set a key to `null` to remove it, or the whole value to `null` |
| securityContext | object | `{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]},"readOnlyRootFilesystem":true,"runAsGroup":1000,"runAsNonRoot":true,"runAsUser":1000,"seccompProfile":{"type":"RuntimeDefault"}}` | Container-level security context. The server only writes to the data volume, so the root filesystem is read-only |

### Networking

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| service.type | string | `"ClusterIP"` | Kubernetes Service type |
| service.port | int | `6060` | Service port. The container listens on `config.port` |
| ingress.enabled | bool | `false` | Specifies whether an Ingress should be created |
| ingress.className | string | `""` | Ingress class name |
| ingress.annotations | object | `{}` | Annotations to add to the Ingress |
| ingress.hosts | list | `[{"host":"chart-example.local","paths":[{"path":"/","pathType":"ImplementationSpecific"}]}]` | Ingress hosts and their paths |
| ingress.tls | list | `[]` | Ingress TLS configuration |
| httpRoute.enabled | bool | `false` | Specifies whether a Gateway API HTTPRoute should be created |
| httpRoute.annotations | object | `{}` | Annotations to add to the HTTPRoute |
| httpRoute.parentRefs | list | `[{"name":"gateway","sectionName":"http"}]` | Gateways the HTTPRoute attaches to |
| httpRoute.hostnames | list | `["chart-example.local"]` | Hostnames the HTTPRoute matches |
| httpRoute.rules | list | `[{"matches":[{"path":{"type":"PathPrefix","value":"/"}}]}]` | HTTPRoute rules, e.g. path matches and filters |

### Resources

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| resources | object | `{"limits":{"memory":"128Mi"},"requests":{"cpu":"10m","memory":"32Mi"}}` | CPU and memory requests and the memory limit of the container. Set `limits` to `null` to remove the memory limit |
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
| persistence.data.enabled | bool | `true` | Create a PersistentVolumeClaim for this volume. If `false` and `existingClaim` is not set, an `emptyDir` is used |
| persistence.data.existingClaim | string | `""` | Name of an existing PersistentVolumeClaim to use instead of creating one. Rendered with `tpl` |
| persistence.data.keep | bool | `true` | Keep the created PersistentVolumeClaim when the release is uninstalled (`helm.sh/resource-policy: keep`) |
| persistence.data.annotations | object | `{}` | Annotations to add to the PersistentVolumeClaim |
| persistence.data.storageClass | string | `""` | Storage class of the PersistentVolumeClaim. Empty omits the field, `-` sets `storageClassName: ""` |
| persistence.data.accessModes | list | `["ReadWriteOnce"]` | Access modes of the PersistentVolumeClaim |
| persistence.data.size | string | `"1Gi"` | Size of the PersistentVolumeClaim |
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

## Upgrading to v2.0.0

| Old key | New key |
|---------|---------|
| `persistence.data.claimName` | `persistence.data.existingClaim` |

Rendering fails if the old key is set. Behaviour changes:

- `user.username.value` and `user.password.value` are stored in the Secret `<fullname>` (keys `username` and `password`) and referenced through `secretKeyRef`, no longer written into the pod spec. The pod restarts when they change.
- `USER_USERNAME` and `USER_PASSWORD` are set only if the matching value or `secretKeyRef.name` is set. A `secretKeyRef.name` without `key` fails rendering.
- `serviceAccount.automount` is now `false`.
- `resources` now defaults to requests of `10m` CPU and `32Mi` memory and a memory limit of `128Mi`.
- `persistence.data.enabled: false` mounts an `emptyDir` instead of a PersistentVolumeClaim. The default is `true`, and the PVC name, size and access modes are unchanged.
