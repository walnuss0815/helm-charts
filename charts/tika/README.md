# tika

![Version: 0.2.2](https://img.shields.io/badge/Version-0.2.2-informational?style=flat-square) ![Type: application](https://img.shields.io/badge/Type-application-informational?style=flat-square) ![AppVersion: 3.4.0.0-full](https://img.shields.io/badge/AppVersion-3.4.0.0--full-informational?style=flat-square)

Apache Tika server for extracting text and metadata from documents

## Maintainers

| Name | Email | Url |
| ---- | ------ | --- |
| walnuss0815 | <walnuss0815@gmail.com> | <https://github.com/walnuss0815> |

Apache Tika server that extracts text and metadata from documents. The
paperless-ngx chart uses it as a subchart.

## Values

### General

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| replicaCount | int | `1` | Number of pod replicas |
| image.repository | string | `"apache/tika"` | Container image repository |
| image.pullPolicy | string | `"IfNotPresent"` | Image pull policy |
| image.tag | string | `""` | Image tag. Defaults to the chart's `appVersion` if not set |
| imagePullSecrets | list | `[]` | Secrets for pulling images from a private registry |
| nameOverride | string | `""` | Override the chart name |
| fullnameOverride | string | `""` | Override the full resource name |
| serviceAccount.create | bool | `true` | Specifies whether a service account should be created |
| serviceAccount.automount | bool | `false` | Automatically mount the service account's API credentials. Apache Tika does not need access to the Kubernetes API |
| serviceAccount.annotations | object | `{}` | Annotations to add to the service account |
| serviceAccount.name | string | `""` | Name of the service account to use. If not set and `create` is `true`, a name is generated using the fullname template |
| podAnnotations | object | `{}` | Annotations to add to the pod |
| podLabels | object | `{}` | Labels to add to the pod |

### Security

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| podSecurityContext | object | `{"runAsGroup":35002,"runAsNonRoot":true,"runAsUser":35002,"seccompProfile":{"type":"RuntimeDefault"}}` | Pod-level security context. Runs as the image's non-root user `35002`. Helm merges maps: set a key to `null` to remove it, or the whole value to `null` |
| securityContext | object | `{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]},"runAsGroup":35002,"runAsNonRoot":true,"runAsUser":35002}` | Container-level security context. The root filesystem stays writable because Tika and Tesseract write temporary files to `/tmp` |

### Networking

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| service.type | string | `"ClusterIP"` | Kubernetes Service type |
| service.port | int | `9998` | Service port. Traffic is forwarded to container port 9998 |
| ingress.enabled | bool | `false` | Specifies whether an Ingress should be created |
| ingress.className | string | `""` | Ingress class name |
| ingress.annotations | object | `{}` | Annotations to add to the Ingress |
| ingress.hosts | list | `[{"host":"chart-example.local","paths":[{"path":"/","pathType":"Prefix"}]}]` | Ingress hosts and their paths |
| ingress.tls | list | `[]` | Ingress TLS configuration |
| httpRoute.enabled | bool | `false` | Specifies whether a Gateway API HTTPRoute should be created |
| httpRoute.annotations | object | `{}` | Annotations to add to the HTTPRoute |
| httpRoute.parentRefs | list | `[{"name":"gateway","sectionName":"http"}]` | Gateways the HTTPRoute attaches to |
| httpRoute.hostnames | list | `["chart-example.local"]` | Hostnames the HTTPRoute matches |
| httpRoute.rules | list | `[{"matches":[{"path":{"type":"PathPrefix","value":"/"}}]}]` | HTTPRoute rules, e.g. path matches and filters |

### Resources

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| resources | object | `{"limits":{"memory":"2Gi"},"requests":{"cpu":"100m","memory":"512Mi"}}` | CPU and memory requests and the memory limit of the container. The JVM sizes its heap from the memory limit; raise it for large or OCR-heavy documents. Set `limits` to `null` to remove the memory limit |
| livenessProbe | object | `{"httpGet":{"path":"/","port":"http"}}` | Liveness probe configuration. Empty (`{}`) disables the probe |
| readinessProbe | object | `{"httpGet":{"path":"/","port":"http"}}` | Readiness probe configuration. Empty (`{}`) disables the probe |
| autoscaling | object | `{"enabled":false,"maxReplicas":100,"minReplicas":1,"targetCPUUtilizationPercentage":80}` | Horizontal Pod Autoscaler: `enabled` creates it, `minReplicas` / `maxReplicas` bound the replica count, `targetCPUUtilizationPercentage` is the CPU target |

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
