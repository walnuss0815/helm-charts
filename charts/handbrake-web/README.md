# handbrake-web

![Version: 4.0.0](https://img.shields.io/badge/Version-4.0.0-informational?style=flat-square) ![Type: application](https://img.shields.io/badge/Type-application-informational?style=flat-square) ![AppVersion: 0.8.1](https://img.shields.io/badge/AppVersion-0.8.1-informational?style=flat-square)

HandBrake Web with a server, transcoding workers and an optional WebDAV share of the video library

**Homepage:** <https://github.com/TheNickOfTime/handbrake-web>

## Maintainers

| Name | Email | URL |
| ---- | ------ | --- |
| walnuss0815 | <walnuss0815@gmail.com> | <https://github.com/walnuss0815> |

## Source Code

* <https://github.com/TheNickOfTime/handbrake-web>
* <https://github.com/walnuss0815/helm-charts/tree/main/charts/handbrake-web>

## Requirements

| Repository | Name | Version |
|------------|------|---------|
| https://walnuss0815.github.io/helm-charts | webdav | 4.0.3 |

HandBrake Web runs as two workloads: the `server` (web UI, job queue and SQLite database) and one or more `worker`s that run HandBrakeCLI on the jobs. Both mount the video volume, and the chart bundles the [webdav chart](https://github.com/walnuss0815/helm-charts/tree/main/charts/webdav) to upload and download videos over WebDAV. The web UI has no login: restrict access to it, e.g. at the Ingress or Gateway.

## Prerequisites

### Required with the default values

| Operator | Needed for | Avoid it with |
|----------|------------|---------------|
| [External Secrets Operator](https://external-secrets.io/) 2.8 or newer | the generated `webdav.user.password` | `webdav.user.password.value` or `webdav.user.password.secretKeyRef` (or `generate: false` together with one of them), or `webdav.enabled: false` |

### Optional

| Operator or CRDs | Needed for |
|------------------|------------|
| [Gateway API CRDs](https://gateway-api.sigs.k8s.io/) | `httpRoute.enabled` |

Other requirements:

- Storage with `ReadWriteMany` for the video volume (`persistence.video`), unless the server, the workers and webdav run on one node: set `persistence.video.accessModes` to `[ReadWriteOnce]` or use `existingClaim`.
- The video volume is mounted at the same path in the server and the workers (`persistence.video.mountPath`, default `/video`), because the server sends file paths to the workers.

## Value shapes

### Secret settings

HandBrake Web has no secrets of its own. The block below describes `webdav.user.username` and `webdav.user.password` of the bundled webdav chart, where `<fullname>` is the name of the webdav resources: `<release>-webdav`, or the release name if it contains `webdav`.

A secret setting has the keys `generate` (only where the values table shows a generated default), `value` and `secretKeyRef` (`name` and `key`). The first one that is set wins:

1. `secretKeyRef.name`: the chart reads the key `secretKeyRef.key` of your Secret. `key` is required, `name` and `key` are rendered with `tpl`.
2. `value`: plain text, stored in a Secret the chart manages and referenced through `secretKeyRef`. It is never written into the pod spec.
3. `generate: true`: the External Secrets Operator generates a random alphanumeric value of 32 characters once and stores it in the Secret `<fullname>-<purpose>` (for example `<fullname>-password`). Read it with `kubectl get secret <fullname>-<purpose> -o jsonpath='{.data.<key>}' | base64 -d`. Deleting the Secret generates a new value (rotation); the Secret survives `helm uninstall`.

If none is set, rendering fails and names the key and the three options. Prefer `secretKeyRef`: a `value` is stored in the Helm release.

### Probes

`livenessProbe`, `readinessProbe` and `startupProbe` (where the chart has them) take a Kubernetes probe object and are documented once as a whole. `null` disables a probe; an empty object (`{}`) does not, because Helm merges it into the default. Helm merges maps, so a probe type in your values is added to the default one: set the default type to `null` to replace it.

### Resources

`resources` takes the Kubernetes `resources` object. The defaults set requests and limits, with a CPU limit of whole cores (at least `1`). Set a key to `null` to remove it.

### Security contexts

`podSecurityContext` and `securityContext` take the Kubernetes security context objects. The defaults run as a non-root user with all capabilities dropped and the `RuntimeDefault` seccomp profile. Helm merges maps: set a key to `null` to remove it, or the whole value to `null`.

## Persistence

The chart creates two PersistentVolumeClaims:

- `<fullname>-data` (1Gi, `ReadWriteOnce`): the SQLite database, the configuration, the presets and the logs of the server. Only the server mounts it.
- `<fullname>-video` (16Gi, `ReadWriteMany`): the video library, mounted by the server, the workers and webdav.

Without `persistence.video.existingClaim`, `enabled: false` fails rendering, because several pods share the volume. `persistence.data.enabled: false` mounts an `emptyDir`, and the server loses its data when the pod restarts.

`webdav.persistence.data.existingClaim` tells webdav which claim to mount. Its default expression builds the name of the video claim from the release name and cannot see `nameOverride`, `fullnameOverride` and `persistence.video.existingClaim`. If one of them is set, rendering fails until you set `webdav.persistence.data.existingClaim` to the name of the video claim:

```yaml
fullnameOverride: hb
webdav:
  persistence:
    data:
      existingClaim: hb-video
```

`persistence.<name>.mountPath` moves a volume inside the containers. The chart sets `DATA_PATH` (server) and `VIDEO_PATH` (server and workers) to match, unless `server.env` or `worker.env` sets them.

## Workers

Every worker transcodes one job at a time. Scale them with `worker.replicaCount`; all of them need the video volume. The default resources fit a 1080p job; raise the CPU and memory limits for 4K, HEVC or slower presets (see `worker.resources`). A worker that is stopped (rolling update, node drain) stops its running transcode and removes the partial output; `worker.terminationGracePeriodSeconds` gives it time to do so.

To spread the workers over the nodes without blocking them when there are more workers than nodes, set a constraint with `ScheduleAnyway`:

```yaml
worker:
  topologySpreadConstraints:
    - maxSkew: 1
      topologyKey: kubernetes.io/hostname
      whenUnsatisfiable: ScheduleAnyway
      labelSelector:
        matchLabels:
          app.kubernetes.io/name: handbrake-web
          app.kubernetes.io/instance: my-release
          app.kubernetes.io/component: worker
```

### Hardware acceleration

Upstream recommends CPU encoding. The workers can use an NVIDIA GPU (NVENC) or an Intel GPU (QSV); neither is tested with this chart, since CI has no GPU.

NVIDIA, with the NVIDIA Container Toolkit and a `nvidia` RuntimeClass:

```yaml
worker:
  runtimeClassName: nvidia
  resources:
    limits:
      nvidia.com/gpu: "1"
```

Intel, with the [Intel GPU device plugin](https://intel.github.io/intel-device-plugins-for-kubernetes/) (the `video` group has the ID `44` on most images; check the group of `/dev/dri/renderD128` on the node):

```yaml
worker:
  podSecurityContext:
    supplementalGroups: [44]
  resources:
    limits:
      gpu.intel.com/i915: "1"
```

## Reverse proxy

The web UI talks to the server over WebSockets (Socket.IO) on the same port. Ingress controllers and Gateways need WebSocket support, and the worker connects through the Service, not the Ingress.

## Values

### General

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| imagePullSecrets | list | `[]` | Secrets for pulling images from a private registry |
| nameOverride | string | `""` | Override the chart name |
| fullnameOverride | string | `""` | Override the full resource name |
| serviceAccount.create | bool | `true` | Specifies whether a service account should be created. The server and the worker pods share it |
| serviceAccount.automount | bool | `false` | Automatically mount the service account's API credentials. HandBrake Web does not need access to the Kubernetes API |
| serviceAccount.annotations | object | `{}` | Annotations to add to the service account |
| serviceAccount.name | string | `""` | Name of the service account to use. If not set and `create` is `true`, a name is generated using the fullname template |

### Networking

| Key | Type | Default | Description |
|-----|------|---------|-------------|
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

### Storage

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| persistence.data.enabled | bool | `true` | Create a PersistentVolumeClaim for this volume. If `false` and `existingClaim` is not set, an `emptyDir` is used. The claim `<fullname>-data` holds the SQLite database, the configuration, the presets and the logs of the server, which an `emptyDir` loses when the pod restarts |
| persistence.data.existingClaim | string | `""` | Name of an existing PersistentVolumeClaim to use instead of creating one. Rendered with `tpl` |
| persistence.data.annotations | object | `{}` | Annotations to add to the PersistentVolumeClaim, e.g. `helm.sh/resource-policy: keep` to keep it when the release is uninstalled |
| persistence.data.labels | object | `{}` | Labels to add to the PersistentVolumeClaim |
| persistence.data.storageClass | string | `""` | Storage class of the PersistentVolumeClaim. Empty omits the field, `-` sets `storageClassName: ""` |
| persistence.data.accessModes | list | `["ReadWriteOnce"]` | Access modes of the PersistentVolumeClaim. Only the server mounts the volume, and SQLite needs a single writer |
| persistence.data.size | string | `"1Gi"` | Size of the PersistentVolumeClaim |
| persistence.data.sizeLimit | string | `"1Gi"` | Size limit of the `emptyDir` used if `enabled` is `false` and `existingClaim` is not set |
| persistence.data.mountPath | string | `"/data"` | Path of the volume in the server container. The chart sets `DATA_PATH` (server) to it, unless `env` sets it |
| persistence.video.enabled | bool | `true` | Create a PersistentVolumeClaim for this volume. If `false` and `existingClaim` is not set, an `emptyDir` is used. The volume `<fullname>-video` holds the video library and is shared with the workers and the bundled webdav subchart, so instead of an `emptyDir` rendering fails unless `existingClaim` is set |
| persistence.video.existingClaim | string | `""` | Name of an existing PersistentVolumeClaim to use instead of creating one. Rendered with `tpl`. With the bundled webdav subchart, also set `webdav.persistence.data.existingClaim` to the same claim |
| persistence.video.annotations | object | `{}` | Annotations to add to the PersistentVolumeClaim, e.g. `helm.sh/resource-policy: keep` to keep it when the release is uninstalled |
| persistence.video.labels | object | `{}` | Labels to add to the PersistentVolumeClaim |
| persistence.video.storageClass | string | `""` | Storage class of the PersistentVolumeClaim. Empty omits the field, `-` sets `storageClassName: ""` |
| persistence.video.accessModes | list | `["ReadWriteMany"]` | Access modes of the PersistentVolumeClaim. `ReadWriteMany` lets the server, the workers and webdav run on different nodes. Use `ReadWriteOnce` only if all of them run on one node |
| persistence.video.size | string | `"16Gi"` | Size of the PersistentVolumeClaim |
| persistence.video.mountPath | string | `"/video"` | Path of the volume in the server and worker containers. The chart sets `VIDEO_PATH` (server and worker) to it, unless `env` sets it |

### Extras

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| extraManifests | list | `[]` | Extra Kubernetes manifests to deploy alongside the chart. Each entry is a string or a map and is rendered with `tpl` |

### Application

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| webdav | object | see the rows below | Configuration of the bundled [webdav chart](https://github.com/walnuss0815/helm-charts/tree/main/charts/webdav), which exposes the video library over WebDAV. Every key of that chart is accepted here and validated by its schema, e.g. `webdav.user.username` and `webdav.user.password` (see the webdav chart's Value shapes) |
| webdav.enabled | bool | `true` | Deploy the bundled webdav subchart |
| webdav.persistence.data.existingClaim | string | `"{{ if contains \"handbrake-web\" .Release.Name }}{{ .Release.Name }}{{ else }}{{ .Release.Name }}-handbrake-web{{ end }}-video"` | Name of the existing PersistentVolumeClaim webdav mounts: the `video` volume of this chart. The expression is rendered by the subchart and cannot see `nameOverride`, `fullnameOverride` or `persistence.video.existingClaim`: if one of them is set, set this key to the claim name (rendering fails otherwise) |

### Server

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| server.replicaCount | int | `1` | Number of pod replicas. Must be `1`: the server keeps its SQLite database, job queue and worker connections in one process |
| server.image.repository | string | `"ghcr.io/thenickoftime/handbrake-web-server"` | Container image repository |
| server.image.pullPolicy | string | `"IfNotPresent"` | Image pull policy |
| server.image.tag | string | `""` | Image tag. Defaults to the chart's `appVersion` if not set |
| server.podAnnotations | object | `{}` | Annotations to add to the pod |
| server.podLabels | object | `{}` | Labels to add to the pod |
| server.podSecurityContext | object | `{"fsGroup":1000,"fsGroupChangePolicy":"OnRootMismatch"}` | Pod-level security context. Runs as UID and GID `1000`; `fsGroup` makes the volumes writable for that user. Helm merges maps: set a key to `null` to remove it, or the whole value to `null`. See [Value shapes](#value-shapes) |
| server.securityContext | object | `{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]},"readOnlyRootFilesystem":true,"runAsGroup":1000,"runAsNonRoot":true,"runAsUser":1000,"seccompProfile":{"type":"RuntimeDefault"}}` | Container-level security context. The root filesystem is read-only: the server writes only to the data and video volumes and to `/tmp`. See [Value shapes](#value-shapes) |
| server.service.type | string | `"ClusterIP"` | Kubernetes Service type |
| server.service.port | int | `9999` | Service port. The server always listens on `9999`; the workers connect through this port |
| server.service.annotations | object | `{}` | Annotations to add to the Service |
| server.resources | object | `{"limits":{"cpu":"1","memory":"512Mi"},"requests":{"cpu":"50m","memory":"128Mi"}}` | CPU and memory requests and limits of the container. Measured with Docker (1 CPU, 512 MiB, read-only root): 54 MiB idle and 58 MiB while it queued and supervised a transcode. The peak with a large library or queue is not measured: raise the memory limit if the pod is OOM-killed. See [Value shapes](#value-shapes) |
| server.startupProbe | object | `{"failureThreshold":60,"httpGet":{"path":"/","port":"http"},"periodSeconds":5,"timeoutSeconds":5}` | Startup probe configuration. `null` disables the probe. The start time grows with database migrations and the number of watched files (up to 5 minutes here). See [Value shapes](#value-shapes) |
| server.livenessProbe | object | `{"failureThreshold":3,"httpGet":{"path":"/","port":"http"},"periodSeconds":10,"timeoutSeconds":5}` | Liveness probe configuration. `null` disables the probe. The server has no health endpoint: every path serves the unauthenticated web UI, so the probe only shows that the server answers. See [Value shapes](#value-shapes) |
| server.readinessProbe | object | `{"failureThreshold":3,"httpGet":{"path":"/","port":"http"},"periodSeconds":10,"timeoutSeconds":5}` | Readiness probe configuration. `null` disables the probe. The server has no health endpoint: every path serves the unauthenticated web UI, so the probe only shows that the server answers. See [Value shapes](#value-shapes) |
| server.env | object | `{}` | Additional environment variables as a map of variable name to a value, or to a Kubernetes `valueFrom` object, e.g. `MY_SECRET: {secretKeyRef: {name: my-secret, key: my-key}}`. An entry replaces the chart's variable of the same name |
| server.envFrom | list | `[]` | Additional environment variables from ConfigMaps or Secrets, using the Kubernetes `envFrom` list syntax |
| server.tmpSizeLimit | string | `"128Mi"` | Size limit of the `emptyDir` mounted at `/tmp`. Empty for no limit. The server uses it only for SQLite temporary files, and the pod is evicted if it grows beyond the limit |
| server.volumes | list | `[]` | Additional volumes, using the Kubernetes `volumes` syntax |
| server.volumeMounts | list | `[]` | Additional volume mounts, using the Kubernetes `volumeMounts` syntax |
| server.nodeSelector | object | `{}` | Node labels for pod assignment |
| server.tolerations | list | `[]` | Tolerations for pod assignment |
| server.affinity | object | `{}` | Affinity rules for pod assignment |
| server.topologySpreadConstraints | list | `[]` | Topology spread constraints for pod assignment |
| server.priorityClassName | string | `""` | Priority class name of the pod |
| server.terminationGracePeriodSeconds | int | `30` | Seconds the pod gets to shut down before it is killed |
| server.initContainers | list | `[]` | Additional init containers, using the Kubernetes `initContainers` syntax. The list is rendered with `tpl` |

### Worker

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| worker.replicaCount | int | `1` | Number of pod replicas. Every worker transcodes one job at a time and needs the video volume (`ReadWriteMany` across nodes) |
| worker.image.repository | string | `"ghcr.io/thenickoftime/handbrake-web-worker"` | Container image repository |
| worker.image.pullPolicy | string | `"IfNotPresent"` | Image pull policy |
| worker.image.tag | string | `""` | Image tag. Defaults to the chart's `appVersion` if not set |
| worker.podAnnotations | object | `{}` | Annotations to add to the pod |
| worker.podLabels | object | `{}` | Labels to add to the pod |
| worker.podSecurityContext | object | `{"fsGroup":1000,"fsGroupChangePolicy":"OnRootMismatch"}` | Pod-level security context. Runs as UID and GID `1000`; `fsGroup` makes the video volume writable for that user. Helm merges maps: set a key to `null` to remove it, or the whole value to `null`. For an Intel GPU add `supplementalGroups` (see the README). See [Value shapes](#value-shapes) |
| worker.securityContext | object | `{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]},"readOnlyRootFilesystem":true,"runAsGroup":1000,"runAsNonRoot":true,"runAsUser":1000,"seccompProfile":{"type":"RuntimeDefault"}}` | Container-level security context. The root filesystem is read-only: the worker writes only to the video volume and to `/tmp`. See [Value shapes](#value-shapes) |
| worker.resources | object | `{"limits":{"cpu":"4","memory":"2Gi"},"requests":{"cpu":"1","memory":"1Gi"}}` | CPU and memory requests and limits of the container. Measured with Docker (4 CPUs, 2 GiB, read-only root): 26 MiB idle and a peak of 1.2 GiB while transcoding a 10 s 1080p H.264 clip (about 380 Mbit/s) with the `Fast 1080p30` preset, using all 4 CPUs. HandBrakeCLI cannot be told how many threads to use and runs as fast as the CPU limit allows. Raise both limits for 4K, HEVC or slower presets. For a GPU add e.g. `nvidia.com/gpu: "1"` to the limits. See [Value shapes](#value-shapes) |
| worker.livenessProbe | object | `null` | Liveness probe configuration. `null` disables the probe. The worker has no port to probe (it connects out to the server) and its image has no shell for an `exec` probe, so the default is `null`. See [Value shapes](#value-shapes) |
| worker.readinessProbe | object | `null` | Readiness probe configuration. `null` disables the probe. The worker receives no traffic, so the default is `null`. See [Value shapes](#value-shapes) |
| worker.env | object | `{}` | Additional environment variables as a map of variable name to a value, or to a Kubernetes `valueFrom` object, e.g. `MY_SECRET: {secretKeyRef: {name: my-secret, key: my-key}}`. An entry replaces the chart's variable of the same name |
| worker.envFrom | list | `[]` | Additional environment variables from ConfigMaps or Secrets, using the Kubernetes `envFrom` list syntax |
| worker.tmpSizeLimit | string | `"1Gi"` | Size limit of the `emptyDir` mounted at `/tmp`. Empty for no limit. The worker keeps the log of every job there until the pod restarts, and the pod is evicted if it grows beyond the limit |
| worker.volumes | list | `[]` | Additional volumes, using the Kubernetes `volumes` syntax |
| worker.volumeMounts | list | `[]` | Additional volume mounts, using the Kubernetes `volumeMounts` syntax |
| worker.nodeSelector | object | `{}` | Node labels for pod assignment |
| worker.tolerations | list | `[]` | Tolerations for pod assignment |
| worker.affinity | object | `{}` | Affinity rules for pod assignment |
| worker.topologySpreadConstraints | list | `[]` | Topology spread constraints for pod assignment, e.g. one worker per node with `ScheduleAnyway` (see the README) |
| worker.priorityClassName | string | `""` | Priority class name of the pod |
| worker.terminationGracePeriodSeconds | int | `300` | Seconds the pod gets to shut down before it is killed. A worker stops its running transcode and removes the partial output on `SIGTERM` |
| worker.runtimeClassName | string | `""` | Runtime class of the pod, e.g. `nvidia` for NVENC (see the README) |
| worker.initContainers | list | `[]` | Additional init containers, using the Kubernetes `initContainers` syntax. The list is rendered with `tpl` |

## Upgrading to v4.0.0

No PVC changes: no keep step is needed.

The bundled webdav chart, enabled by default, moves from 3.0.5 to 4.0.2, which runs webdav v6. Version 3.0.5 of this chart already contains this change. The [upgrade note](https://github.com/walnuss0815/helm-charts/tree/main/charts/webdav#upgrading-to-v400) of the webdav chart applies to the `webdav` key. In short:

- **Renamed config keys.** Rendering fails if `webdav.config` still sets one of the old keys:

  | Old key | New key |
  |---------|---------|
  | `webdav.config.noSniff` | `webdav.config.no_sniff` |
  | `webdav.config.noPassword` | `webdav.config.no_password` |
  | `webdav.config.behindProxy` | `webdav.config.behind_proxy` |
  | `webdav.config.rulesBehavior` | `webdav.config.rules_behavior` |
  | `webdav.config.cors.allowed_hosts` | `webdav.config.cors.allowed_origins` |

- **Access rules.** Check `rules` in `webdav.config` before upgrading, because nothing fails at startup: global rules now also apply to users with their own `rules` (set `rules_behavior: overwrite` on these users to keep the old behaviour), `path` rules match whole names, so `/alice` no longer covers `/alice-private`, and `regex` rules are matched without the trailing slash. A path that was denied only through the old matching becomes accessible.
- **Passwords.** `webdav.user.password` and its Secrets stay plain passwords; the server does not start with a password longer than 72 bytes. Passwords set through `webdav.env.USER_PASSWORD` or `webdav.config.users` must be `{bcrypt}<hash>`.
- **Clients.** `PROPFIND` on a folder with `Depth: infinity` or without `Depth` gets `403`, and locks last at most an hour unless the client refreshes them.
- **Probes.** The webdav probes check `/__webdav__/health` instead of the TCP port. With `webdav.config.prefix` or `webdav.config.tls`, adjust them as the webdav upgrade note describes.

## Upgrading to v3.0.0

Before upgrading, keep both volumes. `persistence.data.keep` and `persistence.video.keep` were `true` by default and set `helm.sh/resource-policy: keep` on the PersistentVolumeClaims. The keys are removed, so the next upgrade drops the annotation and `helm uninstall` (or pruning by a GitOps tool) would delete the database and the video library. To keep the old behaviour, set them in your values before you upgrade:

```yaml
persistence:
  data:
    annotations:
      helm.sh/resource-policy: keep
  video:
    annotations:
      helm.sh/resource-policy: keep
```

| Old key | New key |
|---------|---------|
| `persistence.data.keep: true` | `persistence.data.annotations: {helm.sh/resource-policy: keep}` |
| `persistence.video.keep: true` | `persistence.video.annotations: {helm.sh/resource-policy: keep}` |

The values are now validated by `values.schema.json`: rendering fails for removed keys, for unknown keys such as typos, and for wrong types. This includes the keys you pass to webdav, which has its own schema (see below). The PVC names (`<fullname>-data`, `<fullname>-video`), sizes (`1Gi`, `16Gi`) and access modes are unchanged, and so are the Service names.

Behaviour changes:

- `serviceAccount.automount` is `false` and both pods set `automountServiceAccountToken` from it. The pods mounted the token before.
- `resources` has defaults: the server requests `50m` CPU and `128Mi` and is limited to `1` CPU and `512Mi`; the worker requests `1` CPU and `1Gi` and is limited to `4` CPUs and `2Gi`. A transcode above the memory limit is OOM-killed and the CPU limit throttles HandBrakeCLI. Size `worker.resources` before you upgrade if you transcode 4K or use slow presets.
- The server probes get a `startupProbe`; `initialDelaySeconds` is gone from the liveness and readiness probes.
- `worker.livenessProbe` and `worker.readinessProbe` default to `null` instead of `{}`. `{}` no longer disables a probe (Helm merges it into the default); `null` does.
- `server.service.port` no longer changes the container port, which is fixed at `9999` because the server always listens on it. Only a non-default `service.port` behaved differently, and it did not work before. `SERVER_PORT` of the workers still follows `server.service.port`.
- `persistence.<name>.mountPath` now sets `DATA_PATH` and `VIDEO_PATH`. Changing it broke the application before.
- `server.replicaCount` above `1` fails rendering: the server keeps its SQLite database, job queue and worker connections in one process.
- The workers no longer have a hard-coded topology spread constraint (`maxSkew: 1`, `kubernetes.io/hostname`, `DoNotSchedule`), which left workers pending when there were more workers than nodes. Set `worker.topologySpreadConstraints` to get it back (see [Workers](#workers)).
- `/tmp` of the pods is limited: `server.tmpSizeLimit` (`128Mi`) and `worker.tmpSizeLimit` (`1Gi`). The worker keeps the log of every job there until it restarts.
- `persistence.video.enabled: false` without `existingClaim` fails rendering instead of mounting a missing claim. `persistence.data.enabled: false` mounts a limited `emptyDir`.
- Rendering fails if `nameOverride`, `fullnameOverride` or `persistence.video.existingClaim` is set while `webdav.persistence.data.existingClaim` still has its default. Before, only `fullnameOverride` was checked, and webdav mounted a claim that did not exist.
- New keys per workload: `env`, `envFrom`, `volumes`, `volumeMounts`, `topologySpreadConstraints`, `priorityClassName`, `initContainers`, `tmpSizeLimit`, `server.terminationGracePeriodSeconds`, `server.service.annotations` and `worker.runtimeClassName`; per volume `enabled`, `existingClaim`, `labels` and `sizeLimit` (data only).
- `httpRoute.hostnames` are rendered with `tpl`.

The bundled webdav chart moves from 2.0.1 to 3.0.2. Its [upgrade note](https://github.com/walnuss0815/helm-charts/tree/main/charts/webdav#upgrading-to-v300) applies to the `webdav` key. In short:

- `webdav.persistence.data.keep` is removed. The parent never set it, and webdav mounts the video volume of this chart, so it creates no PVC.
- `webdav` is validated by its schema: unknown keys and wrong types fail, for example `webdav.user.username: admin` (use `webdav.user.username.value`).
- `webdav.user.password.generate` is `true`: if neither `value` nor `secretKeyRef` is set, the External Secrets Operator generates the password (see [Prerequisites](#prerequisites)). Existing releases always set a password, so nothing changes for them. `kubectl get secret <webdav fullname>-password -o jsonpath='{.data.password}' | base64 -d` reads a generated one.
- `webdav.user.username.value` defaults to `admin`.
- webdav has TCP liveness and readiness probes (they were disabled), a CPU limit of `1` (there was none), and its pod and test pod set `automountServiceAccountToken`.
- `webdav.replicaCount` above `1` fails rendering.
