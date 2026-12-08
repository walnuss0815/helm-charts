# text-embeddings-inference

![Version: 2.0.0](https://img.shields.io/badge/Version-2.0.0-informational?style=flat-square) ![Type: application](https://img.shields.io/badge/Type-application-informational?style=flat-square) ![AppVersion: cpu-1.9.4](https://img.shields.io/badge/AppVersion-cpu--1.9.4-informational?style=flat-square)

A Helm chart for Hugging Face Text Embeddings Inference, a fast server for text embedding models with an OpenAI-compatible API

**Homepage:** <https://huggingface.co/docs/text-embeddings-inference>

## Maintainers

| Name | Email | URL |
| ---- | ------ | --- |
| walnuss0815 | <walnuss0815@gmail.com> | <https://github.com/walnuss0815> |

## Source Code

* <https://github.com/huggingface/text-embeddings-inference>
* <https://github.com/walnuss0815/helm-charts/tree/main/charts/text-embeddings-inference>

[Text Embeddings Inference](https://github.com/huggingface/text-embeddings-inference)
(TEI) serves text embedding models behind an OpenAI-compatible API
(`/v1/embeddings`). Any client that supports an OpenAI-style embeddings
endpoint can use it, e.g. the `openai-like` embedding backend of paperless-ngx,
which uses this chart as a subchart.

## Prerequisites

None are required with the default values. The first start downloads the model from Hugging Face, so the pod needs access to `huggingface.co`.

### Optional

| Operator or CRDs | Needed for |
|------------------|------------|
| [External Secrets Operator](https://external-secrets.io/) 2.8 or newer | a generated `auth.apiKey` with `auth.enabled: true` (avoid it with `auth.apiKey.value` or `auth.apiKey.secretKeyRef`) |
| [Prometheus Operator](https://prometheus-operator.dev/) CRDs | `serviceMonitor.enabled` |
| [Gateway API CRDs](https://gateway-api.sigs.k8s.io/) | `httpRoute.enabled` |

## Value shapes

### Secret settings

A secret setting has the keys `generate` (only where the values table shows a generated default), `value` and `secretKeyRef` (`name` and `key`). The first one that is set wins:

1. `secretKeyRef.name`: the chart reads the key `secretKeyRef.key` of your Secret. `key` is required, `name` and `key` are rendered with `tpl`.
2. `value`: plain text, stored in a Secret the chart manages and referenced through `secretKeyRef`. It is never written into the pod spec.
3. `generate: true`: the External Secrets Operator generates a random alphanumeric value of 32 characters once and stores it in the Secret `<fullname>-<purpose>-generated` (for example `<fullname>-password-generated`). Read it with `kubectl get secret <fullname>-<purpose>-generated -o jsonpath='{.data.<key>}' | base64 -d`. Deleting the Secret generates a new value (rotation); the Secret survives `helm uninstall`.

If none is set, rendering fails and names the key and the three options. Prefer `secretKeyRef`: a `value` is stored in the Helm release.

### Probes

`livenessProbe`, `readinessProbe` and `startupProbe` (where the chart has them) take a Kubernetes probe object and are documented once as a whole. `null` disables a probe; an empty object (`{}`) does not, because Helm merges it into the default. Helm merges maps, so a probe type in your values is added to the default one: set the default type to `null` to replace it.

### Resources

`resources` takes the Kubernetes `resources` object. The defaults set requests and a memory limit, plus a CPU limit of whole cores (at least `1`). Set a key to `null` to remove it.

### Security contexts

`podSecurityContext` and `securityContext` take the Kubernetes security context objects. The defaults run as a non-root user with all capabilities dropped and the `RuntimeDefault` seccomp profile. Helm merges maps: set a key to `null` to remove it, or the whole value to `null`.

## Quick start

```yaml
model:
  id: BAAI/bge-m3

# On CPU, long-context models need a lower batch limit, see "Long-context models on CPU"
extraArgs:
  - --max-batch-tokens=2048

resources:
  limits:
    memory: 4Gi
```

Inside the cluster, use the base URL
`http://<release>-text-embeddings-inference:8080/v1`. To try it from your
machine:

```sh
kubectl port-forward svc/<release>-text-embeddings-inference 8080:8080
curl http://127.0.0.1:8080/v1/embeddings \
  -H "Content-Type: application/json" \
  -d '{"model": "BAAI/bge-m3", "input": "Hello world"}'
```

## Model cache

Models are downloaded from Hugging Face into `/data` on first start. The cache
only holds downloadable models and needs no backup. It is a PersistentVolumeClaim
(`persistence.data`, 5Gi by default; size it for your model) so restarts skip the
download. With `persistence.data.enabled: false` and no
`persistence.data.existingClaim`, an `emptyDir` limited by
`persistence.data.sizeLimit` is used and the model is downloaded again on every
pod start; a model larger than the limit evicts the pod.

The volume is `ReadWriteOnce` and the strategy is `Recreate`, so a new pod
never waits for a volume that the old pod still holds. The pod is replaced
rather than rolled, so expect a short outage while the model loads.
`replicaCount` above `1` fails rendering. To scale out, install one release per
replica, each with its own cache, and put your own load balancer in front.

## Image tags

The default tag (`cpu-<version>`) runs on amd64 CPUs. For arm64, set
`image.tag` to `cpu-arm64-<version>`. For NVIDIA GPUs, use a tag without the
`cpu-` prefix that matches your GPU architecture (e.g. `89-<version>`), request
the GPU and use the runtime class of the NVIDIA container runtime:

```yaml
image:
  tag: 89-1.9.4

runtimeClassName: nvidia

resources:
  limits:
    nvidia.com/gpu: "1"
```

The GPU images have not been tested with the chart. Their entrypoint runs
`nvidia-smi` and, if `/usr/local/nvidia/lib64` exists, writes
`/etc/ld.so.conf.d/nvidia-host.conf` and runs `ldconfig`. That fails with the
default read-only root filesystem and a non-root user. If the pod fails at
start with such an error, run as root with a writable root filesystem:

```yaml
podSecurityContext:
  runAsNonRoot: false
  runAsUser: 0
  runAsGroup: 0
securityContext:
  runAsNonRoot: false
  runAsUser: 0
  runAsGroup: 0
  readOnlyRootFilesystem: false
```

## API key

Without authentication, anyone who can reach the Service can use the server.
To require an API key, set `auth.enabled: true`. By default the External
Secrets Operator generates the key (see [Prerequisites](#prerequisites)); read
it as described in [Value shapes](#value-shapes) (the Secret is
`<fullname>-api-key-generated`, the key `api-key`). To bring your own key,
preferably reference an existing Secret:

```yaml
auth:
  enabled: true
  apiKey:
    secretKeyRef:
      name: tei-api-key
      key: api-key
```

Clients then send `Authorization: Bearer <key>`. `/health` and `/metrics` stay
public.

## Long-context models on CPU

On CPU, TEI warms up by running one sequence of
`min(the model's maximum input, --max-batch-tokens)` tokens. The default
`--max-batch-tokens` is 16384, so a model like `BAAI/bge-m3` (8192 tokens) warms
up with a full 8192-token sequence. Attention memory grows with the square of
the sequence length, which together with the weights exceeds 6Gi and gets the
container OOM-killed right after the "Warming up model" log line.

Set `--max-batch-tokens` a little above the longest input your client sends.
For example, paperless-ngx sends chunks of about 1024 tokens, and
`--max-batch-tokens=2048` keeps `BAAI/bge-m3` at about 2 GiB of memory (3.3 GiB
peak with file cache) on 2 CPU threads. Longer inputs are truncated, because
`--auto-truncate` is on by default. The log line "Backend does not support a
batch size > 8" is harmless.

## Resources

The default memory limit (`512Mi`) is sized for the default model; larger
models need more, see "Long-context models on CPU" for `BAAI/bge-m3`.

TEI runs inference on all CPU cores it can see. The chart sets
`RAYON_NUM_THREADS` and `OMP_NUM_THREADS` to `resources.limits.cpu`, which keeps
the thread pools of the Candle backend in line with the CPU limit (the ONNX
Runtime backend reads the limit itself). Set either variable in `env` to
replace it. On nodes with many cores, also limit the tokenizer threads, e.g.
`extraArgs: ["--tokenization-workers=2"]`; the default is the node's core count
minus one.

## Values

### General

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| replicaCount | int | `1` | Number of pod replicas. Must be `1`: the model cache volume is `ReadWriteOnce`, so replicas cannot share it |
| image.repository | string | `"ghcr.io/huggingface/text-embeddings-inference"` | Container image repository. Tags are prefixed by hardware: `cpu-<version>` (amd64), `cpu-arm64-<version>` for arm64, and tags without `cpu-` (e.g. `89-<version>`) for NVIDIA GPUs |
| image.pullPolicy | string | `"IfNotPresent"` | Image pull policy |
| image.tag | string | `""` | Image tag. Defaults to the chart's `appVersion` if not set |
| imagePullSecrets | list | `[]` | Secrets for pulling images from a private registry |
| nameOverride | string | `""` | Override the chart name |
| fullnameOverride | string | `""` | Override the full resource name |
| serviceAccount.create | bool | `true` | Specifies whether a service account should be created |
| serviceAccount.automount | bool | `false` | Automatically mount the service account's API credentials. Text Embeddings Inference does not need access to the Kubernetes API |
| serviceAccount.annotations | object | `{}` | Annotations to add to the service account |
| serviceAccount.name | string | `""` | Name of the service account to use. If not set and `create` is `true`, a name is generated using the fullname template |
| podAnnotations | object | `{}` | Annotations to add to the pod |
| podLabels | object | `{}` | Labels to add to the pod |

### Security

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| podSecurityContext | object | `{"fsGroup":1000,"fsGroupChangePolicy":"OnRootMismatch","runAsGroup":1000,"runAsNonRoot":true,"runAsUser":1000,"seccompProfile":{"type":"RuntimeDefault"}}` | Pod-level security context. Runs as UID and GID `1000`, because the image runs as root otherwise; `fsGroup` makes the model cache writable for that user. Helm merges maps: set a key to `null` to remove it, or the whole value to `null`. See [Value shapes](#value-shapes) |
| securityContext | object | `{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]},"readOnlyRootFilesystem":true,"runAsGroup":1000,"runAsNonRoot":true,"runAsUser":1000}` | Container-level security context. The root filesystem is read-only: the server only writes to the model cache (`/data`). See [Value shapes](#value-shapes) |

### Networking

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| service.type | string | `"ClusterIP"` | Kubernetes Service type |
| service.port | int | `8080` | Service port. Traffic is forwarded to container port 8080 |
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
| resources | object | `{"limits":{"cpu":"2","memory":"512Mi"},"requests":{"cpu":"100m","memory":"256Mi"}}` | CPU and memory requests and limits of the container. Measured with Docker (read-only root, 2 CPUs, 512 MiB) and the default model: 160-180 MiB idle, a peak of 260 MiB under 8 parallel requests of 8 inputs of about 256 tokens each, and 380 MiB while the model is downloaded (file cache included). The thread variables `RAYON_NUM_THREADS` and `OMP_NUM_THREADS` follow the CPU limit. Larger models need a higher memory limit, e.g. about 3-4Gi for `BAAI/bge-m3` on CPU with `--max-batch-tokens=2048` (see the README). See [Value shapes](#value-shapes) |
| startupProbe | object | `{"failureThreshold":60,"httpGet":{"path":"/health","port":"http"},"periodSeconds":10,"timeoutSeconds":5}` | Startup probe configuration. `null` disables the probe. The first start downloads the model, so up to 10 minutes are allowed. See [Value shapes](#value-shapes) |
| livenessProbe | object | `{"failureThreshold":3,"httpGet":{"path":"/health","port":"http"},"periodSeconds":30,"timeoutSeconds":10}` | Liveness probe configuration. `null` disables the probe. See [Value shapes](#value-shapes) |
| readinessProbe | object | `{"failureThreshold":3,"httpGet":{"path":"/health","port":"http"},"periodSeconds":10,"timeoutSeconds":5}` | Readiness probe configuration. `null` disables the probe. See [Value shapes](#value-shapes) |

### Environment

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| env | object | `{}` | Additional environment variables as a map of variable name to a value, or to a Kubernetes `valueFrom` object, e.g. `MY_SECRET: {secretKeyRef: {name: my-secret, key: my-key}}`. An entry named `PORT`, `HF_HOME`, `HUGGINGFACE_HUB_CACHE`, `API_KEY`, `RAYON_NUM_THREADS` or `OMP_NUM_THREADS` replaces the chart's own value (changing `PORT` breaks the probes) |
| envFrom | list | `[]` | Additional environment variables from ConfigMaps or Secrets, using the Kubernetes `envFrom` list syntax |

### Storage

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| persistence.data.enabled | bool | `true` | Create a PersistentVolumeClaim for this volume, the model cache (`/data`). It only holds downloadable models and needs no backup. If `false` and `existingClaim` is not set, an `emptyDir` is used and the model is downloaded again on every pod start |
| persistence.data.existingClaim | string | `""` | Name of an existing PersistentVolumeClaim to use instead of creating one. Rendered with `tpl` |
| persistence.data.annotations | object | `{}` | Annotations to add to the PersistentVolumeClaim, e.g. `helm.sh/resource-policy: keep` to keep it when the release is uninstalled |
| persistence.data.labels | object | `{}` | Labels to add to the PersistentVolumeClaim |
| persistence.data.storageClass | string | `""` | Storage class of the PersistentVolumeClaim. Empty omits the field, `-` sets `storageClassName: ""` |
| persistence.data.accessModes | list | `["ReadWriteOnce"]` | Access modes of the PersistentVolumeClaim |
| persistence.data.size | string | `"5Gi"` | Size of the PersistentVolumeClaim |
| persistence.data.sizeLimit | string | `"5Gi"` | Size limit of the `emptyDir` used if `enabled` is `false` and `existingClaim` is not set. A model that does not fit evicts the pod |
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
| terminationGracePeriodSeconds | int | `30` | Seconds the pod gets to shut down before it is killed. The server shuts down gracefully on `SIGTERM` |
| runtimeClassName | string | `""` | Runtime class name of the pod. NVIDIA GPU images usually need the runtime class of the NVIDIA container runtime, e.g. `nvidia` |

### Extras

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| initContainers | list | `[]` | Additional init containers, using the Kubernetes `initContainers` syntax. The list is rendered with `tpl` |
| extraManifests | list | `[]` | Extra Kubernetes manifests to deploy alongside the chart. Each entry is a string or a map and is rendered with `tpl` |

### Application

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| model.id | string | `"sentence-transformers/all-MiniLM-L6-v2"` | Hugging Face model ID or local path passed as `--model-id`. The small default suits tests; e.g. `BAAI/bge-m3` is a strong multilingual model |
| model.revision | string | `""` | Model revision (commit, branch or tag) passed as `--revision`. Empty uses the default branch |
| extraArgs | list | `[]` | Additional arguments for `text-embeddings-router`, e.g. `--max-batch-tokens=2048` (see the README on long-context models), `--auto-truncate` or `--tokenization-workers=2` |
| auth.enabled | bool | `false` | Turn on authentication: clients must send the API key as `Authorization: Bearer <key>`. `/health` and `/metrics` stay public. With `false`, anyone who can reach the Service can use the server |
| auth.apiKey | object | generated | API key clients must send while `auth.enabled` is `true` (`API_KEY`). A generated key is created once and kept; delete its Secret to rotate it. See [Value shapes](#value-shapes) |

## Upgrading to v2.0.0

Before upgrading, keep the model cache volume. `persistence.data.keep` was `true` by default and set `helm.sh/resource-policy: keep` on the PersistentVolumeClaim. The key is removed, so the next upgrade drops the annotation and `helm uninstall` would delete the volume. The cache only holds downloadable models, so the loss would cost a new download. To keep the old behaviour, set it in your values before you upgrade:

```yaml
persistence:
  data:
    annotations:
      helm.sh/resource-policy: keep
```

| Old key | New key |
|---------|---------|
| `persistence.data.keep: true` | `persistence.data.annotations: {helm.sh/resource-policy: keep}` |
| `apiKey` | `auth.apiKey`, together with `auth.enabled: true` |

The values are now validated by `values.schema.json`: rendering fails for removed keys such as `persistence.data.keep` and `apiKey`, for unknown keys and for wrong types. It also fails if `auth.apiKey.value` or `auth.apiKey.secretKeyRef` is set while `auth.enabled` is `false`. Quote numbers in string fields, e.g. an API key `value: "12345"`. The PVC name (`<fullname>-data`), access modes and size are unchanged, and so are the Service (`<fullname>`, port `8080`), the chart-managed Secret (`<fullname>`, key `api-key`) and the container name.

Behaviour changes:

- `persistence.data.enabled` is `true` (it was `false`). A release that used the `emptyDir` gets a new PersistentVolumeClaim `<fullname>-data` of `5Gi` and needs a default StorageClass or `persistence.data.storageClass`. Set `enabled: false` to keep the `emptyDir`. Its `sizeLimit` is now `5Gi` (it was empty), so a model larger than that evicts the pod: raise it.
- `replicaCount` above `1` fails rendering, because the cache volume is `ReadWriteOnce`. Install one release per replica to scale out.
- Authentication is optional and off, as before, but needs `auth.enabled: true`. With it and no `value` or `secretKeyRef`, the External Secrets Operator generates the key (`generate` is `true`, see [Prerequisites](#prerequisites)). Existing releases that set a key keep working with `auth.enabled: true`.
- `resources.limits.cpu` is `"2"` (there was no CPU limit) and `resources.limits.memory` is `512Mi` (it was `1Gi`). `512Mi` fits the default model (peak 380 MiB while it downloads). Larger models need a higher limit: check yours before upgrading, or the pod is OOM-killed.
- The default `env.RAYON_NUM_THREADS: "1"` is removed. `RAYON_NUM_THREADS` and `OMP_NUM_THREADS` now follow `resources.limits.cpu` (`2`), unless `env` sets them.
- The pod no longer mounts an `emptyDir` at `/tmp`: the server writes nothing there.
- The pod sets `automountServiceAccountToken` from `serviceAccount.automount` (default `false`). With `serviceAccount.create: false` the pod no longer mounts the token of the `default` service account.
- `livenessProbe`, `readinessProbe` and `startupProbe` are disabled with `null`, not with `{}` (Helm merged `{}` into the default before as well).
- `httpRoute.hostnames` are rendered with `tpl`.
- `serviceMonitor.interval` is `30s` (it was empty, the Prometheus default) and `serviceMonitor.scrapeTimeout` is `10s`.
- The Helm test pod has resource requests and limits.
- A parent chart can set `enabled`, which the chart ignores.
- New keys: `service.annotations`, `persistence.data.labels`, `topologySpreadConstraints`, `priorityClassName`, `terminationGracePeriodSeconds`, `runtimeClassName`, `initContainers`, `serviceMonitor.annotations`, `serviceMonitor.scrapeTimeout`, `serviceMonitor.relabelings` and `serviceMonitor.metricRelabelings`.

## Upgrading to v1.0.0

| Old key | New key |
|---------|---------|
| `persistence.enabled` | `persistence.data.enabled` |
| `persistence.existingClaim` | `persistence.data.existingClaim` |
| `persistence.annotations` | `persistence.data.annotations` |
| `persistence.storageClass` | `persistence.data.storageClass` |
| `persistence.accessModes` | `persistence.data.accessModes` |
| `persistence.size` | `persistence.data.size` |
| `persistence.sizeLimit` | `persistence.data.sizeLimit` |
| `envFrom` (map of `NAME: valueFrom`) | `env` (same entries); `envFrom` is now a Kubernetes `envFrom` list |

Rendering fails if an old key is set. Behaviour changes:

- The PersistentVolumeClaim name (`<fullname>-data`), access modes and size are unchanged, so an upgrade adopts the existing PVC.
- The created PersistentVolumeClaim is kept when the release is uninstalled (`persistence.data.keep: true`, `helm.sh/resource-policy: keep`).
- `persistence.data.existingClaim` is now used even if `persistence.data.enabled` is `false`.
- `resources.limits.cpu` was removed, so the container is no longer throttled. `env.RAYON_NUM_THREADS` should match the CPU request.

----------------------------------------------
Autogenerated from chart metadata using [helm-docs v1.15.1](https://github.com/norwoodj/helm-docs/releases/v1.15.1)
