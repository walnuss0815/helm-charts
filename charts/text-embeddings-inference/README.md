# text-embeddings-inference

![Version: 0.1.2](https://img.shields.io/badge/Version-0.1.2-informational?style=flat-square) ![Type: application](https://img.shields.io/badge/Type-application-informational?style=flat-square) ![AppVersion: cpu-1.9.4](https://img.shields.io/badge/AppVersion-cpu--1.9.4-informational?style=flat-square)

A Helm chart for Hugging Face Text Embeddings Inference, a fast server for text embedding models with an OpenAI-compatible API

**Homepage:** <https://huggingface.co/docs/text-embeddings-inference>

## Maintainers

| Name | Email | Url |
| ---- | ------ | --- |
| walnuss0815 | <walnuss0815@gmail.com> | <https://github.com/walnuss0815> |

## Source Code

* <https://github.com/huggingface/text-embeddings-inference>

[Text Embeddings Inference](https://github.com/huggingface/text-embeddings-inference)
(TEI) serves text embedding models behind an OpenAI-compatible API
(`/v1/embeddings`). Any client that supports an OpenAI-style embeddings
endpoint can use it, e.g. the `openai-like` embedding backend of paperless-ngx.

## Quick start

```yaml
model:
  id: BAAI/bge-m3

# On CPU, long-context models need a lower batch limit, see "Long-context models on CPU"
extraArgs:
  - --max-batch-tokens=2048

persistence:
  data:
    enabled: true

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
only holds downloadable models and needs no backup. Without
`persistence.data.enabled` or `persistence.data.existingClaim`, an `emptyDir` is
used and the model is downloaded again on every pod start.

Pods are replaced with the `Recreate` strategy, so a new pod never waits for a
`ReadWriteOnce` cache volume that the old pod still holds. All replicas stop
together during an update, so expect a short outage while the model loads.

## Image tags

The default tag (`cpu-<version>`) runs on amd64 CPUs. For arm64, set
`image.tag` to `cpu-arm64-<version>`. For NVIDIA GPUs, use a tag without the
`cpu-` prefix that matches your GPU architecture (e.g. `89-<version>`) and
request the GPU:

```yaml
image:
  tag: 89-1.9.4

resources:
  limits:
    nvidia.com/gpu: "1"
```

## API key

Without an API key, anyone who can reach the service can use it. To require
one, set `apiKey.value` (stored in a chart-managed Secret) or, preferably,
reference an existing Secret:

```yaml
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

TEI runs inference on all CPU cores it can see. Set `env.RAYON_NUM_THREADS` to
match the CPU request. On nodes with many cores, also limit the tokenizer threads,
e.g. `extraArgs: ["--tokenization-workers=2"]`; the default is the node's core
count.

## Values

### General

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| replicaCount | int | `1` | Number of pod replicas. Each replica downloads and caches the model on its own |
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

### Application

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| model.id | string | `"sentence-transformers/all-MiniLM-L6-v2"` | Hugging Face model ID or local path passed as `--model-id`. The small default suits tests; e.g. `BAAI/bge-m3` is a strong multilingual model |
| model.revision | string | `""` | Model revision (commit, branch or tag) passed as `--revision`. Empty uses the default branch |
| extraArgs | list | `[]` | Additional arguments for `text-embeddings-router`, e.g. `--max-batch-tokens=2048` (see the README on long-context models), `--auto-truncate` or `--tokenization-workers=2` |
| apiKey | object | not set | API key clients must send as `Authorization: Bearer <key>` (`API_KEY`). Health and metrics endpoints stay public |
| apiKey.value | string | `""` | Plain-text value, stored in a chart-managed Secret and referenced through `secretKeyRef`, never written into the pod spec. Ignored if `secretKeyRef.name` is set. Prefer `secretKeyRef` |
| apiKey.secretKeyRef.name | string | `""` | Name of an existing Secret |
| apiKey.secretKeyRef.key | string | `""` | Key within the Secret. Required if `name` is set |

### Security

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| podSecurityContext | object | `{"fsGroup":1000,"fsGroupChangePolicy":"OnRootMismatch","runAsGroup":1000,"runAsNonRoot":true,"runAsUser":1000,"seccompProfile":{"type":"RuntimeDefault"}}` | Pod-level security context. Runs as a non-root user; `fsGroup` makes the model cache writable |
| securityContext | object | `{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]},"readOnlyRootFilesystem":true,"runAsGroup":1000,"runAsNonRoot":true,"runAsUser":1000}` | Container-level security context. The root filesystem is read-only; the model cache (`/data`) and `/tmp` are writable volumes |

### Networking

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| service.type | string | `"ClusterIP"` | Kubernetes Service type |
| service.port | int | `8080` | Service port. Traffic is forwarded to container port 8080 |
| ingress.enabled | bool | `false` | Specifies whether an Ingress should be created |
| ingress.className | string | `""` | Ingress class name |
| ingress.annotations | object | `{}` | Annotations to add to the Ingress, e.g. `nginx.ingress.kubernetes.io/proxy-body-size: 10m` |
| ingress.hosts | list | `[{"host":"chart-example.local","paths":[{"path":"/","pathType":"Prefix"}]}]` | Ingress hosts and their paths |
| ingress.tls | list | `[]` | Ingress TLS configuration |
| httpRoute.enabled | bool | `false` | Specifies whether a Gateway API HTTPRoute should be created. Requires the [Gateway API](https://gateway-api.sigs.k8s.io/guides/) CRDs and a suitable controller in the cluster |
| httpRoute.annotations | object | `{}` | Annotations to add to the HTTPRoute |
| httpRoute.parentRefs | list | `[{"name":"gateway","sectionName":"http"}]` | Gateways the HTTPRoute attaches to |
| httpRoute.hostnames | list | `["chart-example.local"]` | Hostnames the HTTPRoute matches |
| httpRoute.rules | list | `[{"matches":[{"path":{"type":"PathPrefix","value":"/"}}]}]` | HTTPRoute rules, e.g. path matches and filters |

### Resources

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| resources | object | `{"limits":{"memory":"1Gi"},"requests":{"cpu":"100m","memory":"256Mi"}}` | CPU and memory requests and the memory limit of the container, sized for the default small model. Larger models need more, e.g. about 3-4Gi memory for `BAAI/bge-m3` on CPU with `--max-batch-tokens=2048` (see the README) |
| startupProbe | object | `{"failureThreshold":60,"httpGet":{"path":"/health","port":"http"},"periodSeconds":10,"timeoutSeconds":5}` | Startup probe configuration. Empty (`{}`) disables the probe. The first start downloads the model, so up to 10 minutes are allowed |
| livenessProbe | object | `{"failureThreshold":3,"httpGet":{"path":"/health","port":"http"},"periodSeconds":30,"timeoutSeconds":10}` | Liveness probe configuration. Empty (`{}`) disables the probe |
| readinessProbe | object | `{"failureThreshold":3,"httpGet":{"path":"/health","port":"http"},"periodSeconds":10,"timeoutSeconds":5}` | Readiness probe configuration. Empty (`{}`) disables the probe |

### Environment

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| env | object | `{"RAYON_NUM_THREADS":"1"}` | Additional environment variables as a map of variable name to a value, or to a Kubernetes `valueFrom` object, e.g. `MY_SECRET: {secretKeyRef: {name: my-secret, key: my-key}}`. An entry named `PORT`, `HF_HOME`, `HUGGINGFACE_HUB_CACHE` or `API_KEY` replaces the chart's own value (changing `PORT` breaks the probes). `RAYON_NUM_THREADS` should match the CPU request |
| envFrom | list | `[]` | Additional environment variables from ConfigMaps or Secrets, using the Kubernetes `envFrom` list syntax |

### Storage

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| persistence.data.enabled | bool | `false` | Create a PersistentVolumeClaim for the model cache (`/data`) so restarts skip the download. It only holds downloadable models and needs no backup. If `false` and `existingClaim` is not set, an `emptyDir` is used |
| persistence.data.existingClaim | string | `""` | Name of an existing PersistentVolumeClaim to use instead of creating one. Rendered with `tpl` |
| persistence.data.keep | bool | `true` | Keep the created PersistentVolumeClaim when the release is uninstalled (`helm.sh/resource-policy: keep`) |
| persistence.data.annotations | object | `{}` | Annotations to add to the PersistentVolumeClaim |
| persistence.data.storageClass | string | `""` | Storage class of the PersistentVolumeClaim. Empty omits the field, `-` sets `storageClassName: ""` |
| persistence.data.accessModes | list | `["ReadWriteOnce"]` | Access modes of the PersistentVolumeClaim |
| persistence.data.size | string | `"5Gi"` | Size of the PersistentVolumeClaim |
| persistence.data.sizeLimit | string | `""` | Size limit of the `emptyDir` used if no PersistentVolumeClaim is used |
| volumes | list | `[]` | Additional volumes, using the Kubernetes `volumes` syntax |
| volumeMounts | list | `[]` | Additional volume mounts, using the Kubernetes `volumeMounts` syntax |

### Monitoring

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| serviceMonitor.enabled | bool | `false` | Specifies whether a Prometheus Operator ServiceMonitor should be created |
| serviceMonitor.labels | object | `{}` | Additional labels for the ServiceMonitor, e.g. to match the `serviceMonitorSelector` of the Prometheus resource |
| serviceMonitor.interval | string | `""` | Scrape interval, e.g. `30s`. Empty uses the Prometheus default |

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
Autogenerated from chart metadata using [helm-docs v1.14.2](https://github.com/norwoodj/helm-docs/releases/v1.14.2)
