# immich-upload-optimizer

![Version: 0.1.4](https://img.shields.io/badge/Version-0.1.4-informational?style=flat-square) ![Type: application](https://img.shields.io/badge/Type-application-informational?style=flat-square) ![AppVersion: v0.5.6](https://img.shields.io/badge/AppVersion-v0.5.6-informational?style=flat-square)

A Helm chart for Immich Upload Optimizer, the smart upload proxy that optimizes images losslessly and transcodes videos with hardware acceleration before they reach Immich

## Maintainers

| Name | Email | Url |
| ---- | ------ | --- |
| walnuss0815 | <walnuss0815@gmail.com> | <https://github.com/walnuss0815> |

### Required

- A running [Immich](https://immich.app) server (the proxy forwards uploads to it).

### Optional

- An Ingress controller (e.g. [ingress-nginx](https://kubernetes.github.io/ingress-nginx/)) when exposing the proxy via `ingress`
- [Gateway API](https://gateway-api.sigs.k8s.io/) when exposing the proxy via `httpRoute`
- GPU device plugins when requesting an accelerator device in `resources`

## Quick start

`upstream` (the Immich server this proxy fronts) is required:

```yaml
upstream: "http://immich-server:2283"

service:
  port: 2283
```

This chart is a proxy: point the Immich client at this chart's Service and let it
optimize images / transcode videos before they are stored on the Immich server.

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
    memory: 128Mi
    nvidia.com/gpu: "1"
  limits:
    memory: 512Mi
    nvidia.com/gpu: "1"

nodeSelector:
  nvidia.com/gpu.present: "true"
tolerations:
  - key: nvidia.com/gpu
    operator: Exists
```

The `nvidia.com/gpu` device resource lets the cluster device plugin inject the
accelerator into the container. See the
[immich-upload-optimizer docs](https://github.com/miguelangel-nubla/immich-upload-optimizer)
for encoder flags to use inside task commands.

## Values

### General

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| replicaCount | int | `1` | Number of pod replicas |
| image.repository | string | `"ghcr.io/miguelangel-nubla/immich-upload-optimizer"` | Container image repository. The default ships a multi-arch manifest: the amd64 variant is based on jlesage/handbrake (includes the HandBrake GUI + CLI and all codecs); the arm64 variant is a plain Ubuntu base with the CLI tools only. Pin a release tag (e.g. `v0.5.5`) for reproducibility |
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

### Application

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| listen | string | `":2283"` | Address the proxy listens on inside the container. Maps to `IUO_LISTEN` |
| upstream | string | `""` | Upstream Immich server URL, e.g. `http://immich-server:2283`. Maps to `IUO_UPSTREAM`. Required. Rendered with `tpl`, so it may reference chart values (e.g. `{{ .Release.Namespace }}`). A literal `{{`/`}}` in the URL (e.g. in an encoded query string) is parsed as a Go template and must be escaped (e.g. `{{ "{{" }}`) |
| filterPath | string | `"/api/assets"` | Only process uploads to this backend path. Maps to `IUO_FILTER_PATH` |
| filterFormKey | string | `"assetData"` | Only process uploads with this multipart form key. Maps to `IUO_FILTER_FORM_KEY` |
| tasksPath | string | `""` | Path of the tasks file. Maps to `IUO_TASKS_FILE`. Empty uses `/config/tasks.yaml`, the bundled ConfigMap mount |
| config.tasks | list | `[{"command":"cjxl --lossless_jpeg=1 {{.folder}}/{{.name}}.{{.extension}} {{.folder}}/{{.name}}-new.jxl && rm {{.folder}}/{{.name}}.{{.extension}}","extensions":["jpeg","jpg","png","pgx","pam","pnm","pgm","ppm","pfm","gif","exr"],"name":"jpeg-xl"},{"command":"caesiumclt --keep-dates --exif --quality=0 --output-dir={{.folder}} {{.folder}}/{{.name}}.{{.extension}}","extensions":["jpeg","jpg","png","tiff","tif","webp","gif"],"name":"caesium"},{"command":"","extensions":["avif","bmp","heic","heif","insp","jxl","psd","raw","rw2","svg"],"name":"passthrough-images"},{"command":"","extensions":["3gp","3gpp","avi","flv","m4v","mkv","mts","m2ts","m2t","mp4","insv","mpg","mpe","mpeg","mov","webm","wmv"],"name":"passthrough-videos"}]` | Task definitions (see TASKS.md / README), rendered under the `tasks` key of the generated `/config/tasks.yaml`. `${TOKEN}`-style placeholders in a task `command` are shell-expanded at runtime by `sh -c`, so values from `env` and `envFrom` (e.g. Kubernetes Secrets) are available directly |

### Security

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| podSecurityContext | object | `{"fsGroup":1000}` | Pod-level security context |
| securityContext | object | `{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]},"readOnlyRootFilesystem":true,"runAsGroup":1000,"runAsNonRoot":true,"runAsUser":1000,"seccompProfile":{"type":"RuntimeDefault"}}` | Container-level security context. The chart mounts a writable `emptyDir` at `/tmp` for encoder temp files; the rest of the root filesystem stays read-only |

### Networking

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| service.type | string | `"ClusterIP"` | Kubernetes Service type |
| service.port | int | `2283` | Service port. Also the container port: keep it in sync with the port in `listen` |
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
| resources | object | `{"limits":{"memory":"512Mi"},"requests":{"cpu":"100m","memory":"128Mi"}}` | CPU and memory requests and the memory limit of the container. For hardware video transcoding (NVIDIA NVENC, Intel QSV/VAAPI, AMD VAAPI), request the accelerator device here (e.g. `nvidia.com/gpu: "1"`, `gpu.intel.com/i915: "1"`, `amd.com/gpu: "1"`) and schedule the pod onto an accelerator node via `nodeSelector` and `tolerations`; drive the encoder via task flags. The bundled image variants (amd64: jlesage/handbrake; arm64: plain Ubuntu) already include HandBrakeCLI, FFmpeg, ImageMagick/libjxl etc. The default memory limit suits image-only optimization: video transcoding buffers large uploads and typically needs a higher limit, e.g. `1Gi`-`2Gi` |
| livenessProbe | object | `{"periodSeconds":30,"tcpSocket":{"port":"http"}}` | Liveness probe configuration. Empty (`{}`) disables the probe. The proxy exposes no unauthenticated health endpoint (the `/_immich-upload-optimizer/*` routes require job parameters), so a TCP socket check against the listener is used |
| readinessProbe | object | `{"periodSeconds":10,"tcpSocket":{"port":"http"}}` | Readiness probe configuration. Empty (`{}`) disables the probe. Gates the Service endpoints so traffic is only routed to a proxy that is accepting connections |
| startupProbe | object | `{}` | Startup probe configuration. Empty (`{}`) disables the probe |

### Environment

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| env | object | `{}` | Additional environment variables as a map of variable name to a value, or to a Kubernetes `valueFrom` object, e.g. `MY_SECRET: {secretKeyRef: {name: my-secret, key: my-key}}`. A variable named like one of the chart's own `IUO_*` variables replaces it. Values are rendered with `tpl`: a literal `{{`/`}}` must be escaped (e.g. `{{ "{{" }}`) |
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
Autogenerated from chart metadata using [helm-docs v1.14.2](https://github.com/norwoodj/helm-docs/releases/v1.14.2)
