# openchamber

![Version: 2.0.1](https://img.shields.io/badge/Version-2.0.1-informational?style=flat-square) ![Type: application](https://img.shields.io/badge/Type-application-informational?style=flat-square) ![AppVersion: 2.9.0](https://img.shields.io/badge/AppVersion-2.9.0-informational?style=flat-square)

A Helm chart for OpenChamber, a web workspace for running and reviewing AI coding work with OpenCode

**Homepage:** <https://openchamber.dev>

## Maintainers

| Name | Email | URL |
| ---- | ------ | --- |
| walnuss0815 | <walnuss0815@gmail.com> | <https://github.com/walnuss0815> |

## Source Code

* <https://github.com/openchamber/openchamber>

> **Security:** OpenChamber runs AI agents that execute commands, and its UI
> includes a terminal. Anyone who can sign in has a shell in the pod and can
> read every credential stored in it. Keep the UI password enabled and expose
> the service only over HTTPS.

## Prerequisites

### Required with the default values

| Operator | Needed for | Avoid it with |
|----------|------------|---------------|
| [External Secrets Operator](https://external-secrets.io/) 2.8 or newer | the generated `auth.uiPassword` | `auth.uiPassword.value` or `auth.uiPassword.secretKeyRef` (or `generate: false` together with one of them), or `auth.enabled: false` |

### Optional

| Operator or CRDs | Needed for |
|------------------|------------|
| [External Secrets Operator](https://external-secrets.io/) 2.8 or newer | a generated `auth.jwt.secret` with `auth.jwt.enabled: true` (avoid it with `auth.jwt.secret.value` or `auth.jwt.secret.secretKeyRef`, or `generate: false` together with one of them) |
| [Gateway API](https://gateway-api.sigs.k8s.io/) CRDs | `httpRoute.enabled` |

The persistent volumes (`persistence.data` and `persistence.workspaces`) need a default StorageClass or `storageClass` set.

## Value shapes

### Secret settings

A secret setting has the keys `generate` (only where the values table shows a generated default), `value` and `secretKeyRef` (`name` and `key`). The first one that is set wins:

1. `secretKeyRef.name`: the chart reads the key `secretKeyRef.key` of your Secret. `key` is required, `name` and `key` are rendered with `tpl`.
2. `value`: plain text, stored in the Secret `<fullname>` the chart manages and referenced through `secretKeyRef`. It is never written into the pod spec.
3. `generate: true`: the External Secrets Operator generates a random alphanumeric value of 32 characters once and stores it in the Secret `<fullname>-<purpose>-generated` (for example `<fullname>-ui-password-generated`). Read it with `kubectl get secret <fullname>-<purpose>-generated -o jsonpath='{.data.<key>}' | base64 -d`. Deleting the Secret generates a new value (rotation); the Secret survives `helm uninstall`.

If none is set, rendering fails and names the key and the three options. Prefer `secretKeyRef`: a `value` is stored in the Helm release.

The chart-managed Secret `<fullname>` holds the keys `ui-password`, `jwt-secret`, `tunnel-token`, `ngrok-authtoken` and `jev-api-key`; the generated Secrets are `<fullname>-ui-password-generated` (key `ui-password`) and `<fullname>-jwt-secret-generated` (key `jwt-secret`). The tunnel token, the ngrok token and the Jev API key are external credentials: they have no `generate`.

`ssh.privateKey` is not a secret setting. It takes only `secretKeyRef`, because a private key in `values.yaml` would end up in the Helm release and in git. See [SSH key](#ssh-key).

### Probes

`livenessProbe`, `readinessProbe` and `startupProbe` take a Kubernetes probe object and are documented once as a whole. `null` disables a probe; an empty object (`{}`) does not, because Helm merges it into the default. Helm merges maps, so a probe type in your values is added to the default one: set the default type to `null` to replace it, for example `httpGet: null` before you set an `exec` probe.

All probes call `/health`, which needs no password. It answers `200` even if the bundled OpenCode failed to start, so readiness does not reflect OpenCode.

### Resources

`resources` takes the Kubernetes `resources` object. The defaults set requests and a memory limit, plus a CPU limit of whole cores (at least `1`). Set a key to `null` to remove it.

### Security contexts

`podSecurityContext` and `securityContext` take the Kubernetes security context objects. The defaults run as a non-root user with all capabilities dropped and the `RuntimeDefault` seccomp profile. Helm merges maps: set a key to `null` to remove it, or the whole value to `null`.

## Container image

The chart uses the official image
[`ghcr.io/openchamber/openchamber`](https://github.com/openchamber/openchamber/pkgs/container/openchamber)
(`linux/amd64`, `linux/arm64`). Its tags have no `v` prefix (`2.9.0`), and so
does the `appVersion` of the chart.

The chart starts the server from `packages/web/build/bin/cli.js`, which exists
from OpenChamber v2.7.3. A pinned `image.tag` must be 2.7.3 or newer.

## Quick start

```yaml
auth:
  uiPassword:
    secretKeyRef:
      name: openchamber-auth
      key: ui-password

# Model provider API keys, e.g. ANTHROPIC_API_KEY
envFrom:
  - secretRef:
      name: openchamber-provider-keys
```

Without `auth.uiPassword` the External Secrets Operator generates the password
(see [Prerequisites](#prerequisites)); the notes printed by `helm install` show
how to read it.

## Persistence

Two volumes are used and both are enabled by default. When a volume is
disabled (`persistence.<name>.enabled: false`) and has no `existingClaim`, an
`emptyDir` limited by `persistence.<name>.sizeLimit` takes its place and its
content is lost whenever the pod is replaced.

| Volume | Path in the container | Content |
|--------|-----------------------|---------|
| `data` | `~/.config/openchamber` | Settings, project settings, passkeys, paired devices, GitHub/Linear tokens, environment variables set in the UI, session goals, themes, extensions, speech models, chats without a project, the global Git config (`gitconfig`) |
| `data` | `~/.config/opencode` | OpenCode config, agents, commands, skills and plugins created in the UI |
| `data` | `~/.local/share/opencode` | Provider credentials (`auth.json`), session and message history, logs, undo snapshots |
| `data` | `~/.local/state/opencode` | Recently used models, prompt history |
| `data` | `~/.ssh` | SSH key generated on first start (or provided via `ssh.privateKey`) |
| `data` | `~/.cache/opencode` | Downloaded provider SDKs and plugins, with `persistence.cache.enabled` (default). Otherwise an `emptyDir` of `persistence.cache.sizeLimit` |
| `workspaces` | `~/workspaces` | Cloned repositories, worktrees, dependencies and build output |

The `data` volume contains credentials; treat its backups accordingly.
`persistence.cache` creates no volume of its own: the cache is a subPath
(`opencode-cache`) of the `data` volume, so that volume (5Gi by default) also
holds it.

## Read-only root filesystem

The root filesystem of the container is read-only. OpenCode does not start
without a writable `~/.cache/opencode`, and agents and their tools write to
several places in the home directory, so these paths are volumes:

| Path | Volume | Limit |
|------|--------|-------|
| `/tmp` | `emptyDir` | `tmpSizeLimit` (`1Gi`) |
| `~/.cache` | `emptyDir`, e.g. for Bun, Go and Playwright caches | `cacheSizeLimit` (`2Gi`) |
| `~/.npm` | `emptyDir`, the npm cache | `npmCacheSizeLimit` (`2Gi`) |
| `~/.npm-global` | `emptyDir`, the prefix of `npm install -g` | `npmGlobalSizeLimit` (`1Gi`) |
| the paths of [Persistence](#persistence) | PersistentVolumeClaims | their size |

The content of the `emptyDir`s is lost when the pod restarts, and the kubelet evicts a pod that exceeds a limit. Raise a limit if your workloads need more (several npm projects, browsers downloaded by Playwright, Go build caches); an empty value removes it. `cacheSizeLimit` is for `~/.cache` as a whole and has nothing to do with `persistence.cache`, which holds `~/.cache/opencode`. Git writes its global config (`git config --global`) to `~/.config/openchamber/gitconfig` on the `data` volume: the chart sets `GIT_CONFIG_GLOBAL` to that file, unless `env` sets it.

Checked with the image under these settings: OpenChamber and OpenCode start, `npm i`, `npm i -g`, `bun add`, `git config --global` and a commit work.

Everything else stays read-only, for example `pip install --user` (`~/.local/bin`, `~/.local/lib`), `~/.bun`, `~/.bash_history`, `~/.gitconfig`, `~/.git-credentials`, `~/.config/git` and `~/.config/gh` (so `gh auth login` fails) and other directories in `~/.config`. Add a volume for what your tools need:

```yaml
volumes:
  - name: bun
    emptyDir:
      sizeLimit: 1Gi
volumeMounts:
  - name: bun
    mountPath: /home/openchamber/.bun
```

An `emptyDir` is lost with the pod. To keep a login such as `gh auth`, mount a PersistentVolumeClaim you created (`persistentVolumeClaim.claimName`) or a Secret instead, at `/home/openchamber/.config/gh`. For the Git credential store, point it to a writable path, e.g. on the `data` volume: `git config --global credential.helper "store --file ~/.config/openchamber/git-credentials"`.

## Reverse proxy requirements

OpenChamber uses WebSockets (`/api/event/ws`, `/api/global/event/ws`,
`/api/terminal/ws`) and Server-Sent Events (`/api/event`, `/api/global/event`,
`/api/notifications/stream`, `/api/openchamber/events`). The proxy in front of
it must:

- support WebSocket upgrades,
- not buffer responses (SSE),
- allow long read timeouts (e.g. 3600s),
- accept request bodies of at least 50 MB,
- compress responses in only one layer (see `openchamber.compressApi`).

Example for ingress-nginx:

```yaml
ingress:
  enabled: true
  className: nginx
  annotations:
    nginx.ingress.kubernetes.io/proxy-body-size: "50m"
    nginx.ingress.kubernetes.io/proxy-buffering: "off"
    nginx.ingress.kubernetes.io/proxy-request-buffering: "off"
    nginx.ingress.kubernetes.io/proxy-read-timeout: "3600"
    nginx.ingress.kubernetes.io/proxy-send-timeout: "3600"
  hosts:
    - host: openchamber.example.com
      paths:
        - path: /
          pathType: Prefix
  tls:
    - secretName: openchamber-tls
      hosts:
        - openchamber.example.com
```

With an Ingress, `OPENCHAMBER_LAN_URL` is derived from the first host so device
pairing links point to it (wildcard hosts are skipped). With an HTTPRoute or a
wildcard Ingress host, set `openchamber.lanUrl`.

Behind a proxy, OpenChamber counts all users as one client for its failed-login
limit unless it knows the proxy: set `env.OPENCHAMBER_TRUSTED_PROXIES` (see the
[environment variables](https://github.com/openchamber/openchamber/blob/main/packages/docs/content/docs/environment.mdx)).

## Running without a UI password

Only do this behind an authenticating proxy (e.g. oauth2-proxy) or on a fully
trusted network:

```yaml
auth:
  enabled: false
```

The chart then sets `OPENCHAMBER_ALLOW_UNAUTHENTICATED_LAN=true`, without which
OpenChamber refuses to listen on all interfaces without authentication.
`auth.uiPassword` must stay unset: rendering fails if it is set while
`auth.enabled` is `false`.

Without a password, OpenChamber answers `403` (also for `/health`) to requests
whose `Host` header is a public domain name, unless it is the host of
`OPENCHAMBER_LAN_URL`. With an HTTPRoute, or an Ingress without a usable first
host, set `openchamber.lanUrl` to the external URL, otherwise every request
through the route fails. Requests to the Service by its in-cluster name, as
the test pod does, are not affected.

## SSH key

The image generates an SSH key on first start; add its public key (printed in
the container log) to your Git host. To use a key you manage, store it in a
Secret and reference it:

```yaml
ssh:
  privateKey:
    secretKeyRef:
      name: openchamber-ssh
      key: id_ed25519
```

An init container copies the key to `~/.ssh/id_ed25519` with mode 0600. The
key has no `value` field on purpose: a private key in `values.yaml` would be
stored in the Helm release and in your Git repository.

## OpenCode configuration

`opencode.config` is rendered as `opencode.json` into a ConfigMap:

```yaml
opencode:
  config:
    $schema: https://opencode.ai/config.json
    model: anthropic/claude-sonnet-4-5
    autoupdate: false
```

## Values

### General

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| replicaCount | int | `1` | Number of pod replicas. Must be `1`: OpenChamber keeps its databases and settings on local disk |
| image.repository | string | `"ghcr.io/openchamber/openchamber"` | Container image repository. The official image of the OpenChamber project |
| image.pullPolicy | string | `"IfNotPresent"` | Image pull policy |
| image.tag | string | `""` | Image tag. Defaults to the chart's `appVersion` if not set. Tags have no `v` prefix |
| imagePullSecrets | list | `[]` | Secrets for pulling images from a private registry |
| nameOverride | string | `""` | Override the chart name |
| fullnameOverride | string | `""` | Override the full resource name |
| serviceAccount.create | bool | `true` | Specifies whether a service account should be created |
| serviceAccount.automount | bool | `false` | Automatically mount the service account's API credentials. OpenChamber does not need access to the Kubernetes API |
| serviceAccount.annotations | object | `{}` | Annotations to add to the service account |
| serviceAccount.name | string | `""` | Name of the service account to use. If not set and `create` is `true`, a name is generated using the fullname template |
| podAnnotations | object | `{}` | Annotations to add to the pod |
| podLabels | object | `{}` | Labels to add to the pod |

### Security

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| podSecurityContext | object | `{"fsGroup":1000,"fsGroupChangePolicy":"OnRootMismatch","runAsGroup":1000,"runAsNonRoot":true,"runAsUser":1000,"seccompProfile":{"type":"RuntimeDefault"}}` | Pod-level security context. The image runs as user `openchamber` (UID/GID 1000); `fsGroup` makes the volumes writable for that user. Helm merges maps: set a key to `null` to remove it, or the whole value to `null`. See [Value shapes](#value-shapes) |
| securityContext | object | `{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]},"readOnlyRootFilesystem":true,"runAsGroup":1000,"runAsNonRoot":true,"runAsUser":1000,"seccompProfile":{"type":"RuntimeDefault"}}` | Container-level security context. The root filesystem is read-only; the paths the app and common tools write to are volumes, see the chart README. See [Value shapes](#value-shapes) |

### Networking

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| service.type | string | `"ClusterIP"` | Kubernetes Service type |
| service.port | int | `80` | Service port. Traffic is forwarded to the container port 3000 |
| service.annotations | object | `{}` | Annotations to add to the Service |
| ingress.enabled | bool | `false` | Specifies whether an Ingress should be created. OpenChamber gives shell access to the pod, so only expose it with `auth.enabled` on |
| ingress.className | string | `""` | Ingress class name |
| ingress.annotations | object | `{}` | Annotations to add to the Ingress. OpenChamber needs WebSockets, unbuffered SSE, long read timeouts and large request bodies; see the chart README for an ingress-nginx example |
| ingress.hosts | list | `[{"host":"chart-example.local","paths":[{"path":"/","pathType":"Prefix"}]}]` | Ingress hosts and their paths |
| ingress.tls | list | `[]` | Ingress TLS configuration |
| httpRoute.enabled | bool | `false` | Specifies whether a Gateway API HTTPRoute should be created. Requires the [Gateway API](https://gateway-api.sigs.k8s.io/guides/) CRDs and a suitable controller in the cluster |
| httpRoute.annotations | object | `{}` | Annotations to add to the HTTPRoute |
| httpRoute.parentRefs | list | `[{"name":"gateway","sectionName":"http"}]` | Gateways the HTTPRoute attaches to |
| httpRoute.hostnames | list | `["chart-example.local"]` | Hostnames the HTTPRoute matches. Each entry is rendered with `tpl` |
| httpRoute.rules | list | `[{"matches":[{"path":{"type":"PathPrefix","value":"/"}}]}]` | HTTPRoute rules, e.g. path matches and filters. Long-lived WebSocket and SSE connections need generous timeouts; with Gateway API v1.2+ add `timeouts: {request: "0s"}` to a rule |

### Resources

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| resources | object | `{"limits":{"cpu":"2","memory":"4Gi"},"requests":{"cpu":"100m","memory":"1Gi"}}` | CPU and memory requests and limits of the container. Measured with Docker at a limit of 1 CPU: 250 MiB idle and a start peak of 337 MiB (start takes about 3 s and is CPU-bound). The limits are sized for agent builds, clones and language servers that run inside the container: a clone and `bun install` of a large repository (1663 packages) peaked at 2.8 GiB, of which 190 MiB was process memory and the rest reclaimable page cache. Lower them for light use. See [Value shapes](#value-shapes) |
| startupProbe | object | `{"failureThreshold":60,"httpGet":{"path":"/health","port":"http"},"periodSeconds":5,"timeoutSeconds":5}` | Startup probe configuration. `null` disables the probe. `/health` answers without authentication. The first start can be slow on small nodes, so up to 5 minutes are allowed. See [Value shapes](#value-shapes) |
| livenessProbe | object | `{"failureThreshold":3,"httpGet":{"path":"/health","port":"http"},"periodSeconds":30,"timeoutSeconds":5}` | Liveness probe configuration. `null` disables the probe. See [Value shapes](#value-shapes) |
| readinessProbe | object | `{"failureThreshold":3,"httpGet":{"path":"/health","port":"http"},"periodSeconds":10,"timeoutSeconds":5}` | Readiness probe configuration. `null` disables the probe. `/health` answers `200` even if the bundled OpenCode failed to start, so readiness does not reflect OpenCode. See [Value shapes](#value-shapes) |

### Environment

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| env | object | `{}` | Additional environment variables as a map of variable name to a value, or to a Kubernetes `valueFrom` object, e.g. `MY_SECRET: {secretKeyRef: {name: my-secret, key: my-key}}`. An entry named like one of the chart's own variables (e.g. `GIT_CONFIG_GLOBAL`) replaces it |
| envFrom | list | `[]` | Additional environment variables from ConfigMaps or Secrets, using the Kubernetes `envFrom` list syntax, e.g. model provider API keys such as `ANTHROPIC_API_KEY` |

### Storage

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| persistence.data.enabled | bool | `true` | Create a PersistentVolumeClaim for this volume. If `false` and `existingClaim` is not set, an `emptyDir` is used and everything is lost when the pod is replaced. Persists application state: `~/.config/openchamber` (settings, logins, paired devices, GitHub/Linear tokens), `~/.config/opencode` (OpenCode config), `~/.local/share/opencode` (provider credentials, session history), `~/.local/state/opencode`, `~/.ssh` and, with `persistence.cache`, `~/.cache/opencode` |
| persistence.data.existingClaim | string | `""` | Name of an existing PersistentVolumeClaim to use instead of creating one. Rendered with `tpl` |
| persistence.data.annotations | object | `{}` | Annotations to add to the PersistentVolumeClaim, e.g. `helm.sh/resource-policy: keep` to keep it when the release is uninstalled |
| persistence.data.labels | object | `{}` | Labels to add to the PersistentVolumeClaim |
| persistence.data.storageClass | string | `""` | Storage class of the PersistentVolumeClaim. Empty omits the field, `-` sets `storageClassName: ""` |
| persistence.data.accessModes | list | `["ReadWriteOnce"]` | Access modes of the PersistentVolumeClaim |
| persistence.data.size | string | `"5Gi"` | Size of the PersistentVolumeClaim |
| persistence.data.sizeLimit | string | `"1Gi"` | Size limit of the `emptyDir` used if `enabled` is `false` and `existingClaim` is not set |
| persistence.workspaces.enabled | bool | `true` | Create a PersistentVolumeClaim for this volume. If `false` and `existingClaim` is not set, an `emptyDir` is used. Persists `~/workspaces`, where repositories, worktrees and build output live |
| persistence.workspaces.existingClaim | string | `""` | Name of an existing PersistentVolumeClaim to use instead of creating one. Rendered with `tpl` |
| persistence.workspaces.annotations | object | `{}` | Annotations to add to the PersistentVolumeClaim, e.g. `helm.sh/resource-policy: keep` to keep it when the release is uninstalled |
| persistence.workspaces.labels | object | `{}` | Labels to add to the PersistentVolumeClaim |
| persistence.workspaces.storageClass | string | `""` | Storage class of the PersistentVolumeClaim. Empty omits the field, `-` sets `storageClassName: ""` |
| persistence.workspaces.accessModes | list | `["ReadWriteOnce"]` | Access modes of the PersistentVolumeClaim |
| persistence.workspaces.size | string | `"20Gi"` | Size of the PersistentVolumeClaim |
| persistence.workspaces.sizeLimit | string | `"5Gi"` | Size limit of the `emptyDir` used if `enabled` is `false` and `existingClaim` is not set. It holds repositories, so it is larger than the one of `data` |
| persistence.cache.enabled | bool | `true` | Store `~/.cache/opencode` (downloaded provider SDKs and plugins) in the `data` volume (subPath `opencode-cache`), so it survives restarts. No PersistentVolumeClaim is created for it. If `false`, an `emptyDir` is used and the cache is downloaded again after a restart |
| persistence.cache.sizeLimit | string | `"1Gi"` | Size limit of the `emptyDir` used if `enabled` is `false` |
| tmpSizeLimit | string | `"1Gi"` | Size limit of the `emptyDir` mounted at `/tmp`, where tools and builds write temporary files. Empty for no limit. A pod that exceeds the limit is evicted |
| cacheSizeLimit | string | `"2Gi"` | Size limit of the `emptyDir` mounted at `~/.cache`, where tools such as Bun, Go and Playwright keep their caches. Not the cache of OpenCode, which is `persistence.cache` at `~/.cache/opencode`. Empty for no limit. A pod that exceeds the limit is evicted |
| npmCacheSizeLimit | string | `"2Gi"` | Size limit of the `emptyDir` mounted at `~/.npm`, the npm cache. Empty for no limit. A pod that exceeds the limit is evicted |
| npmGlobalSizeLimit | string | `"1Gi"` | Size limit of the `emptyDir` mounted at `~/.npm-global`, the prefix of `npm install -g`. Empty for no limit. A pod that exceeds the limit is evicted |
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
| initContainers | list | `[]` | Additional init containers, using the Kubernetes `initContainers` syntax. The list is rendered with `tpl` and runs after the chart's own `ssh-key` init container |
| extraManifests | list | `[]` | Extra Kubernetes manifests to deploy alongside the chart. Each entry is a string or a map and is rendered with `tpl` |

### Authentication

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| auth.enabled | bool | `true` | Protect the browser UI with a password (`OPENCHAMBER_UI_PASSWORD`). OpenChamber gives shell access to the pod, so turn it off only behind an authenticating proxy or on a fully trusted network. When `false`, the chart sets `OPENCHAMBER_ALLOW_UNAUTHENTICATED_LAN=true`, which OpenChamber requires to listen on all interfaces without authentication |
| auth.uiPassword | object | generated | Password of the UI, exposed to OpenChamber as `OPENCHAMBER_UI_PASSWORD`. Used only with `auth.enabled`. A generated password is created once and kept; delete its Secret to rotate it. See [Value shapes](#value-shapes) |
| auth.jwt.enabled | bool | `false` | Pin the secret that signs the UI login tokens (`OPENCODE_JWT_SECRET`). When `false`, OpenChamber generates one in `~/.config/openchamber/jwt-secret`, which survives restarts with `persistence.data` enabled. Pinning it disables "sign out everywhere" in the UI |
| auth.jwt.secret | object | generated | Signing secret of the UI login tokens. Used only with `auth.jwt.enabled`. A generated secret is created once and kept; delete its Secret to rotate it. See [Value shapes](#value-shapes) |
| auth.sessionTtlHours | string | `""` | Browser sign-in lifetime in hours when "trust this device" is off (`OPENCHAMBER_UI_SESSION_TTL_HOURS`). Empty uses the app default (12) |
| auth.trustedSessionTtlDays | string | `""` | Sign-in lifetime in days on trusted devices (`OPENCHAMBER_UI_TRUSTED_SESSION_TTL_DAYS`). Empty uses the app default (7) |

### Application

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| openchamber.lanUrl | string | `""` | External origin other devices use to reach OpenChamber (`OPENCHAMBER_LAN_URL`), used in pairing links and QR codes, for example `https://openchamber.example.com`. When empty, it is derived from the first Ingress host if the Ingress is enabled and the host is not a wildcard |
| openchamber.apiOnly | bool | `false` | Serve only the API, without the browser UI (`OPENCHAMBER_API_ONLY`) |
| openchamber.frameAncestors | string | `""` | Origins allowed to embed OpenChamber in a frame, separated by spaces (`OPENCHAMBER_FRAME_ANCESTORS`) |
| openchamber.compressApi | string | `""` | API response compression (`OPENCHAMBER_COMPRESS_API`): `"true"`, `"false"` or empty for the app default. Disable it if your proxy or CDN already compresses responses |
| openchamber.verboseRequestLogs | bool | `false` | Log every HTTP request (`OPENCHAMBER_VERBOSE_REQUEST_LOGS`) |
| openchamber.terminalShell | string | `""` | Shell for terminal sessions (`OPENCHAMBER_TERMINAL_SHELL`), e.g. `/bin/bash` |
| openchamber.proxy.httpProxy | string | `""` | Proxy for plain HTTP requests (`HTTP_PROXY`) |
| openchamber.proxy.httpsProxy | string | `""` | Proxy for HTTPS requests (`HTTPS_PROXY`) |
| openchamber.proxy.noProxy | string | `""` | Hosts that bypass the proxy (`NO_PROXY`), e.g. `localhost,127.0.0.1,.svc,.cluster.local` |
| openchamber.extraArgs | list | `[]` | Additional arguments appended to the server command (`bun packages/web/build/bin/cli.js serve --foreground --port 3000`) |
| opencode.config | object | `{}` | OpenCode configuration rendered as `opencode.json` into a ConfigMap and loaded via `OPENCODE_CONFIG`. OpenCode merges it with the global config in `~/.config/opencode`, so settings changed in the UI keep working. See the chart README for an example |
| opencode.external.enabled | bool | `false` | Connect to an existing OpenCode server instead of starting one inside the container (`OPENCODE_HOST` and `OPENCODE_SKIP_START=true`) |
| opencode.external.host | string | `""` | OpenCode server origin with an explicit port and no path, e.g. `http://opencode:4096` |
| ssh.privateKey | object | not set | Existing Secret holding an SSH private key (ed25519 recommended) for git over SSH, as `secretKeyRef: {name, key}`. An init container copies it to `~/.ssh/id_ed25519` with mode 0600. There is no `value`: a private key in values would end up in the Helm release and in git. When not set, the image generates a key on first start, which survives restarts with `persistence.data` enabled. `name` and `key` are rendered with `tpl` |

### Tunnel

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| tunnel.enabled | bool | `false` | Start a tunnel together with OpenChamber |
| tunnel.provider | string | `"cloudflare"` | Tunnel provider (`OPENCHAMBER_TUNNEL_PROVIDER`), e.g. `cloudflare` |
| tunnel.mode | string | `"quick"` | Tunnel mode (`OPENCHAMBER_TUNNEL_MODE`): `quick`, `managed-remote` or `managed-local` |
| tunnel.hostname | string | `""` | Public hostname (`OPENCHAMBER_TUNNEL_HOSTNAME`), required for `managed-remote` |
| tunnel.token | object | not set | Tunnel token (`OPENCHAMBER_TUNNEL_TOKEN`), required for `managed-remote`. See [Value shapes](#value-shapes) |
| tunnel.configPath | string | `""` | Path to a cloudflared config file for `managed-local` (`OPENCHAMBER_TUNNEL_CONFIG`). Mount the file with `volumes` and `volumeMounts` |
| tunnel.ngrokAuthToken | object | not set | ngrok auth token (`NGROK_AUTHTOKEN`). See [Value shapes](#value-shapes) |

### Enterprise

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| enterprise.enabled | bool | `false` | Enable enterprise mode (`OPENCHAMBER_ENTERPRISE_MODE=1`). Restricts model providers to the OpenCode config and turns off public tunnels, cloud speech and data-sending extensions unless allowed below |
| enterprise.allowNetworkAccess | bool | `true` | Allow connections from other machines (`OPENCHAMBER_ALLOW_NETWORK_ACCESS=1`). Must stay `true` in Kubernetes, otherwise OpenChamber refuses to listen beyond the container |
| enterprise.relayUrl | string | `""` | Self-hosted relay URL (`OPENCHAMBER_RELAY_URL`), e.g. `wss://relay.example.com/ws` |
| enterprise.allowedExtensions | list | `[]` | Repository URLs extensions may be installed from (`OPENCHAMBER_ALLOWED_EXTENSIONS`), e.g. `["https://github.com/acme/"]` |
| enterprise.allowLocalExtensions | bool | `false` | Allow installing extensions from a local folder (`OPENCHAMBER_ALLOW_LOCAL_EXTENSIONS=1`) |
| enterprise.jev.url | string | `""` | Classification (Jev) endpoint (`OPENCHAMBER_JEV_URL`) |
| enterprise.jev.model | string | `""` | Classification model (`OPENCHAMBER_JEV_MODEL`) |
| enterprise.jev.apiKey | object | not set | API key for the classification endpoint (`OPENCHAMBER_JEV_API_KEY`). See [Value shapes](#value-shapes) |

### Policy

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| policy.enabled | bool | `false` | Mount a `policy.json` at `/etc/openchamber/policy.json`. The policy file works with or without enterprise mode (e.g. `opencodeBinary`, `hideBuiltinSkillCatalogs`). See the [security documentation](https://github.com/openchamber/openchamber/blob/main/packages/docs/content/docs/security.mdx) |
| policy.content | object | `{}` | Policy content rendered as JSON into a chart-managed Secret, e.g. `{enterpriseMode: true, organization: Acme}`. Ignored when `existingSecret.name` is set |
| policy.existingSecret.name | string | `""` | Name of an existing Secret holding the policy file. Rendered with `tpl` |
| policy.existingSecret.key | string | `"policy.json"` | Key of the policy file in the existing Secret |

## Upgrading to v2.0.0

Before upgrading, keep both volumes. `persistence.data.keep` and `persistence.workspaces.keep` were `true` by default and set `helm.sh/resource-policy: keep` on the PersistentVolumeClaims. The keys are removed, so the next upgrade drops the annotation and `helm uninstall` would delete your settings, credentials and repositories. To keep the old behaviour, set it in your values before you upgrade:

```yaml
persistence:
  data:
    annotations:
      helm.sh/resource-policy: keep
  workspaces:
    annotations:
      helm.sh/resource-policy: keep
```

| Old key | New key |
|---------|---------|
| `persistence.data.keep: true` | `persistence.data.annotations: {helm.sh/resource-policy: keep}` |
| `persistence.workspaces.keep: true` | `persistence.workspaces.annotations: {helm.sh/resource-policy: keep}` |
| `auth.uiPassword.enabled` | `auth.enabled` |
| `auth.jwtSecret.value` / `auth.jwtSecret.secretKeyRef` | `auth.jwt.secret.value` / `auth.jwt.secret.secretKeyRef`, and `auth.jwt.enabled: true` |
| `ohMyOpencode.enabled` | removed: it has had no effect since OpenChamber v2.8.1 |

The values are now validated by `values.schema.json`: rendering fails for removed keys such as the ones above, for unknown keys and for wrong types. Quote numbers in string fields, e.g. `auth.sessionTtlHours: "24"`. The PVC names (`<fullname>-data`, `<fullname>-workspaces`), access modes and sizes, the Secret `<fullname>` with its keys, the Service, the ConfigMap and the pod volumes are unchanged.

Behaviour changes:

- The chart uses the official image `ghcr.io/openchamber/openchamber` instead of the community build `ghcr.io/coyotle/openchamber`. It is built from the same `Dockerfile`, and its tags have no `v` prefix. If you pinned `image.tag: v2.9.0`, change it to `2.9.0`. If you keep `image.repository: ghcr.io/coyotle/openchamber`, you must pin its tag with the `v` yourself, because the default tag has none.
- `auth.uiPassword` has `generate: true`: if neither `value` nor `secretKeyRef` is set, the External Secrets Operator generates the password (see [Prerequisites](#prerequisites)). Existing releases always set one, so nothing changes for them.
- `auth.uiPassword.value` or `secretKeyRef` set together with `auth.enabled: false` fails rendering. The same holds for `auth.jwt.secret` without `auth.jwt.enabled`.
- The root filesystem is read-only (`securityContext.readOnlyRootFilesystem: true`). Paths other than the ones in [Read-only root filesystem](#read-only-root-filesystem) are no longer writable. The global Git config is read from `~/.config/openchamber/gitconfig` on the `data` volume (`GIT_CONFIG_GLOBAL`); a Git config you created by hand in `~/.gitconfig` was lost with the pod before.
- `persistence.cache.enabled` is `true`: `~/.cache/opencode` now lives in the `data` volume by default and survives restarts. It was in the container before and was downloaded again after each restart. With `false`, an `emptyDir` limited by `persistence.cache.sizeLimit` (`1Gi`) is used.
- `/tmp`, `~/.cache`, `~/.npm` and `~/.npm-global` are `emptyDir`s with a size limit (`tmpSizeLimit`, `cacheSizeLimit`, `npmCacheSizeLimit` and `npmGlobalSizeLimit`; an empty value removes the limit). The pod is evicted above the limit; there was none before.
- `{}` no longer disables a probe: Helm merges it into the default. Use `null`.
- `replicaCount` above `1` fails rendering. OpenChamber keeps SQLite databases and settings on local disk.
- `resources` now requests `1Gi` of memory (was `512Mi`) with limits of `2` CPUs (none before) and `4Gi` memory (was `2Gi`). The `ssh-key` init container has a CPU limit of `1` and a memory limit of `32Mi` (was `64Mi`).
- `initContainers` and `httpRoute.hostnames` are rendered with `tpl`.
- The pod sets `terminationGracePeriodSeconds` from the new key (default `30`).
- New keys: `replicaCount`, `tmpSizeLimit`, `cacheSizeLimit`, `npmCacheSizeLimit`, `npmGlobalSizeLimit`, `service.annotations`, `persistence.<name>.labels`, `persistence.<name>.sizeLimit`, `persistence.cache.sizeLimit`, `topologySpreadConstraints`, `priorityClassName` and `terminationGracePeriodSeconds`.

## Upgrading to v1.0.0

| Old key | New key |
|---------|---------|
| `extraVolumes` | `volumes` |
| `extraVolumeMounts` | `volumeMounts` |
| `extraInitContainers` | `initContainers` |
| `env` (list of `name` / `value` / `valueFrom`) | `env` (map of variable name to a value or a `valueFrom` object) |

Rendering fails if an old key is set or if `env` is a list. For example, `env: [{name: OPENCODE_DISABLE_AUTOUPDATE, value: "true"}]` becomes `env: {OPENCODE_DISABLE_AUTOUPDATE: "true"}`. Behaviour changes:

- The data and workspaces PVCs (`<fullname>-data` 5Gi and `<fullname>-workspaces` 20Gi) are now created by default (`persistence.data.enabled` and `persistence.workspaces.enabled` are `true`). Set them to `false` to keep the old `emptyDir` behaviour. Names, access modes and sizes are unchanged, so an existing PVC is adopted.
- `persistence.<name>.existingClaim` is used even if `enabled` is `false`.
- An `env` entry with the name of a variable the chart sets replaces it instead of adding a second entry. Numbers and booleans are rendered as quoted strings and values are rendered with `tpl`.
- `ssh.privateKey.secretKeyRef.name` without `key` fails rendering, and so does `secretKeyRef.name` without `key` for the other secrets, instead of falling back to `value`.

----------------------------------------------
Autogenerated from chart metadata using [helm-docs v1.15.1](https://github.com/norwoodj/helm-docs/releases/v1.15.1)
