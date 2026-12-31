# immich-optimizer

![Version: 0.1.2](https://img.shields.io/badge/Version-0.1.2-informational?style=flat-square) ![Type: application](https://img.shields.io/badge/Type-application-informational?style=flat-square) ![AppVersion: v0.5.0](https://img.shields.io/badge/AppVersion-v0.5.0-informational?style=flat-square)

Immich Optimizer, a proxy, library and watcher service that converts photos and videos to smaller formats before they reach Immich

**Homepage:** <https://github.com/miguelangel-nubla/immich-optimizer>

## Maintainers

| Name | Email | URL |
| ---- | ------ | --- |
| walnuss0815 | <walnuss0815@gmail.com> | <https://github.com/walnuss0815> |

## Source Code

* <https://github.com/miguelangel-nubla/immich-optimizer>
* <https://github.com/walnuss0815/helm-charts/tree/main/charts/immich-optimizer>

Immich Optimizer sits between your Immich clients and Immich and converts photos and videos to smaller formats. This chart runs it in any of its three modes, alone or combined:

- `proxy` (the default): converts every upload on its way to Immich. It needs no API key, because each client's own credentials are forwarded.
- `library`: converts the assets that are already in Immich, once you tag them. It needs an API key per user.
- `watcher`: converts the files you copy into a folder and uploads them to Immich. It needs an API key.

`immich.url` is required. Immich must be 3.0 or later, 3.2 or later for `library`: the optimizer reads the version at startup and every five minutes, and stops with an error if it is older. The other upstream settings are `IO_*` environment variables: set them in `env`, as [the upstream documentation](https://github.com/miguelangel-nubla/immich-optimizer/blob/main/docs/configuration.md) lists them.

## Prerequisites

### Required with the default values

None. The pod needs a StorageClass that provisions volumes: the default one, or the one you set in `tmpVolume.storageClass` and `persistence.<name>.storageClass`. Without one the pod stays `Pending` ([The `/tmp` volume](#the-tmp-volume)).

### Optional

| Operator or CRDs | Needed for |
|------------------|------------|
| [Gateway API CRDs](https://gateway-api.sigs.k8s.io/) | `httpRoute.enabled` |

## Value shapes

### Secret settings

A secret setting has the keys `generate` (only where the values table shows a generated default), `value` and `secretKeyRef` (`name` and `key`). The first one that is set wins:

1. `secretKeyRef.name`: the chart reads the key `secretKeyRef.key` of your Secret. `key` is required, `name` and `key` are rendered with `tpl`.
2. `value`: plain text, stored in a Secret the chart manages and referenced through `secretKeyRef`. It is never written into the pod spec.

This chart has one secret setting, `immich.apiKeys`, with no `generate`: an API key comes from Immich. If neither is set and `library` or `watcher` is in `modes`, rendering fails and names the key and the options. Prefer `secretKeyRef`: a `value` is stored in the Helm release.

The optimizer reads its API keys from a file, so the chart mounts the Secret key at `/etc/immich-optimizer/secrets/api-keys` and sets `IO_IMMICH_API_KEY_FILE` to it. The chart-managed Secret is `<fullname>-immich` with the key `api-keys`. Setting `IO_IMMICH_API_KEY_FILE` in `env` replaces the chart's mount (and the chart-managed Secret is not rendered), and the file wins over `env.IO_IMMICH_API_KEY` upstream.

### Probes

`livenessProbe`, `readinessProbe` and `startupProbe` (where the chart has them) take a Kubernetes probe object and are documented once as a whole. `null` disables a probe; an empty object (`{}`) does not, because Helm merges it into the default. Helm merges maps, so a probe type in your values is added to the default one: set the default type to `null` to replace it, for example `httpGet: null` before you set an `exec` probe.

With `proxy` in `modes` all three probes call the proxy's own health path `/_immich-optimizer/health`, which answers `200` and does not ask Immich (`503` while the proxy shuts down). Without `proxy` nothing listens, so the chart replaces `httpGet` by `exec: immich-optimizer -healthcheck`, which only confirms that the process runs, and keeps the other keys of the probe (`periodSeconds` and so on). The optimizer waits for Immich before it starts and keeps the proxy's port closed until then. The `startupProbe` gives it an hour, during which the pod is not ready but is not restarted; after that the pod restarts and waits again. Once started, an Immich that goes away does not fail the probes. A health request is answered in a few milliseconds even while the CPU limit is saturated by conversions, so the default timeouts hold.

### Resources

`resources` takes the Kubernetes `resources` object. The defaults set requests and a memory limit, plus a CPU limit of whole cores (at least `1`). Set a key to `null` to remove it. The numbers are measured, see [Resources](#resource-measurements).

### Security contexts

`podSecurityContext` and `securityContext` take the Kubernetes security context objects. The defaults run as a non-root user with all capabilities dropped and the `RuntimeDefault` seccomp profile. Helm merges maps: set a key to `null` to remove it, or the whole value to `null`.

The image runs as UID 1001 and the root filesystem is read-only. The optimizer writes to exactly three paths, all of them volumes (checked with `docker diff`): `/tmp`, `/undone` and, with `watcher` in `modes`, `/watch`. `fsGroup: 1001` makes the volumes writable for that user, which the optimizer checks at startup ("not writable by uid 1001").

## Point every client at the proxy

A converted file has a different checksum than the original. The official apps decide what to back up by that checksum, and the proxy tells them the checksums of the originals so that converted photos count as backed up. A client that reaches Immich **directly**, even only part of the time, never learns them and uploads the converted photos again. This also holds with library mode.

So every client must reach Immich only through the proxy: the web app, the phones, the Immich CLI and `immich-go`.

- **Replace the route of Immich with the one of the proxy.** Enable `ingress` or `httpRoute` of this chart with the host name your clients already use, and remove Immich's own route for that host or move it to another name (for example a direct route as a fallback that no phone uses).
- **Inside the cluster** the proxy is the Service `<fullname>` on port `2283`.
- **Large uploads**: set the body-size limit of your Ingress controller or gateway high enough for your videos, for example `nginx.ingress.kubernetes.io/proxy-body-size: "0"` for ingress-nginx. The proxy itself keeps long conversions alive for the web app behind a reverse proxy that cuts long requests, see [the upstream proxy documentation](https://github.com/miguelangel-nubla/immich-optimizer/blob/main/docs/proxy.md#uploads).
- **A restart of the optimizer interrupts Immich for clients** while it is the main route. The Deployment strategy is `Recreate`, so the pod is gone briefly during an upgrade.

## Modes and API keys

`modes` is a list of `proxy`, `library` and `watcher`, rendered as `IO_MODE`.

- **`proxy`** needs only `immich.url`. It is the only mode with a port: the Service, Ingress, HTTPRoute and the test pod exist only with it.
- **`library`** converts what you tag `immich-optimizer/convert` in Immich. Phones that back up with the Immich app must also use `proxy` and go through it. Needs Immich 3.2 or later and stops at startup with an older one. Before you tag anything:
  - **Android: turn off "Sync remote deletions"** in the Immich app (Settings, Advanced). With it on, the app deletes a photo from the phone when the server moves it to the trash, which is what library mode does with every original.
  - **The originals go to Immich's trash**, and the space is freed when Immich empties it (after 30 days by default). Until then they can be restored.
  - Without `proxy` in `modes` the pod is ready even while the optimizer waits for Immich: the probes only confirm that the process runs.
- **`watcher`** converts every file that appears in `/watch`, uploads it as the user of the API key and deletes it. It needs `persistence.watch.enabled: true` or `persistence.watch.existingClaim`: files must reach the folder from outside the pod, and an `emptyDir` cannot be filled that way. The watch folder must be on a local file system. Rendering fails without a volume.

`immich.apiKeys` holds the API keys, **one per line** (blank lines and lines starting with `#` are ignored). Immich lets a key act on its owner's photos only, so each user whose photos should be converted creates a key (Account Settings, API Keys) with **all permissions**.

- A key must have at least 10 characters.
- Library mode takes **one key per user**, each of a different user.
- The watcher uploads as the user of the **first** key. With `watcher` but without `library` in `modes` the optimizer takes only **one key** and stops at startup with several: run one release per user.
- `immich.apiKeys` is ignored (nothing is mounted) with `proxy` alone.
- The file named by `IO_IMMICH_API_KEY_FILE` wins over `env.IO_IMMICH_API_KEY`.

The undone folder and the audit log are kept at `/undone` in every mode, on `persistence.undone`. Failed conversions never upload the original: it is kept there with the reason. Its default size of `5Gi` is an estimate for the failed originals. The `watch` size of `10Gi` is an estimate for one import batch. Neither is measured against a real library; set them to fit yours.

The common combination of proxy and library on demand, without converting every new upload:

```yaml
modes: [proxy, library]
immich:
  url: http://immich-server:2283
  apiKeys:
    secretKeyRef:
      name: immich-optimizer-keys
      key: api-keys
env:
  IO_PROXY_CONVERT_UPLOADS: "false"
```

## Tasks and bundled profiles

The tasks file says which command converts which file type. The image's default is the bundled `lossless` profile: JPEG and PNG become JPEG XL without loss, everything else is uploaded unchanged (videos included). The tools in the image are `cjxl`/`djxl`, `caesiumclt`, `vips`, ImageMagick, HandBrake, `ffmpeg` and ExifTool.

- **`tasks`** is the content of your own tasks file (YAML). Set, the chart mounts it as `/etc/immich-optimizer/config/tasks.yaml` from a ConfigMap and the pod restarts when it changes. The mount **hides everything else in that folder**, so scripts or presets your tasks call (`./convert.sh`) need their own volume at another path (`volumes` and `volumeMounts`), readable and executable by UID 1001, and an absolute path in the command. Commands run in the folder of the tasks file.
- **Other bundled profiles** are under `/etc/immich-optimizer/bundled-configs/<profile>/`. Select one with `env.IO_TASKS_FILE`, for example `/etc/immich-optimizer/bundled-configs/profile1/tasks.yaml` for lossy JPEG XL and HandBrake. Leave `tasks` empty then: `profile1` calls `handbrake.json` next to its tasks file.
- **Library mode** can convert with a profile per tag (`immich-optimizer/convert/<profile>`): the bundled ones work as they are, your own go into a volume mounted at `/etc/immich-optimizer/profiles`.
- The chart ships no profiles of its own. Everything upstream documents about [tasks](https://github.com/miguelangel-nubla/immich-optimizer/blob/main/docs/tasks.md) holds.

```yaml
tasks: |
  tasks:
    - name: jpeg-xl
      command: |
        cjxl --lossless_jpeg=1 -d 0 \
          "{{.src_folder}}/{{.name}}.{{.extension}}" \
          "{{.dst_folder}}/{{.name}}.jxl"
      extensions: [jpg, jpeg]
    - name: passthrough
      command: ""
      extensions: [png, heic, mp4, mov]
```

The `{{...}}` placeholders belong to the optimizer, not to Helm; the chart stores `tasks` as it is.

## Video and shutdown timeouts

Converting a video takes minutes (HandBrake with `profile1` needed 80 seconds for 10 seconds of 1080p video on 2 CPUs). Two things must fit:

- **`terminationGracePeriodSeconds`** (default `120`): how long Kubernetes waits for the pod to stop.
- **`IO_SHUTDOWN_TIMEOUT`**: how long the optimizer lets running conversions finish before it cancels them. The chart sets it to `terminationGracePeriodSeconds` minus 15 seconds, so the two always fit, unless `env` sets it. A conversion that does not finish is not lost: the proxy answers `503` and the client retries, the watcher keeps the file for the next start, and library mode undoes the asset.

For video, raise `terminationGracePeriodSeconds` (upstream suggests 15 minutes, `900`). Also consider `env.IO_TASKS_TIMEOUT` (the longest one file may take, default no limit) and `env.IO_TASKS_CONCURRENCY` (the chart sets it to the CPU limit; set `1` or `2` for video, see [Resource measurements](#resource-measurements)).

## The `/tmp` volume

Every upload that waits or is being converted has files in `/tmp`, up to three times its size. Before accepting a new upload, the proxy checks the free space of the file system under `/tmp` and answers `503` with `Retry-After` when there is no room: a phone that sends faster than the conversions run slows down. There is nothing to set: **the limit is the free space itself.**

An `emptyDir` with a `sizeLimit` does not give the proxy that free space. The file system under it is the node's, and the `sizeLimit` is enforced by evicting the pod after the fact. The proxy would see the node's free space, accept a burst, and the pod would be evicted with conversions running. A generic ephemeral volume is a PersistentVolumeClaim per pod, so its file system has the size you set and the back-pressure works. This is a documented exception to the scratch-space rule of this repository (`AGENTS.md`).

- `tmpVolume.size` (default `20Gi`) is the size. Three times the largest uploads you convert at once must fit, and every video in a batch counts.
- `tmpVolume.storageClass`: empty uses the default StorageClass, `-` sets `storageClassName: ""`. A cluster without a default StorageClass needs this key, otherwise the pod stays `Pending`.
- The volume is created with the pod and deleted with it, so every pod start waits for the provisioning. It holds scratch files only: failed originals are kept in `/undone`.

## Resource measurements

The chart sets `IO_TASKS_CONCURRENCY` (how many files are converted at the same time) to the CPU limit, `4` by default, through `resourceFieldRef`. Upstream's own default is a fixed `10`, which ignores the container's size. The measurements below use the chart's settings and the numbers are the peak of the container's cgroup:

| Case | Peak memory | CPU |
|------|-------------|-----|
| Idle | 4 MiB | none |
| One 12 MP JPEG (3.7 MB) converted to JPEG XL, `lossless` | 314 MiB | 1.9 cores |
| One 48 MP JPEG (14 MB), `lossless` | 1.2 GiB | 2.6 cores |
| Four 48 MP JPEGs at once (the default concurrency of 4) | 4.7 GiB | saturates 4 cores |
| Six and eight 48 MP JPEGs at once (the proxy queues the extra ones) | 4.7 GiB | saturates 4 cores |
| Ten 12 MP JPEGs at once with the default concurrency of 4 | 1.3 GiB | saturates 4 cores |
| Ten 12 MP JPEGs at once with `env.IO_TASKS_CONCURRENCY: "10"` | 3.0 GiB | saturates 4 cores for 9 s |
| 1080p video of 30 s (44 MB) through the proxy, `lossless` | 8 MiB (passed through unchanged) | 0.5 cores |
| The same video with `profile1` (HandBrake, SVT-AV1) | 3.3 GiB | saturates 4 cores for 125 s |

The CPU column is the highest use over one second. The memory limit of `6Gi` is about 1.3 times the four-photo peak and the request a quarter of the limit. With a 3 GiB limit and four 48 MP photos at once the kernel's out-of-memory killer ended `cjxl` processes (exit status 137), not the optimizer: the container kept running without a restart, the optimizer ran the next task of the file type for those photos, and every client got `201`.

Raising the concurrency, photos above 48 MP, 4K video (not measured) and every video profile need more memory: raise `resources.limits.memory` together with `env.IO_TASKS_CONCURRENCY`. One 1080p conversion with `profile1` takes 3.3 GiB, so with a video profile set `IO_TASKS_CONCURRENCY` to `1` or `2`. Lowering `resources.limits.cpu` lowers the concurrency with it. With `resources.limits.cpu: null` the chart leaves the variable out and upstream's default of `10` applies.

The Go runtime reads the CPU limit. HandBrake sizes its threads from the node's CPUs (the same conversion, limited to two cores on a 16-CPU node, was throttled in about 800 CPU periods, and in 180 when also pinned to two CPUs) and neither HandBrake nor `cjxl` has an environment variable for it, so the chart sets none: the CPU limit throttles them. Pass thread counts on the command line of your own tasks if that matters.

## Migrating from immich-upload-optimizer

The old and the new application differ (`IO_*` instead of `IUO_*` variables, other tasks syntax, an undone folder, UID 1001). Upstream documents every change in [its migration guide](https://github.com/miguelangel-nubla/immich-optimizer/blob/main/docs/migration.md). In this chart: `IUO_UPSTREAM` is `immich.url`, `IUO_*` variables become `env.IO_*` entries, a custom tasks file goes into `tasks` (with `{{.src_folder}}` and `{{.dst_folder}}` instead of `{{.folder}}`), and the undone folder is `persistence.undone`.

## Values

### General

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| replicaCount | int | `1` | Number of pod replicas. Must be `1`: the undone folder and audit log live on one volume, and library mode must not run twice |
| image.repository | string | `"ghcr.io/miguelangel-nubla/immich-optimizer"` | Container image repository |
| image.pullPolicy | string | `"IfNotPresent"` | Image pull policy |
| image.tag | string | `""` | Image tag. Defaults to the chart's `appVersion` if not set, which is prefixed with `v` |
| imagePullSecrets | list | `[]` | Secrets for pulling images from a private registry |
| nameOverride | string | `""` | Override the chart name |
| fullnameOverride | string | `""` | Override the full resource name |
| serviceAccount.create | bool | `true` | Specifies whether a service account should be created |
| serviceAccount.automount | bool | `false` | Automatically mount the service account's API credentials. The optimizer does not need access to the Kubernetes API |
| serviceAccount.annotations | object | `{}` | Annotations to add to the service account |
| serviceAccount.name | string | `""` | Name of the service account to use. If not set and `create` is `true`, a name is generated using the fullname template |
| podAnnotations | object | `{}` | Annotations to add to the pod |
| podLabels | object | `{}` | Labels to add to the pod |

### Security

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| podSecurityContext | object | `{"fsGroup":1001,"fsGroupChangePolicy":"OnRootMismatch"}` | Pod-level security context. Runs as UID and GID `1001`, the user of the image; `fsGroup` makes the volumes writable for that user. Helm merges maps: set a key to `null` to remove it, or the whole value to `null`. See [Value shapes](#value-shapes) |
| securityContext | object | `{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]},"readOnlyRootFilesystem":true,"runAsGroup":1001,"runAsNonRoot":true,"runAsUser":1001,"seccompProfile":{"type":"RuntimeDefault"}}` | Container-level security context. The root filesystem is read-only; every path the optimizer writes to is a volume. See [Value shapes](#value-shapes) |

### Networking

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| service.type | string | `"ClusterIP"` | Kubernetes Service type |
| service.port | int | `2283` | Service port. The proxy listens on `2283`. The Service is rendered only with `proxy` in `modes` |
| service.annotations | object | `{}` | Annotations to add to the Service |
| ingress.enabled | bool | `false` | Specifies whether an Ingress should be created. Needs `proxy` in `modes` |
| ingress.className | string | `""` | Ingress class name |
| ingress.annotations | object | `{}` | Annotations to add to the Ingress |
| ingress.hosts | list | `[{"host":"chart-example.local","paths":[{"path":"/","pathType":"ImplementationSpecific"}]}]` | Ingress hosts and their paths |
| ingress.tls | list | `[]` | Ingress TLS configuration |
| httpRoute.enabled | bool | `false` | Specifies whether a Gateway API HTTPRoute should be created. Needs `proxy` in `modes` |
| httpRoute.annotations | object | `{}` | Annotations to add to the HTTPRoute |
| httpRoute.parentRefs | list | `[{"name":"gateway","sectionName":"http"}]` | Gateways the HTTPRoute attaches to |
| httpRoute.hostnames | list | `["chart-example.local"]` | Hostnames the HTTPRoute matches. Each entry is rendered with `tpl` |
| httpRoute.rules | list | `[{"matches":[{"path":{"type":"PathPrefix","value":"/"}}]}]` | HTTPRoute rules, e.g. path matches and filters |

### Resources

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| resources | object | `{"limits":{"cpu":"4","memory":"6Gi"},"requests":{"cpu":"100m","memory":"1536Mi"}}` | CPU and memory requests and limits of the container, measured with Docker under the chart's security settings and the default `lossless` profile. Idle uses 4 MiB. One 48 MP JPEG to JPEG XL conversion peaks at 1.2 GiB and 2.6 cores. The chart sets `IO_TASKS_CONCURRENCY` to the CPU limit (4), so four at once peak at 4.7 GiB and saturate 4 cores; six or eight at once queue behind them at the same peak. The memory limit is about 1.3 times that peak and the request a quarter of the limit. With a 3 GiB limit the kernel ended `cjxl` processes, not the optimizer, and the next task of the file type ran. A higher concurrency or a video profile needs more memory, see the README. The Go runtime sizes its threads from the CPU limit; HandBrake sizes its threads from the node and is throttled by it. See [Value shapes](#value-shapes) |
| startupProbe | object | `{"failureThreshold":720,"httpGet":{"path":"/_immich-optimizer/health","port":"http"},"periodSeconds":5}` | Startup probe configuration. `null` disables the probe. The optimizer opens its port only once Immich answers, so the default allows an hour; after that the pod restarts and waits again. Without `proxy` in `modes` the chart replaces its `httpGet` like that of the liveness probe. See [Value shapes](#value-shapes) |
| livenessProbe | object | `{"httpGet":{"path":"/_immich-optimizer/health","port":"http"}}` | Liveness probe configuration. `null` disables the probe. The default is an `httpGet` of the proxy's health path; without `proxy` in `modes` the chart replaces its `httpGet` with `exec: immich-optimizer -healthcheck`, which only confirms that the process runs, and keeps the other keys. To use another probe type, set `httpGet: null` as well, or both render. See [Value shapes](#value-shapes) |
| readinessProbe | object | `{"httpGet":{"path":"/_immich-optimizer/health","port":"http"}}` | Readiness probe configuration. `null` disables the probe. The default is an `httpGet` of the proxy's health path; without `proxy` in `modes` the chart replaces its `httpGet` with `exec: immich-optimizer -healthcheck`, which only confirms that the process runs, and keeps the other keys. To use another probe type, set `httpGet: null` as well, or both render. See [Value shapes](#value-shapes) |

### Environment

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| env | object | `{}` | Additional environment variables as a map of variable name to a value, or to a Kubernetes `valueFrom` object, e.g. `MY_SECRET: {secretKeyRef: {name: my-secret, key: my-key}}`. The chart sets `IO_MODE`, `IO_IMMICH_URL`, `IO_IMMICH_API_KEY_FILE`, `IO_SHUTDOWN_TIMEOUT` and `IO_TASKS_CONCURRENCY` (from the CPU limit); an entry of the same name replaces them |
| envFrom | list | `[]` | Additional environment variables from ConfigMaps or Secrets, using the Kubernetes `envFrom` list syntax |

### Storage

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| persistence.undone.enabled | bool | `true` | Create a PersistentVolumeClaim for this volume. If `false` and `existingClaim` is not set, an `emptyDir` is used |
| persistence.undone.existingClaim | string | `""` | Name of an existing PersistentVolumeClaim to use instead of creating one. Rendered with `tpl` |
| persistence.undone.annotations | object | `{}` | Annotations to add to the PersistentVolumeClaim, e.g. `helm.sh/resource-policy: keep` to keep it when the release is uninstalled |
| persistence.undone.labels | object | `{}` | Labels to add to the PersistentVolumeClaim |
| persistence.undone.storageClass | string | `""` | Storage class of the PersistentVolumeClaim. Empty omits the field, `-` sets `storageClassName: ""` |
| persistence.undone.accessModes | list | `["ReadWriteOnce"]` | Access modes of the PersistentVolumeClaim |
| persistence.undone.size | string | `"5Gi"` | Size of the PersistentVolumeClaim. The undone folder at `/undone` keeps the originals of failed conversions and the audit log, in every mode. The audit log grows by about 330 bytes per converted file (measured), so it stays small; the size is an estimate for the failed originals, about a hundred 45 MB videos or a thousand 4 MB photos |
| persistence.undone.sizeLimit | string | `"5Gi"` | Size limit of the `emptyDir` used if `enabled` is `false` and `existingClaim` is not set |
| persistence.watch.enabled | bool | `false` | Create a PersistentVolumeClaim for this volume. Off by default: the watch folder at `/watch` is an input buffer, mounted only with `watcher` in `modes`, which then needs this or `existingClaim`. The claim follows this key only, never `modes` |
| persistence.watch.existingClaim | string | `""` | Name of an existing PersistentVolumeClaim to use instead of creating one. Rendered with `tpl` |
| persistence.watch.annotations | object | `{}` | Annotations to add to the PersistentVolumeClaim, e.g. `helm.sh/resource-policy: keep` to keep it when the release is uninstalled |
| persistence.watch.labels | object | `{}` | Labels to add to the PersistentVolumeClaim |
| persistence.watch.storageClass | string | `""` | Storage class of the PersistentVolumeClaim. Empty omits the field, `-` sets `storageClassName: ""` |
| persistence.watch.accessModes | list | `["ReadWriteOnce"]` | Access modes of the PersistentVolumeClaim |
| persistence.watch.size | string | `"10Gi"` | Size of the PersistentVolumeClaim. The folder only holds files that wait to be converted (each is deleted after its upload), so the size is an estimate for one import batch: about 2,500 photos of 4 MB or 200 videos of 45 MB |
| persistence.watch.sizeLimit | string | `"10Gi"` | Size limit of the `emptyDir` used if `enabled` is `false` and `existingClaim` is not set. Unused: without a volume `watcher` in `modes` fails rendering |
| tmpVolume.size | string | `"20Gi"` | Size of the per-pod volume at `/tmp`, where conversions are staged. A generic ephemeral volume instead of an `emptyDir`, so the proxy's free-space check sees this size, see [The `/tmp` volume](#the-tmp-volume) |
| tmpVolume.storageClass | string | `""` | Storage class of the `/tmp` volume. Empty omits the field, `-` sets `storageClassName: ""` |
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
| terminationGracePeriodSeconds | int | `120` | Seconds the pod gets to shut down before it is killed. The chart sets `IO_SHUTDOWN_TIMEOUT` to this minus 15 seconds, so running conversions can finish; an entry of the same name in `env` replaces it. Must be greater than `15` unless `env` sets it |

### Extras

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| initContainers | list | `[]` | Additional init containers, using the Kubernetes `initContainers` syntax. The list is rendered with `tpl` |
| extraManifests | list | `[]` | Extra Kubernetes manifests to deploy alongside the chart. Each entry is a string or a map and is rendered with `tpl` |

### Application

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| modes | list | `["proxy"]` | Modes to run, any of `proxy`, `library` and `watcher`; rendered as `IO_MODE`, joined with commas. Only `proxy` listens on a port: the Service, Ingress, HTTPRoute and test pod exist only with it |
| immich.url | string | `""` | URL of the Immich server, e.g. `http://immich-server:2283`, rendered with `tpl` and exposed as `IO_IMMICH_URL`. Required |
| immich.apiKeys | object | not set | Immich API keys, one per line (at least 10 characters each), exposed as a file through `IO_IMMICH_API_KEY_FILE`, which wins over `env.IO_IMMICH_API_KEY`. Library mode needs one key per user, watcher mode uploads as the user of the first key and takes only one key unless `library` is also in `modes`. Required with `library` or `watcher` in `modes`, ignored otherwise. See [Value shapes](#value-shapes) |
| tasks | string | `""` | Content of the tasks file (YAML), mounted at `/etc/immich-optimizer/config/tasks.yaml` in place of the bundled `lossless` profile. Empty uses the image default. The mount hides everything else in that folder: put scripts the tasks call into `volumes` and `volumeMounts` at another path |
