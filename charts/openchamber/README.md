# openchamber

![Version: 1.0.1](https://img.shields.io/badge/Version-1.0.1-informational?style=flat-square) ![Type: application](https://img.shields.io/badge/Type-application-informational?style=flat-square) ![AppVersion: v2.9.0](https://img.shields.io/badge/AppVersion-v2.9.0-informational?style=flat-square)

A Helm chart for OpenChamber, a web workspace for running and reviewing AI coding work with OpenCode

**Homepage:** <https://openchamber.dev>

## Maintainers

| Name | Email | URL |
| ---- | ------ | --- |
| walnuss0815 | <walnuss0815@gmail.com> | <https://github.com/walnuss0815> |

## Source Code

* <https://github.com/openchamber/openchamber>
* <https://github.com/coyotle/openchamber>

> **Security:** OpenChamber runs AI agents that execute commands, and its UI
> includes a terminal. Anyone who can sign in has a shell in the pod and can
> read every credential stored in it. Keep the UI password enabled and expose
> the service only over HTTPS.

### Required

- A UI password via `auth.uiPassword.value` or `auth.uiPassword.secretKeyRef`.
  Rendering fails without one unless `auth.uiPassword.enabled` is explicitly
  set to `false`.

### Optional

- An Ingress controller or [Gateway API](https://gateway-api.sigs.k8s.io/) implementation
- A default StorageClass for the persistent volumes (`persistence.data` and `persistence.workspaces`)

## Container image

OpenChamber does not publish an official container image. The chart defaults
to [`ghcr.io/coyotle/openchamber`](https://github.com/coyotle/openchamber), a
community image built daily from the unmodified upstream `Dockerfile` for every
upstream release (`linux/amd64`, `linux/arm64`). Override `image.repository`
to use your own build of the upstream `Dockerfile`.

The chart starts the server from `packages/web/build/bin/cli.js`, which exists
from OpenChamber v2.7.3. A pinned `image.tag` must be v2.7.3 or newer.

## Quick start

```yaml
auth:
  uiPassword:
    secretKeyRef:
      name: openchamber-auth
      key: ui-password
  jwtSecret:
    secretKeyRef:
      name: openchamber-auth
      key: jwt-secret

# Model provider API keys, e.g. ANTHROPIC_API_KEY
envFrom:
  - secretRef:
      name: openchamber-provider-keys
```

## Persistence

Two volumes are used and both are enabled by default. When a volume is
disabled (`persistence.<name>.enabled: false`) and has no `existingClaim`, an
`emptyDir` takes its place and its content is lost whenever the pod is replaced.

| Volume | Path in the container | Content |
|--------|-----------------------|---------|
| `data` | `~/.config/openchamber` | Settings, project settings, passkeys, paired devices, GitHub/Linear tokens, environment variables set in the UI, session goals, themes, extensions, speech models, chats without a project |
| `data` | `~/.config/opencode` | OpenCode config, agents, commands, skills and plugins created in the UI |
| `data` | `~/.local/share/opencode` | Provider credentials (`auth.json`), session and message history, logs, undo snapshots |
| `data` | `~/.local/state/opencode` | Recently used models, prompt history |
| `data` | `~/.ssh` | SSH key generated on first start (or provided via `ssh.privateKey`) |
| `data` | `~/.cache/opencode` | Only with `persistence.cache.enabled`: downloaded provider SDKs and plugins |
| `workspaces` | `~/workspaces` | Cloned repositories, worktrees, dependencies and build output |

The `data` volume contains credentials; treat its backups accordingly.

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

## Running without a UI password

Only do this behind an authenticating proxy (e.g. oauth2-proxy) or on a fully
trusted network:

```yaml
auth:
  uiPassword:
    enabled: false
```

The chart then sets `OPENCHAMBER_ALLOW_UNAUTHENTICATED_LAN=true`, without which
OpenChamber refuses to listen on all interfaces without authentication.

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
| image.repository | string | `"ghcr.io/coyotle/openchamber"` | Container image repository. OpenChamber does not publish an official image; the default is a community build of the unmodified upstream Dockerfile |
| image.pullPolicy | string | `"IfNotPresent"` | Image pull policy |
| image.tag | string | `""` | Image tag. Defaults to the chart's `appVersion` if not set |
| imagePullSecrets | list | `[]` | Secrets for pulling images from a private registry |
| nameOverride | string | `""` | Override the chart name |
| fullnameOverride | string | `""` | Override the full resource name |
| serviceAccount.create | bool | `true` | Specifies whether a service account should be created |
| serviceAccount.automount | bool | `false` | Automatically mount the service account's API credentials. OpenChamber does not need access to the Kubernetes API |
| serviceAccount.annotations | object | `{}` | Annotations to add to the service account |
| serviceAccount.name | string | `""` | Name of the service account to use. If not set and `create` is `true`, a name is generated using the fullname template |
| podAnnotations | object | `{}` | Annotations to add to the pod |
| podLabels | object | `{}` | Labels to add to the pod |
| initContainers | list | `[]` | Additional init containers, using the Kubernetes `initContainers` syntax. They run after the chart's own `ssh-key` init container |

### Application

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| auth.uiPassword.enabled | bool | `true` | Protect the browser UI with a password (`OPENCHAMBER_UI_PASSWORD`). When `true`, either `value` or `secretKeyRef` must be set, otherwise rendering fails. Running without a password must be chosen explicitly by setting this to `false`; the chart then sets `OPENCHAMBER_ALLOW_UNAUTHENTICATED_LAN=true`, which OpenChamber requires to listen on all interfaces without authentication |
| auth.uiPassword.value | string | `""` | Plain-text value, stored in a chart-managed Secret and referenced through `secretKeyRef`, never written into the pod spec. Ignored if `secretKeyRef.name` is set. Prefer `secretKeyRef` |
| auth.uiPassword.secretKeyRef.name | string | `""` | Name of an existing Secret |
| auth.uiPassword.secretKeyRef.key | string | `""` | Key within the Secret. Required if `name` is set |
| auth.jwtSecret.value | string | `""` | Plain-text value, stored in a chart-managed Secret and referenced through `secretKeyRef`, never written into the pod spec. Ignored if `secretKeyRef.name` is set. Prefer `secretKeyRef`. Signs UI login tokens (`OPENCODE_JWT_SECRET`). When not set, OpenChamber generates one in `~/.config/openchamber/jwt-secret`, which only survives restarts with `persistence.data` enabled |
| auth.jwtSecret.secretKeyRef.name | string | `""` | Name of an existing Secret |
| auth.jwtSecret.secretKeyRef.key | string | `""` | Key within the Secret. Required if `name` is set |
| auth.sessionTtlHours | string | `""` | Browser sign-in lifetime in hours when "trust this device" is off (`OPENCHAMBER_UI_SESSION_TTL_HOURS`). Empty uses the app default (12) |
| auth.trustedSessionTtlDays | string | `""` | Sign-in lifetime in days on trusted devices (`OPENCHAMBER_UI_TRUSTED_SESSION_TTL_DAYS`). Empty uses the app default (7) |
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
| ohMyOpencode.enabled | bool | `false` | Install and set up oh-my-opencode on first start (`OH_MY_OPENCODE=true`). No effect from OpenChamber v2.8.1, which no longer installs oh-my-opencode |
| tunnel.enabled | bool | `false` | Start a tunnel together with OpenChamber |
| tunnel.provider | string | `"cloudflare"` | Tunnel provider (`OPENCHAMBER_TUNNEL_PROVIDER`), e.g. `cloudflare` |
| tunnel.mode | string | `"quick"` | Tunnel mode (`OPENCHAMBER_TUNNEL_MODE`): `quick`, `managed-remote` or `managed-local` |
| tunnel.hostname | string | `""` | Public hostname (`OPENCHAMBER_TUNNEL_HOSTNAME`), required for `managed-remote` |
| tunnel.token.value | string | `""` | Plain-text value, stored in a chart-managed Secret and referenced through `secretKeyRef`, never written into the pod spec. Ignored if `secretKeyRef.name` is set. Prefer `secretKeyRef`. Tunnel token (`OPENCHAMBER_TUNNEL_TOKEN`), required for `managed-remote` |
| tunnel.token.secretKeyRef.name | string | `""` | Name of an existing Secret |
| tunnel.token.secretKeyRef.key | string | `""` | Key within the Secret. Required if `name` is set |
| tunnel.configPath | string | `""` | Path to a cloudflared config file for `managed-local` (`OPENCHAMBER_TUNNEL_CONFIG`). Mount the file with `volumes` and `volumeMounts` |
| tunnel.ngrokAuthToken.value | string | `""` | Plain-text value, stored in a chart-managed Secret and referenced through `secretKeyRef`, never written into the pod spec. Ignored if `secretKeyRef.name` is set. Prefer `secretKeyRef`. ngrok auth token (`NGROK_AUTHTOKEN`) |
| tunnel.ngrokAuthToken.secretKeyRef.name | string | `""` | Name of an existing Secret |
| tunnel.ngrokAuthToken.secretKeyRef.key | string | `""` | Key within the Secret. Required if `name` is set |
| enterprise.enabled | bool | `false` | Enable enterprise mode (`OPENCHAMBER_ENTERPRISE_MODE=1`). Restricts model providers to the OpenCode config and turns off public tunnels, cloud speech and data-sending extensions unless allowed below |
| enterprise.allowNetworkAccess | bool | `true` | Allow connections from other machines (`OPENCHAMBER_ALLOW_NETWORK_ACCESS=1`). Must stay `true` in Kubernetes, otherwise OpenChamber refuses to listen beyond the container |
| enterprise.relayUrl | string | `""` | Self-hosted relay URL (`OPENCHAMBER_RELAY_URL`), e.g. `wss://relay.example.com/ws` |
| enterprise.allowedExtensions | list | `[]` | Repository URLs extensions may be installed from (`OPENCHAMBER_ALLOWED_EXTENSIONS`), e.g. `["https://github.com/acme/"]` |
| enterprise.allowLocalExtensions | bool | `false` | Allow installing extensions from a local folder (`OPENCHAMBER_ALLOW_LOCAL_EXTENSIONS=1`) |
| enterprise.jev.url | string | `""` | Classification (Jev) endpoint (`OPENCHAMBER_JEV_URL`) |
| enterprise.jev.model | string | `""` | Classification model (`OPENCHAMBER_JEV_MODEL`) |
| enterprise.jev.apiKey.value | string | `""` | Plain-text value, stored in a chart-managed Secret and referenced through `secretKeyRef`, never written into the pod spec. Ignored if `secretKeyRef.name` is set. Prefer `secretKeyRef`. API key for the classification endpoint (`OPENCHAMBER_JEV_API_KEY`) |
| enterprise.jev.apiKey.secretKeyRef.name | string | `""` | Name of an existing Secret |
| enterprise.jev.apiKey.secretKeyRef.key | string | `""` | Key within the Secret. Required if `name` is set |
| policy.enabled | bool | `false` | Mount a `policy.json` at `/etc/openchamber/policy.json`. The policy file works with or without enterprise mode (e.g. `opencodeBinary`, `hideBuiltinSkillCatalogs`). See the [security documentation](https://github.com/openchamber/openchamber/blob/main/packages/docs/content/docs/security.mdx) |
| policy.content | object | `{}` | Policy content rendered as JSON into a chart-managed Secret, e.g. `{enterpriseMode: true, organization: Acme}`. Ignored when `existingSecret.name` is set |
| policy.existingSecret.name | string | `""` | Name of an existing Secret holding the policy file |
| policy.existingSecret.key | string | `"policy.json"` | Key of the policy file in the existing Secret |
| ssh.privateKey.secretKeyRef.name | string | `""` | Name of an existing Secret holding an SSH private key (ed25519 recommended) to use for git over SSH. An init container copies it to `~/.ssh/id_ed25519` with mode 0600. When not set, the image generates a key on first start, which only survives restarts with `persistence.data` enabled. Rendered with `tpl` |
| ssh.privateKey.secretKeyRef.key | string | `""` | Key within the Secret. Required if `name` is set. Rendered with `tpl` |

### Security

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| podSecurityContext | object | `{"fsGroup":1000,"fsGroupChangePolicy":"OnRootMismatch","runAsGroup":1000,"runAsNonRoot":true,"runAsUser":1000,"seccompProfile":{"type":"RuntimeDefault"}}` | Pod-level security context. The image runs as user `openchamber` (UID/GID 1000) |
| securityContext | object | `{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]},"readOnlyRootFilesystem":false,"runAsGroup":1000,"runAsNonRoot":true,"runAsUser":1000}` | Container-level security context. The root filesystem stays writable because git, npm, bun and the agent's tools write to several locations in the home directory and `/tmp` |

### Networking

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| service.type | string | `"ClusterIP"` | Kubernetes Service type |
| service.port | int | `80` | Service port. Traffic is forwarded to the container port 3000 |
| ingress.enabled | bool | `false` | Specifies whether an Ingress should be created. OpenChamber gives shell access to the pod, so only expose it with `auth.uiPassword` enabled |
| ingress.className | string | `""` | Ingress class name |
| ingress.annotations | object | `{}` | Annotations to add to the Ingress. OpenChamber needs WebSockets, unbuffered SSE, long read timeouts and large request bodies; see the chart README for an ingress-nginx example |
| ingress.hosts | list | `[{"host":"chart-example.local","paths":[{"path":"/","pathType":"Prefix"}]}]` | Ingress hosts and their paths |
| ingress.tls | list | `[]` | Ingress TLS configuration |
| httpRoute.enabled | bool | `false` | Specifies whether a Gateway API HTTPRoute should be created. Requires the [Gateway API](https://gateway-api.sigs.k8s.io/guides/) CRDs and a suitable controller in the cluster |
| httpRoute.annotations | object | `{}` | Annotations to add to the HTTPRoute |
| httpRoute.parentRefs | list | `[{"name":"gateway","sectionName":"http"}]` | Gateways the HTTPRoute attaches to |
| httpRoute.hostnames | list | `["chart-example.local"]` | Hostnames the HTTPRoute matches |
| httpRoute.rules | list | `[{"matches":[{"path":{"type":"PathPrefix","value":"/"}}]}]` | HTTPRoute rules, e.g. path matches and filters. Long-lived WebSocket and SSE connections need generous timeouts; with Gateway API v1.2+ add `timeouts: {request: "0s"}` to a rule |

### Resources

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| resources | object | `{"limits":{"memory":"2Gi"},"requests":{"cpu":"100m","memory":"512Mi"}}` | CPU and memory requests and the memory limit of the container. Agents, language servers and builds run inside this container, so raise the memory limit for larger projects |
| startupProbe | object | `{"failureThreshold":60,"httpGet":{"path":"/health","port":"http"},"periodSeconds":5,"timeoutSeconds":5}` | Startup probe configuration. Empty (`{}`) disables the probe. `/health` answers without authentication. The first start can be slow on small nodes, so up to 5 minutes are allowed |
| livenessProbe | object | `{"failureThreshold":3,"httpGet":{"path":"/health","port":"http"},"periodSeconds":30,"timeoutSeconds":5}` | Liveness probe configuration. Empty (`{}`) disables the probe |
| readinessProbe | object | `{"failureThreshold":3,"httpGet":{"path":"/health","port":"http"},"periodSeconds":10,"timeoutSeconds":5}` | Readiness probe configuration. Empty (`{}`) disables the probe |

### Environment

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| env | object | `{}` | Additional environment variables as a map of variable name to a value, or to a Kubernetes `valueFrom` object, e.g. `MY_SECRET: {secretKeyRef: {name: my-secret, key: my-key}}`. An entry with the name of a variable the chart sets replaces it |
| envFrom | list | `[]` | Additional environment variables from ConfigMaps or Secrets, using the Kubernetes `envFrom` list syntax, e.g. model provider API keys such as `ANTHROPIC_API_KEY` |

### Storage

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| persistence.data.enabled | bool | `true` | Create a PersistentVolumeClaim for this volume. If `false` and `existingClaim` is not set, an `emptyDir` is used and everything is lost when the pod is replaced. Persists application state: `~/.config/openchamber` (settings, logins, paired devices, GitHub/Linear tokens), `~/.config/opencode` (OpenCode config), `~/.local/share/opencode` (provider credentials, session history), `~/.local/state/opencode` and `~/.ssh` |
| persistence.data.existingClaim | string | `""` | Name of an existing PersistentVolumeClaim to use instead of creating one. Rendered with `tpl` |
| persistence.data.keep | bool | `true` | Keep the created PersistentVolumeClaim when the release is uninstalled (`helm.sh/resource-policy: keep`). It holds the settings, logins and credentials. Delete it manually with `kubectl delete pvc <fullname>-data` |
| persistence.data.annotations | object | `{}` | Annotations to add to the PersistentVolumeClaim |
| persistence.data.storageClass | string | `""` | Storage class of the PersistentVolumeClaim. Empty omits the field, `-` sets `storageClassName: ""` |
| persistence.data.accessModes | list | `["ReadWriteOnce"]` | Access modes of the PersistentVolumeClaim |
| persistence.data.size | string | `"5Gi"` | Size of the PersistentVolumeClaim |
| persistence.workspaces.enabled | bool | `true` | Create a PersistentVolumeClaim for this volume. If `false` and `existingClaim` is not set, an `emptyDir` is used. Persists `~/workspaces`, where repositories, worktrees and build output live |
| persistence.workspaces.existingClaim | string | `""` | Name of an existing PersistentVolumeClaim to use instead of creating one. Rendered with `tpl` |
| persistence.workspaces.keep | bool | `true` | Keep the created PersistentVolumeClaim when the release is uninstalled (`helm.sh/resource-policy: keep`). It holds the repositories, worktrees and build output. Delete it manually with `kubectl delete pvc <fullname>-workspaces` |
| persistence.workspaces.annotations | object | `{}` | Annotations to add to the PersistentVolumeClaim |
| persistence.workspaces.storageClass | string | `""` | Storage class of the PersistentVolumeClaim. Empty omits the field, `-` sets `storageClassName: ""` |
| persistence.workspaces.accessModes | list | `["ReadWriteOnce"]` | Access modes of the PersistentVolumeClaim |
| persistence.workspaces.size | string | `"20Gi"` | Size of the PersistentVolumeClaim |
| persistence.cache.enabled | bool | `false` | Store `~/.cache/opencode` (downloaded provider SDKs and plugins) on the data volume to speed up restarts. When disabled, the cache lives in the container and is downloaded again after a restart |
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
