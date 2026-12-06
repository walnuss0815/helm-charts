# paperless-ai

![Version: 2.0.5](https://img.shields.io/badge/Version-2.0.5-informational?style=flat-square) ![Type: application](https://img.shields.io/badge/Type-application-informational?style=flat-square) ![AppVersion: 4.9.1](https://img.shields.io/badge/AppVersion-4.9.1-informational?style=flat-square)

AI document tagging for Paperless-ngx (paperless-ai)

## Maintainers

| Name | Email | URL |
| ---- | ------ | --- |
| walnuss0815 | <walnuss0815@gmail.com> | <https://github.com/walnuss0815> |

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

## Running as root

The paperless-ai image has no non-root user, so the chart runs the container
as root. The data volume of existing installations is owned by root as well.
To run as non-root, set `runAsNonRoot`, `runAsUser`, `runAsGroup` and
`fsGroup` in `podSecurityContext` (for example to `1000`) and make sure the
data volume belongs to that user. `fsGroup` does not change ownership on
hostPath or NFS volumes.

## Values

### General

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| replicaCount | int | `1` | Number of pod replicas |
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
| podSecurityContext | object | `{"seccompProfile":{"type":"RuntimeDefault"}}` | Pod-level security context. Runs as root because the image has no non-root user and existing data volumes are owned by root. To run as non-root, set `runAsNonRoot`, `runAsUser`, `runAsGroup` and `fsGroup` (e.g. `1000`) and make sure the data volume belongs to that user; `fsGroup` does not change ownership on hostPath or NFS volumes |
| securityContext | object | `{"allowPrivilegeEscalation":false}` | Container-level security context. Capabilities are kept because root needs them to write to volumes owned by other users |

### Networking

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| service.type | string | `"ClusterIP"` | Kubernetes Service type |
| service.port | int | `3000` | Service port. Also used as the container port, so it must match the port paperless-ai listens on (`3000`) |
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
| resources | object | `{"limits":{"memory":"3Gi"},"requests":{"cpu":"100m","memory":"512Mi"}}` | CPU and memory requests and the memory limit of the container. paperless-ai 4 is one Node.js process and downloads its models into the data volume (`/app/data/models`). Helm merges maps: set `limits` to `null` to remove the memory limit |
| startupProbe | object | `{"failureThreshold":60,"httpGet":{"path":"/health","port":"http"},"periodSeconds":5,"timeoutSeconds":5}` | Startup probe configuration. Empty (`{}`) disables the probe. `/health` answers without authentication. paperless-ai 4 migrates the data of a 3.x volume before it listens, so up to 5 minutes are allowed |
| livenessProbe | object | `{"httpGet":{"path":"/health","port":"http"}}` | Liveness probe configuration. Empty (`{}`) disables the probe |
| readinessProbe | object | `{"httpGet":{"path":"/health","port":"http"}}` | Readiness probe configuration. Empty (`{}`) disables the probe |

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
| persistence.data.keep | bool | `true` | Keep the created PersistentVolumeClaim when the release is uninstalled (`helm.sh/resource-policy: keep`). Delete it manually with `kubectl delete pvc <fullname>-data` |
| persistence.data.annotations | object | `{}` | Annotations to add to the PersistentVolumeClaim |
| persistence.data.storageClass | string | `""` | Storage class of the PersistentVolumeClaim. Empty omits the field, `-` sets `storageClassName: ""` |
| persistence.data.accessModes | list | `["ReadWriteOnce"]` | Access modes of the PersistentVolumeClaim |
| persistence.data.size | string | `"1Gi"` | Size of the PersistentVolumeClaim |
| persistence.data.sizeLimit | string | `""` | Size limit of the `emptyDir` used if no PersistentVolumeClaim is used |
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
