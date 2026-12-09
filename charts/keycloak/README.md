# keycloak

![Version: 2.0.3](https://img.shields.io/badge/Version-2.0.3-informational?style=flat-square) ![Type: application](https://img.shields.io/badge/Type-application-informational?style=flat-square) ![AppVersion: 26.8.2](https://img.shields.io/badge/AppVersion-26.8.2-informational?style=flat-square)

Keycloak, the open source identity and access management solution, with a bundled CloudNativePG database

**Homepage:** <https://www.keycloak.org>

## Maintainers

| Name | Email | URL |
| ---- | ------ | --- |
| walnuss0815 | <walnuss0815@gmail.com> | <https://github.com/walnuss0815> |

## Source Code

* <https://github.com/keycloak/keycloak>

## Prerequisites

### Required with the default values

| Operator | Needed for | Avoid it with |
|----------|------------|---------------|
| [CloudNativePG](https://cloudnative-pg.io/) | the bundled PostgreSQL `Cluster` | `postgres.enabled: false` (external PostgreSQL 14 to 18) |
| [External Secrets Operator](https://external-secrets.io/) 2.8 or newer | the generated `bootstrapAdmin.user.password` | `bootstrapAdmin.user.password.value` or `bootstrapAdmin.user.password.secretKeyRef` (or `generate: false` together with one of them), or `bootstrapAdmin.user.enabled: false`. The client is disabled by default |

### Optional

| Operator or CRDs | Needed for |
|------------------|------------|
| [Prometheus Operator](https://prometheus-operator.dev/) CRDs | `serviceMonitor.enabled`, `postgres.podMonitor.enabled` |
| [Barman Cloud Plugin](https://cloudnative-pg.io/plugin-barman-cloud/) | `postgres.backup` with `method: plugin` and recovery from an object store |
| [VolumeSnapshot](https://kubernetes-csi.github.io/docs/snapshot-controller.html) CRDs | `postgres.backup` with `method: volumeSnapshot` and `postgres.recovery.volumeSnapshots` |
| [Gateway API](https://gateway-api.sigs.k8s.io/) CRDs | `httpRoute.enabled` |

Other requirements:

- Keycloak 26.6 or newer. The chart passes secrets as `KCRAW_` environment
  variables, which older versions do not know.
- `keycloak.hostname`: the public URL of Keycloak, e.g. `https://sso.example.com`.
- Optionally an Ingress controller and cert-manager for the certificate of
  `tls.secretName`.

## Value shapes

### Secret settings

A secret setting has the keys `generate` (only where the values table shows a generated default), `value` and `secretKeyRef` (`name` and `key`). The first one that is set wins:

1. `secretKeyRef.name`: the chart reads the key `secretKeyRef.key` of your Secret. `key` is required, `name` and `key` are rendered with `tpl`.
2. `value`: plain text, stored in a Secret the chart manages and referenced through `secretKeyRef`. It is never written into the pod spec.
3. `generate: true`: the External Secrets Operator generates a random alphanumeric value of 32 characters once and stores it in the Secret `<fullname>-<purpose>-generated` (for example `<fullname>-password-generated`). Read it with `kubectl get secret <fullname>-<purpose>-generated -o jsonpath='{.data.<key>}' | base64 -d`. Deleting the Secret generates a new value (rotation); the Secret survives `helm uninstall`.

If none is set, rendering fails and names the key and the three options. Prefer `secretKeyRef`: a `value` is stored in the Helm release.

### Probes

`livenessProbe`, `readinessProbe` and `startupProbe` (where the chart has them) take a Kubernetes probe object and are documented once as a whole. `null` disables a probe; an empty object (`{}`) does not, because Helm merges it into the default. Helm merges maps, so a probe type in your values is added to the default one: set the default type to `null` to replace it.

### Resources

`resources` takes the Kubernetes `resources` object. The defaults set requests and a memory limit, plus a CPU limit of whole cores (at least `1`). Set a key to `null` to remove it.

### Security contexts

`podSecurityContext` and `securityContext` take the Kubernetes security context objects. The defaults run as a non-root user with all capabilities dropped and the `RuntimeDefault` seccomp profile. Helm merges maps: set a key to `null` to remove it, or the whole value to `null`.

## Quick start

Only `keycloak.hostname` is required. The External Secrets Operator generates
the password of the temporary admin user `admin` (see
[Bootstrap admin](#bootstrap-admin)):

```yaml
keycloak:
  hostname: https://sso.example.com

ingress:
  enabled: true
  className: nginx
  hosts:
    - host: sso.example.com
      paths:
        - path: /
          pathType: Prefix
  tls:
    - secretName: sso-example-com-tls
      hosts:
        - sso.example.com
```

The chart deploys a CloudNativePG cluster `<fullname>-postgresql`. Keycloak
becomes ready once the database is running.

## Optimized start

Keycloak persists some options, the build options (`db`, `health-enabled`,
`metrics-enabled`, `features`, `features-disabled`, `http-relative-path`, ...),
in an optimized build. Starting with `--optimized` skips the build step and is
the recommended way to run Keycloak in production. The stock image is built
with the default build options, which do not match this chart, so
`build.mode` decides where the build happens:

| `build.mode` | Build | Start | Root filesystem |
|--------------|-------|-------|-----------------|
| `initContainer` (default) | Init container on every pod start (about 10-30s) | `start --optimized` | Read-only |
| `prebuilt` | In your custom image | `start --optimized` | Read-only |
| `auto` | Keycloak rebuilds itself on start when build options changed | `start` | Writable |

With `initContainer`, the init container copies the Keycloak distribution of
`image` into the `emptyDir` volume `keycloak-home` and runs `kc.sh build` with
the same environment ConfigMap the Keycloak container loads, so the build
options always match.

### Providers

For themes, see [Themes](#themes). With `build.mode: initContainer`, add other
providers with an init container that writes into `keycloak-home` before the
build:

```yaml
initContainers:
  - name: providers
    image: ghcr.io/example/keycloak-providers:1.0.0
    command: [sh, -c, "mkdir -p /keycloak-home/providers && cp /providers/*.jar /keycloak-home/providers/"]
    volumeMounts:
      - name: keycloak-home
        mountPath: /keycloak-home
```

### Custom optimized image

For `build.mode: prebuilt`, the build options of the image must match the
chart's values, otherwise Keycloak refuses to start:

```dockerfile
FROM quay.io/keycloak/keycloak:26.8.2 AS builder
ENV KC_DB=postgres \
    KC_HEALTH_ENABLED=true \
    KC_METRICS_ENABLED=false
# Providers, themes, KC_FEATURES, KC_HTTP_RELATIVE_PATH, ...
RUN /opt/keycloak/bin/kc.sh build

FROM quay.io/keycloak/keycloak:26.8.2
COPY --from=builder /opt/keycloak/ /opt/keycloak/
```

## Themes

Keycloak themes customize the login, account, admin and email pages and the
welcome page ([themes guide](https://www.keycloak.org/ui-customization/themes)).
`themes.custom` adds themes in two formats:

- `type: directory` (default): a theme directory with one subdirectory per
  theme type (`login/theme.properties`, ...). It is mounted read-only at
  `/opt/keycloak/themes/<name>` and needs no build.
- `type: jar`: a theme archive with `META-INF/keycloak-themes.json`, e.g. built
  with [Keycloakify](https://www.keycloakify.dev/). It is added as
  `providers/<name>.jar` before the build. Not supported with
  `build.mode: prebuilt`; add the JAR to your image instead.

Each theme comes from one source:

| Source | Settings | Notes |
|--------|----------|-------|
| Image, copied | `image` | An init container copies `path` from the image. The image needs `sh` and `cp` (e.g. based on busybox), and the files must be readable by UID `1000` |
| Image volume | `image`, `imageVolume: true` | Mounted as a Kubernetes [image volume](https://kubernetes.io/docs/concepts/storage/volumes/#image), so scratch images work. Requires a Kubernetes version and container runtime with image volume support |
| ConfigMap | `configMap` | Directory themes only. Map flat ConfigMap keys to paths with `items`. Changes are not picked up until the pods restart |

`path` is the location of the theme directory or JAR in the image (default
`/theme` or `/theme.jar`).

```yaml
themes:
  custom:
    # Directory theme copied from an image
    - name: acme
      image:
        repository: ghcr.io/acme/keycloak-theme
        tag: 1.2.0
      path: /theme
    # Keycloakify JAR from a scratch image
    - name: acme-keycloakify
      type: jar
      imageVolume: true
      image:
        repository: ghcr.io/acme/keycloakify-theme
        tag: 3.0.0
      path: /keycloak-theme.jar
    # Small directory theme from a ConfigMap
    - name: branding
      configMap:
        name: keycloak-branding
        items:
          - key: login-theme.properties
            path: login/theme.properties
          - key: login-styles.css
            path: login/resources/css/styles.css
  # The welcome page theme is set server-wide
  welcomeTheme: acme
```

Login, account, admin and email themes are selected per realm, in the Admin
Console (*Realm settings* > *Themes*) or declaratively, e.g. with
`spec.themes` (`loginTheme`, `accountTheme`, `adminConsoleTheme`,
`emailTheme`) of an edp-keycloak-operator `KeycloakRealm`. Clients can
override the login theme.

Set `themes.cache: false` only while developing a theme: it disables the
theme, template and static resource caches.

> Themes contain FreeMarker templates that Keycloak executes. Only use themes
> from trusted sources.

## Exposing Keycloak

Keycloak serves the public endpoints and the Admin Console on the `http` port
(`8080`), or `https` (`8443`) with `tls.enabled`, through the Service
`<fullname>`. Health checks and metrics are served on the `management` port
(`9000`) by the separate Service `<fullname>-management`, which is always of
type `ClusterIP`, so a `LoadBalancer` or `NodePort` `service.type` never
publishes them. Never route the management port through an Ingress or a
Gateway.

### Reverse proxy

- **Edge termination** (default): the proxy terminates TLS and forwards plain
  HTTP to port `8080`.
- **Re-encrypt** (`tls.enabled`): the proxy terminates TLS and opens a new TLS
  connection to port `8443`. Configure the proxy for HTTPS to the backend, e.g.
  `nginx.ingress.kubernetes.io/backend-protocol: HTTPS`, or a `BackendTLSPolicy`
  for an HTTPRoute.

In both modes the proxy must **overwrite** the `X-Forwarded-*` headers
(`keycloak.proxyHeaders: xforwarded`) or the `Forwarded` header (`forwarded`).
Restrict `keycloak.proxyTrustedAddresses` to the proxy addresses where possible,
and use `networkPolicy.ingressFrom` so clients cannot bypass the proxy.

### Paths

Keycloak only needs these paths to be public
([reverse proxy guide](https://www.keycloak.org/server/reverseproxy)):

| Path | Public |
|------|--------|
| `/realms/` | Yes (`/realms/master/` only internally) |
| `/resources/` | Yes |
| `/.well-known/` | Yes |
| `/admin/` | Only internally |

Example HTTPRoute exposing only the public paths. Serve the Admin Console on an
internal hostname with `keycloak.hostnameAdmin`:

```yaml
httpRoute:
  enabled: true
  parentRefs:
    - name: public-gateway
      namespace: gateway
      sectionName: https
  hostnames:
    - sso.example.com
  rules:
    - matches:
        - path:
            type: PathPrefix
            value: /realms/
        - path:
            type: PathPrefix
            value: /resources/
        - path:
            type: PathPrefix
            value: /.well-known/
```

Requests to `/realms/master/` still match `/realms/`; block them with an
additional rule or at the Gateway if the `master` realm must not be public.

## Bootstrap admin

Keycloak creates the bootstrap admin user (`bootstrapAdmin.user`) and service
account client (`bootstrapAdmin.client`) in the `master` realm **only on its
first start**. Later changes to these values have no effect. The accounts are
marked as temporary: create permanent admin accounts and delete the temporary
ones afterwards.

The usernames, the client ID and the passwords are secret settings (see
[Value shapes](#secret-settings)). The user name defaults to `admin` and the
client ID to `temp-admin`; the password and the client secret are generated by
default:

| Concern | Chart-managed Secret (`value`) | Generated Secret (`generate`) |
|---------|--------------------------------|-------------------------------|
| Admin user | `<fullname>-bootstrap-admin` with the keys `username` and `password` | `<fullname>-bootstrap-admin-generated` with the key `password` |
| Admin client | `<fullname>-bootstrap-client` with the keys `client-id` and `client-secret` | `<fullname>-bootstrap-client-generated` with the key `client-secret` |

A generated Secret holds only the generated value, never the username. Read the
generated admin password with:

```bash
kubectl get secret <fullname>-bootstrap-admin-generated -o jsonpath='{.data.password}' | base64 -d
```

Values from `secretKeyRef` stay in their Secret. Keycloak needs the user name
together with the password, and the client ID together with the client secret,
so the chart sets each pair together.

## Managing Keycloak with the edp-keycloak-operator

The chart does not depend on any operator. To manage realms, clients, users
and more declaratively with the
[edp-keycloak-operator](https://github.com/epam/edp-keycloak-operator),
install the operator separately and create a `Keycloak` resource pointing to
the internal Service. Let Keycloak resolve backchannel URLs from the request,
so token requests via the internal URL work:

```yaml
keycloak:
  hostname: https://sso.example.com
  hostnameBackchannelDynamic: true

bootstrapAdmin:
  client:
    enabled: true
    clientSecret:
      secretKeyRef:
        name: keycloak-operator-client
        key: client-secret
```

```yaml
apiVersion: v1.edp.epam.com/v1
kind: Keycloak
metadata:
  name: keycloak
spec:
  url: http://<fullname>.<namespace>.svc:8080
  auth:
    clientCredentials:
      clientId:
        value: temp-admin
      clientSecretRef:
        name: keycloak-operator-client
        key: client-secret
```

With `tls.enabled`, use `https://<fullname>.<namespace>.svc:8443` and set
`caCert` or `insecureSkipVerify`. For a password grant, use `auth.passwordGrant`
with the user name and the password of the temporary admin user (see
[Bootstrap admin](#bootstrap-admin) for the Secrets).

The bootstrap accounts are temporary: create a permanent admin service account
(e.g. with the operator) and switch the `Keycloak` resource to it.

## High availability

Replicas form a cluster through the database (`jdbc-ping` stack, encrypted with
mTLS). No headless Service is required. The pods must reach each other on the
TCP ports `7800` and `57800`. For high availability:

- set `replicaCount` to 2 or more and spread the pods with
  `topologySpreadConstraints`,
- enable `podDisruptionBudget`,
- run 2 or more PostgreSQL instances (`postgres.instances`).

Keep `replicas * postgres.poolMaxSize` below the `max_connections` of the
database (CNPG default: `100`, raise it with `postgres.parameters`).

## Upgrades

Keycloak only supports rolling updates between **patch** releases of the same
minor version. Minor and major upgrades migrate the database schema, require
all nodes to be stopped and **cannot be rolled back**. The default
`strategy.type: Recreate` stops all pods before starting the new version.
`RollingUpdate` is only safe for configuration changes and patch upgrades.

Back up the database before a minor or major upgrade. Keycloak minor upgrades
are released as a minor version of this chart.

## Database

### Retention

The chart sets no retention policy: deleting the release or the `Cluster`
deletes the PVCs of the database. To keep the `Cluster` when the release is
uninstalled, annotate it through `postgres.annotations`:

```yaml
postgres:
  annotations:
    helm.sh/resource-policy: keep
```

The PVCs belong to the Cluster and stay with it. Reinstalling under the same
release name and namespace adopts the Cluster again. GitOps tools have their
own annotations for the same purpose, e.g. Argo CD's
`argocd.argoproj.io/sync-options: Delete=false`.

- The annotation does not protect against auto-prune when the Cluster
  disappears from the rendered manifests (e.g. `postgres.enabled: false`). Add
  the prune protection of your GitOps tool (for Argo CD
  `argocd.argoproj.io/sync-options: Prune=false`) through `postgres.annotations`.
- A kept `Cluster` keeps running, but the `ScheduledBackup` is deleted with the
  release, and so is the `ObjectStore` if the chart created it
  (`postgres.backup.objectStore.create`). While WAL archiving is enabled
  (`postgres.backup.enabled` with `method: plugin`, or with an object store for
  `method: volumeSnapshot`), the kept `Cluster` still archives into that
  deleted `ObjectStore`. Every attempt fails, and PostgreSQL keeps the WAL
  files on the database volume until it is full. To avoid this, set
  `postgres.backup.enabled: false` and upgrade before uninstalling, or archive
  into an `ObjectStore` managed outside the release
  (`postgres.backup.objectStore.create: false` and
  `postgres.backup.objectStore.name`). Otherwise reinstall or delete the kept
  `Cluster` promptly.
- Delete the Cluster manually when it is no longer needed:
  `kubectl delete cluster.postgresql.cnpg.io <fullname>-postgresql`.

### Bundled CloudNativePG cluster

By default the chart creates the CNPG `Cluster` `<fullname>-postgresql` and
Keycloak connects to its read-write Service `<fullname>-postgresql-rw`.

The connection is encrypted and the server certificate is verified against the
CNPG CA (Secret `<fullname>-postgresql-ca`, `postgres.sslMode` empty, i.e.
`verify-full`). The database user `postgres.username` owns the database, so
only `value` is supported.

The database password comes from, in this order:

1. `postgres.bootstrapSecretOverride`: an existing Secret with `username` and `password`,
2. `postgres.password.secretKeyRef`: an existing Secret with `username` and `password` (`key` must be `password`),
3. `postgres.password.value`: stored in the Secret `<fullname>-postgresql-credentials`,
4. otherwise the Secret `<fullname>-postgresql-app` generated by CloudNativePG.

The PostgreSQL major version is pinned by `postgres.image.tag`. Changing it
starts a CNPG major upgrade.

### External database

```yaml
postgres:
  enabled: false
  host: postgres.example.com
  database: keycloak
  username:
    value: keycloak
  password:
    secretKeyRef:
      name: keycloak-db
      key: password
  sslMode: verify-full
  caSecretKeyRef:
    name: postgres-ca
    key: ca.crt
```

`postgres.username` is a secret setting too: with an external database,
`secretKeyRef` reads the user name from a Secret, independently of the source
of the password.

`postgres.sslMode` takes the libpq values and defaults to `require` for an
external database, so set `disable` for a database without TLS:

| `postgres.sslMode` | Bundled `Cluster` | External database |
|--------------------|-------------------|-------------------|
| empty (default) | `verify-full` against the CNPG CA | `require` |
| `disable`, `allow`, `prefer`, `require` | as set | as set |
| `verify-ca` | verifies the CA, not the host name | as set; `caSecretKeyRef` is required |
| `verify-full` | verifies the CA and the host name | as set; `caSecretKeyRef`, or a publicly trusted certificate |

`postgres.urlProperties` is combined with the `sslmode` parameter and must not
contain `sslmode` itself.

### Backups and recovery

Physical backups use the CNPG `ScheduledBackup`:

- `postgres.backup.method: plugin` stores base backups and the WAL archive in
  object storage through the Barman Cloud Plugin, which enables point-in-time
  recovery. The chart creates the `ObjectStore` from
  `postgres.backup.objectStore.configuration`.
- `postgres.backup.method: volumeSnapshot` uses CSI volume snapshots
  (`postgres.backup.volumeSnapshot.className`). Add an `ObjectStore`
  configuration to archive WAL files as well.

Example with S3-compatible storage:

```yaml
postgres:
  backup:
    enabled: true
    objectStore:
      configuration:
        destinationPath: s3://backups/keycloak
        endpointURL: https://s3.example.com
        s3Credentials:
          accessKeyId:
            name: keycloak-backup-s3
            key: ACCESS_KEY_ID
          secretAccessKey:
            name: keycloak-backup-s3
            key: ACCESS_SECRET_KEY
        wal:
          compression: gzip
```

To restore, the CNPG cluster must be created again: delete the existing
`Cluster` (`kubectl delete cluster.postgresql.cnpg.io <fullname>-postgresql`;
its PVCs go with it), which an uninstall alone does not do if it is annotated
with `helm.sh/resource-policy: keep` (see [Retention](#retention)). Then
install with `postgres.recovery` enabled. A WAL archive must start empty, so
the restored cluster has to archive into a new folder:

```yaml
postgres:
  backup:
    objectStore:
      # Folder the restored cluster archives to
      serverName: <fullname>-postgresql-2
  recovery:
    enabled: true
    # Folder of the backup to restore, defaults to <fullname>-postgresql
    serverName: <fullname>-postgresql
    # Optional point-in-time recovery
    recoveryTarget:
      targetTime: "2026-01-01 00:00:00+00"
```

Test the restore regularly.

## Network policy

`networkPolicy.enabled` restricts the ingress traffic of the Keycloak pods:

- the HTTP(S) port from `networkPolicy.ingressFrom` (all sources if empty),
- the cluster ports between Keycloak pods,
- the management port from `networkPolicy.managementFrom` only, e.g. Prometheus.

Kubelet probes are not affected with most network plugins.
`networkPolicy.egress.enabled` additionally restricts egress traffic to DNS,
the bundled database and the other Keycloak pods. Add identity providers, LDAP,
SMTP or an external database with `networkPolicy.egress.extraEgress`.

## Values

### General

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| replicaCount | int | `1` | Number of pod replicas. Replicas form a cluster through the database (`jdbc-ping`). Ignored when `autoscaling.enabled` is `true` |
| strategy | object | `{"type":"Recreate"}` | Deployment update strategy. `Recreate` stops all pods before starting the new version, which minor and major Keycloak upgrades require. `RollingUpdate` is only safe for configuration changes and patch upgrades with 2+ replicas |
| image.repository | string | `"quay.io/keycloak/keycloak"` | Container image repository |
| image.pullPolicy | string | `"IfNotPresent"` | Image pull policy |
| image.tag | string | `""` | Image tag. Defaults to the chart's `appVersion` if not set. The chart requires Keycloak 26.6 or newer (`KCRAW_` environment variables); this is only checked for plain `X.Y.Z` tags of the official image |
| imagePullSecrets | list | `[]` | Secrets for pulling images from a private registry |
| nameOverride | string | `""` | Override the chart name |
| fullnameOverride | string | `""` | Override the full resource name |
| serviceAccount.create | bool | `true` | Specifies whether a service account should be created |
| serviceAccount.automount | bool | `false` | Automatically mount the service account's API credentials. Keycloak does not need the Kubernetes API |
| serviceAccount.annotations | object | `{}` | Annotations to add to the service account |
| serviceAccount.name | string | `""` | Name of the service account to use. If not set and `create` is `true`, a name is generated using the fullname template |
| podAnnotations | object | `{}` | Annotations to add to the pod |
| podLabels | object | `{}` | Labels to add to the pod |

### Security

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| podSecurityContext | object | `{"fsGroup":1000,"fsGroupChangePolicy":"OnRootMismatch","runAsGroup":1000,"runAsNonRoot":true,"runAsUser":1000,"seccompProfile":{"type":"RuntimeDefault"}}` | Pod-level security context. Runs as UID and GID `1000`. See [Value shapes](#value-shapes) |
| securityContext | object | `{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]},"readOnlyRootFilesystem":true,"runAsGroup":1000,"runAsNonRoot":true,"runAsUser":1000,"seccompProfile":{"type":"RuntimeDefault"}}` | Container-level security context of the Keycloak and build containers. `readOnlyRootFilesystem` is ignored (always `false`) with `build.mode: auto`. See [Value shapes](#value-shapes) |

### Networking

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| service.type | string | `"ClusterIP"` | Kubernetes Service type |
| service.annotations | object | `{}` | Annotations to add to the Service |
| service.port | int | `8080` | Service port. HTTP port, only exposed when HTTP is enabled |
| service.httpsPort | int | `8443` | HTTPS port of the Service. Only exposed with `tls.enabled` |
| service.managementPort | int | `9000` | Management port (health and metrics). It is served by the separate `<fullname>-management` Service, which is always of type `ClusterIP`. Never route it through an Ingress or a Gateway |
| ingress.enabled | bool | `false` | Specifies whether an Ingress should be created |
| ingress.className | string | `""` | Ingress class name |
| ingress.annotations | object | `{}` | Annotations to add to the Ingress. With `tls.enabled`, configure the controller to use HTTPS to the backend (e.g. `nginx.ingress.kubernetes.io/backend-protocol: HTTPS`) |
| ingress.hosts | list | `[{"host":"chart-example.local","paths":[{"path":"/","pathType":"Prefix"}]}]` | Ingress hosts and their paths |
| ingress.tls | list | `[]` | Ingress TLS configuration |
| httpRoute.enabled | bool | `false` | Specifies whether a Gateway API HTTPRoute should be created. With `tls.enabled`, a `BackendTLSPolicy` is needed for HTTPS to the backend |
| httpRoute.annotations | object | `{}` | Annotations to add to the HTTPRoute |
| httpRoute.parentRefs | list | `[{"name":"gateway","sectionName":"http"}]` | Gateways the HTTPRoute attaches to |
| httpRoute.hostnames | list | `["chart-example.local"]` | Hostnames the HTTPRoute matches. Each entry is rendered with `tpl` |
| httpRoute.rules | list | `[{"matches":[{"path":{"type":"PathPrefix","value":"/"}}]}]` | HTTPRoute rules, e.g. path matches and filters. Each rule supports `matches`, `filters` and `timeouts`; the backend is always the Keycloak Service |
| networkPolicy.enabled | bool | `false` | Create a NetworkPolicy for the Keycloak pods. It always allows the cluster traffic (ports 7800 and 57800) between Keycloak pods |
| networkPolicy.ingressFrom | list | `[]` | Peers allowed to reach the HTTP(S) port, in the NetworkPolicy `from` format, e.g. the namespace of the Ingress controller. Empty allows all sources |
| networkPolicy.managementFrom | list | `[]` | Peers allowed to reach the management port (health, metrics), e.g. Prometheus. Empty allows no source besides the Keycloak pods |
| networkPolicy.egress.enabled | bool | `false` | Restrict egress traffic. Allows DNS, the bundled database, the Keycloak cluster traffic and `extraEgress` |
| networkPolicy.egress.extraEgress | list | `[]` | Additional egress rules, e.g. for an external database, identity providers, LDAP or SMTP |

### Resources

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| resources | object | `{"limits":{"cpu":"2","memory":"1Gi"},"requests":{"cpu":"250m","memory":"1Gi"}}` | CPU and memory requests and limits of the container. The JVM sizes its heap relative to the memory limit and its thread pools from the CPU limit, so keep both. Use at least `2Gi` of memory for production. See [Value shapes](#value-shapes) |
| startupProbe | object | `{"failureThreshold":60,"httpGet":{"path":"/health/started","port":"management"},"periodSeconds":5,"timeoutSeconds":2}` | Startup probe configuration. `null` disables the probe. Paths of probes on the `management` port are prefixed with `keycloak.httpRelativePath` and the scheme follows `tls.enabled`. See [Value shapes](#value-shapes) |
| livenessProbe | object | `{"failureThreshold":3,"httpGet":{"path":"/health/live","port":"management"},"periodSeconds":10,"timeoutSeconds":2}` | Liveness probe configuration. `null` disables the probe. See [Value shapes](#value-shapes) |
| readinessProbe | object | `{"failureThreshold":3,"httpGet":{"path":"/health/ready","port":"management"},"periodSeconds":10,"timeoutSeconds":2}` | Readiness probe configuration. `null` disables the probe. See [Value shapes](#value-shapes) |
| autoscaling.enabled | bool | `false` | Specifies whether a Horizontal Pod Autoscaler should be created. Requires at least one of the two utilization targets |
| autoscaling.minReplicas | int | `2` | Minimum number of replicas |
| autoscaling.maxReplicas | int | `4` | Maximum number of replicas |
| autoscaling.targetCPUUtilizationPercentage | int | `80` | Target average CPU utilization in percent. Empty disables the CPU metric |
| autoscaling.targetMemoryUtilizationPercentage | string | `""` | Target average memory utilization in percent. Empty disables the memory metric |
| autoscaling.behavior | object | `{}` | Scaling behavior of the HorizontalPodAutoscaler |

### Environment

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| env | object | `{}` | Additional environment variables as a map of variable name to a value, or to a Kubernetes `valueFrom` object, e.g. `MY_SECRET: {secretKeyRef: {name: my-secret, key: my-key}}`. An entry named like one of the chart's own variables replaces it. Also set in the build init container. Use `KCRAW_*` names for secrets that may contain `$` |
| envFrom | list | `[]` | Additional environment variables from ConfigMaps or Secrets, using the Kubernetes `envFrom` list syntax |

### Storage

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| tmpSizeLimit | string | `"256Mi"` | Size limit of the `emptyDir` mounted at `/tmp`. Empty for no limit |
| volumes | list | `[]` | Additional volumes, using the Kubernetes `volumes` syntax |
| volumeMounts | list | `[]` | Additional volume mounts, using the Kubernetes `volumeMounts` syntax |

### Database

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| postgres.enabled | bool | `true` | Deploy a bundled CloudNativePG `Cluster`. If `false`, an external database configured with the keys below is used |
| postgres.annotations | object | `{}` | Annotations to add to the CNPG Cluster, e.g. `helm.sh/resource-policy: keep` to keep it when the release is uninstalled |
| postgres.inheritedMetadata | object | `{}` | Labels and annotations that CloudNativePG propagates to the resources it creates, in the CNPG `inheritedMetadata` format (`labels`, `annotations`) |
| postgres.host | string | `""` | Host of the external database. Ignored if `enabled` is `true`. Required if `enabled` is `false` |
| postgres.port | int | `5432` | Port of the external database |
| postgres.username | object | `keycloak` | Database user (`KC_DB_USERNAME`). Owns the database in the CNPG cluster, so only `value` is supported with the bundled `Cluster`. See [Value shapes](#value-shapes) |
| postgres.database | string | `"keycloak"` | Name of the database |
| postgres.password | object | not set | Database password (`KCRAW_DB_PASSWORD`). Required for an external database; optional for the bundled `Cluster`, which generates one if not set (CloudNativePG stores it in the `<fullname>-postgresql-app` Secret). With the bundled `Cluster`, a `secretKeyRef` Secret also bootstraps the database: it must be of type `kubernetes.io/basic-auth` with the keys `username` (equal to `postgres.username.value`) and `password`, so `key` must be `password`. See [Value shapes](#value-shapes) |
| postgres.sslMode | string | `""` | TLS mode of the database connection, one of the libpq `sslmode` values `disable`, `allow`, `prefer`, `require`, `verify-ca` and `verify-full`. Empty uses `verify-full` with the bundled cluster and `require` with an external database. Set `disable` for an external database without TLS |
| postgres.caSecretKeyRef | object | `{"key":"","name":""}` | Secret with the CA certificate (PEM) of the database server, as `name` and `key` (default `ca.crt`). Empty uses the CNPG CA Secret `<fullname>-postgresql-ca` with the bundled cluster. Required for `verify-ca` with an external database; `verify-full` without it needs a publicly trusted certificate |
| postgres.urlProperties | string | `""` | Additional JDBC URL properties (`KC_DB_URL_PROPERTIES`), including the leading `?`, e.g. `?ApplicationName=keycloak`. Must not contain `sslmode`: use `sslMode` |
| postgres.poolMaxSize | int | `50` | Maximum size of the Keycloak connection pool per replica (`KC_DB_POOL_MAX_SIZE`). Keep `replicas * poolMaxSize` below the `max_connections` of the database |
| postgres.bootstrapSecretOverride | string | `""` | Name of an existing Secret of type `kubernetes.io/basic-auth` with `username` and `password` keys, used to bootstrap the CNPG cluster and as the Keycloak database password. Takes precedence over `password` |
| postgres.image.repository | string | `"ghcr.io/cloudnative-pg/postgresql"` | PostgreSQL image repository of the CNPG cluster instances |
| postgres.image.tag | string | `"18.7-standard-trixie"` | PostgreSQL image tag. Keycloak supports PostgreSQL 14 to 18. Changing the major version triggers a CNPG major upgrade |
| postgres.instances | int | `1` | Number of instances of the bundled `Cluster`. A PodDisruptionBudget is created if greater than 1. Use 2+ for high availability |
| postgres.parameters | object | `{}` | PostgreSQL parameters (`postgresql.parameters` of the Cluster), e.g. `max_connections: "200"` |
| postgres.initdb | object | `{}` | Additional fields of the CNPG `bootstrap.initdb` section, e.g. `localeCollate`, `localeCType` or `postInitApplicationSQL`. `database`, `owner` and `secret` are set by the chart |
| postgres.resources | object | `{"limits":{"cpu":"1","memory":"1Gi"},"requests":{"cpu":"100m","memory":"1Gi"}}` | CPU and memory requests and limits of the PostgreSQL instances. See [Value shapes](#value-shapes) |
| postgres.podSecurityContext | object | `{}` | Pod-level security context of the PostgreSQL instances. Empty applies the CloudNativePG defaults (UID/GID `26`). See [Value shapes](#value-shapes) |
| postgres.securityContext | object | `{}` | Container-level security context of the PostgreSQL instance container. Merged with the CloudNativePG defaults. See [Value shapes](#value-shapes) |
| postgres.nodeSelector | object | `{}` | Node selector for PostgreSQL instance scheduling. Merged into the CNPG `spec.affinity`; do not also set `affinity.nodeSelector` |
| postgres.tolerations | list | `[]` | Tolerations for PostgreSQL instance scheduling. Merged into the CNPG `spec.affinity`; do not also set `affinity.tolerations` |
| postgres.affinity | object | `{}` | Scheduling of the PostgreSQL instances in the CNPG `AffinityConfiguration` format (`enablePodAntiAffinity`, `topologyKey`, `nodeAffinity`, `additionalPodAntiAffinity`, ...). See the [CNPG docs](https://cloudnative-pg.io/docs/1.30/scheduling) |
| postgres.storage.storageClass | string | `""` | Storage class of the PostgreSQL PVCs. Empty uses the cluster's default StorageClass |
| postgres.storage.size | string | `"10Gi"` | Storage size of each instance of the bundled `Cluster` |
| postgres.backup.enabled | bool | `false` | Enable scheduled physical backups of the CNPG cluster (`ScheduledBackup`). Requires the [Barman Cloud Plugin](https://cloudnative-pg.io/plugin-barman-cloud/) for `method: plugin`, or CSI volume snapshots for `method: volumeSnapshot` |
| postgres.backup.method | string | `"plugin"` | Backup method: `plugin` (Barman Cloud Plugin, object storage) or `volumeSnapshot` (Kubernetes CSI volume snapshots) |
| postgres.backup.schedule | string | `"0 0 3 * * *"` | Backup schedule as a six-field cron expression including seconds (e.g. `0 0 3 * * *` = daily at 03:00) |
| postgres.backup.immediate | bool | `false` | Take a backup immediately when the `ScheduledBackup` is created |
| postgres.backup.target | string | `""` | Instance to back up from: `prefer-standby` or `primary`. Empty uses the CNPG default (`prefer-standby`) |
| postgres.backup.objectStore.create | bool | `true` | Create a Barman Cloud `ObjectStore` named `<fullname>-postgresql` from `configuration`. Set to `false` to reference an existing one via `name` |
| postgres.backup.objectStore.name | string | `""` | Name of an existing `ObjectStore`. Only used when `create` is `false` |
| postgres.backup.objectStore.configuration | object | `{}` | `ObjectStore` configuration (`destinationPath`, `endpointURL`, `s3Credentials`, `wal`, `data`, ...). See the [plugin docs](https://cloudnative-pg.io/plugin-barman-cloud/docs/object_stores/). When set, WAL archiving is enabled even with `method: volumeSnapshot` |
| postgres.backup.objectStore.retentionPolicy | string | `"30d"` | Recovery window of the backups in the `ObjectStore` (e.g. `30d`) |
| postgres.backup.objectStore.instanceSidecarConfiguration | object | `{"resources":{"limits":{"cpu":"1","memory":"512Mi"},"requests":{"cpu":"10m","memory":"128Mi"}}}` | Barman Cloud sidecar settings of the `ObjectStore`: `resources` and the other fields of the plugin's `instanceSidecarConfiguration`. The default resources are not measured: the plugin documents no numbers, so they are sized for reported backup peaks. An OOM-killed sidecar stops WAL archiving |
| postgres.backup.objectStore.serverName | string | `""` | Folder name of this cluster inside the object store. Defaults to the Cluster name. Must differ from `recovery.serverName` when restoring from the same object store |
| postgres.backup.volumeSnapshot | object | `{}` | CNPG `volumeSnapshot` backup configuration (e.g. `className`). Only used with `method: volumeSnapshot` |
| postgres.recovery.enabled | bool | `false` | Bootstrap the CNPG cluster from a backup instead of an empty database. Only applies when the Cluster is created |
| postgres.recovery.objectStoreName | string | `""` | Barman Cloud `ObjectStore` holding the backup. Defaults to the backup object store |
| postgres.recovery.serverName | string | `""` | Folder name of the source cluster inside the object store. Defaults to the Cluster name |
| postgres.recovery.volumeSnapshots | object | `{}` | Recover from CSI volume snapshots instead of an object store, in the CNPG `bootstrap.recovery.volumeSnapshots` format |
| postgres.recovery.recoveryTarget | object | `{}` | Point-in-time recovery target in the CNPG `recoveryTarget` format (e.g. `targetTime: "2026-01-01 00:00:00+00"`). Empty restores the latest state |
| postgres.podMonitor.enabled | bool | `false` | Create a Prometheus Operator PodMonitor for the PostgreSQL instances (replaces the deprecated CNPG `enablePodMonitor`) |
| postgres.podMonitor.labels | object | `{}` | Extra labels to add to the PodMonitor |

### Monitoring

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| serviceMonitor.enabled | bool | `false` | Specifies whether a Prometheus Operator ServiceMonitor should be created for the management port. Requires `keycloak.metricsEnabled` |
| serviceMonitor.annotations | object | `{}` | Annotations to add to the ServiceMonitor |
| serviceMonitor.labels | object | `{}` | Extra labels to add to the ServiceMonitor |
| serviceMonitor.interval | string | `"30s"` | Scrape interval |
| serviceMonitor.scrapeTimeout | string | `"10s"` | Scrape timeout |
| serviceMonitor.relabelings | list | `[]` | Relabeling rules applied to the targets before scraping, in the Prometheus Operator `relabelings` format |
| serviceMonitor.metricRelabelings | list | `[]` | Relabeling rules applied to the samples before ingestion, in the Prometheus Operator `metricRelabelings` format |

### Scheduling

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| nodeSelector | object | `{}` | Node labels for pod assignment |
| tolerations | list | `[]` | Tolerations for pod assignment |
| affinity | object | `{}` | Affinity rules for pod assignment |
| topologySpreadConstraints | list | `[]` | Topology spread constraints for pod assignment. The list is rendered with `tpl` |
| priorityClassName | string | `""` | Priority class name of the pod |
| terminationGracePeriodSeconds | int | `30` | Grace period for the pod shutdown. Must be longer than Keycloak's `shutdown-delay` plus `shutdown-timeout` (default `1s` + `10s`) |
| podDisruptionBudget.enabled | bool | `false` | Create a PodDisruptionBudget. Useful with 2+ replicas |
| podDisruptionBudget.minAvailable | string | `""` | Minimum number of available pods, e.g. `1`. Takes precedence over `maxUnavailable` if set. Empty is unset; `0` is a valid value |
| podDisruptionBudget.maxUnavailable | int | `1` | Maximum number of unavailable pods, used if `minAvailable` is not set. `0` blocks voluntary evictions, which makes node drains wait until the pod is moved manually |

### Extras

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| initContainers | list | `[]` | Additional init containers, run before the theme and build init containers. With `build.mode: initContainer`, mount the volume `keycloak-home` to add providers (`providers/`) before the build. For themes, prefer `themes.custom`. The list is rendered with `tpl` |
| extraManifests | list | `[]` | Extra Kubernetes manifests to deploy alongside the chart. Each entry is a string or a map and is rendered with `tpl` |

### Application

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| build.mode | string | `"initContainer"` | How the optimized Keycloak build is created. `initContainer`: an init container copies the Keycloak distribution of `image` into an `emptyDir`, runs `kc.sh build` with the chart's build options and Keycloak starts with `--optimized` from there. Works with the stock image and a read-only root filesystem. `prebuilt`: `image` already contains an optimized build whose build options match the chart's values, Keycloak starts with `--optimized`. `auto`: Keycloak starts without `--optimized` and rebuilds itself on start when build options differ, which needs a writable root filesystem |
| build.resources | object | `{"limits":{"cpu":"2","memory":"1Gi"},"requests":{"cpu":"250m","memory":"1Gi"}}` | CPU and memory requests and limits of the build init container. The build runs a JVM, which sizes its heap relative to the memory limit. See [Value shapes](#value-shapes) |
| build.sizeLimit | string | `"1Gi"` | Size limit of the `emptyDir` holding the Keycloak distribution (about 200Mi) and the Keycloak data directory with `mode: initContainer`, or the data directory with `mode: prebuilt`. Not used with `mode: auto` |
| keycloak.hostname | string | `""` | Public address of Keycloak (`KC_HOSTNAME`), preferably a full URL such as `https://sso.example.com`. Required unless `hostnameStrict` is `false` |
| keycloak.hostnameAdmin | string | `""` | Address of the Admin Console (`KC_HOSTNAME_ADMIN`), e.g. an internal-only URL. Empty serves it on `hostname` |
| keycloak.hostnameBackchannelDynamic | bool | `false` | Resolve backchannel URLs (token, userinfo, ...) from the request (`KC_HOSTNAME_BACKCHANNEL_DYNAMIC`). Enable when clients, e.g. the edp-keycloak-operator, reach Keycloak via the internal Service URL. Requires `hostname` to be a full URL |
| keycloak.hostnameStrict | bool | `true` | Only accept the configured `hostname` (`KC_HOSTNAME_STRICT`). Set to `false` only if the proxy overwrites the `Host` header |
| keycloak.httpRelativePath | string | `""` | Path Keycloak serves its resources under (`KC_HTTP_RELATIVE_PATH`, a build option), e.g. `/auth`. Empty serves them under `/`. The management interface and the probes inherit it |
| keycloak.proxyHeaders | string | `"xforwarded"` | Reverse proxy headers Keycloak trusts (`KC_PROXY_HEADERS`): `xforwarded`, `forwarded` or empty. The proxy must overwrite these headers. Must be empty with TLS passthrough |
| keycloak.proxyTrustedAddresses | list | `[]` | IP addresses or CIDRs of the proxies whose headers are trusted (`KC_PROXY_TRUSTED_ADDRESSES`). Empty trusts all addresses |
| keycloak.features | list | `[]` | Features to enable (`KC_FEATURES`, a build option), e.g. `token-exchange` |
| keycloak.featuresDisabled | list | `[]` | Features to disable (`KC_FEATURES_DISABLED`, a build option) |
| keycloak.metricsEnabled | bool | `false` | Expose Prometheus metrics on the management port under `/metrics` (`KC_METRICS_ENABLED`, a build option). Also enables the database health check |
| keycloak.logLevel | string | `"info"` | Log level (`KC_LOG_LEVEL`), e.g. `info` or `info,org.keycloak:debug` |
| keycloak.logConsoleOutput | string | `"default"` | Console log format (`KC_LOG_CONSOLE_OUTPUT`): `default` or `json` |
| keycloak.javaOptsHeap | string | `""` | JVM heap options (`JAVA_OPTS_KC_HEAP`). Empty uses the image default, which sizes the heap relative to the container memory limit (`-XX:MaxRAMPercentage=70 -XX:InitialRAMPercentage=50`) |
| keycloak.javaOptsAppend | string | `""` | Additional JVM options (`JAVA_OPTS_APPEND`), e.g. `-Djava.net.preferIPv4Stack=true` |
| keycloak.config | object | `{"spi-sticky-session-encoder--infinispan--should-attach-route":"false"}` | Additional Keycloak options as a map of option name to value, rendered as `KC_*` environment variables in a ConfigMap, e.g. `http-max-queued-requests: 1000`. See [all configuration](https://www.keycloak.org/server/all-config). Do not put secrets here; use `env` with a `valueFrom` object. The default disables the deprecated sticky session route |
| bootstrapAdmin.user.enabled | bool | `true` | Create a temporary admin user (`KC_BOOTSTRAP_ADMIN_USERNAME` and `_PASSWORD`) |
| bootstrapAdmin.user.username | object | `admin` | Username of the temporary admin user (`KC_BOOTSTRAP_ADMIN_USERNAME`). See [Value shapes](#value-shapes) |
| bootstrapAdmin.user.password | object | generated | Password of the temporary admin user (`KCRAW_BOOTSTRAP_ADMIN_PASSWORD`). A generated password is created once and kept; delete its Secret to rotate it. See [Value shapes](#value-shapes) |
| bootstrapAdmin.client.enabled | bool | `false` | Create a temporary admin service account client (`KC_BOOTSTRAP_ADMIN_CLIENT_ID` and `_SECRET`) for the client credentials grant |
| bootstrapAdmin.client.clientId | object | `temp-admin` | Client ID of the temporary admin service account (`KC_BOOTSTRAP_ADMIN_CLIENT_ID`). See [Value shapes](#value-shapes) |
| bootstrapAdmin.client.clientSecret | object | generated | Client secret of the temporary admin service account (`KCRAW_BOOTSTRAP_ADMIN_CLIENT_SECRET`). A generated secret is created once and kept; delete its Secret to rotate it. See [Value shapes](#value-shapes) |

### TLS

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| tls.enabled | bool | `false` | Serve HTTPS on port 8443 with the certificate from `secretName`. The management interface (health, metrics) then uses HTTPS as well |
| tls.secretName | string | `""` | Name of an existing `kubernetes.io/tls` Secret with `tls.crt` and `tls.key`, e.g. issued by cert-manager. Keycloak reloads it periodically |
| tls.httpEnabled | bool | `false` | Keep the plain HTTP listener on port 8080 in addition to HTTPS |

### Themes

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| themes.custom | list | `[]` | Custom themes. Each entry needs a `name` and one source: `image` (copied by an init container, or mounted as an ImageVolume with `imageVolume: true`) or `configMap` (directory themes only). `type` is `directory` (default, mounted at `themes/<name>`) or `jar` (a theme archive such as Keycloakify output, added as `providers/<name>.jar`; not with `build.mode: prebuilt`). `path` is the theme location in the image, default `/theme` or `/theme.jar`. `image.repository` and `image.tag` are rendered with `tpl` |
| themes.welcomeTheme | string | `""` | Theme of the welcome page (`spi-theme--welcome-theme`). Empty uses the default theme |
| themes.cache | bool | `true` | Cache themes, templates and static resources. Set to `false` only while developing a theme |
| themes.initContainerResources | object | `{"limits":{"cpu":"1","memory":"64Mi"},"requests":{"cpu":"10m","memory":"16Mi"}}` | CPU and memory requests and limits of the init containers copying themes from images. See [Value shapes](#value-shapes) |
| themes.sizeLimit | string | `"512Mi"` | Size limit of the `emptyDir` the theme init containers copy into. Empty for no limit |

## Upgrading to v2.0.0

Before upgrading, keep the database. `postgres.keep` was `true` by default and set `helm.sh/resource-policy: keep` on the CloudNativePG `Cluster`. The key is removed, so the next upgrade drops the annotation, and `helm uninstall` or the deletion of the `Cluster` would delete the database and its PVCs. To keep the old behaviour, set it in your values before you upgrade:

```yaml
postgres:
  annotations:
    helm.sh/resource-policy: keep
```

| Old key | New key |
|---------|---------|
| `postgres.keep: true` | `postgres.annotations: {helm.sh/resource-policy: keep}` |
| `postgres.tls.mode: verify-server` | `postgres.sslMode: verify-full` (empty does the same with the bundled `Cluster`) |
| `postgres.tls.mode: disabled` | `postgres.sslMode: disable` |
| `postgres.tls.caSecretKeyRef` | `postgres.caSecretKeyRef` |
| `postgres.username: keycloak` | `postgres.username.value: keycloak` |
| `bootstrapAdmin.user.username: admin` | `bootstrapAdmin.user.username.value: admin` |
| `bootstrapAdmin.client.clientId: temp-admin` | `bootstrapAdmin.client.clientId.value: temp-admin` |
| `serviceMonitor.honorLabels` | removed, no replacement |

The values are now validated by `values.schema.json`: rendering fails for removed keys such as `postgres.keep`, for unknown keys and for wrong types, for example `postgres.username: keycloak` (use `postgres.username.value`). Quote numbers in string fields, e.g. a secret `value: "12345"`; `postgres.port` must be a number. The `Cluster` name `<fullname>-postgresql` and `postgres.storage.size` are unchanged.

Behaviour changes:

- `generate` is back for `bootstrapAdmin.user.password` and `bootstrapAdmin.client.clientSecret`, now through the External Secrets Operator (see [Prerequisites](#prerequisites)). It is the default when neither `value` nor `secretKeyRef` is set. Existing releases set a password in v1, so nothing changes for them. `value` together with `secretKeyRef` no longer fails: `secretKeyRef` wins.
- External databases (`postgres.enabled: false`) connect with `sslmode=require` by default. They used the driver default, which did not require TLS. Set `postgres.sslMode: disable` for a database without TLS. With the bundled `Cluster`, the connection is still verified against the CNPG CA.
- `postgres.urlProperties` must not contain `sslmode`: use `postgres.sslMode`.
- The client credentials move from the Secret `<fullname>-bootstrap-admin` to `<fullname>-bootstrap-client` (keys `client-id` and `client-secret`). The admin user stays in `<fullname>-bootstrap-admin` (keys `username` and `password`). Both keys of a pair are set together: Keycloak does not start with only one of them.
- `KC_DB_USERNAME` comes from a Secret instead of the ConfigMap: with the bundled `Cluster` from the Secret the password comes from, with an external database from the Secret of `postgres.username`. The pods restart once.
- `postgres.username` only accepts `value` with the bundled `Cluster`: it owns the database.
- The CPU limits are new: `resources.limits.cpu` and `build.resources.limits.cpu` are `2`, `themes.initContainerResources.limits.cpu` is `1`, and `postgres.resources.limits.cpu` is `1`. There was no CPU limit before.
- The memory request of the build init container and of the PostgreSQL instances is `1Gi` (it was `512Mi` and `256Mi`). Check that your nodes have room for it.
- With `postgres.backup` enabled, the Barman Cloud sidecar has default resources (`postgres.backup.objectStore.instanceSidecarConfiguration.resources`).
- With `build.mode: prebuilt`, the `data` volume is an `emptyDir` limited to `build.sizeLimit` (`1Gi`).
- The Helm test pod has resource requests and limits.
- New keys: `postgres.sslMode`, `postgres.caSecretKeyRef`, `postgres.inheritedMetadata`, `serviceMonitor.relabelings` and `serviceMonitor.metricRelabelings`.

## Upgrading to v1.0.0

| Old key | New key |
|---------|---------|
| `extraEnv` | `env` |
| `extraEnvFrom` | `env` (map values are `valueFrom` objects) |
| `extraVolumes` | `volumes` |
| `extraVolumeMounts` | `volumeMounts` |
| `bootstrapAdmin.user.password.generate` | `bootstrapAdmin.user.password.value` or `bootstrapAdmin.user.password.secretKeyRef` |
| `bootstrapAdmin.client.clientSecret.generate` | `bootstrapAdmin.client.clientSecret.value` or `bootstrapAdmin.client.clientSecret.secretKeyRef` |
| `postgres.enablePDB` | removed, derived from `postgres.instances` |

Rendering fails if an old key is set. Behaviour changes:

- `generate` was removed in v1 because it needed `lookup` and random values, which change on every render without cluster access. It is back in v2.0.0, generated by the External Secrets Operator. Before upgrading to v1, set `value` or `secretKeyRef`. Keycloak created the admin account on its first start and ignores these values afterwards, so the existing account is not changed. To keep the generated value in the chart-managed Secret `<fullname>-bootstrap-admin`, read it first (`kubectl get secret <fullname>-bootstrap-admin -o jsonpath='{.data.password}' | base64 -d`, or `client-secret`) and set it as `value`, or copy it into your own Secret for `secretKeyRef`. The Secret no longer carries `helm.sh/resource-policy: keep`.
- The CloudNativePG `Cluster` creates its PodDisruptionBudgets only if `postgres.instances` is greater than 1. Previously `postgres.enablePDB` defaulted to `true`, which blocked node drains with a single instance.
- `postgres.nodeSelector` and `postgres.tolerations` are new. They are merged into the `Cluster`'s `spec.affinity`; rendering fails if `postgres.affinity.nodeSelector` or `postgres.affinity.tolerations` is set as well.
- `env` entries replace chart variables of the same name instead of adding a duplicate. `env` is also set in the build init container. `envFrom` is a new Kubernetes `envFrom` list for the Keycloak container.
- The pods carry a `checksum/secret` annotation and restart when a chart-managed Secret changes.

----------------------------------------------
Autogenerated from chart metadata using [helm-docs v1.15.1](https://github.com/norwoodj/helm-docs/releases/v1.15.1)
