# gotenberg

![Version: 1.0.1](https://img.shields.io/badge/Version-1.0.1-informational?style=flat-square) ![Type: application](https://img.shields.io/badge/Type-application-informational?style=flat-square) ![AppVersion: 9.13](https://img.shields.io/badge/AppVersion-9.13-informational?style=flat-square)

Gotenberg API for converting documents to PDF

**Homepage:** <https://github.com/gotenberg/gotenberg>

## Maintainers

| Name | Email | URL |
| ---- | ------ | --- |
| walnuss0815 | <walnuss0815@gmail.com> | <https://github.com/walnuss0815> |

## Source Code

* <https://github.com/gotenberg/gotenberg>
* <https://github.com/walnuss0815/helm-charts/tree/main/charts/gotenberg>

Gotenberg API that converts documents to PDF with Chromium and
LibreOffice. The paperless-ngx chart uses it as a subchart.

The root filesystem is read-only. Gotenberg writes only to two `emptyDir` volumes: `/tmp` (uploads, the Chromium and LibreOffice profiles and the converted files, limited by `tmpSizeLimit`) and `/home/gotenberg` (font and browser caches, limited to `64Mi`). Scratch space counts against the ephemeral storage of the node, and a pod that exceeds a limit is evicted. Chromium and LibreOffice start with the first conversion. Set `CHROMIUM_AUTO_START` and `LIBREOFFICE_AUTO_START` to `true` in `env` to start them with the API: the `startupProbe` waits for them.

## Prerequisites

None are required with the default values.

### Optional

| Operator or CRDs | Needed for |
|------------------|------------|
| [Prometheus Operator](https://prometheus-operator.dev/) CRDs | `serviceMonitor.enabled` |
| [Gateway API](https://gateway-api.sigs.k8s.io/) CRDs | `httpRoute.enabled` |

## Value shapes

### Probes

`livenessProbe`, `readinessProbe` and `startupProbe` (where the chart has them) take a Kubernetes probe object and are documented once as a whole. `null` disables a probe; an empty object (`{}`) does not, because Helm merges it into the default. Helm merges maps, so a probe type in your values is added to the default one: set the default type to `null` to replace it.

### Resources

`resources` takes the Kubernetes `resources` object. The defaults set requests and a memory limit, plus a CPU limit of whole cores (at least `1`). Set a key to `null` to remove it.

### Security contexts

`podSecurityContext` and `securityContext` take the Kubernetes security context objects. The defaults run as a non-root user with all capabilities dropped and the `RuntimeDefault` seccomp profile. Helm merges maps: set a key to `null` to remove it, or the whole value to `null`.

## Values

### General

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| replicaCount | int | `1` | Number of pod replicas |
| image.repository | string | `"gotenberg/gotenberg"` | Container image repository |
| image.pullPolicy | string | `"IfNotPresent"` | Image pull policy |
| image.tag | string | `""` | Image tag. Defaults to the chart's `appVersion` if not set |
| imagePullSecrets | list | `[]` | Secrets for pulling images from a private registry |
| nameOverride | string | `""` | Override the chart name |
| fullnameOverride | string | `""` | Override the full resource name |
| serviceAccount.create | bool | `true` | Specifies whether a service account should be created |
| serviceAccount.automount | bool | `false` | Automatically mount the service account's API credentials. Gotenberg does not need access to the Kubernetes API |
| serviceAccount.annotations | object | `{}` | Annotations to add to the service account |
| serviceAccount.name | string | `""` | Name of the service account to use. If not set and `create` is `true`, a name is generated using the fullname template |
| podAnnotations | object | `{}` | Annotations to add to the pod |
| podLabels | object | `{}` | Labels to add to the pod |

### Security

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| podSecurityContext | object | `{"runAsGroup":1001,"runAsNonRoot":true,"runAsUser":1001,"seccompProfile":{"type":"RuntimeDefault"}}` | Pod-level security context. Runs as the image's non-root user `gotenberg` (`1001`). Helm merges maps: set a key to `null` to remove it, or the whole value to `null`. See [Value shapes](#value-shapes) |
| securityContext | object | `{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]},"readOnlyRootFilesystem":true,"runAsGroup":1001,"runAsNonRoot":true,"runAsUser":1001}` | Container-level security context. The root filesystem is read-only: Chromium, LibreOffice and the request files only write to the `emptyDir` volumes at `/tmp` and `/home/gotenberg`. See [Value shapes](#value-shapes) |

### Networking

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| service.type | string | `"ClusterIP"` | Kubernetes Service type |
| service.port | int | `3000` | Service port. Traffic is forwarded to container port 3000 |
| service.annotations | object | `{}` | Annotations to add to the Service |
| ingress.enabled | bool | `false` | Specifies whether an Ingress should be created |
| ingress.className | string | `""` | Ingress class name |
| ingress.annotations | object | `{}` | Annotations to add to the Ingress |
| ingress.hosts | list | `[{"host":"chart-example.local","paths":[{"path":"/","pathType":"Prefix"}]}]` | Ingress hosts and their paths |
| ingress.tls | list | `[]` | Ingress TLS configuration |
| httpRoute.enabled | bool | `false` | Specifies whether a Gateway API HTTPRoute should be created |
| httpRoute.annotations | object | `{}` | Annotations to add to the HTTPRoute |
| httpRoute.parentRefs | list | `[{"name":"gateway","sectionName":"http"}]` | Gateways the HTTPRoute attaches to |
| httpRoute.hostnames | list | `["chart-example.local"]` | Hostnames the HTTPRoute matches. Each entry is rendered with `tpl` |
| httpRoute.rules | list | `[{"matches":[{"path":{"type":"PathPrefix","value":"/"}}]}]` | HTTPRoute rules, e.g. path matches and filters |

### Resources

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| resources | object | `{"limits":{"cpu":"2","memory":"2Gi"},"requests":{"cpu":"100m","memory":"512Mi"}}` | CPU and memory requests and limits of the container. Measured with Docker (read-only root, 2 CPUs, 2 GiB): 7 MiB idle, 190 MiB idle with `CHROMIUM_AUTO_START` and `LIBREOFFICE_AUTO_START`, and a peak of 750 MiB for 6 parallel Chromium and 2 parallel LibreOffice conversions of small documents. One conversion needs about 1 CPU for 0.5 seconds, so the CPU limit only throttles parallel bursts. The memory request is the upstream minimum of 512 MiB; raise the memory limit for large documents. See [Value shapes](#value-shapes) |
| startupProbe | object | `{"failureThreshold":30,"httpGet":{"path":"/health","port":"http"},"periodSeconds":2}` | Startup probe configuration. `null` disables the probe. Chromium and LibreOffice start with the API if `CHROMIUM_AUTO_START` or `LIBREOFFICE_AUTO_START` is `true`, which takes up to 30 seconds. See [Value shapes](#value-shapes) |
| livenessProbe | object | `{"httpGet":{"path":"/health","port":"http"}}` | Liveness probe configuration. `null` disables the probe. See [Value shapes](#value-shapes) |
| readinessProbe | object | `{"httpGet":{"path":"/health","port":"http"}}` | Readiness probe configuration. `null` disables the probe. See [Value shapes](#value-shapes) |
| autoscaling.enabled | bool | `false` | Specifies whether a Horizontal Pod Autoscaler should be created |
| autoscaling.minReplicas | int | `1` | Minimum number of replicas |
| autoscaling.maxReplicas | int | `100` | Maximum number of replicas |
| autoscaling.targetCPUUtilizationPercentage | int | `80` | Target average CPU utilization in percent |
| autoscaling.targetMemoryUtilizationPercentage | string | `""` | Target average memory utilization in percent |

### Environment

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| env | object | `{}` | Additional environment variables as a map of variable name to a value, or to a Kubernetes `valueFrom` object, e.g. `MY_SECRET: {secretKeyRef: {name: my-secret, key: my-key}}` |
| envFrom | list | `[]` | Additional environment variables from ConfigMaps or Secrets, using the Kubernetes `envFrom` list syntax |

### Storage

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| tmpSizeLimit | string | `"1Gi"` | Size limit of the `emptyDir` mounted at `/tmp`. Empty for no limit |
| volumes | list | `[]` | Additional volumes, using the Kubernetes `volumes` syntax |
| volumeMounts | list | `[]` | Additional volume mounts, using the Kubernetes `volumeMounts` syntax |

### Monitoring

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| serviceMonitor.enabled | bool | `false` | Specifies whether a Prometheus Operator ServiceMonitor should be created |
| serviceMonitor.annotations | object | `{}` | Annotations to add to the ServiceMonitor |
| serviceMonitor.labels | object | `{}` | Extra labels to add to the ServiceMonitor, e.g. to match the `serviceMonitorSelector` of the Prometheus resource |
| serviceMonitor.interval | string | `"30s"` | Scrape interval |
| serviceMonitor.scrapeTimeout | string | `"10s"` | Scrape timeout |
| serviceMonitor.relabelings | list | `[]` | Relabeling rules applied to the targets before scraping, in the Prometheus Operator `relabelings` format |
| serviceMonitor.metricRelabelings | list | `[]` | Relabeling rules applied to the samples before ingestion, in the Prometheus Operator `metricRelabelings` format |

### Scheduling

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| nodeSelector | object | `{}` | Node labels for pod assignment |
| tolerations | list | `[]` | Tolerations for pod assignment |
| affinity | object | `{}` | Affinity rules for pod assignment |
| topologySpreadConstraints | list | `[]` | Topology spread constraints for pod assignment |
| priorityClassName | string | `""` | Priority class name of the pod |
| terminationGracePeriodSeconds | int | `60` | Seconds the pod gets to shut down before it is killed. Gotenberg drains in-flight requests for up to 30 seconds after `SIGTERM` |

### Extras

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| initContainers | list | `[]` | Additional init containers, using the Kubernetes `initContainers` syntax. The list is rendered with `tpl` |
| extraManifests | list | `[]` | Extra Kubernetes manifests to deploy alongside the chart. Each entry is a string or a map and is rendered with `tpl` |

## Upgrading to v1.0.0

No key was removed, renamed or retyped, and the Service (`<release>-gotenberg`, port `3000`), the Deployment selector and the ServiceAccount keep their names. There is no data to keep: the chart has no volume or database.

The values are now validated by `values.schema.json`: rendering fails for unknown keys and for wrong types. Quote numbers in string fields.

Behaviour changes:

- `securityContext.readOnlyRootFilesystem` is `true`. `/tmp` and `/home/gotenberg` are `emptyDir` volumes: `/tmp` is limited by the new key `tmpSizeLimit` (default `1Gi`, empty for no limit), `/home/gotenberg` to `64Mi`. A conversion that needs more scratch space than `tmpSizeLimit` evicts the pod.
- `resources.limits.cpu` is `"2"`. There was no CPU limit before, so parallel conversions can be throttled.
- `startupProbe` is new: it checks `/health` every 2 seconds for up to 60 seconds (twice the 30 s start timeout), so `CHROMIUM_AUTO_START` and `LIBREOFFICE_AUTO_START` no longer risk a liveness kill while the browsers start.
- `terminationGracePeriodSeconds` is `60` (it was the Kubernetes default of `30`): Gotenberg drains requests for up to 30 seconds after `SIGTERM`.
- The chart no longer sets `API_DISABLE_HEALTH_CHECK_LOGGING`. It is deprecated since Gotenberg 8.40 and its replacement, `API_DISABLE_HEALTH_CHECK_ROUTE_TELEMETRY`, is already `true` by default, so the logs do not change.
- The pod sets `automountServiceAccountToken` from `serviceAccount.automount` (default `false`). With `serviceAccount.create: false` the pod no longer mounts the token of the `default` service account.
- `httpRoute.hostnames` are rendered with `tpl`.
- `serviceMonitor.interval` is `30s` (it was empty, the Prometheus default) and `serviceMonitor.scrapeTimeout` is `10s`.
- `autoscaling.targetMemoryUtilizationPercentage` is now a documented key (empty by default, the memory metric stays off).
- A parent chart can set `enabled`, which the chart ignores.
- New keys: `tmpSizeLimit`, `startupProbe`, `service.annotations`, `serviceMonitor.annotations`, `serviceMonitor.scrapeTimeout`, `serviceMonitor.relabelings`, `serviceMonitor.metricRelabelings`, `topologySpreadConstraints`, `priorityClassName`, `terminationGracePeriodSeconds` and `initContainers`.
