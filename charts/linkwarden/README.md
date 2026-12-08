# linkwarden

![Version: 3.0.0](https://img.shields.io/badge/Version-3.0.0-informational?style=flat-square) ![Type: application](https://img.shields.io/badge/Type-application-informational?style=flat-square) ![AppVersion: 2.17.0](https://img.shields.io/badge/AppVersion-2.17.0-informational?style=flat-square)

Linkwarden, a self-hosted collaborative bookmark manager that archives web pages, with a bundled CloudNativePG database

**Homepage:** <https://linkwarden.app>

## Maintainers

| Name | Email | URL |
| ---- | ------ | --- |
| walnuss0815 | <walnuss0815@gmail.com> | <https://github.com/walnuss0815> |

## Source Code

* <https://github.com/linkwarden/linkwarden>
* <https://github.com/walnuss0815/helm-charts/tree/main/charts/linkwarden>

Linkwarden is a self-hosted collaborative bookmark manager that archives the pages you save (screenshots, PDFs, readable copies and a full page snapshot) with a headless browser. The chart runs it as a single pod with a bundled CloudNativePG database.

## Prerequisites

### Required with the default values

| Operator | Needed for | Avoid it with |
|----------|------------|---------------|
| [CloudNativePG](https://cloudnative-pg.io/) | the bundled PostgreSQL `Cluster` | `postgres.enabled: false` (external PostgreSQL) |
| [External Secrets Operator](https://external-secrets.io/) 2.8 or newer | the generated `nextauth.secret` | `nextauth.secret.value` or `nextauth.secret.secretKeyRef` (or `generate: false` together with one of them) |

### Optional

| Operator or CRDs | Needed for |
|------------------|------------|
| [Prometheus Operator](https://prometheus-operator.dev/) CRDs | `postgres.podMonitor.enabled` |
| [Barman Cloud Plugin](https://cloudnative-pg.io/plugin-barman-cloud/) | `postgres.backup` with `method: plugin` and recovery from an object store |
| [VolumeSnapshot](https://kubernetes-csi.github.io/docs/snapshot-controller.html) CRDs | `postgres.backup` with `method: volumeSnapshot` and `postgres.recovery.volumeSnapshots` |
| [Gateway API](https://gateway-api.sigs.k8s.io/) CRDs | `httpRoute.enabled` |

Other requirements:

- `nextauth.url`: the public URL of the NextAuth endpoint, e.g. `https://links.example.com/api/v1/auth`. It is required: NextAuth validates redirects and callbacks against it, so it must match the Ingress or HTTPRoute host.

## Value shapes

### Secret settings

A secret setting has the keys `generate` (only where the values table shows a generated default), `value` and `secretKeyRef` (`name` and `key`). The first one that is set wins:

1. `secretKeyRef.name`: the chart reads the key `secretKeyRef.key` of your Secret. `key` is required, `name` and `key` are rendered with `tpl`.
2. `value`: plain text, stored in a Secret the chart manages and referenced through `secretKeyRef`. It is never written into the pod spec.
3. `generate: true`: the External Secrets Operator generates a random alphanumeric value of 32 characters once and stores it in the Secret `<fullname>-<purpose>-generated` (for example `<fullname>-nextauth-secret-generated`). Read it with `kubectl get secret <fullname>-<purpose>-generated -o jsonpath='{.data.<key>}' | base64 -d`. Deleting the Secret generates a new value (rotation); the Secret survives `helm uninstall`.

If none is set, rendering fails and names the key and the three options. Prefer `secretKeyRef`: a `value` is stored in the Helm release.

### Probes

`livenessProbe`, `readinessProbe` and `startupProbe` (where the chart has them) take a Kubernetes probe object and are documented once as a whole. `null` disables a probe; an empty object (`{}`) does not, because Helm merges it into the default. Helm merges maps, so a probe type in your values is added to the default one: set the default type to `null` to replace it.

### Resources

`resources` takes the Kubernetes `resources` object. The defaults set requests and limits, with a CPU limit of whole cores (at least `1`). Set a key to `null` to remove it.

### Security contexts

`podSecurityContext` and `securityContext` take the Kubernetes security context objects. The defaults run as a non-root user with all capabilities dropped and the `RuntimeDefault` seccomp profile. Helm merges maps: set a key to `null` to remove it, or the whole value to `null`.

## Quick start

Only `nextauth.url` is required. The External Secrets Operator generates `NEXTAUTH_SECRET`, and CloudNativePG creates the database and its password:

```yaml
nextauth:
  url: https://links.example.com/api/v1/auth

ingress:
  enabled: true
  className: nginx
  hosts:
    - host: links.example.com
      paths:
        - path: /
          pathType: Prefix
  tls:
    - secretName: links-example-com-tls
      hosts:
        - links.example.com
```

Linkwarden starts after the init container `wait-for-database` sees the database, because it runs its database migrations on start. Read the generated secret with the command in the notes printed by `helm install`.

## Running Linkwarden

- One pod only: `replicaCount` above `1` fails rendering. The worker takes batches of links without a lock, so a second pod would archive the same links, and the data volume is `ReadWriteOnce`.
- The root filesystem is read-only. Linkwarden writes to the data volume (`/data/data`, the archives) and to two `emptyDir` volumes: `/tmp` (the temporary profile of the archiving browser, limited by `tmpSizeLimit`) and `/data/apps/web/.next/cache` (the Next.js image optimizer, limited by `cacheSizeLimit`). A pod that exceeds an `emptyDir` limit is evicted.
- An archived page takes about 8 MiB, so the default `2Gi` data volume holds about 250 links. Raise `persistence.data.size` before it fills up (the storage class must allow expansion).
- Memory and CPU: archiving runs a headless browser next to the web server, so the pod needs much more than the idle `0.5 GiB`. Raise the limits for many parallel archives (`ARCHIVE_TAKE_COUNT`).
- Linkwarden has no health endpoint. The probes request the start page (`/`), as the `HEALTHCHECK` of the upstream image does. The port opens only after the database migrations ran, so the `startupProbe` allows up to 5 minutes.
- The app does not use `service.port` to listen: it always listens on port `3000`. `service.port` is only the port of the Service.
- Other settings (SMTP, OAuth and OIDC providers, S3 storage, AI tagging, Meilisearch) are not chart keys: set them in `env`, with `valueFrom` for credentials, or in `envFrom`. See the [Linkwarden configuration](https://docs.linkwarden.app/self-hosting/environment-variables).

```yaml
env:
  NEXT_PUBLIC_EMAIL_PROVIDER: "true"
  EMAIL_FROM: links@example.com
  BASE_URL: https://links.example.com
  EMAIL_SERVER:
    secretKeyRef:
      name: linkwarden-smtp
      key: url
```

## Database

### Retention

The chart sets no retention policy: deleting the release or the `Cluster` deletes the PVCs of the database. To keep the `Cluster` when the release is uninstalled, annotate it through `postgres.annotations`:

```yaml
postgres:
  annotations:
    helm.sh/resource-policy: keep
```

The PVCs belong to the Cluster and stay with it. Reinstalling under the same release name and namespace adopts the Cluster again. GitOps tools have their own annotations for the same purpose, e.g. Argo CD's `argocd.argoproj.io/sync-options: Delete=false`. The same holds for the data volume (`persistence.data.annotations`).

- The annotation does not protect against auto-prune when the Cluster disappears from the rendered manifests (e.g. `postgres.enabled: false`). Add the prune protection of your GitOps tool (for Argo CD `argocd.argoproj.io/sync-options: Prune=false`) through `postgres.annotations`.
- A kept `Cluster` keeps running, but the `ScheduledBackup` is deleted with the release, and so is the `ObjectStore` if the chart created it (`postgres.backup.objectStore.create`). While WAL archiving is enabled (`postgres.backup.enabled` with `method: plugin`, or with an object store for `method: volumeSnapshot`), the kept `Cluster` still archives into that deleted `ObjectStore`. Every attempt fails, and PostgreSQL keeps the WAL files on the database volume until it is full. To avoid this, set `postgres.backup.enabled: false` and upgrade before uninstalling, or archive into an `ObjectStore` managed outside the release (`postgres.backup.objectStore.create: false` and `postgres.backup.objectStore.name`). Otherwise reinstall or delete the kept `Cluster` promptly.
- Delete the Cluster manually when it is no longer needed: `kubectl delete cluster.postgresql.cnpg.io <fullname>-postgresql`.

### Bundled CloudNativePG cluster

By default the chart creates the CloudNativePG `Cluster` `<fullname>-postgresql`, and Linkwarden connects to its read-write Service `<fullname>-postgresql-rw`. The init container `wait-for-database` waits until the database accepts connections.

The connection is encrypted and the server certificate is verified against the CNPG CA (Secret `<fullname>-postgresql-ca`, mounted at `/etc/linkwarden/db-ca`; `postgres.sslMode` empty, i.e. `verify-full`). The database user `postgres.username` owns the database, so only `value` is supported.

The chart sets `DATABASE_HOST`, `DATABASE_PORT`, `DATABASE_NAME`, `DATABASE_USER` and `DATABASE_PASSWORD`, and builds `DATABASE_URL` from them (Linkwarden only reads `DATABASE_URL`). The database password comes from, in this order:

1. `postgres.bootstrapSecretOverride`: an existing Secret with `username` and `password`,
2. `postgres.password.secretKeyRef`: an existing Secret with `username` and `password` (`key` must be `password`),
3. `postgres.password.value`: stored in the Secret `<fullname>-postgresql-credentials`,
4. otherwise the Secret `<fullname>-postgresql-app` generated by CloudNativePG.

The user name and the password must be URL-safe: Kubernetes composes `DATABASE_URL` as `postgresql://$(DATABASE_USER):$(DATABASE_PASSWORD)@$(DATABASE_HOST):$(DATABASE_PORT)/$(DATABASE_NAME)` and cannot percent-encode them, so a character such as `@`, `:`, `/`, `?`, `#` or `%` breaks the URL (Prisma reports an invalid port number). Use letters and digits. The password CloudNativePG generates has no symbols.

The PostgreSQL major version is pinned by `postgres.image.tag`. Changing it starts a CNPG major upgrade.

### External database

```yaml
postgres:
  enabled: false
  host: postgres.example.com
  database: linkwarden
  username:
    value: linkwarden
  password:
    secretKeyRef:
      name: linkwarden-db
      key: password
  sslMode: verify-full
  caSecretKeyRef:
    name: postgres-ca
    key: ca.crt
```

`postgres.username` is a secret setting too: with an external database, `secretKeyRef` reads the user name from a Secret, independently of the source of the password.

To pass a complete connection URL instead, set `postgres.enabled: false` and `DATABASE_URL` in `env`. The chart then sets no `DATABASE_*` variables, mounts no CA and starts no `wait-for-database` init container, and `postgres.host` and `postgres.password` are not required (`postgres.sslMode` is ignored: put the TLS parameters into the URL):

```yaml
postgres:
  enabled: false
env:
  DATABASE_URL:
    secretKeyRef:
      name: linkwarden-db
      key: url
```

A `DATABASE_URL` from `envFrom` is not detected: the chart's own `DATABASE_URL` takes precedence over it. Use `env` instead.

### TLS

`postgres.sslMode` takes the libpq values. Linkwarden uses Prisma 6, which only knows `sslmode=disable`, `prefer` and `require` and silently treats every other value, including `verify-ca` and `verify-full`, as `prefer`: an encrypted but unverified connection. The chart therefore never passes `verify-*` through. It verifies the certificate with the Prisma parameters `sslaccept=strict` and `sslcert`:

| `postgres.sslMode` | Bundled `Cluster` | External database | Query of `DATABASE_URL` |
|--------------------|-------------------|-------------------|-------------------------|
| empty (default) | `verify-full` against the CNPG CA | `require` | as below |
| `disable` | as set | as set | `?sslmode=disable` |
| `allow` | as set | as set | `?sslmode=prefer`: Prisma has no `allow` |
| `prefer` | as set | as set | `?sslmode=prefer` |
| `require` | as set | as set | `?sslmode=require`: encrypted, not verified |
| `verify-ca` | verifies the CA and the host name | as set; `caSecretKeyRef` is required | `?sslmode=require&sslaccept=strict&sslcert=/etc/linkwarden/db-ca/ca.crt` |
| `verify-full` | verifies the CA and the host name | as set; `caSecretKeyRef`, or a publicly trusted certificate | the same; without a CA `?sslmode=require&sslaccept=strict` (system certificates) |

Prisma always checks the host name when it verifies the certificate, so `verify-ca` is as strict as `verify-full`: a certificate without a matching subject alternative name needs `require`. An external database without TLS needs `postgres.sslMode: disable`.

### Backups and recovery

Physical backups use the CNPG `ScheduledBackup`:

- `postgres.backup.method: plugin` stores base backups and the WAL archive in object storage through the Barman Cloud Plugin, which enables point-in-time recovery. The chart creates the `ObjectStore` from `postgres.backup.objectStore.configuration`.
- `postgres.backup.method: volumeSnapshot` uses CSI volume snapshots (`postgres.backup.volumeSnapshot.className`). Add an `ObjectStore` configuration to archive WAL files as well.

Example with S3-compatible storage:

```yaml
postgres:
  backup:
    enabled: true
    objectStore:
      configuration:
        destinationPath: s3://backups/linkwarden
        endpointURL: https://s3.example.com
        s3Credentials:
          accessKeyId:
            name: linkwarden-backup-s3
            key: ACCESS_KEY_ID
          secretAccessKey:
            name: linkwarden-backup-s3
            key: ACCESS_SECRET_KEY
        wal:
          compression: gzip
```

To restore, the CNPG cluster must be created again: delete the existing `Cluster` (`kubectl delete cluster.postgresql.cnpg.io <fullname>-postgresql`; its PVCs go with it), which an uninstall alone does not do if it is annotated with `helm.sh/resource-policy: keep` (see [Retention](#retention)). Then install with `postgres.recovery` enabled. A WAL archive must start empty, so the restored cluster has to archive into a new folder:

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

The database holds the links, users and settings; the archived files are in the data volume (`persistence.data`) and need their own backup. Test the restore regularly.

## Values

### General

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| replicaCount | int | `1` | Number of pod replicas. Must be `1`: the worker has no lock on the links it archives, and the data volume is `ReadWriteOnce` |
| image.repository | string | `"ghcr.io/linkwarden/linkwarden"` | Container image repository |
| image.pullPolicy | string | `"IfNotPresent"` | Image pull policy |
| image.tag | string | `""` | Image tag. Defaults to the chart's `appVersion` if not set, prefixed with `v` |
| imagePullSecrets | list | `[]` | Secrets for pulling images from a private registry |
| nameOverride | string | `""` | Override the chart name |
| fullnameOverride | string | `""` | Override the full resource name |
| serviceAccount.create | bool | `true` | Specifies whether a service account should be created |
| serviceAccount.automount | bool | `false` | Automatically mount the service account's API credentials. Linkwarden does not need access to the Kubernetes API |
| serviceAccount.annotations | object | `{}` | Annotations to add to the service account |
| serviceAccount.name | string | `""` | Name of the service account to use. If not set and `create` is `true`, a name is generated using the fullname template |
| podAnnotations | object | `{}` | Annotations to add to the pod |
| podLabels | object | `{}` | Labels to add to the pod |

### Security

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| podSecurityContext | object | `{"fsGroup":1000,"fsGroupChangePolicy":"OnRootMismatch"}` | Pod-level security context. See [Value shapes](#value-shapes) |
| securityContext | object | `{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]},"readOnlyRootFilesystem":true,"runAsGroup":1000,"runAsNonRoot":true,"runAsUser":1000,"seccompProfile":{"type":"RuntimeDefault"}}` | Container-level security context. Also used by the `wait-for-database` init container. The root filesystem is read-only: Linkwarden writes to `/tmp`, `/data/apps/web/.next/cache` and the data volume only. See [Value shapes](#value-shapes) |

### Networking

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| service.type | string | `"ClusterIP"` | Kubernetes Service type |
| service.annotations | object | `{}` | Annotations to add to the Service |
| service.port | int | `3000` | Service port. Linkwarden listens on port `3000` in the container, whatever this is |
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
| resources | object | `{"limits":{"cpu":"4","memory":"3Gi"},"requests":{"cpu":"100m","memory":"768Mi"}}` | CPU and memory requests and limits of the container. Measured with Docker under these settings: 0.47 GiB right after the start, 0.55-0.7 GiB when idle after archiving, a peak of 1.9 GiB (cgroup `memory.peak`, includes page cache) while archiving 16 links in two rounds, and up to 3.8 of 4 CPUs. The archiving browser sets the peak: raise the limits for more parallel archives (`ARCHIVE_TAKE_COUNT`) or very large pages. See [Value shapes](#value-shapes) |
| startupProbe | object | `{"failureThreshold":60,"httpGet":{"path":"/","port":"http"},"periodSeconds":5}` | Startup probe configuration. `null` disables the probe. The port opens only after the database migrations ran, which takes longer after an upgrade than on a restart. See [Value shapes](#value-shapes) |
| livenessProbe | object | `{"httpGet":{"path":"/","port":"http"}}` | Liveness probe configuration. `null` disables the probe. Linkwarden has no health endpoint: the probe requests the start page, as the upstream image's `HEALTHCHECK` does. See [Value shapes](#value-shapes) |
| readinessProbe | object | `{"httpGet":{"path":"/","port":"http"}}` | Readiness probe configuration. `null` disables the probe. See [Value shapes](#value-shapes) |

### Environment

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| env | object | `{}` | Additional environment variables as a map of variable name to a value, or to a Kubernetes `valueFrom` object, e.g. `MY_SECRET: {secretKeyRef: {name: my-secret, key: my-key}}`. An entry replaces the chart's variable of the same name. `DATABASE_URL` is only allowed with `postgres.enabled: false` |
| envFrom | list | `[]` | Additional environment variables from ConfigMaps or Secrets, using the Kubernetes `envFrom` list syntax |

### Storage

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| persistence.data.enabled | bool | `true` | Create a PersistentVolumeClaim for this volume. If `false` and `existingClaim` is not set, an `emptyDir` is used. Mounted at `/data/data`, it holds the archived pages, screenshots and uploads |
| persistence.data.existingClaim | string | `""` | Name of an existing PersistentVolumeClaim to use instead of creating one. Rendered with `tpl` |
| persistence.data.annotations | object | `{}` | Annotations to add to the PersistentVolumeClaim, e.g. `helm.sh/resource-policy: keep` to keep it when the release is uninstalled |
| persistence.data.labels | object | `{}` | Labels to add to the PersistentVolumeClaim |
| persistence.data.storageClass | string | `""` | Storage class of the PersistentVolumeClaim. Empty omits the field, `-` sets `storageClassName: ""` |
| persistence.data.accessModes | list | `["ReadWriteOnce"]` | Access modes of the PersistentVolumeClaim |
| persistence.data.size | string | `"2Gi"` | Size of the PersistentVolumeClaim. An archived page takes about `8Mi`, so `2Gi` holds about 250 links |
| persistence.data.sizeLimit | string | `"2Gi"` | Size limit of the `emptyDir` used if `enabled` is `false` and `existingClaim` is not set |
| tmpSizeLimit | string | `"512Mi"` | Size limit of the `emptyDir` mounted at `/tmp`. Empty for no limit. It holds the temporary profile of the archiving browser |
| cacheSizeLimit | string | `"256Mi"` | Size limit of the `emptyDir` mounted at `/data/apps/web/.next/cache`, the cache of the Next.js image optimizer. Empty for no limit |
| volumes | list | `[]` | Additional volumes, using the Kubernetes `volumes` syntax |
| volumeMounts | list | `[]` | Additional volume mounts, using the Kubernetes `volumeMounts` syntax |

### Database

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| postgres.enabled | bool | `true` | Deploy a bundled CloudNativePG `Cluster`. If `false`, an external database configured with the keys below is used |
| postgres.annotations | object | `{}` | Annotations to add to the CNPG Cluster, e.g. `helm.sh/resource-policy: keep` to keep it when the release is uninstalled |
| postgres.inheritedMetadata | object | `{}` | Labels and annotations that CloudNativePG propagates to the resources it creates, in the CNPG `inheritedMetadata` format (`labels`, `annotations`) |
| postgres.host | string | `""` | Host of the external database. Ignored if `enabled` is `true`. Required if `enabled` is `false`, unless `env.DATABASE_URL` is set |
| postgres.port | int | `5432` | Port of the external database |
| postgres.username | object | `linkwarden` | Database user (`DATABASE_USER`). Owns the database in the CNPG cluster, so only `value` is supported with the bundled `Cluster`. Must be URL-safe, because the chart builds `DATABASE_URL` from it. See [Value shapes](#value-shapes) |
| postgres.database | string | `"linkwarden"` | Name of the database |
| postgres.password | object | not set | Database password (`DATABASE_PASSWORD`). Required for an external database; optional for the bundled `Cluster`, which generates one if not set (CloudNativePG stores it in the `<fullname>-postgresql-app` Secret). With the bundled `Cluster`, a `secretKeyRef` Secret also bootstraps the database: it must be of type `kubernetes.io/basic-auth` with the keys `username` (equal to `postgres.username.value`) and `password`, so `key` must be `password`. Must be URL-safe, because the chart builds `DATABASE_URL` from it. See [Value shapes](#value-shapes) |
| postgres.sslMode | string | `""` | TLS mode of the database connection, one of the libpq `sslmode` values `disable`, `allow`, `prefer`, `require`, `verify-ca` and `verify-full`. Empty uses `verify-full` with the bundled cluster and `require` with an external database. Set `disable` for an external database without TLS. Prisma knows fewer modes: see the README for the mapping |
| postgres.caSecretKeyRef | object | `{"key":"","name":""}` | Secret with the CA certificate (PEM) of the database server, as `name` and `key` (default `ca.crt`). Empty uses the CNPG CA Secret `<fullname>-postgresql-ca` with the bundled cluster. Required for `verify-ca` with an external database; `verify-full` without it needs a publicly trusted certificate |
| postgres.bootstrapSecretOverride | string | `""` | Name of an existing Secret of type `kubernetes.io/basic-auth` with `username` and `password` keys, used to bootstrap the CNPG cluster and as the Linkwarden database password. Takes precedence over `password` |
| postgres.image.repository | string | `"ghcr.io/cloudnative-pg/postgresql"` | PostgreSQL image repository of the CNPG cluster instances and the `wait-for-database` init container |
| postgres.image.tag | string | `"18.7-standard-trixie"` | PostgreSQL image tag. Changing the major version triggers a CNPG major upgrade |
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
| postgres.storage.size | string | `"8Gi"` | Storage size of each instance of the bundled `Cluster` |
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

### Scheduling

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| nodeSelector | object | `{}` | Node labels for pod assignment |
| tolerations | list | `[]` | Tolerations for pod assignment |
| affinity | object | `{}` | Affinity rules for pod assignment |
| topologySpreadConstraints | list | `[]` | Topology spread constraints for pod assignment. The list is rendered with `tpl` |
| priorityClassName | string | `""` | Priority class name of the pod |
| terminationGracePeriodSeconds | int | `30` | Seconds the pod gets to shut down before it is killed |

### Extras

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| initContainers | list | `[]` | Additional init containers, using the Kubernetes `initContainers` syntax. The list is rendered with `tpl`. They run before the chart's `wait-for-database` init container |
| extraManifests | list | `[]` | Extra Kubernetes manifests to deploy alongside the chart. Each entry is a string or a map and is rendered with `tpl` |

### Application

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| nextauth.url | string | `""` | Public URL of the NextAuth API endpoint (`NEXTAUTH_URL`), e.g. `https://links.example.com/api/v1/auth`. Required. NextAuth uses it for redirect and callback validation, so it must be the externally reachable URL, matching the Ingress or HTTPRoute host |
| nextauth.secret | object | generated | NextAuth session-signing secret (`NEXTAUTH_SECRET`). It also signs the links of preserved files and the email verification codes, so changing it signs every user out. A generated secret is created once and kept; delete its Secret to rotate it. See [Value shapes](#value-shapes) |
| auth.disableRegistration | bool | `false` | Disable new user registration (`NEXT_PUBLIC_DISABLE_REGISTRATION`) |

## Upgrading to v3.0.0

Before upgrading, keep the data volume and the database. `persistence.data.keep` and `postgres.keep` were `true` by default and set `helm.sh/resource-policy: keep` on the PersistentVolumeClaim and on the CloudNativePG `Cluster`. Both keys are removed, so the next upgrade drops the annotations, and `helm uninstall` (or an Argo CD prune) would delete the archives, the database and its PVCs. To keep the old behaviour, set both in your values before you upgrade:

```yaml
persistence:
  data:
    annotations:
      helm.sh/resource-policy: keep
postgres:
  annotations:
    helm.sh/resource-policy: keep
```

The `Cluster` spec changes (resources, see below), so CloudNativePG restarts the database instance once: with `postgres.instances: 1` the database is unavailable for a short time. Take a backup first if the data matters.

| Old key | New key |
|---------|---------|
| `persistence.data.keep: true` | `persistence.data.annotations: {helm.sh/resource-policy: keep}` |
| `postgres.keep: true` | `postgres.annotations: {helm.sh/resource-policy: keep}` |
| `postgres.username: linkwarden` | `postgres.username.value: linkwarden` (a secret setting; with the bundled `Cluster` only `value`) |

The values are now validated by `values.schema.json`: rendering fails for removed keys such as `persistence.data.keep`, for the keys of version 1 (`database`, `postgres.secret`, `postgres.persistence`, `postgres.service`), for unknown keys and for wrong types, for example `postgres.username: linkwarden` (use `postgres.username.value`). Quote numbers in string fields, e.g. a secret `value: "12345"`; `postgres.port` must be a number. The PVC name `<fullname>-data`, its size and access modes, the Secret names, the `Cluster` name `<fullname>-postgresql` and `postgres.storage.size` are unchanged. Names of resources new in this version: `<fullname>-nextauth-secret-generated` (`Password`, `ExternalSecret` and the generated Secret, only if you set neither `value` nor `secretKeyRef`).

Behaviour changes:

- `nextauth.url` is required and has no default (it was `http://localhost:3000/api/v1/auth`, which is wrong behind any Ingress). Rendering fails without it.
- `nextauth.secret.generate` is `true`: if neither `value` nor `secretKeyRef` is set, the External Secrets Operator generates `NEXTAUTH_SECRET` (see [Prerequisites](#prerequisites)). The secret was required before, so existing releases set one and nothing changes for them.
- `replicaCount` above `1` fails rendering (see [Running Linkwarden](#running-linkwarden)).
- `postgres.sslMode` is new. Empty means `verify-full` with the bundled `Cluster`: Linkwarden now verifies the server certificate and host name against the CNPG CA (Prisma's default was `prefer`: encrypted, not verified), and the Secret `<fullname>-postgresql-ca` is mounted at `/etc/linkwarden/db-ca`. With an external database, empty means `require`, which fails if the server has no TLS: set `postgres.sslMode: disable` for it. See [TLS](#tls) for the mapping to Prisma.
- `DATABASE_URL` carries query parameters, and `DATABASE_USER` comes from a Secret instead of a plain value: with the bundled `Cluster` from the Secret the password comes from, with an external database from the Secret of `postgres.username`. The pods restart once. The user name and the password must be URL-safe (see [Bundled CloudNativePG cluster](#bundled-cloudnativepg-cluster)).
- `resources` of Linkwarden are requests of `100m` CPU and `768Mi` memory (they were `512Mi`) and limits of `4` CPU and `3Gi` memory (the limit was `1Gi`, below the memory an archiving run needs: the pod could be OOM-killed). The default limits need nodes that can fit them.
- CPU limits are new on the init container `wait-for-database` (`1`), the test pod (`1`) and the PostgreSQL instances (`postgres.resources`: `1`). The memory request of the PostgreSQL instances is `1Gi` (it was `256Mi`) and equals their limit. The Barman Cloud sidecar has default resources (`postgres.backup.objectStore.instanceSidecarConfiguration.resources`).
- The probes: `null` (not `{}`) disables a probe, and the `startupProbe` replaces `initialDelaySeconds`, which is gone from the liveness and readiness probes.
- The pod sets `automountServiceAccountToken` from `serviceAccount.automount` (default `false`). With `serviceAccount.create: false` the pod no longer mounts the token of the `default` service account.
- `/tmp` is limited to `tmpSizeLimit` (`512Mi`), and `/data/apps/web/.next/cache` is a new `emptyDir` limited to `cacheSizeLimit` (`256Mi`). A pod that exceeds an `emptyDir` limit is evicted.
- The container port is always `3000`; `service.port` only changes the port of the Service (before, a `service.port` other than `3000` broke the pod).
- The environment variables `UID` and `GID` are gone: Linkwarden never read them.
- `httpRoute.hostnames` are rendered with `tpl`.
- The test pod uses `busybox` `1.38.0` with resource limits and a read-only root filesystem.
- New keys: `tmpSizeLimit`, `cacheSizeLimit`, `service.annotations`, `initContainers`, `topologySpreadConstraints`, `priorityClassName`, `terminationGracePeriodSeconds`, `startupProbe`, `persistence.data.labels`, `persistence.data.sizeLimit`, `postgres.inheritedMetadata`, `postgres.sslMode` and `postgres.caSecretKeyRef`.

## Upgrading to v2.0.0

Before upgrading:

1. Values that only set `postgres.enabled: true` pass every check and render a new, empty CloudNativePG database: nothing stops the upgrade, so dump the old database first (see below).
2. A `DATABASE_URL` provided through `envFrom` is not detected and would be overridden by the chart's own: remove it, or set `postgres.enabled: false` and move it to `env`.
3. If you used the bundled PostgreSQL (`postgres.enabled: true`), run `pg_dump` against it: the new database starts empty.
4. With Argo CD auto-prune, the old database and its PVC can be deleted in the same sync that creates the new `Cluster`, so take the dump first.

The bundled PostgreSQL subchart is replaced by a CloudNativePG `Cluster`, which requires the [CloudNativePG operator](https://cloudnative-pg.io/). The new `Cluster` does not take over the data of the old subchart. Dump the old database, then restore it into the new cluster after the upgrade. The dump uses the user and database of the old subchart:

```bash
# Before upgrading: dump the old database
kubectl exec -n <namespace> deployment/<release>-postgres -- sh -c 'pg_dump -U "$POSTGRES_USER" -Fc "$POSTGRES_DB"' > linkwarden.dump
# Upgrade, then stop Linkwarden so it does not write during the restore
kubectl scale -n <namespace> deployment/<fullname> --replicas=0
kubectl exec -i -n <namespace> <fullname>-postgresql-1 -- pg_restore -U postgres -d linkwarden --clean --if-exists --no-owner --role=linkwarden < linkwarden.dump
kubectl scale -n <namespace> deployment/<fullname> --replicas=1
```

| Old key | New key |
|---------|---------|
| `database.enabled` | `postgres.enabled: false` |
| `database.host` | `postgres.host` |
| `database.port` | `postgres.port` |
| `database.name` | `postgres.database` |
| `database.username` | `postgres.username` (plain value) |
| `database.password` | `postgres.password` |
| `database.url` | `env.DATABASE_URL` with `postgres.enabled: false` |
| `postgres.secret.*` | `postgres.password` or `postgres.bootstrapSecretOverride` |
| `postgres.persistence.*` | `postgres.storage` |
| `postgres.service.*` | removed: the `Cluster` serves the database as `<fullname>-postgresql-rw` |
| `postgres.initdb.<script file>` | `postgres.initdb.postInitApplicationSQL` |

Rendering fails if an old key is set, or if `env.DATABASE_URL` is set while `postgres.enabled` is `true`. Behaviour changes:

- `postgres.enabled` now defaults to `true` and deploys a CloudNativePG `Cluster` `<fullname>-postgresql` (8Gi). An init container `wait-for-database` waits for the database before Linkwarden starts.
- `nextauth.secret.value` is stored in the Secret `<fullname>` (key `nextauth-secret`) and referenced through `secretKeyRef`, no longer written into the pod spec. The pod restarts when it changes. A `secretKeyRef.name` without `key` fails rendering.
- `serviceAccount.automount` is now `false`.
- `resources` now defaults to requests of `100m` CPU and `512Mi` memory and a memory limit of `1Gi`.
- `persistence.data` gains `enabled` and `existingClaim`. `enabled: false` mounts an `emptyDir`. The default is `true`, and the PVC name, size and access modes are unchanged.
- `env` entries may be `valueFrom` objects, and an entry replaces the chart's variable of the same name instead of adding a duplicate. `volumes` and `volumeMounts` are new.

----------------------------------------------
Autogenerated from chart metadata using [helm-docs v1.15.1](https://github.com/norwoodj/helm-docs/releases/v1.15.1)
