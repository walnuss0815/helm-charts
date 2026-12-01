# immich-kiosk

![Version: 1.0.1](https://img.shields.io/badge/Version-1.0.1-informational?style=flat-square) ![Type: application](https://img.shields.io/badge/Type-application-informational?style=flat-square) ![AppVersion: 0.48.1](https://img.shields.io/badge/AppVersion-0.48.1-informational?style=flat-square)

Immich Kiosk slideshow for displaying Immich photos on kiosk devices

## Maintainers

| Name | Email | Url |
| ---- | ------ | --- |
| walnuss0815 | <walnuss0815@gmail.com> | <https://github.com/walnuss0815> |

Immich Kiosk shows a slideshow of photos from an Immich server. The chart
mounts the API key, the password and the weather API key as files and passes
their paths to the app through its `*_FILE` variables.

## Values

### General

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| replicaCount | int | `1` | Number of pod replicas |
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

### Application

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| immich.url | string | `""` | URL of the Immich server (internal cluster URL) |
| immich.externalURL | string | `""` | External URL of the Immich server, used for generating links |
| immich.apiKey.value | string | `""` | Plain-text value, stored in a chart-managed Secret and referenced through `secretKeyRef`, never written into the pod spec. Ignored if `secretKeyRef.name` is set. Prefer `secretKeyRef`. Mounted as a file and read through `KIOSK_IMMICH_API_KEY_FILE` |
| immich.apiKey.secretKeyRef.name | string | `""` | Name of an existing Secret |
| immich.apiKey.secretKeyRef.key | string | `""` | Key within the Secret. Required if `name` is set |
| password.value | string | `""` | Plain-text value, stored in a chart-managed Secret and referenced through `secretKeyRef`, never written into the pod spec. Ignored if `secretKeyRef.name` is set. Prefer `secretKeyRef`. Mounted as a file and read through `KIOSK_PASSWORD_FILE`. Protects the kiosk UI, see the [password documentation](https://docs.immichkiosk.app/configuration/additional-options/#password) |
| password.secretKeyRef.name | string | `""` | Name of an existing Secret |
| password.secretKeyRef.key | string | `""` | Key within the Secret. Required if `name` is set |
| weather.apiKey.value | string | `""` | Plain-text value, stored in a chart-managed Secret and referenced through `secretKeyRef`, never written into the pod spec. Ignored if `secretKeyRef.name` is set. Prefer `secretKeyRef`. OpenWeatherMap API key, mounted as a file and read through `KIOSK_WEATHER_API_KEY_FILE`; it is injected into each weather location at startup, so leave the `api` field of the locations in `config` empty. See the [weather documentation](https://docs.immichkiosk.app/configuration/weather/) |
| weather.apiKey.secretKeyRef.name | string | `""` | Name of an existing Secret |
| weather.apiKey.secretKeyRef.key | string | `""` | Key within the Secret. Required if `name` is set |
| lang | string | `"en_GB"` | Locale for display formatting, see the [ICU locale list](https://www.localeplanet.com/icu/) |
| timeZone | string | `"UTC"` | Time zone, see the [tz database time zones](https://en.wikipedia.org/wiki/List_of_tz_database_time_zones#List) |
| config | object | `{}` | Immich Kiosk application configuration, rendered as the app's `config.yaml`. See the [configuration documentation](https://docs.immichkiosk.app/configuration/) |
| customCSS | string | `""` | Custom CSS injected into the kiosk UI |

### Security

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| podSecurityContext | object | `{"runAsGroup":65532,"runAsNonRoot":true,"runAsUser":65532,"seccompProfile":{"type":"RuntimeDefault"}}` | Pod-level security context. Runs as the image's distroless non-root user `65532`. Helm merges maps: set a key to `null` to remove it, or the whole value to `null` |
| securityContext | object | `{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]},"runAsGroup":65532,"runAsNonRoot":true,"runAsUser":65532}` | Container-level security context. The root filesystem stays writable |

### Networking

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| service.type | string | `"ClusterIP"` | Kubernetes Service type |
| service.port | int | `3000` | Service port |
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
| resources | object | `{"limits":{"memory":"512Mi"},"requests":{"cpu":"25m","memory":"64Mi"}}` | CPU and memory requests and the memory limit of the container. Kiosk processes images in memory; raise the limit for high-resolution photos |
| livenessProbe | object | `{"exec":{"command":["/kiosk","--healthcheck"]}}` | Liveness probe configuration. Empty (`{}`) disables the probe |
| readinessProbe | object | `{"exec":{"command":["/kiosk","--healthcheck"]}}` | Readiness probe configuration. Empty (`{}`) disables the probe |

### Environment

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| env | object | `{}` | Additional environment variables as a map of variable name to a value, or to a Kubernetes `valueFrom` object, e.g. `MY_SECRET: {secretKeyRef: {name: my-secret, key: my-key}}`. An entry named like one of the chart's own variables (e.g. `TZ` or `KIOSK_IMMICH_URL`) replaces it |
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
| `envFrom` (map of `NAME: valueFrom`) | `env` (map of `NAME: valueFrom`) |

`envFrom` is now a Kubernetes `envFrom` list (`configMapRef` / `secretRef`). Rendering fails if it is still a map. Behaviour changes:

- The `*_FILE`, `KIOSK_*`, `LANG` and `TZ` variables set by the chart are skipped if the same name is set in `env`.
- A secret object with `secretKeyRef.name` set now needs `secretKeyRef.key`; rendering fails otherwise. Before, a missing `key` silently used the chart-managed Secret.
- The chart-managed Secrets `<fullname>-immich-api-key`, `<fullname>-password` and `<fullname>-weather-api-key` are rendered only if `value` is set and `secretKeyRef.name` is not.
- `secretKeyRef.name` and `secretKeyRef.key` are rendered with `tpl`.
- `volumes` and `volumeMounts` were added.
