# immich-upload-optimizer

> **:exclamation: This Helm Chart is deprecated!**

![Version: 2.0.2](https://img.shields.io/badge/Version-2.0.2-informational?style=flat-square) ![Type: application](https://img.shields.io/badge/Type-application-informational?style=flat-square) ![AppVersion: v0.5.6](https://img.shields.io/badge/AppVersion-v0.5.6-informational?style=flat-square)

A Helm chart for Immich Upload Optimizer, the smart upload proxy that optimizes images losslessly and transcodes videos with hardware acceleration before they reach Immich

**Homepage:** <https://github.com/miguelangel-nubla/immich-upload-optimizer>

## Maintainers

| Name | Email | URL |
| ---- | ------ | --- |
| walnuss0815 | <walnuss0815@gmail.com> | <https://github.com/walnuss0815> |

## Source Code

* <https://github.com/miguelangel-nubla/immich-upload-optimizer>
* <https://github.com/walnuss0815/helm-charts/tree/main/charts/immich-upload-optimizer>

An upload proxy in front of an [Immich](https://immich.app) server. It optimizes images and transcodes videos before they reach Immich.

> **Deprecated:** the upstream project is retired (v0.5.6 is its last release) and replaced by [immich-optimizer](https://github.com/miguelangel-nubla/immich-optimizer), which is not a drop-in replacement (see its [migration guide](https://github.com/miguelangel-nubla/immich-optimizer/blob/main/docs/migration.md)). This chart gets no further updates and is removed in a later release. The immich chart no longer bundles it since its 2.0.0 release.

## Prerequisites

### Required with the default values

None.

### Optional

| Operator or CRDs | Needed for |
|------------------|------------|
| [Gateway API CRDs](https://gateway-api.sigs.k8s.io/) | `httpRoute.enabled` |
| A GPU device plugin | requesting an accelerator device in `resources` (see [Hardware acceleration](#hardware-acceleration)) |

A running Immich server is required: set `upstream` to its URL.

## Quick start

`upstream` (the Immich server this proxy fronts) is required:

```yaml
upstream: "http://immich-server:2283"
```

This chart is a proxy: point the Immich client at this chart's Service and let it
optimize images / transcode videos before they are stored on the Immich server.

The container listens on the port of `listen`; `service.port` only changes the port of the Service.

## Tasks configuration

Immich Upload Optimizer maps file extensions to shell commands in a YAML tasks
file. Configure it via `config.tasks` (rendered into a ConfigMap at
`/config/tasks.yaml` and referenced by `IUO_TASKS_FILE`):

```yaml
config:
  tasks:
    - name: jpeg-xl
      command: cjxl --lossless_jpeg=1 {{.folder}}/{{.name}}.{{.extension}} {{.folder}}/{{.name}}-new.jxl && rm {{.folder}}/{{.name}}.{{.extension}}
      extensions: [jpeg, jpg, png]
    - name: passthrough-videos
      command: ""
      extensions: [mp4, mov]
```

> `${TOKEN}`-style placeholders in a `command` are shell-expanded by the proxy at
> runtime, so values from `env` or `envFrom` (e.g. Kubernetes Secrets) are
> available directly. The base tasks ConfigMap stays plaintext - never put real
> secrets in `command` itself; reference them via `env` or `envFrom`.

The root filesystem is read-only. Tasks must write to the working folder they are given (below `/tmp`, an `emptyDir` limited by `tmpSizeLimit`), nothing else.

## Memory and scratch space

The proxy buffers every upload in memory and writes it to `/tmp` about three times (upload, work copy, tool output). The default `resources` and `tmpSizeLimit` suit uploads of up to about 500 MB. For larger videos raise `resources.limits.memory` (about 3.2 times the largest upload) and `tmpSizeLimit`: the pod is evicted if `/tmp` exceeds the limit, and every upload in flight is lost when the pod is killed, because the proxy has no graceful shutdown. At most 10 tasks run at the same time.

The Go runtime does not read the CPU limit, so the chart sets `GOMAXPROCS` from `resources.limits.cpu`. The tools that tasks run (`cjxl`, `caesiumclt`, `HandBrakeCLI`, `ffmpeg`) choose their own thread counts: pass thread flags in the task command if they should stay within the CPU limit. Set `env.GOMAXPROCS` to replace the chart's value.

## Replicas

The proxy keeps no state on disk, so `replicaCount` may be above `1`. It keeps the state of each upload job in memory. Mobile uploads (the Immich apps) get the response directly and work with any number of replicas. Browser uploads are redirected to a status URL of the same proxy pod: with several replicas, configure session affinity at the Ingress or Gateway, or the browser gets "job not found".

## Hardware acceleration

The bundled image (amd64: jlesage/handbrake; arm64: plain Ubuntu) includes
HandBrakeCLI, FFmpeg, ImageMagick/libjxl, etc. Hardware video transcoding (NVIDIA
NVENC, Intel QSV/VAAPI, AMD VAAPI) is achieved by giving the proxy pod access to
the accelerator and driving it via task flags. Set the device resource directly in
the root `resources` block and schedule the pod on the right node:

```yaml
resources:
  requests:
    cpu: 100m
    memory: 512Mi
    nvidia.com/gpu: "1"
  limits:
    cpu: "2"
    memory: 2Gi
    nvidia.com/gpu: "1"

nodeSelector:
  nvidia.com/gpu.present: "true"
tolerations:
  - key: nvidia.com/gpu
    operator: Exists
```

The `nvidia.com/gpu` device resource lets the cluster device plugin inject the
accelerator into the container. Other accelerators use their own resource
names, e.g. `gpu.intel.com/i915: "1"` or `amd.com/gpu: "1"`. The pod runs as
UID `1000`: if the device nodes belong to a group such as `render` or `video`,
add its GID to `podSecurityContext.supplementalGroups`. NVIDIA setups usually also need `runtimeClassName: nvidia`. See the
[immich-upload-optimizer docs](https://github.com/miguelangel-nubla/immich-upload-optimizer)
for encoder flags to use inside task commands.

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
| image.repository | string | `"ghcr.io/miguelangel-nubla/immich-upload-optimizer"` | Container image repository. The default ships a multi-arch manifest: the amd64 variant is based on jlesage/handbrake (includes the HandBrake GUI + CLI and all codecs); the arm64 variant is a plain Ubuntu base with the CLI tools only |
| image.pullPolicy | string | `"IfNotPresent"` | Image pull policy |
| image.tag | string | `""` | Image tag. Defaults to the chart's `appVersion` if not set |
| imagePullSecrets | list | `[]` | Secrets for pulling images from a private registry |
| nameOverride | string | `""` | Override the chart name |
| fullnameOverride | string | `""` | Override the full resource name |
| serviceAccount.create | bool | `true` | Specifies whether a service account should be created |
| serviceAccount.automount | bool | `false` | Automatically mount the service account's API credentials |
| serviceAccount.annotations | object | `{}` | Annotations to add to the service account |
| serviceAccount.name | string | `""` | Name of the service account to use. If not set and `create` is `true`, a name is generated using the fullname template |
| podAnnotations | object | `{}` | Annotations to add to the pod |
| podLabels | object | `{}` | Labels to add to the pod |

### Security

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| podSecurityContext | object | `{"fsGroup":1000}` | Pod-level security context. See [Value shapes](#value-shapes) |
| securityContext | object | `{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]},"readOnlyRootFilesystem":true,"runAsGroup":1000,"runAsNonRoot":true,"runAsUser":1000,"seccompProfile":{"type":"RuntimeDefault"}}` | Container-level security context. Runs as UID and GID `1000`. The root filesystem is read-only: the proxy and its tools write only to the `emptyDir` at `/tmp`. See [Value shapes](#value-shapes) |

### Networking

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| service.type | string | `"ClusterIP"` | Kubernetes Service type |
| service.port | int | `2283` | Service port. The container listens on the port of `listen` |
| service.annotations | object | `{}` | Annotations to add to the Service |
| ingress.enabled | bool | `false` | Specifies whether an Ingress should be created |
| ingress.className | string | `""` | Ingress class name |
| ingress.annotations | object | `{}` | Annotations to add to the Ingress |
| ingress.hosts | list | `[{"host":"chart-example.local","paths":[{"path":"/","pathType":"ImplementationSpecific"}]}]` | Ingress hosts and their paths |
| ingress.tls | list | `[]` | Ingress TLS configuration |
| httpRoute.enabled | bool | `false` | Specifies whether a Gateway API HTTPRoute should be created |
| httpRoute.annotations | object | `{}` | Annotations to add to the HTTPRoute |
| httpRoute.parentRefs | list | `[{"name":"gateway","sectionName":"http"}]` | Gateways the HTTPRoute attaches to |
| httpRoute.hostnames | list | `["chart-example.local"]` | Hostnames the HTTPRoute matches. Each entry is rendered with `tpl` |
| httpRoute.rules | list | `[{"matches":[{"path":{"type":"PathPrefix","value":"/"}}]}]` | HTTPRoute rules, e.g. path matches and filters |

### Resources

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| resources | object | `{"limits":{"cpu":"2","memory":"2Gi"},"requests":{"cpu":"100m","memory":"512Mi"}}` | CPU and memory requests and limits of the container. The proxy buffers each upload in memory. Measured with the amd64 image under the chart's security settings (2 CPUs, 2 GiB): idle 2 MiB; a 15 MB, 24 MP JPEG converted to JXL peaked at 1.06 GiB (the `cjxl` process); a 425 MB video passed through peaked at 1.38 GiB, about 3.2 times the upload. Uploads of 500 MB or more need a higher memory limit. See [Value shapes](#value-shapes) |
| livenessProbe | object | `{"periodSeconds":30,"tcpSocket":{"port":"http"}}` | Liveness probe configuration. `null` disables the probe. The proxy has no health endpoint of its own and forwards every other path to Immich, so the probe only checks the port. See [Value shapes](#value-shapes) |
| readinessProbe | object | `{"periodSeconds":10,"tcpSocket":{"port":"http"}}` | Readiness probe configuration. `null` disables the probe. The proxy has no health endpoint of its own and forwards every other path to Immich, so the probe only checks the port. See [Value shapes](#value-shapes) |
| startupProbe | object | `{}` | Startup probe configuration. `null` disables the probe. The default is empty: the proxy is a static Go binary that listens right after it has read its tasks file. See [Value shapes](#value-shapes) |

### Environment

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| env | object | `{}` | Additional environment variables as a map of variable name to a value, or to a Kubernetes `valueFrom` object, e.g. `MY_SECRET: {secretKeyRef: {name: my-secret, key: my-key}}`. A variable named like one of the chart's own variables (`IUO_*`, `GOMAXPROCS`) replaces it. Values are rendered with `tpl`: a literal `{{`/`}}` must be escaped (e.g. `{{ "{{" }}`) |
| envFrom | list | `[]` | Additional environment variables from ConfigMaps or Secrets, using the Kubernetes `envFrom` list syntax |

### Storage

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| tmpSizeLimit | string | `"8Gi"` | Size limit of the `emptyDir` mounted at `/tmp`. Empty for no limit. Every upload is written there about three times (upload, work copy, tool output), so size it at three times the sum of the concurrent uploads (at most 10 tasks run at once): the pod is evicted if the limit is exceeded |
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
| runtimeClassName | string | `""` | Runtime class of the pod, e.g. `nvidia` for GPU access |

### Extras

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| initContainers | list | `[]` | Additional init containers, using the Kubernetes `initContainers` syntax. The list is rendered with `tpl` |
| extraManifests | list | `[]` | Extra Kubernetes manifests to deploy alongside the chart. Each entry is a string or a map and is rendered with `tpl` |

### Application

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| listen | string | `":2283"` | Address the proxy listens on inside the container, `<host>:<port>`. Maps to `IUO_LISTEN`. The container port is its port |
| upstream | string | `""` | Upstream Immich server URL, e.g. `http://immich-server:2283`. Maps to `IUO_UPSTREAM`. Required. Rendered with `tpl`, so it may reference chart values (e.g. `{{ .Release.Namespace }}`). A literal `{{`/`}}` in the URL (e.g. in an encoded query string) is parsed as a Go template and must be escaped (e.g. `{{ "{{" }}`) |
| filterPath | string | `"/api/assets"` | Only process uploads to this backend path. Maps to `IUO_FILTER_PATH` |
| filterFormKey | string | `"assetData"` | Only process uploads with this multipart form key. Maps to `IUO_FILTER_FORM_KEY` |
| tasksPath | string | `""` | Path of the tasks file. Maps to `IUO_TASKS_FILE`. Empty uses `/config/tasks.yaml`, the bundled ConfigMap mount |
| config.tasks | list | `[{"command":"cjxl --lossless_jpeg=1 {{.folder}}/{{.name}}.{{.extension}} {{.folder}}/{{.name}}-new.jxl && rm {{.folder}}/{{.name}}.{{.extension}}","extensions":["jpeg","jpg","png","pgx","pam","pnm","pgm","ppm","pfm","gif","exr"],"name":"jpeg-xl"},{"command":"","extensions":["avif","bmp","heic","heif","insp","jxl","psd","raw","rw2","svg","tiff","tif","webp"],"name":"passthrough-images"},{"command":"","extensions":["3gp","3gpp","avi","flv","m4v","mkv","mts","m2ts","m2t","mp4","insv","mpg","mpe","mpeg","mov","webm","wmv"],"name":"passthrough-videos"}]` | Task definitions (see TASKS.md / README), rendered under the `tasks` key of the generated `/config/tasks.yaml`. `${TOKEN}`-style placeholders in a task `command` are shell-expanded at runtime by `sh -c`, so values from `env` and `envFrom` (e.g. Kubernetes Secrets) are available directly |

## Upgrading to v2.0.0

No key was renamed or removed, and the names of the Deployment, Service, ServiceAccount and ConfigMap are unchanged. There is no data to keep: the chart has no PersistentVolumeClaim and no database.

The values are now validated by `values.schema.json`: rendering fails for unknown keys and for wrong types, which includes the keys removed in v1.0.0 (`extraEnv`, `extraEnvFrom`, `extraVolumes` and `extraVolumeMounts`) and an `envFrom` map. Quote numbers in string fields.

Behaviour changes:

- `resources` defaults to requests of `100m` CPU and `512Mi` memory and limits of `2` CPUs and `2Gi` memory. It was `100m`/`128Mi` with a memory limit of `512Mi` and no CPU limit. Helm merges maps: a `resources` value of your own keeps the new `limits.cpu` unless you set it to `null`.
- The `emptyDir` at `/tmp` has a size limit, `tmpSizeLimit` (default `8Gi`). The pod is evicted if the uploads in flight need more. Set it to an empty string for no limit.
- The container sets `GOMAXPROCS` from `resources.limits.cpu`, unless `env` sets it.
- The container port is the port of `listen`. It was `service.port`, so changing `service.port` alone broke the Service. `listen` must end in a port.
- The pod sets `automountServiceAccountToken` from `serviceAccount.automount` (default `false`). With `serviceAccount.create: false` the pod no longer mounts the token of the `default` service account.
- `httpRoute.hostnames` are rendered with `tpl`.
- The pod annotation `checksum/immich-upload-optimizer-config` is now `checksum/config`, so the pods restart once.
- The test pod has resources and a read-only root filesystem.
- A parent chart's `condition` can set `enabled`, which the chart ignores. immich sets `upload-optimizer.enabled` this way.
- The default `config.tasks` no longer has the `caesium` task. It passed `--output-dir`, which the `caesiumclt` of the image rejects, so uploads of `tiff`, `tif` and `webp` failed with HTTP 500. `passthrough-images` now lists these three extensions, and they are forwarded unoptimised. Add your own `caesium` task if you need it. A `config.tasks` value of your own replaces the whole list and is not affected.
- New keys: `tmpSizeLimit`, `service.annotations`, `topologySpreadConstraints`, `priorityClassName`, `terminationGracePeriodSeconds`, `runtimeClassName` and `initContainers`.

## Upgrading to v1.0.0

| Old key | New key |
|---------|---------|
| `extraEnv` | `env` |
| `extraEnvFrom` | `env` (a `valueFrom` object per variable) |
| `extraVolumes` | `volumes` |
| `extraVolumeMounts` | `volumeMounts` |

Rendering fails if an old key is set. Behaviour changes:

- `envFrom` is new and takes the Kubernetes `envFrom` list syntax (`configMapRef` / `secretRef`). It does not replace `extraEnvFrom`, which maps variable names to `valueFrom` objects: move those entries to `env`.
- A variable in `env` named like one of the chart's own `IUO_*` variables replaces it instead of adding a second entry.
- `env` values that are numbers or booleans are rendered as quoted strings.
- The Service gets a test pod (`helm test`) that checks the TCP port.

----------------------------------------------
Autogenerated from chart metadata using [helm-docs v1.15.1](https://github.com/norwoodj/helm-docs/releases/v1.15.1)
