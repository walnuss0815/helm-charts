# webdav

![Version: 4.0.1](https://img.shields.io/badge/Version-4.0.1-informational?style=flat-square) ![Type: application](https://img.shields.io/badge/Type-application-informational?style=flat-square) ![AppVersion: v6.0.0](https://img.shields.io/badge/AppVersion-v6.0.0-informational?style=flat-square)

WebDAV server (hacdias/webdav) with a persistent data volume

**Homepage:** <https://github.com/hacdias/webdav>

## Maintainers

| Name | Email | URL |
| ---- | ------ | --- |
| walnuss0815 | <walnuss0815@gmail.com> | <https://github.com/walnuss0815> |

## Source Code

* <https://github.com/hacdias/webdav>
* <https://github.com/walnuss0815/helm-charts/tree/main/charts/webdav>

WebDAV server that serves a persistent data volume. The handbrake-web and
paperless-ngx charts use it as a subchart to expose their volumes.

## Prerequisites

### Required with the default values

| Operator | Needed for | Avoid it with |
|----------|------------|---------------|
| [External Secrets Operator](https://external-secrets.io/) 2.8 or newer | the generated `user.password` | `user.password.value` or `user.password.secretKeyRef` (or `generate: false` together with one of them) |

### Optional

| Operator or CRDs | Needed for |
|------------------|------------|
| [Gateway API CRDs](https://gateway-api.sigs.k8s.io/) | `httpRoute.enabled` |

## Value shapes

### Secret settings

A secret setting has the keys `generate` (only where the values table shows a generated default), `value` and `secretKeyRef` (`name` and `key`). The first one that is set wins:

1. `secretKeyRef.name`: the chart reads the key `secretKeyRef.key` of your Secret. `key` is required, `name` and `key` are rendered with `tpl`.
2. `value`: plain text, stored in a Secret the chart manages and referenced through `secretKeyRef`. It is never written into the pod spec.
3. `generate: true`: the External Secrets Operator generates a random alphanumeric value of 32 characters once and stores it in the Secret `<fullname>-<purpose>` (for example `<fullname>-password`). Read it with `kubectl get secret <fullname>-<purpose> -o jsonpath='{.data.<key>}' | base64 -d`. Deleting the Secret generates a new value (rotation); the Secret survives `helm uninstall`.

If none is set, rendering fails and names the key and the three options. Prefer `secretKeyRef`: a `value` is stored in the Helm release.

### Probes

`livenessProbe`, `readinessProbe` and `startupProbe` (where the chart has them) take a Kubernetes probe object and are documented once as a whole. `null` disables a probe; an empty object (`{}`) does not, because Helm merges it into the default. Helm merges maps, so a probe type in your values is added to the default one: set the default type to `null` to replace it.

### Resources

`resources` takes the Kubernetes `resources` object. The defaults set requests and a memory limit, plus a CPU limit of whole cores (at least `1`). Set a key to `null` to remove it.

### Security contexts

`podSecurityContext` and `securityContext` take the Kubernetes security context objects. The defaults run as a non-root user with all capabilities dropped and the `RuntimeDefault` seccomp profile. Helm merges maps: set a key to `null` to remove it, or the whole value to `null`.

## Values

### General

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| replicaCount | int | `1` | Number of pod replicas. Must be `1`: the server keeps WebDAV file locks in memory per pod |
| image.repository | string | `"hacdias/webdav"` | Container image repository |
| image.pullPolicy | string | `"IfNotPresent"` | Image pull policy |
| image.tag | string | `""` | Image tag. Defaults to the chart's `appVersion` if not set |
| imagePullSecrets | list | `[]` | Secrets for pulling images from a private registry |
| nameOverride | string | `""` | Override the chart name |
| fullnameOverride | string | `""` | Override the full resource name |
| serviceAccount.create | bool | `true` | Specifies whether a service account should be created |
| serviceAccount.automount | bool | `false` | Automatically mount the service account's API credentials. WebDAV does not need access to the Kubernetes API |
| serviceAccount.annotations | object | `{}` | Annotations to add to the service account |
| serviceAccount.name | string | `""` | Name of the service account to use. If not set and `create` is `true`, a name is generated using the fullname template |
| podAnnotations | object | `{}` | Annotations to add to the pod |
| podLabels | object | `{}` | Labels to add to the pod |

### Security

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| podSecurityContext | object | `{"fsGroup":1000,"fsGroupChangePolicy":"OnRootMismatch"}` | Pod-level security context. Runs as UID and GID `1000`; `fsGroup` makes the data volume writable for that user. Helm merges maps: set a key to `null` to remove it, or the whole value to `null`. See [Value shapes](#value-shapes) |
| securityContext | object | `{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]},"readOnlyRootFilesystem":true,"runAsGroup":1000,"runAsNonRoot":true,"runAsUser":1000,"seccompProfile":{"type":"RuntimeDefault"}}` | Container-level security context. The server only writes to the data volume, so the root filesystem is read-only. See [Value shapes](#value-shapes) |

### Networking

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| service.type | string | `"ClusterIP"` | Kubernetes Service type |
| service.port | int | `6060` | Service port. The container listens on `config.port` |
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
| resources | object | `{"limits":{"cpu":"1","memory":"128Mi"},"requests":{"cpu":"10m","memory":"32Mi"}}` | CPU and memory requests and limits of the container. The CPU limit is a whole core, because the Go runtime (1.25 or newer) sizes its threads (`GOMAXPROCS`) from the CPU limit. See [Value shapes](#value-shapes) |
| livenessProbe | object | `{"httpGet":{"path":"/__webdav__/health","port":"http"}}` | Liveness probe configuration. `null` disables the probe. Checks the unauthenticated health endpoint; prefix the path with `config.prefix` if set, and set `scheme: HTTPS` with `config.tls`. See [Value shapes](#value-shapes) |
| readinessProbe | object | `{"httpGet":{"path":"/__webdav__/health","port":"http"}}` | Readiness probe configuration. `null` disables the probe. Checks the unauthenticated health endpoint; prefix the path with `config.prefix` if set, and set `scheme: HTTPS` with `config.tls`. See [Value shapes](#value-shapes) |

### Environment

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| env | object | `{}` | Additional environment variables as a map of variable name to a value, or to a Kubernetes `valueFrom` object, e.g. `MY_SECRET: {secretKeyRef: {name: my-secret, key: my-key}}` |
| envFrom | list | `[]` | Additional environment variables from ConfigMaps or Secrets, using the Kubernetes `envFrom` list syntax |

### Storage

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| persistence.data.enabled | bool | `true` | Create a PersistentVolumeClaim for this volume. If `false` and `existingClaim` is not set, an `emptyDir` is used |
| persistence.data.existingClaim | string | `""` | Name of an existing PersistentVolumeClaim to use instead of creating one. Rendered with `tpl` |
| persistence.data.annotations | object | `{}` | Annotations to add to the PersistentVolumeClaim, e.g. `helm.sh/resource-policy: keep` to keep it when the release is uninstalled |
| persistence.data.labels | object | `{}` | Labels to add to the PersistentVolumeClaim |
| persistence.data.storageClass | string | `""` | Storage class of the PersistentVolumeClaim. Empty omits the field, `-` sets `storageClassName: ""` |
| persistence.data.accessModes | list | `["ReadWriteOnce"]` | Access modes of the PersistentVolumeClaim |
| persistence.data.size | string | `"1Gi"` | Size of the PersistentVolumeClaim |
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

### Application

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| user.username | object | `admin` | Username of the WebDAV user, exposed to the server as `USER_USERNAME` and required while `config.users` references `{env}USER_USERNAME`. See [Value shapes](#value-shapes) |
| user.password | object | generated | Password of the WebDAV user, exposed to the server as `USER_PASSWORD` and required while `config.users` references `{env}USER_PASSWORD`. A generated password is created once and kept; delete its Secret to rotate it. See [Value shapes](#value-shapes) |
| config | object | `{"behind_proxy":true,"cors":{"enabled":false},"debug":false,"directory":"/data","log":{"format":"json"},"no_sniff":false,"permissions":"CRUD","port":6060,"users":[{"password":"{env}USER_PASSWORD","username":"{env}USER_USERNAME"}]}` | WebDAV server configuration, rendered as the server's `config.yml`. `config.port` is the container's listen port |

## Upgrading to v4.0.0

This version runs webdav v6. Read the [webdav v6.0.0 release notes](https://github.com/hacdias/webdav/releases/tag/v6.0.0) before upgrading.

Before upgrading, keep the data volume, unless you already did for v3.0.0:

```yaml
persistence:
  data:
    annotations:
      helm.sh/resource-policy: keep
```

webdav v6 uses snake_case config keys and stops at startup on unknown keys. Rendering fails if `config` still sets one of the old keys:

| Old key | New key |
|---------|---------|
| `config.noSniff` | `config.no_sniff` |
| `config.noPassword` | `config.no_password` |
| `config.behindProxy` | `config.behind_proxy` |
| `config.rulesBehavior` | `config.rules_behavior` |
| `config.cors.allowed_hosts` | `config.cors.allowed_origins` |

Behaviour changes:

- webdav v6 accepts only bcrypt password hashes. The chart hashes `USER_PASSWORD` when the container starts, so `user.password` and its Secrets stay plain passwords and need no change; a value that already starts with `{bcrypt}` is used as it is. bcrypt limits passwords to 72 bytes and one line: a longer password stops the server at startup. Passwords you set yourself, through `env.USER_PASSWORD`, other `{env}` users or literal passwords in `config.users`, must be `{bcrypt}<hash>`, with the hash from `printf '%s\n' "$PASSWORD" | webdav bcrypt`.
- `rules_behavior` defaults to `append`: global rules also apply to users with their own `rules`. Set `rules_behavior: overwrite` on these users to keep the old behaviour.
- `path` rules and `prefix` match whole names, and `regex` rules are matched without the trailing slash.
- `cors.allowed_origins` is required when CORS is enabled. Set `'*'` to keep the old behaviour.
- `no_sniff` also applies to downloads.
- `PROPFIND` on a collection with `Depth: infinity` or without `Depth` gets `403`.
- `livenessProbe` and `readinessProbe` check the unauthenticated health endpoint `/__webdav__/health` instead of the TCP port. With `config.prefix` set, prefix the path in both probes; with `config.tls: true`, set `scheme: HTTPS` in both probes. The test pod checks the same endpoint and adds the prefix itself; with `config.tls: true` it checks only the port.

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

The values are now validated by `values.schema.json`: rendering fails for removed keys such as `persistence.data.keep`, for unknown keys and for wrong types, for example `user.username: admin` (use `user.username.value`). Quote numbers in string fields, e.g. a secret `value: "12345"`. The PVC name, access modes and size are unchanged.

Behaviour changes:

- `replicaCount` above `1` fails rendering. The server keeps WebDAV locks in memory per process, so a second pod rejects the lock tokens of the first (HTTP 412).
- `user.password.generate` is `true`: if neither `value` nor `secretKeyRef` is set, the External Secrets Operator generates the password (see [Prerequisites](#prerequisites)). Existing releases always set a password, so nothing changes for them.
- `user.username.value` defaults to `admin`.
- `USER_USERNAME` and `USER_PASSWORD` are set only while `config.users` references `{env}USER_USERNAME` or `{env}USER_PASSWORD` and `env` does not set the variable.
- `livenessProbe` and `readinessProbe` check the TCP port `http`. Every path of the server requires authentication, so there is no HTTP probe. They were disabled before.
- `resources.limits.cpu` is `1`. There was no CPU limit before.
- The pod sets `automountServiceAccountToken` from `serviceAccount.automount` (default `false`). With `serviceAccount.create: false` the pod no longer mounts the token of the `default` service account.
- `httpRoute.hostnames` are rendered with `tpl`.
- New keys: `service.annotations`, `persistence.data.labels`, `persistence.data.sizeLimit` (size limit of the `emptyDir`, default `1Gi`), `initContainers`, `topologySpreadConstraints`, `priorityClassName` and `terminationGracePeriodSeconds`.

## Upgrading to v2.0.0

| Old key | New key |
|---------|---------|
| `persistence.data.claimName` | `persistence.data.existingClaim` |

Rendering fails if the old key is set. Behaviour changes:

- `user.username.value` and `user.password.value` are stored in the Secret `<fullname>` (keys `username` and `password`) and referenced through `secretKeyRef`, no longer written into the pod spec. The pod restarts when they change.
- `USER_USERNAME` and `USER_PASSWORD` are set only if the matching value or `secretKeyRef.name` is set. A `secretKeyRef.name` without `key` fails rendering.
- `serviceAccount.automount` is now `false`.
- `resources` now defaults to requests of `10m` CPU and `32Mi` memory and a memory limit of `128Mi`.
- `persistence.data.enabled: false` mounts an `emptyDir` instead of a PersistentVolumeClaim. The default is `true`, and the PVC name, size and access modes are unchanged.
