# kavita

![Version: 2.0.0](https://img.shields.io/badge/Version-2.0.0-informational?style=flat-square) ![Type: application](https://img.shields.io/badge/Type-application-informational?style=flat-square) ![AppVersion: 0.9.2](https://img.shields.io/badge/AppVersion-0.9.2-informational?style=flat-square)

Kavita, a self-hosted reader and server for books, comics and manga

**Homepage:** <https://github.com/Kareadita/Kavita>

## Maintainers

| Name | Email | URL |
| ---- | ------ | --- |
| walnuss0815 | <walnuss0815@gmail.com> | <https://github.com/walnuss0815> |

## Source Code

* <https://github.com/Kareadita/Kavita>
* <https://github.com/walnuss0815/helm-charts/tree/main/charts/kavita>

[Kavita](https://www.kavitareader.com/) serves a library of books, comics and manga. The chart keeps its state (database, settings, covers) on the `config` volume and mounts the `library` volume at `/library`. Kavita is configured in its web UI, so the chart has no application settings. Existing libraries are used through `persistence.library.existingClaim`.

## Prerequisites

### Required with the default values

None.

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

`podSecurityContext` and `securityContext` take the Kubernetes security context objects. The defaults run as a non-root user with all capabilities dropped and the `RuntimeDefault` seccomp profile. Helm merges maps: set a key to `null` to remove it, or the whole value to `null`.

## First start

Kavita makes the first account that is registered on a new server the admin, and the registration is open until then. Register the admin account right after the first start, before you enable `ingress` or `httpRoute`.

## Base URL

Kavita can be served below a path (Settings → Base URL, for example `/kavita/`). To apply it, Kavita rewrites `<base href>` in `wwwroot/index.html` at every start, which a read-only root filesystem forbids. An init container therefore copies `index.html` into an `emptyDir` that is mounted over the file, and the Base URL works as usual. The probes and the test pod use `/api/health`, which answers with and without the Base URL.

## Temporary directory

Kavita writes its temporary files to `/scratch` (`TMPDIR`, limited by `tmpSizeLimit`).

## Initial configuration

At the first start Kavita moves its initial `appsettings.json` from the image to the config volume, which a read-only root filesystem forbids. The init container therefore copies the file if the config volume has none; an existing `appsettings.json` is never changed. It needs Kavita 0.9.2 or later: with an older `image.tag` a new installation fails in the init container.

## Values

### General

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| replicaCount | int | `1` | Number of pod replicas. Must be `1`: Kavita keeps its state in a SQLite database on a ReadWriteOnce volume |
| image.repository | string | `"jvmilazz0/kavita"` | Container image repository |
| image.pullPolicy | string | `"IfNotPresent"` | Image pull policy |
| image.tag | string | `""` | Image tag. Defaults to the chart's `appVersion` if not set |
| imagePullSecrets | list | `[]` | Secrets for pulling images from a private registry |
| nameOverride | string | `""` | Override the chart name |
| fullnameOverride | string | `""` | Override the full resource name |
| serviceAccount.create | bool | `true` | Specifies whether a service account should be created |
| serviceAccount.automount | bool | `false` | Automatically mount the service account's API credentials. Kavita does not need access to the Kubernetes API |
| serviceAccount.annotations | object | `{}` | Annotations to add to the service account |
| serviceAccount.name | string | `""` | Name of the service account to use. If not set and `create` is `true`, a name is generated using the fullname template |
| podAnnotations | object | `{}` | Annotations to add to the pod |
| podLabels | object | `{}` | Labels to add to the pod |

### Security

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| podSecurityContext | object | `{"fsGroup":1000,"fsGroupChangePolicy":"OnRootMismatch"}` | Pod-level security context. Runs as UID and GID `1000`; `fsGroup` makes the config and library volumes writable for that user. Helm merges maps: set a key to `null` to remove it, or the whole value to `null`. See [Value shapes](#value-shapes) |
| securityContext | object | `{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]},"readOnlyRootFilesystem":true,"runAsGroup":1000,"runAsNonRoot":true,"runAsUser":1000,"seccompProfile":{"type":"RuntimeDefault"}}` | Container-level security context. Kavita only writes to the config volume, the scratch directory and `wwwroot/index.html` (see [Base URL](#base-url)), so the root filesystem is read-only. See [Value shapes](#value-shapes) |

### Networking

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| service.type | string | `"ClusterIP"` | Kubernetes Service type |
| service.port | int | `5000` | Service port. The container always listens on `5000` |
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
| resources | object | `{"limits":{"cpu":"2","memory":"512Mi"},"requests":{"cpu":"100m","memory":"256Mi"}}` | CPU and memory requests and limits of the container. Measured with Docker under these settings (2 CPUs, read-only root, UID 1000): idle about 260 MiB, peak 402 MiB (cgroup `memory.peak`, includes page cache) during the first scan of 200 comic archives in 40 series (25 pages of 1600x2400 pixels each). The scan of 4 archives without a CPU limit used up to 135 % of a core. The peak grows with the library and with cover generation, so raise the memory limit for large libraries. See [Value shapes](#value-shapes) |
| livenessProbe | object | `{"httpGet":{"path":"/api/health","port":"http"}}` | Liveness probe configuration. `null` disables the probe. See [Value shapes](#value-shapes) |
| readinessProbe | object | `{"httpGet":{"path":"/api/health","port":"http"}}` | Readiness probe configuration. `null` disables the probe. See [Value shapes](#value-shapes) |
| startupProbe | object | `{"failureThreshold":60,"httpGet":{"path":"/api/health","port":"http"},"periodSeconds":10}` | Startup probe configuration. `null` disables the probe. The start takes 15 to 20 seconds, and a database migration after an upgrade can take minutes, so the default waits up to 10 minutes. See [Value shapes](#value-shapes) |

### Environment

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| env | object | `{}` | Additional environment variables as a map of variable name to a value, or to a Kubernetes `valueFrom` object, e.g. `MY_SECRET: {secretKeyRef: {name: my-secret, key: my-key}}` |
| envFrom | list | `[]` | Additional environment variables from ConfigMaps or Secrets, using the Kubernetes `envFrom` list syntax |

### Storage

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| persistence.config.enabled | bool | `true` | Create a PersistentVolumeClaim for this volume. If `false` and `existingClaim` is not set, an `emptyDir` is used. Mounted at `/kavita/config`, it holds the database, settings and covers |
| persistence.config.existingClaim | string | `""` | Name of an existing PersistentVolumeClaim to use instead of creating one. Rendered with `tpl` |
| persistence.config.annotations | object | `{}` | Annotations to add to the PersistentVolumeClaim, e.g. `helm.sh/resource-policy: keep` to keep it when the release is uninstalled |
| persistence.config.labels | object | `{}` | Labels to add to the PersistentVolumeClaim |
| persistence.config.storageClass | string | `""` | Storage class of the PersistentVolumeClaim. Empty omits the field, `-` sets `storageClassName: ""` |
| persistence.config.accessModes | list | `["ReadWriteOnce"]` | Access modes of the PersistentVolumeClaim |
| persistence.config.size | string | `"1Gi"` | Size of the PersistentVolumeClaim |
| persistence.config.sizeLimit | string | `"1Gi"` | Size limit of the `emptyDir` used if `enabled` is `false` and `existingClaim` is not set |
| persistence.library.enabled | bool | `true` | Create a PersistentVolumeClaim for this volume. If `false` and `existingClaim` is not set, an `emptyDir` is used. Mounted at `/library`, it holds the books, comics and manga |
| persistence.library.existingClaim | string | `""` | Name of an existing PersistentVolumeClaim to use instead of creating one. Rendered with `tpl` |
| persistence.library.annotations | object | `{}` | Annotations to add to the PersistentVolumeClaim, e.g. `helm.sh/resource-policy: keep` to keep it when the release is uninstalled |
| persistence.library.labels | object | `{}` | Labels to add to the PersistentVolumeClaim |
| persistence.library.storageClass | string | `""` | Storage class of the PersistentVolumeClaim. Empty omits the field, `-` sets `storageClassName: ""` |
| persistence.library.accessModes | list | `["ReadWriteOnce"]` | Access modes of the PersistentVolumeClaim |
| persistence.library.size | string | `"1Gi"` | Size of the PersistentVolumeClaim |
| persistence.library.sizeLimit | string | `"1Gi"` | Size limit of the `emptyDir` used if `enabled` is `false` and `existingClaim` is not set |
| tmpSizeLimit | string | `"256Mi"` | Size limit of the `emptyDir` mounted at `/scratch`, the temporary directory (`TMPDIR`) of Kavita. Empty for no limit |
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

## Upgrading to v2.0.0

Before upgrading, keep the volumes. `persistence.config.keep` and `persistence.library.keep` were `true` by default and set `helm.sh/resource-policy: keep` on the PersistentVolumeClaims. The keys are removed, so the next upgrade drops the annotations and `helm uninstall` would delete your configuration and your library. To keep the old behaviour, set it in your values before you upgrade:

```yaml
persistence:
  config:
    annotations:
      helm.sh/resource-policy: keep
  library:
    annotations:
      helm.sh/resource-policy: keep
```

| Old key | New key |
|---------|---------|
| `persistence.config.keep: true` | `persistence.config.annotations: {helm.sh/resource-policy: keep}` |
| `persistence.library.keep: true` | `persistence.library.annotations: {helm.sh/resource-policy: keep}` |

The values are now validated by `values.schema.json`: rendering fails for removed keys such as `persistence.config.keep`, for unknown keys and for wrong types. Quote numbers in string fields, e.g. `size`, `sizeLimit` and `tmpSizeLimit`. The PVC names (`<fullname>-config`, `<fullname>-library`), access modes and sizes are unchanged.

Behaviour changes:

- Kavita runs as UID and GID `1000` with `fsGroup: 1000`, a read-only root filesystem and all capabilities dropped. It ran as root before. Your existing volumes are owned by root, and Kubernetes changes their group to `1000` at the first start if the storage driver supports `fsGroup`. On a large library volume this first start takes longer, once (`fsGroupChangePolicy: OnRootMismatch`).
- Volumes that ignore `fsGroup` (`hostPath`, NFS and some CSI drivers) stay owned by root, and Kavita fails with database write errors. Either change the owner once, for example with a Job or on the storage host, and keep the rest of the defaults:

  ```shell
  chown -R 1000:1000 <config volume> <library volume>
  ```

  or keep running as root, with the read-only root filesystem and the dropped capabilities:

  ```yaml
  securityContext:
    runAsNonRoot: false
    runAsUser: 0
    runAsGroup: 0
  ```

  Running as root needs Pod Security `baseline` in the namespace; `restricted` rejects the pod.
- Kavita writes its temporary files to an `emptyDir` at `/scratch` (`TMPDIR`, `tmpSizeLimit`, default `256Mi`), and `wwwroot/index.html` lives on an `emptyDir` that an init container fills (see [Base URL](#base-url)).
- `livenessProbe` and `readinessProbe` check `/api/health` instead of `/`, and the new `startupProbe` waits up to 10 minutes for the start and for database migrations. An empty object (`{}`) no longer disables a probe, because Helm merges it into the default: use `null`.
- `resources.limits.cpu` is `2` (there was no CPU limit), and `resources.limits.memory` is `512Mi` (it was `2Gi`; measured peak 402 MiB with 200 archives). For a large library, or one with big PDFs or EPUBs, set `resources.limits.memory` before upgrading (e.g. back to `2Gi`), so the pod is not OOM-killed at the first start.
- `replicaCount` above `1` fails rendering. Kavita keeps its state in a SQLite database on a ReadWriteOnce volume.
- The container port is always `5000`: Kavita ignores any other port in a container. `service.port` only changes the port of the Service. It also set the container port before, so a release with another `service.port` did not work.
- The pod sets `automountServiceAccountToken` from `serviceAccount.automount` (default `false`). With `serviceAccount.create: false` the pod no longer mounts the token of the `default` service account.
- `httpRoute.hostnames` are rendered with `tpl`.
- The test pod calls `/api/health`.
- New keys: `service.annotations`, `persistence.<name>.labels`, `persistence.<name>.sizeLimit` (size limit of the `emptyDir`, default `1Gi`), `tmpSizeLimit`, `startupProbe`, `initContainers`, `topologySpreadConstraints`, `priorityClassName` and `terminationGracePeriodSeconds`.
