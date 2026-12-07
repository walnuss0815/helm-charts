# tika

![Version: 1.0.0](https://img.shields.io/badge/Version-1.0.0-informational?style=flat-square) ![Type: application](https://img.shields.io/badge/Type-application-informational?style=flat-square) ![AppVersion: 3.4.0.0-full](https://img.shields.io/badge/AppVersion-3.4.0.0--full-informational?style=flat-square)

Apache Tika server for extracting text and metadata from documents

**Homepage:** <https://tika.apache.org/>

## Maintainers

| Name | Email | URL |
| ---- | ------ | --- |
| walnuss0815 | <walnuss0815@gmail.com> | <https://github.com/walnuss0815> |

## Source Code

* <https://github.com/apache/tika-docker>
* <https://github.com/apache/tika>
* <https://github.com/walnuss0815/helm-charts/tree/main/charts/tika>

Apache Tika server that extracts text and metadata from documents, with OCR through Tesseract. The paperless-ngx chart uses it as a subchart.

## Prerequisites

### Required with the default values

None: the chart needs no operator or CRDs with the default values.

### Optional

| Operator or CRDs | Needed for |
|------------------|------------|
| [Gateway API CRDs](https://gateway-api.sigs.k8s.io/) | `httpRoute.enabled` |
| [Metrics Server](https://github.com/kubernetes-sigs/metrics-server) | `autoscaling.enabled` |

## Value shapes

### Probes

`livenessProbe`, `readinessProbe` and `startupProbe` (where the chart has them) take a Kubernetes probe object and are documented once as a whole. `null` disables a probe; an empty object (`{}`) does not, because Helm merges it into the default. Helm merges maps, so a probe type in your values is added to the default one: set the default type to `null` to replace it.

### Resources

`resources` takes the Kubernetes `resources` object. The defaults set requests and a memory limit, plus a CPU limit of whole cores (at least `1`). Set a key to `null` to remove it.

### Security contexts

`podSecurityContext` and `securityContext` take the Kubernetes security context objects. The defaults run as a non-root user with all capabilities dropped and the `RuntimeDefault` seccomp profile. Helm merges maps: set a key to `null` to remove it, or the whole value to `null`.

The root filesystem is read-only. Tika Server does not start without a writable `/tmp`: it creates a status file there for its forked child process, and it spools uploads and the temporary files of Tesseract and ImageMagick there. The chart therefore mounts an `emptyDir` at `/tmp`, limited by `tmpSizeLimit`. The pod is evicted if the files in it grow beyond the limit, so raise it if you process very large documents. Nothing else is written.

## Memory

The image runs two JVMs: a watchdog (PID 1) and the child that serves port `9998`. The child is restarted if it crashes, runs out of memory or a request takes longer than 5 minutes. Each JVM sizes its maximum heap as 25 % of the container's memory limit (512 MiB each with the default `2Gi`). OCR runs in native processes (Tesseract, ImageMagick) outside the heap, so most of the remaining memory is for them. The default `resources` were measured with an OCR of a 10-page A4 scan at 300 dpi.

To change the heap, set `JAVA_TOOL_OPTIONS`. Two JVMs can each claim the heap you give them, so a higher share leaves less memory for OCR; raise `resources.limits.memory` (and the request, which equals the limit) together with it:

```yaml
env:
  JAVA_TOOL_OPTIONS: "-XX:MaxRAMPercentage=50"
```

Tesseract sizes its OpenMP threads from the CPUs of the node, not from the CPU limit. The chart sets `OMP_THREAD_LIMIT` to `resources.limits.cpu` (rounded up to whole cores) so it stays within the limit. An `env` entry of the same name replaces it. If you remove `resources.limits.cpu`, `OMP_THREAD_LIMIT` falls back to the allocatable CPUs of the node.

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
| podSecurityContext | object | `{"runAsGroup":35002,"runAsNonRoot":true,"runAsUser":35002,"seccompProfile":{"type":"RuntimeDefault"}}` | Pod-level security context. Runs as the image's non-root user `35002`. Helm merges maps: set a key to `null` to remove it, or the whole value to `null`. See [Value shapes](#value-shapes) |
| securityContext | object | `{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]},"readOnlyRootFilesystem":true,"runAsGroup":35002,"runAsNonRoot":true,"runAsUser":35002,"seccompProfile":{"type":"RuntimeDefault"}}` | Container-level security context. The root filesystem is read-only: Tika and Tesseract only write temporary files, and the server does not start without a writable `/tmp`, which is an `emptyDir` limited by `tmpSizeLimit`. See [Value shapes](#value-shapes) |

### Networking

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| service.type | string | `"ClusterIP"` | Kubernetes Service type |
| service.port | int | `9998` | Service port. Traffic is forwarded to container port 9998 |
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
| resources | object | `{"limits":{"cpu":"2","memory":"2Gi"},"requests":{"cpu":"100m","memory":"2Gi"}}` | CPU and memory requests and limits of the container. Measured with Docker (2 CPUs, 2 GiB, read-only root filesystem): 180 MiB idle and a peak of 1.27 GiB while OCR-ing a 10-page A4 scan at 300 dpi. The memory request equals the limit because the server is a JVM (two, in fact), and the CPU limit is two whole cores for OCR. See [Value shapes](#value-shapes) |
| startupProbe | object | `{"failureThreshold":30,"httpGet":{"path":"/","port":"http"},"periodSeconds":5,"timeoutSeconds":2}` | Startup probe configuration. The start takes 2 to 15 seconds, depending on the CPU. `null` disables the probe. See [Value shapes](#value-shapes) |
| livenessProbe | object | `{"failureThreshold":3,"httpGet":{"path":"/","port":"http"},"periodSeconds":10,"timeoutSeconds":2}` | Liveness probe configuration. `null` disables the probe. See [Value shapes](#value-shapes) |
| readinessProbe | object | `{"failureThreshold":3,"httpGet":{"path":"/","port":"http"},"periodSeconds":10,"timeoutSeconds":2}` | Readiness probe configuration. `null` disables the probe. See [Value shapes](#value-shapes) |
| autoscaling.enabled | bool | `false` | Specifies whether a Horizontal Pod Autoscaler should be created |
| autoscaling.minReplicas | int | `1` | Minimum number of replicas |
| autoscaling.maxReplicas | int | `100` | Maximum number of replicas |
| autoscaling.targetCPUUtilizationPercentage | int | `80` | Target average CPU utilization in percent. Empty disables the CPU metric |
| autoscaling.targetMemoryUtilizationPercentage | string | `""` | Target average memory utilization in percent. Empty disables the memory metric |
| autoscaling.behavior | object | `{}` | Scaling behavior of the HorizontalPodAutoscaler |

### Environment

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| env | object | `{}` | Additional environment variables as a map of variable name to a value, or to a Kubernetes `valueFrom` object, e.g. `MY_SECRET: {secretKeyRef: {name: my-secret, key: my-key}}`. An entry named like one of the chart's own variables replaces it |
| envFrom | list | `[]` | Additional environment variables from ConfigMaps or Secrets, using the Kubernetes `envFrom` list syntax |

### Storage

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| tmpSizeLimit | string | `"1Gi"` | Size limit of the `emptyDir` mounted at `/tmp`. Empty for no limit. Tika spools uploads and OCR temporary files there, and the pod is evicted if it grows beyond the limit |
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

## Upgrading to v1.0.0

No keys are renamed or removed. The values are now validated by `values.schema.json`: rendering fails for unknown keys and for wrong types, for example a stray `extraEnv` (use `env`). Quote numbers in string fields.

Behaviour changes:

- The root filesystem is read-only (`securityContext.readOnlyRootFilesystem: true`) and `/tmp` is an `emptyDir` limited by the new key `tmpSizeLimit` (default `1Gi`). If you override `securityContext` as a whole, or mount a volume at `/tmp` in `volumeMounts`, adjust it: a second mount at `/tmp` fails the pod, so remove the extra mount and use `tmpSizeLimit` instead.
- `resources` changed: the memory request is `2Gi` (it was `512Mi`) and equals the limit, and the CPU limit is `2` (there was none before). Check that your nodes have room for it.
- `OMP_THREAD_LIMIT` is set from `resources.limits.cpu`. Set it in `env` to replace it.
- A `startupProbe` is new, and the liveness and readiness probes have timings (period 10 s, timeout 2 s, 3 failures). They still check `/`.
- The pod sets `automountServiceAccountToken` from `serviceAccount.automount` (default `false`). With `serviceAccount.create: false` the pod no longer mounts the token of the `default` service account.
- `httpRoute.hostnames` are rendered with `tpl`.
- The `securityContext` sets the `RuntimeDefault` seccomp profile on the container too (the pod already set it).
- The Helm test pod has resource requests and limits and a read-only root filesystem.
- New keys: `enabled` (lets a parent chart set `tika.enabled`, otherwise ignored), `tmpSizeLimit`, `startupProbe`, `service.annotations`, `autoscaling.targetMemoryUtilizationPercentage` (now declared in `values.yaml`, so the schema accepts it), `autoscaling.behavior`, `initContainers`, `topologySpreadConstraints`, `priorityClassName` and `terminationGracePeriodSeconds`.
