# immich-kiosk

![Version: 2.0.1](https://img.shields.io/badge/Version-2.0.1-informational?style=flat-square) ![Type: application](https://img.shields.io/badge/Type-application-informational?style=flat-square) ![AppVersion: 0.48.1](https://img.shields.io/badge/AppVersion-0.48.1-informational?style=flat-square)

Immich Kiosk slideshow for displaying Immich photos on kiosk devices

**Homepage:** <https://docs.immichkiosk.app/>

## Maintainers

| Name | Email | URL |
| ---- | ------ | --- |
| walnuss0815 | <walnuss0815@gmail.com> | <https://github.com/walnuss0815> |

## Source Code

* <https://github.com/damongolding/immich-kiosk>
* <https://github.com/walnuss0815/helm-charts/tree/main/charts/immich-kiosk>

Immich Kiosk shows a slideshow of photos from an Immich server. The chart
mounts the API key, the password and the weather API key as files and passes
their paths to the app through its `*_FILE` variables, so they never end up in
the ConfigMap.

`immich.url` and `immich.apiKey` are required. Set them with these keys, not in `config` or `env`: the chart fails to render without them. `config` is stored in a ConfigMap, so put secrets only into the secret settings.

## Prerequisites

None are required with the default values.

### Optional

| Operator or CRDs | Needed for |
|------------------|------------|
| [External Secrets Operator](https://external-secrets.io/) 2.8 or newer | a generated `auth.password` with `auth.enabled: true` (avoid it with `auth.password.value` or `auth.password.secretKeyRef`, or `generate: false` together with one of them) |
| [Gateway API](https://gateway-api.sigs.k8s.io/) CRDs | `httpRoute.enabled` |

## Value shapes

### Secret settings

A secret setting has the keys `generate` (only where the values table shows a generated default), `value` and `secretKeyRef` (`name` and `key`). The first one that is set wins:

1. `secretKeyRef.name`: the chart reads the key `secretKeyRef.key` of your Secret. `key` is required, `name` and `key` are rendered with `tpl`.
2. `value`: plain text, stored in a Secret the chart manages and referenced through `secretKeyRef`. It is never written into the pod spec.
3. `generate: true`: the External Secrets Operator generates a random alphanumeric value of 32 characters once and stores it in the Secret `<fullname>-<purpose>-generated` (for example `<fullname>-password-generated`). Read it with `kubectl get secret <fullname>-<purpose>-generated -o jsonpath='{.data.<key>}' | base64 -d`. Deleting the Secret generates a new value (rotation); the Secret survives `helm uninstall`.

If none is set, rendering fails and names the key and the three options. Prefer `secretKeyRef`: a `value` is stored in the Helm release.

Immich Kiosk reads its secrets from files, so the chart mounts the Secret key as a file and sets the `*_FILE` variable. The chart-managed Secrets are `<fullname>-immich-api-key`, `<fullname>-password` and `<fullname>-weather-api-key`, each with a key of the same name as the suffix (`immich-api-key`, `password`, `weather-api-key`); the generated one is `<fullname>-password-generated` with the key `password`. Setting the `*_FILE` variable in `env` replaces the chart's mount.

### Probes

`livenessProbe`, `readinessProbe` and `startupProbe` (where the chart has them) take a Kubernetes probe object and are documented once as a whole. `null` disables a probe; an empty object (`{}`) does not, because Helm merges it into the default. Helm merges maps, so a probe type in your values is added to the default one: set the default type to `null` to replace it, for example `httpGet: null` before you set an `exec` probe.

All probes call `/health`, which needs no password. The kiosk starts to listen only after it asked Immich for its version. If Immich does not answer, that takes up to `http_timeout` (20 seconds by default), so the `startupProbe` waits 60 seconds. Raise `startupProbe.failureThreshold` together with `http_timeout`.

### Resources

`resources` takes the Kubernetes `resources` object. The defaults set requests and a memory limit, plus a CPU limit of whole cores (at least `1`). Set a key to `null` to remove it.

### Security contexts

`podSecurityContext` and `securityContext` take the Kubernetes security context objects. The defaults run as a non-root user with all capabilities dropped and the `RuntimeDefault` seccomp profile. Helm merges maps: set a key to `null` to remove it, or the whole value to `null`.

The root filesystem is read-only. The kiosk writes to two paths, and both are volumes:

- `/tmp`: the videos and live photos it downloads while it plays them, removed after about 10 minutes. It is an `emptyDir` limited by `tmpSizeLimit` (default `1Gi`, a pod that exceeds it is evicted). Without a writable `/tmp` the kiosk still starts and `/health` stays `200`, but it logs `Failed to initialize video manager` and silently shows live photos as stills and skips videos.
- `/offline-assets`: the assets of the offline mode (`offline_mode.enabled` in `config`, off by default). It is an `emptyDir` limited by `persistence.offline-assets.sizeLimit` unless you enable the PersistentVolumeClaim, see below.

## Offline mode

The offline mode shows photos when Immich is unreachable. It keeps its assets in `/offline-assets`, which is lost with the pod unless you enable a volume. To keep them, enable both:

```yaml
config:
  offline_mode:
    enabled: true

persistence:
  offline-assets:
    enabled: true
```

The PersistentVolumeClaim `<fullname>-offline-assets` is `ReadWriteOnce` and the Deployment uses the `Recreate` strategy with it. `replicaCount` above `1` fails rendering then. Increase `persistence.offline-assets.size` if you raise `number_of_assets` or use `use_original_image`.

## Password protection

With `auth.enabled: true` every route except `/health` and `/assets` needs the password. The kiosk accepts it as `Authorization: Bearer`, `X-Api-Key`, the query parameter `password` or a form field. Without `auth.enabled` the kiosk is open to everyone who can reach the Service.

## Values

### General

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| replicaCount | int | `1` | Number of pod replicas. Must be `1` with `persistence.offline-assets`: the volume is `ReadWriteOnce`. The kiosk keeps downloaded videos and Immich responses per pod, so a video request that reaches another pod fails |
| image.repository | string | `"ghcr.io/damongolding/immich-kiosk"` | Container image repository |
| image.pullPolicy | string | `"IfNotPresent"` | Image pull policy |
| image.tag | string | `""` | Image tag. Defaults to the chart's `appVersion` if not set |
| imagePullSecrets | list | `[]` | Secrets for pulling images from a private registry |
| nameOverride | string | `""` | Override the chart name |
| fullnameOverride | string | `""` | Override the full resource name |
| serviceAccount.create | bool | `true` | Specifies whether a service account should be created |
| serviceAccount.automount | bool | `false` | Automatically mount the service account's API credentials. Immich Kiosk does not need access to the Kubernetes API |
| serviceAccount.annotations | object | `{}` | Annotations to add to the service account |
| serviceAccount.name | string | `""` | Name of the service account to use. If not set and `create` is `true`, a name is generated using the fullname template |
| podAnnotations | object | `{}` | Annotations to add to the pod |
| podLabels | object | `{}` | Labels to add to the pod |

### Security

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| podSecurityContext | object | `{"fsGroup":65532,"fsGroupChangePolicy":"OnRootMismatch","runAsGroup":65532,"runAsNonRoot":true,"runAsUser":65532,"seccompProfile":{"type":"RuntimeDefault"}}` | Pod-level security context. Runs as the image's distroless non-root user `65532`; `fsGroup` makes the offline assets volume writable for that user. Helm merges maps: set a key to `null` to remove it, or the whole value to `null`. See [Value shapes](#value-shapes) |
| securityContext | object | `{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]},"readOnlyRootFilesystem":true,"runAsGroup":65532,"runAsNonRoot":true,"runAsUser":65532,"seccompProfile":{"type":"RuntimeDefault"}}` | Container-level security context. The root filesystem is read-only: the kiosk only writes downloaded videos to `/tmp` and offline assets to `/offline-assets`, both `emptyDir` volumes or PVCs. Without a writable `/tmp`, videos and live photos are silently disabled. See [Value shapes](#value-shapes) |

### Networking

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| service.type | string | `"ClusterIP"` | Kubernetes Service type |
| service.port | int | `3000` | Service port. The container listens on it (`KIOSK_PORT`) |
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
| resources | object | `{"limits":{"cpu":"1","memory":"256Mi"},"requests":{"cpu":"25m","memory":"64Mi"}}` | CPU and memory requests and limits of the container. Measured with Docker (read-only root, 1 CPU): 13 MiB idle, a peak of 91 MiB at 24 and of 160 to 240 MiB at 80 parallel requests for 1440 px preview images served without delay (180 to 196 MiB under the 256Mi limit). The kiosk decodes images in memory, so raise the memory limit for `use_original_image` (full-size photos) and for many displays at once. See [Value shapes](#value-shapes) |
| startupProbe | object | `{"failureThreshold":12,"httpGet":{"path":"/health","port":"http"},"periodSeconds":5,"timeoutSeconds":2}` | Startup probe configuration. `null` disables the probe. The kiosk listens only after it has asked Immich for its version, which takes up to `http_timeout` (20 seconds by default) if Immich does not answer; the default allows 60 seconds. See [Value shapes](#value-shapes) |
| livenessProbe | object | `{"failureThreshold":3,"httpGet":{"path":"/health","port":"http"},"periodSeconds":10,"timeoutSeconds":2}` | Liveness probe configuration. `null` disables the probe. See [Value shapes](#value-shapes) |
| readinessProbe | object | `{"failureThreshold":3,"httpGet":{"path":"/health","port":"http"},"periodSeconds":10,"timeoutSeconds":2}` | Readiness probe configuration. `null` disables the probe. See [Value shapes](#value-shapes) |

### Environment

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| env | object | `{}` | Additional environment variables as a map of variable name to a value, or to a Kubernetes `valueFrom` object, e.g. `MY_SECRET: {secretKeyRef: {name: my-secret, key: my-key}}`. An entry named like one of the chart's own variables (e.g. `TZ`, `KIOSK_PORT` or `KIOSK_IMMICH_URL`) replaces it |
| envFrom | list | `[]` | Additional environment variables from ConfigMaps or Secrets, using the Kubernetes `envFrom` list syntax |

### Storage

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| persistence.offline-assets.enabled | bool | `false` | Create a PersistentVolumeClaim for this volume. If `false` and `existingClaim` is not set, an `emptyDir` is used. The volume holds the assets of the offline mode, which is off unless `offline_mode.enabled` is set in `config`; enable both to keep them across pod restarts |
| persistence.offline-assets.existingClaim | string | `""` | Name of an existing PersistentVolumeClaim to use instead of creating one. Rendered with `tpl` |
| persistence.offline-assets.annotations | object | `{}` | Annotations to add to the PersistentVolumeClaim, e.g. `helm.sh/resource-policy: keep` to keep it when the release is uninstalled |
| persistence.offline-assets.labels | object | `{}` | Labels to add to the PersistentVolumeClaim |
| persistence.offline-assets.storageClass | string | `""` | Storage class of the PersistentVolumeClaim. Empty omits the field, `-` sets `storageClassName: ""` |
| persistence.offline-assets.accessModes | list | `["ReadWriteOnce"]` | Access modes of the PersistentVolumeClaim |
| persistence.offline-assets.size | string | `"1Gi"` | Size of the PersistentVolumeClaim |
| persistence.offline-assets.sizeLimit | string | `"1Gi"` | Size limit of the `emptyDir` used if `enabled` is `false` and `existingClaim` is not set |
| tmpSizeLimit | string | `"1Gi"` | Size limit of the `emptyDir` mounted at `/tmp`. Empty for no limit. The kiosk keeps the videos it plays here for about 10 minutes, and a pod that exceeds the limit is evicted |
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

### Application

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| immich.url | string | `""` | URL of the Immich server (internal cluster URL), exposed to the kiosk as `KIOSK_IMMICH_URL`. Required, e.g. `http://immich-server.immich.svc:2283` |
| immich.externalURL | string | `""` | External URL of the Immich server, used for generating links |
| immich.apiKey | object | `not set` | API key of the Immich server, mounted as a file and read through `KIOSK_IMMICH_API_KEY_FILE`. Required. See [Value shapes](#value-shapes) |
| lang | string | `"en_GB"` | Locale for display formatting, see the [ICU locale list](https://www.localeplanet.com/icu/) |
| timeZone | string | `"UTC"` | Time zone, see the [tz database time zones](https://en.wikipedia.org/wiki/List_of_tz_database_time_zones#List) |
| config | object | `{}` | Immich Kiosk application configuration, rendered as the app's `config.yaml` and stored in a ConfigMap: put secrets only into the secret settings. See the [configuration documentation](https://docs.immichkiosk.app/configuration/) |
| customCSS | string | `""` | Custom CSS injected into the kiosk UI |

### Authentication

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| auth.enabled | bool | `false` | Turn on authentication: every route except `/health` and `/assets` then needs the password (`KIOSK_PASSWORD_FILE`). See the [password documentation](https://docs.immichkiosk.app/configuration/additional-options/#password) |
| auth.password | object | generated | Password of the kiosk, mounted as a file and read through `KIOSK_PASSWORD_FILE`. Used only with `auth.enabled`. A generated password is created once and kept; delete its Secret to rotate it. See [Value shapes](#value-shapes) |

### Weather

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| weather.apiKey | object | `not set` | OpenWeatherMap API key, mounted as a file and read through `KIOSK_WEATHER_API_KEY_FILE`. It is injected into each weather location at startup, so leave the `api` field of the locations in `config` empty. See the [weather documentation](https://docs.immichkiosk.app/configuration/weather/) and [Value shapes](#value-shapes) |

## Upgrading to v2.0.0

There is no data to keep: the chart has no database, and the offline assets were an `emptyDir`. Names do not change: the Deployment, Service, ServiceAccount, ConfigMaps (`<fullname>-config`, `<fullname>-custom-css`) and the Secrets `<fullname>-immich-api-key`, `<fullname>-password` and `<fullname>-weather-api-key` keep their names and keys.

| Old key | New key |
|---------|---------|
| `password.value` | `auth.password.value` and `auth.enabled: true` |
| `password.secretKeyRef` | `auth.password.secretKeyRef` and `auth.enabled: true` |

Rendering fails if `password` is still set. Authentication is a toggle now: `auth.enabled` is `false` by default, as the kiosk had no password before. A release that set a password must set `auth.enabled: true`, otherwise the kiosk would be open. Rendering fails if `auth.password.value` or `auth.password.secretKeyRef.name` is set while `auth.enabled` is `false`.

The values are now validated by `values.schema.json`: rendering fails for unknown keys and for wrong types, for example `immich.apiKey: abc` (use `immich.apiKey.value`) or `envFrom` as a map. Quote numbers in string fields, e.g. a secret `value: "12345"`.

Behaviour changes:

- `immich.url` and `immich.apiKey` are required: rendering fails if they are empty. Setting them only through `config` (`immich_url`, `immich_api_key`) or `env` (`KIOSK_IMMICH_URL`, `KIOSK_IMMICH_API_KEY`) no longer works. Set the chart keys; the pod used to crash-loop without them.
- `auth.password.generate` is `true`: with `auth.enabled: true` and neither `value` nor `secretKeyRef`, the External Secrets Operator generates the password (see [Prerequisites](#prerequisites)).
- `securityContext.readOnlyRootFilesystem` is `true`. `/tmp` is an `emptyDir` limited by the new key `tmpSizeLimit` (default `1Gi`, empty for no limit). If you override `securityContext`, keep `readOnlyRootFilesystem: true` and the `/tmp` volume, or videos and live photos stop working. A `volumeMounts` entry for `/tmp` collides with the chart's.
- `securityContext.seccompProfile` is set on the container as well as on the pod, and `podSecurityContext.fsGroup` is `65532` (it makes the offline assets volume writable).
- `resources.limits.memory` is `256Mi` (it was `512Mi`; measured peak 91 MiB at 24 and up to 240 MiB at 80 parallel preview requests without a limit, 180 to 196 MiB under the 256Mi limit) and `resources.limits.cpu` is `1` (there was no CPU limit). Raise the memory limit for `use_original_image`.
- The probes call `/health` over HTTP instead of running `/kiosk --healthcheck`, with explicit timings, and the new `startupProbe` waits up to 60 seconds. If you set an `exec` probe, set `httpGet: null` next to it, otherwise Helm merges both into an invalid probe.
- `KIOSK_PORT` is set from `service.port`. Before, a non-default `service.port` changed only the Service and the container port, while the kiosk kept listening on `3000`. A `KIOSK_PORT` in `env` still wins.
- The offline assets `emptyDir` is `persistence.offline-assets` now: its limit is `persistence.offline-assets.sizeLimit` (`1Gi`, it was a fixed `500Mi`), and you can switch to a PersistentVolumeClaim (see [Offline mode](#offline-mode)). It is off by default, so no new PersistentVolumeClaim is created.
- The kiosk no longer mounts a secret whose `*_FILE` variable `env` sets. Mount the file yourself with `volumes` and `volumeMounts` if you point the variable at your own path.
- The pod sets `automountServiceAccountToken` from `serviceAccount.automount` (default `false`). With `serviceAccount.create: false` the pod no longer mounts the token of the `default` service account.
- `httpRoute.hostnames` are rendered with `tpl`.
- The pod annotation `checksum/secrets` is now `checksum/secret`, so the pod restarts once.
- The Helm test pod calls `/health` with `wget` and has resource requests and limits.
- New keys: `service.annotations`, `auth.enabled`, `tmpSizeLimit`, `startupProbe`, `persistence.offline-assets`, `initContainers`, `topologySpreadConstraints`, `priorityClassName` and `terminationGracePeriodSeconds`.

## Upgrading to v1.0.0

| Old key | New key |
|---------|---------|
| `envFrom` (map of `NAME: valueFrom`) | `env` (map of `NAME: valueFrom`) |

`envFrom` is now a Kubernetes `envFrom` list (`configMapRef` / `secretRef`). Rendering fails if it is still a map. Behaviour changes:

- The `*_FILE`, `KIOSK_*`, `LANG` and `TZ` variables set by the chart are skipped if the same name is set in `env`.
- A secret setting with `secretKeyRef.name` set now needs `secretKeyRef.key`; rendering fails otherwise. Before, a missing `key` silently used the chart-managed Secret.
- The chart-managed Secrets `<fullname>-immich-api-key`, `<fullname>-password` and `<fullname>-weather-api-key` are rendered only if `value` is set and `secretKeyRef.name` is not.
- `secretKeyRef.name` and `secretKeyRef.key` are rendered with `tpl`.
- `volumes` and `volumeMounts` were added.
