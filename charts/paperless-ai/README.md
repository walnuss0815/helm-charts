# paperless-ai

![Version: 3.0.4](https://img.shields.io/badge/Version-3.0.4-informational?style=flat-square) ![Type: application](https://img.shields.io/badge/Type-application-informational?style=flat-square) ![AppVersion: 4.11.0](https://img.shields.io/badge/AppVersion-4.11.0-informational?style=flat-square)

AI document tagging for Paperless-ngx (paperless-ai)

**Homepage:** <https://github.com/clusterzx/paperless-ai>

## Maintainers

| Name | Email | URL |
| ---- | ------ | --- |
| walnuss0815 | <walnuss0815@gmail.com> | <https://github.com/walnuss0815> |

## Source Code

* <https://github.com/clusterzx/paperless-ai>
* <https://github.com/walnuss0815/helm-charts/tree/main/charts/paperless-ai>

paperless-ai tags documents with an AI model. Version 4 is also a built-in archive with OCR and a search over your documents. The web interface has a setup wizard, which stores the settings in `config.json` on the data volume. Open it and finish the wizard before you expose the service: it is open to anyone until the first account exists.

## Prerequisites

### Required with the default values

None: the chart needs no operator and no CRDs.

### Optional

| Operator or CRDs | Needed for |
|------------------|------------|
| [Gateway API CRDs](https://gateway-api.sigs.k8s.io/) | `httpRoute.enabled` |

## Value shapes

### Probes

`livenessProbe`, `readinessProbe` and `startupProbe` (where the chart has them) take a Kubernetes probe object and are documented once as a whole. `null` disables a probe; an empty object (`{}`) does not, because Helm merges it into the default. Helm merges maps, so a probe type in your values is added to the default one: set the default type to `null` to replace it.

### Resources

`resources` takes the Kubernetes `resources` object. The defaults set requests and a memory limit, plus a CPU limit of whole cores (at least `1`). Set a key to `null` to remove it.

### Security contexts

`podSecurityContext` and `securityContext` take the Kubernetes security context objects. The defaults drop all capabilities, use the `RuntimeDefault` seccomp profile and a read-only root filesystem, but run as root, see [Running as root](#running-as-root). Helm merges maps: set a key to `null` to remove it, or the whole value to `null`.

## Running as root

The chart is the exception to the non-root default. The image sets no user (the `node` user with UID `1000` exists but is not used) and the data volumes of existing releases are owned by root. As non-root the app starts and reads such a volume, but it fails with `EPERM` when it writes `config.json` (it copies the file to `config.json.bak` and keeps the owner), even with `fsGroup`. That is why the container runs as UID `0`. It has no capabilities, cannot gain any, and only `/app/data` is writable: the root filesystem is read-only and nothing else needs a writable directory. This is also how the upstream `docker-compose.yml` hardens the container.

Root without capabilities cannot write to a volume that belongs to another user and has no group or world write permission, for example NFS with mapped IDs: the app fails with `EACCES` at start. Give the volume to root, or add the capabilities back:

```yaml
securityContext:
  capabilities:
    add: [DAC_OVERRIDE, CHOWN, FOWNER]
```

The `ci/cluster.yaml` of the chart uses the Pod Security level `baseline`, because `restricted` requires `runAsNonRoot`.

### Running as non-root

paperless-ai runs as UID `1000` (the `node` user of the image) on a new volume, or on one you `chown -R 1000:1000` first, for example with a one-off Job:

```yaml
podSecurityContext:
  runAsNonRoot: true
  runAsUser: 1000
  runAsGroup: 1000
  fsGroup: 1000
  fsGroupChangePolicy: OnRootMismatch
```

On a new volume `fsGroup` is enough: the app creates its files itself. It is not enough for the existing root-owned volume of an older release.

## Data volume

The data volume `persistence.data` is mounted at `/app/data`. It holds `config.json`, the SQLite databases (`paperless-ai.db`, `index.db`), the built-in archive in `library/`, the OCR models (about 20 MB) in `models/`, the local embedding model (about 120 MB), the Office converter (about 240 MB), backups and exports. The default size of `1Gi` is small for the 4.x features and cannot change in an existing chart: set `persistence.data.size` (what is possible depends on the storage class) or move parts of the data to another volume with `volumes`, `volumeMounts` and the `PAPERLESS_AI_STORAGE_DIR`, `PAPERLESS_AI_EXPORT_DIR` and `BACKUP_DIR` variables. Anything you point outside `/app/data` needs such a mount, because the root filesystem is read-only.

The data is SQLite in WAL mode: use block storage with `ReadWriteOnce`, never NFS or SMB, which can corrupt the databases. Only one pod writes to it, so `replicaCount` must be `1` and the pod is replaced with the `Recreate` strategy.

## Secrets and AI provider keys

The chart has no secret values: you set credentials in the setup wizard, or read them from a Secret that you manage, with `env` (or `envFrom`). A value in `env` locks that setting in the web interface:

```yaml
env:
  OPENAI_API_KEY:
    secretKeyRef:
      name: ai-provider
      key: api-key
```

`JWT_SECRET` and `API_KEY` are generated and stored in `config.json` by the app itself when they are not set.

## Behind an Ingress or HTTPRoute

Set `env.TRUST_PROXY` behind a reverse proxy, otherwise all users share one login rate limit and cookies are not marked secure. The value is the number of proxy hops you trust, for example `"1"` for one Ingress controller or Gateway. The chart does not set it: a wrong number lets clients spoof `X-Forwarded-For` and bypass the rate limit.

```yaml
env:
  TRUST_PROXY: "1"
```

## Values

### General

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| replicaCount | int | `1` | Number of pod replicas. Must be `1`: the SQLite database, the job queue and the rate limits live in one process |
| image.repository | string | `"clusterzx/paperless-ai"` | Container image repository |
| image.pullPolicy | string | `"IfNotPresent"` | Image pull policy |
| image.tag | string | `""` | Image tag. Defaults to the chart's `appVersion` if not set |
| imagePullSecrets | list | `[]` | Secrets for pulling images from a private registry |
| nameOverride | string | `""` | Override the chart name |
| fullnameOverride | string | `""` | Override the full resource name |
| serviceAccount.create | bool | `true` | Specifies whether a service account should be created |
| serviceAccount.automount | bool | `false` | Automatically mount the service account's API credentials. paperless-ai does not need access to the Kubernetes API |
| serviceAccount.annotations | object | `{}` | Annotations to add to the service account |
| serviceAccount.name | string | `""` | Name of the service account to use. If not set and `create` is `true`, a name is generated using the fullname template |
| podAnnotations | object | `{}` | Annotations to add to the pod |
| podLabels | object | `{}` | Labels to add to the pod |

### Security

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| podSecurityContext | object | `{"seccompProfile":{"type":"RuntimeDefault"}}` | Pod-level security context. The container runs as root (UID `0`) because the data volumes of existing releases are owned by root: as non-root the app fails with `EPERM` when it writes `config.json` there, even with `fsGroup`. To run as non-root on a new or `chown`ed volume, see [Running as non-root](#running-as-non-root). See [Value shapes](#value-shapes) |
| securityContext | object | `{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]},"readOnlyRootFilesystem":true}` | Container-level security context. Runs as root because the data volumes of existing releases are owned by root (see `podSecurityContext`), with all capabilities dropped, so it cannot write to volumes owned by another user. Only the data volume is writable, the root filesystem is read-only. See [Value shapes](#value-shapes) |

### Networking

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| service.type | string | `"ClusterIP"` | Kubernetes Service type |
| service.port | int | `3000` | Service port. Also used as the container port, and the chart sets it as `PAPERLESS_AI_PORT` |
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
| resources | object | `{"limits":{"cpu":"2","memory":"2Gi"},"requests":{"cpu":"100m","memory":"512Mi"}}` | CPU and memory requests and limits of the container. Measured with Docker (`--cpus 2`) on 4.9.1: 107 MiB idle, a peak of 943 MiB for OCR of one A4 page (cgroup `memory.peak`). Local embeddings, the Office converter and long documents were not measured: raise the memory limit for many-page OCR, Office conversion and large RAG indexes. The CPU limit is whole cores, which Node.js uses for its thread counts. See [Value shapes](#value-shapes) |
| startupProbe | object | `{"failureThreshold":60,"httpGet":{"path":"/health","port":"http"},"periodSeconds":5,"timeoutSeconds":5}` | Startup probe configuration. `null` disables the probe. `/health` answers without authentication. paperless-ai 4 migrates the data of a 3.x volume before it listens, so up to 5 minutes are allowed. See [Value shapes](#value-shapes) |
| livenessProbe | object | `{"httpGet":{"path":"/health","port":"http"},"timeoutSeconds":5}` | Liveness probe configuration. `null` disables the probe. `/health` answers without authentication and fails if the database does not answer. See [Value shapes](#value-shapes) |
| readinessProbe | object | `{"httpGet":{"path":"/health","port":"http"},"timeoutSeconds":5}` | Readiness probe configuration. `null` disables the probe. `/health` answers without authentication and fails if the database does not answer. See [Value shapes](#value-shapes) |

### Environment

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| env | object | `{}` | Additional environment variables as a map of variable name to a value, or to a Kubernetes `valueFrom` object, e.g. `MY_SECRET: {secretKeyRef: {name: my-secret, key: my-key}}` |
| envFrom | list | `[]` | Additional environment variables from ConfigMaps or Secrets, using the Kubernetes `envFrom` list syntax |

### Storage

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| persistence.data.enabled | bool | `true` | Create a PersistentVolumeClaim for this volume. If `false` and `existingClaim` is not set, an `emptyDir` is used. Mounted at `/app/data`, it holds the application data and settings |
| persistence.data.existingClaim | string | `""` | Name of an existing PersistentVolumeClaim to use instead of creating one. Rendered with `tpl` |
| persistence.data.annotations | object | `{}` | Annotations to add to the PersistentVolumeClaim, e.g. `helm.sh/resource-policy: keep` to keep it when the release is uninstalled |
| persistence.data.labels | object | `{}` | Labels to add to the PersistentVolumeClaim |
| persistence.data.storageClass | string | `""` | Storage class of the PersistentVolumeClaim. Empty omits the field, `-` sets `storageClassName: ""` |
| persistence.data.accessModes | list | `["ReadWriteOnce"]` | Access modes of the PersistentVolumeClaim |
| persistence.data.size | string | `"1Gi"` | Size of the PersistentVolumeClaim. The default is small for the 4.x features, see [Data volume](#data-volume) |
| persistence.data.sizeLimit | string | `"1Gi"` | Size limit of the `emptyDir` used if `enabled` is `false` and `existingClaim` is not set |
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

## Upgrading to v3.0.0

Before upgrading, keep the data volume. `persistence.data.keep` was `true` by default and set `helm.sh/resource-policy: keep` on the PersistentVolumeClaim. The key is removed, so the next upgrade drops the annotation and `helm uninstall` would delete your data. To keep the old behaviour, set it in your values before you upgrade:

```yaml
persistence:
  data:
    annotations:
      helm.sh/resource-policy: keep
```

| Old key | New key |
|---------|---------|
| `persistence.data.keep: true` | `persistence.data.annotations: {helm.sh/resource-policy: keep}` |

The values are now validated by `values.schema.json`: rendering fails for removed keys such as `persistence.data.keep`, for unknown keys and for wrong types. Quote numbers in string fields. The PVC name, access modes and size are unchanged.

Behaviour changes:

- `replicaCount` above `1` fails rendering. The SQLite database, the job queue and the rate limits live in one process.
- `livenessProbe`, `readinessProbe` and `startupProbe` set to `{}` no longer disable the probe, because Helm merges the empty object into the default. Set them to `null`.
- The container has `readOnlyRootFilesystem: true` and no capabilities (`drop: [ALL]`), see [Running as root](#running-as-root). It still runs as root. On a volume that belongs to another user and is not writable for root without capabilities, add them back as described there.
- `resources.limits.cpu` is `2`. There was no CPU limit before. `resources.limits.memory` is `2Gi` (was `3Gi`): 943 MiB were measured for OCR of one A4 page. Raise it for many-page OCR, Office conversion and large RAG indexes.
- The liveness and readiness probes have `timeoutSeconds: 5`. The event loop that answers `/health` is shared with the web interface.
- The pod sets `automountServiceAccountToken` from `serviceAccount.automount` (default `false`). With `serviceAccount.create: false` the pod no longer mounts the token of the `default` service account.
- The chart sets `PAPERLESS_AI_PORT` from `service.port`, unless `env` sets it. Changing `service.port` alone no longer breaks the pod.
- `httpRoute.hostnames` are rendered with `tpl`.
- `persistence.data.sizeLimit` (size limit of the `emptyDir`) defaults to `1Gi`.
- New keys: `service.annotations`, `persistence.data.labels`, `initContainers`, `topologySpreadConstraints`, `priorityClassName` and `terminationGracePeriodSeconds`.

## Upgrading to v2.0.0

The chart moves to paperless-ai 4. No keys are renamed. Behaviour changes:

- Back up the data volume before upgrading. paperless-ai 4 migrates it on first start (`.env` to `config.json`, `documents.db` to `paperless-ai.db`) and leaves the 3.x files in place, but a rollback to 3.x loses everything done in 4.x.
- Every version up to 3.0.9 allows an unauthenticated takeover ([GHSA-qgr5-7f3c-qqm3](https://github.com/clusterzx/paperless-ai/security/advisories/GHSA-qgr5-7f3c-qqm3)). If the instance was reachable from untrusted networks, do not migrate its data: start on a new, empty volume (e.g. a new PVC in `persistence.data.existingClaim`) and run the setup again. Rotate its Paperless-ngx API token and the API keys of its AI provider, as the [upstream upgrade guide](https://github.com/clusterzx/paperless-ai/blob/v4.8.2/docs/guide/upgrading.md#upgrading-from-3x) describes.
- `RAG_SERVICE_URL`, `PUID` and `PGID` in `env` are ignored. `RAG_SERVICE_ENABLED` locks that setting in the UI.
- All 3.x users become admins.
- Models are downloaded from huggingface.co, about 120 MB in the data volume.
- Probes and the test pod use `/health`. The startup probe allows 5 minutes.
- Service environment variables are no longer injected (`enableServiceLinks: false`).
- Behind an Ingress or HTTPRoute, set `env.TRUST_PROXY: "1"`, otherwise all users share one login rate limit.
