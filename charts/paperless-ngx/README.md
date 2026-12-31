# paperless-ngx

![Version: 8.0.0](https://img.shields.io/badge/Version-8.0.0-informational?style=flat-square) ![Type: application](https://img.shields.io/badge/Type-application-informational?style=flat-square) ![AppVersion: 3.6.3](https://img.shields.io/badge/AppVersion-3.6.3-informational?style=flat-square)

A Helm chart for Paperless-ngx, the document management system that scans, indexes and archives your paper documents

**Homepage:** <https://docs.paperless-ngx.com>

## Maintainers

| Name | Email | URL |
| ---- | ------ | --- |
| walnuss0815 | <walnuss0815@gmail.com> | <https://github.com/walnuss0815> |

## Source Code

* <https://github.com/paperless-ngx/paperless-ngx>
* <https://github.com/walnuss0815/helm-charts/tree/main/charts/paperless-ngx>

## Requirements

| Repository | Name | Version |
|------------|------|---------|
| https://valkey.io/valkey-helm/ | valkey | 1.1.1 |
| https://walnuss0815.github.io/helm-charts | gotenberg | 1.0.1 |
| https://walnuss0815.github.io/helm-charts | embeddings(text-embeddings-inference) | 2.0.3 |
| https://walnuss0815.github.io/helm-charts | tika | 1.0.1 |
| https://walnuss0815.github.io/helm-charts | webdav | 4.0.2 |

Paperless-ngx scans, indexes and archives your paper documents. The chart runs it as a single pod with a bundled CloudNativePG database and Valkey, and the subcharts Apache Tika and Gotenberg for Office documents and emails. WebDAV for dropping documents into the consumption folder and a Text Embeddings Inference server for the AI features are optional subcharts.

## Prerequisites

### Required with the default values

| Operator | Needed for | Avoid it with |
|----------|------------|---------------|
| [CloudNativePG](https://cloudnative-pg.io/) | the bundled PostgreSQL `Cluster` | `postgres.enabled: false` (SQLite on the data volume, or an external PostgreSQL with `postgres.host`) |
| [External Secrets Operator](https://external-secrets.io/) 2.8 or newer | the generated `secretKey` and `redis.password`, and, if enabled, the generated `webdav.user.password` and `embeddings.auth.apiKey` | `secretKey.value` or `secretKey.secretKeyRef` and `redis.password.value` or `redis.password.secretKeyRef` (or `generate: false` together with one of them), or an external `redis.host`; for the subcharts their `value` or `secretKeyRef` |

### Optional

| Operator or CRDs | Needed for |
|------------------|------------|
| [Prometheus Operator](https://prometheus-operator.dev/) CRDs | `postgres.podMonitor.enabled` |
| [Barman Cloud Plugin](https://cloudnative-pg.io/plugin-barman-cloud/) | `postgres.backup` with `method: plugin` and recovery from an object store |
| [VolumeSnapshot](https://kubernetes-csi.github.io/docs/snapshot-controller.html) CRDs | `postgres.backup` with `method: volumeSnapshot` and `postgres.recovery.volumeSnapshots` |
| [Gateway API](https://gateway-api.sigs.k8s.io/) CRDs | `httpRoute.enabled` |

Other requirements:

- `url`: the public URL of Paperless-ngx, e.g. `https://paperless.example.com`. It is required: Django checks the origin of every form submission against it, so it must match the Ingress or HTTPRoute host.
- Memory: the default install requests about 4.6 GiB (Paperless-ngx `1Gi`, Tika `2Gi`, PostgreSQL `1Gi`, Gotenberg `512Mi`, Valkey `128Mi`), or 3.6 GiB without the bundled PostgreSQL (`postgres.enabled: false`). WebDAV and the embeddings server add their own requests.

## Value shapes

### Secret settings

A secret setting has the keys `generate` (only where the values table shows a generated default), `value` and `secretKeyRef` (`name` and `key`). The first one that is set wins:

1. `secretKeyRef.name`: the chart reads the key `secretKeyRef.key` of your Secret. `key` is required, `name` and `key` are rendered with `tpl`.
2. `value`: plain text, stored in a Secret the chart manages and referenced through `secretKeyRef`. It is never written into the pod spec.
3. `generate: true`: the External Secrets Operator generates a random alphanumeric value of 32 characters once and stores it in the Secret `<fullname>-<purpose>` (for example `<fullname>-secret-key`). Read it with `kubectl get secret <fullname>-<purpose> -o jsonpath='{.data.<key>}' | base64 -d`. Deleting the Secret generates a new value (rotation); the Secret survives `helm uninstall`.

If none is set, rendering fails and names the key and the three options. Prefer `secretKeyRef`: a `value` is stored in the Helm release.

### Probes

`livenessProbe`, `readinessProbe` and `startupProbe` (where the chart has them) take a Kubernetes probe object and are documented once as a whole. `null` disables a probe; an empty object (`{}`) does not, because Helm merges it into the default. Helm merges maps, so a probe type in your values is added to the default one: set the default type to `null` to replace it. Helm replaces lists: if you set `httpHeaders` on a probe, include `Host: localhost`, otherwise the probe gets `400`.

### Resources

`resources` takes the Kubernetes `resources` object. The defaults set requests and limits, with a CPU limit of whole cores (at least `1`). Set a key to `null` to remove it.

### Security contexts

`podSecurityContext` and `securityContext` take the Kubernetes security context objects. The defaults run as a non-root user with all capabilities dropped and the `RuntimeDefault` seccomp profile. Helm merges maps: set a key to `null` to remove it, or the whole value to `null`.

## Quick start

Only `url` is required. The External Secrets Operator generates `PAPERLESS_SECRET_KEY` and the Valkey password, and CloudNativePG creates the database and its password:

```yaml
url: https://paperless.example.com

ingress:
  enabled: true
  className: nginx
  hosts:
    - host: paperless.example.com
      paths:
        - path: /
          pathType: Prefix
  tls:
    - secretName: paperless-example-com-tls
      hosts:
        - paperless.example.com
```

Paperless-ngx has no default user. Create the first one after the pod is ready:

```bash
kubectl exec -it deployment/<fullname> -- createsuperuser
```

## Running Paperless-ngx

- One pod only: `replicaCount` above `1` fails rendering. The consumer watches the consumption folder, the task scheduler runs its schedules and SQLite (if used) locks its file once per pod. The volumes are `ReadWriteOnce`, so the Deployment uses the `Recreate` strategy.
- The root filesystem is read-only. Paperless-ngx writes to the volumes below `/volumes` and to two `emptyDir` volumes: `/run` (s6-overlay, `64Mi`) and `/tmp` (scratch files of the consumer and OCR, and the model of `ai.llm.embedding.backend: huggingface`, limited by `tmpSizeLimit`). A pod that exceeds an `emptyDir` limit is evicted.
- The container runs as UID `1000` without root, so `PAPERLESS_OCR_LANGUAGES` cannot install OCR languages at start. The image includes `eng`, `deu`, `fra`, `ita` and `spa`; for other languages build an image on top of it.
- OCR threads: Python counts the CPUs of the node, not the CPU limit of the container, so Paperless-ngx would start as many OCR threads as the node has cores. The chart sets `PAPERLESS_THREADS_PER_WORKER` from `resources.limits.cpu`. Set it in `env` to override it, together with `PAPERLESS_TASK_WORKERS` and `PAPERLESS_WEBSERVER_WORKERS` (both default to `1`); keep task workers × threads at or below the CPU limit.
- Paperless-ngx has no health endpoint. The probes request the login page `/accounts/login/`, which answers `200` without authentication. The probes send `Host: localhost`, because Paperless-ngx rejects other host names, see `PAPERLESS_ALLOWED_HOSTS` in [Upgrading to v6.0.0](#upgrading-to-v600). The port opens only after the database migrations ran (33-47 s measured), so the `startupProbe` allows up to 10 minutes for upgrades with long migrations.
- The app always listens on port `8000`; `service.port` is only the port of the Service.
- Every setting of the [Paperless-ngx configuration](https://docs.paperless-ngx.com/configuration/) that is not a chart key goes into `env`, with `valueFrom` for credentials, or into `envFrom`. An `env` entry replaces the chart's variable of the same name.

## Database

Paperless-ngx uses one of three databases:

| `postgres.enabled` | `postgres.host` | Database |
|--------------------|-----------------|----------|
| `true` (default) | ignored | the bundled CloudNativePG `Cluster` `<fullname>-postgresql` |
| `false` | set | an external PostgreSQL |
| `false` | empty | SQLite in the data volume (`/volumes/data/db.sqlite3`) |

SQLite needs no operator and suits small single-user installations. Its data volume must never be `ReadWriteMany`: rendering fails for that, because SQLite locks do not work across nodes. Setting `postgres.password` or `postgres.bootstrapSecretOverride` without `postgres.host` fails too, so a forgotten host does not silently switch to SQLite. MariaDB is not a chart option: with `postgres.enabled: false` and no host, set `PAPERLESS_DBENGINE: mariadb` and the other `PAPERLESS_DB*` variables in `env`.

The chart sets `PAPERLESS_DBENGINE`, `PAPERLESS_DBHOST`, `PAPERLESS_DBPORT`, `PAPERLESS_DBNAME`, `PAPERLESS_DBUSER`, `PAPERLESS_DBPASS` and `PAPERLESS_DB_OPTIONS` for PostgreSQL. Paperless-ngx waits for the database at start, so there is no init container.

### Bundled CloudNativePG cluster

By default the chart creates the CloudNativePG `Cluster` `<fullname>-postgresql`, and Paperless-ngx connects to its read-write Service `<fullname>-postgresql-rw`. The connection is encrypted and the server certificate is verified against the CNPG CA (Secret `<fullname>-postgresql-ca`, mounted at `/etc/paperless-ngx/db-ca`; `postgres.sslMode` empty, i.e. `verify-full`). The database user `postgres.username` owns the database, so only `value` is supported.

The database password comes from, in this order:

1. `postgres.bootstrapSecretOverride`: an existing Secret with `username` and `password`,
2. `postgres.password.secretKeyRef`: an existing Secret with `username` and `password` (`key` must be `password`),
3. `postgres.password.value`: stored in the Secret `<fullname>-postgresql-credentials`,
4. otherwise the Secret `<fullname>-postgresql-app` generated by CloudNativePG.

The PostgreSQL major version is pinned by `postgres.image.tag`. Changing it starts a CNPG major upgrade.

### External database

```yaml
postgres:
  enabled: false
  host: postgres.example.com
  database: paperless
  username:
    value: paperless
  password:
    secretKeyRef:
      name: paperless-db
      key: password
  sslMode: verify-full
  caSecretKeyRef:
    name: postgres-ca
    key: ca.crt
```

`postgres.username` is a secret setting too: with an external database, `secretKeyRef` reads the user name from a Secret, independently of the source of the password.

### TLS

`postgres.sslMode` takes the libpq `sslmode` values; Paperless-ngx uses psycopg on libpq, which supports all six. The chart passes them as `PAPERLESS_DB_OPTIONS` (the `PAPERLESS_DBSSLMODE` and `PAPERLESS_DBSSLROOTCERT` variables are deprecated since Paperless-ngx 3.0):

| `postgres.sslMode` | `PAPERLESS_DB_OPTIONS` |
|--------------------|------------------------|
| empty, bundled `Cluster` | `sslmode=verify-full,sslrootcert=/etc/paperless-ngx/db-ca/ca.crt` |
| empty, external database | `sslmode=require` |
| `disable`, `allow`, `prefer`, `require` | `sslmode=<mode>` |
| `verify-ca`, `verify-full` with a CA (bundled, or `caSecretKeyRef`) | `sslmode=<mode>,sslrootcert=/etc/paperless-ngx/db-ca/ca.crt` |
| `verify-full` external without `caSecretKeyRef` | `sslmode=verify-full,sslrootcert=system` (the public CAs of the image) |

`verify-ca` with an external database requires `caSecretKeyRef`. An external database without TLS needs `postgres.sslMode: disable`. To add other options, e.g. a connection pool, set `PAPERLESS_DB_OPTIONS` in `env` with the TLS options included, e.g. `sslmode=verify-full,sslrootcert=/etc/paperless-ngx/db-ca/ca.crt,pool.max_size=10`.

### Retention

The chart sets no retention policy: deleting the release or the `Cluster` deletes the PVCs of the database. To keep the `Cluster` when the release is uninstalled, annotate it through `postgres.annotations`:

```yaml
postgres:
  annotations:
    helm.sh/resource-policy: keep
```

The PVCs belong to the Cluster and stay with it. Reinstalling under the same release name and namespace adopts the Cluster again. GitOps tools have their own annotations for the same purpose, e.g. Argo CD's `argocd.argoproj.io/sync-options: Delete=false`. The same holds for the volumes (`persistence.<name>.annotations`).

- The annotation does not protect against auto-prune when the Cluster disappears from the rendered manifests (e.g. `postgres.enabled: false`). Add the prune protection of your GitOps tool (for Argo CD `argocd.argoproj.io/sync-options: Prune=false`) through `postgres.annotations`.
- A kept `Cluster` keeps running, but the `ScheduledBackup` is deleted with the release, and so is the `ObjectStore` if the chart created it (`postgres.backup.objectStore.create`). While WAL archiving is enabled (`postgres.backup.enabled` with `method: plugin`, or with an object store for `method: volumeSnapshot`), the kept `Cluster` still archives into that deleted `ObjectStore`. Every attempt fails, and PostgreSQL keeps the WAL files on the database volume until it is full. To avoid this, set `postgres.backup.enabled: false` and upgrade before uninstalling, or archive into an `ObjectStore` managed outside the release (`postgres.backup.objectStore.create: false` and `postgres.backup.objectStore.name`). Otherwise reinstall or delete the kept `Cluster` promptly.
- Delete the Cluster manually when it is no longer needed: `kubectl delete cluster.postgresql.cnpg.io <fullname>-postgresql`.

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
        destinationPath: s3://backups/paperless
        endpointURL: https://s3.example.com
        s3Credentials:
          accessKeyId:
            name: paperless-backup-s3
            key: ACCESS_KEY_ID
          secretAccessKey:
            name: paperless-backup-s3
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

The database holds the metadata (tags, correspondents, users, settings); the documents are in the media volume (`persistence.media`) and need their own backup. The [document exporter](https://docs.paperless-ngx.com/administration/#exporter) writes both into one folder. Test the restore regularly.

## Redis

The bundled Valkey requires a password: `redis.password` is generated by default, and Valkey reads the same Secret. Paperless-ngx only takes a URL, so the chart sets `REDIS_USERNAME` (if `redis.username` is set) and `REDIS_PASSWORD` from their Secrets and composes `PAPERLESS_REDIS` as `redis://$(REDIS_USERNAME):$(REDIS_PASSWORD)@<host>:<port>/<dbindex>`. Kubernetes cannot percent-encode these values, so the user name and the password must be URL-safe: use letters and digits. The generated password has no symbols. For an external server set `valkey.enabled: false` and `redis.host`; nothing is generated then, and without a password the URL has no credentials.

## Single sign-on

Paperless-ngx logs users in through OpenID Connect providers, e.g. Keycloak, Authentik, Zitadel, Google, Microsoft Entra ID or GitLab. Each entry of `sso.providers` is one provider, keyed by its allauth `provider_id`; only the client ID and the client secret are secret settings:

```yaml
sso:
  enabled: true
  autoSignup: true
  providers:
    keycloak:
      name: Company SSO
      serverUrl: https://sso.example.com/realms/example
      settings:
        scope: [openid, profile, email, groups]
        oauth_pkce_enabled: true
      clientId:
        secretKeyRef: {name: paperless-sso, key: keycloak-client-id}
      clientSecret:
        secretKeyRef: {name: paperless-sso, key: keycloak-client-secret}
    google:
      name: Google
      serverUrl: https://accounts.google.com
      clientId:
        value: 1234.apps.googleusercontent.com
      clientSecret:
        secretKeyRef: {name: paperless-sso, key: google-client-secret}
env:
  PAPERLESS_DISABLE_REGULAR_LOGIN: true
  PAPERLESS_SOCIAL_ACCOUNT_SYNC_GROUPS: true
```

```bash
kubectl create secret generic paperless-sso --from-literal=keycloak-client-id=paperless --from-literal=keycloak-client-secret='<client secret>' --from-literal=google-client-secret='<client secret>'
```

- **Keys:** `serverUrl` is the issuer URL; allauth reads `<serverUrl>/.well-known/openid-configuration`. `name` is the label of the login button and defaults to the key. `settings` takes further [allauth app settings](https://docs.allauth.org/en/latest/socialaccount/providers/openid_connect.html), e.g. `scope` (the default is `openid`, `profile` and `email`; add `groups` for `PAPERLESS_SOCIAL_ACCOUNT_SYNC_GROUPS`), `oauth_pkce_enabled` or `token_auth_method`.
- **Callback URL:** register `<url>/accounts/oidc/<key>/login/callback/` at the provider, e.g. `https://paperless.example.com/accounts/oidc/keycloak/login/callback/`. allauth stores linked accounts under the key, so never change it.
- **Order:** allauth sorts the login buttons by `name` (which defaults to the key), upper case before lower case. `PAPERLESS_REDIRECT_LOGIN_TO_SSO` sends users to the first button, so give the provider to redirect to the name that sorts first.
- **Secrets:** the chart passes the client ID and secret as `SSO_<n>_CLIENT_ID` and `SSO_<n>_CLIENT_SECRET` (`<n>` counts the providers from 0 in the sorted order of their keys, upper case before lower case) and builds `PAPERLESS_SOCIALACCOUNT_PROVIDERS` with `$(SSO_<n>_CLIENT_ID)` and `$(SSO_<n>_CLIENT_SECRET)`. Kubernetes inserts them without escaping, so they must not contain `"`, `\` or line breaks (watch for the trailing newline of a Secret created with `--from-file`); rendering fails for such a `value`. A `value` is stored in the Secret `<fullname>-sso` under `<key>-client-id` and `<key>-client-secret`.
- **Login settings:** every other setting, e.g. `PAPERLESS_DISABLE_REGULAR_LOGIN`, `PAPERLESS_REDIRECT_LOGIN_TO_SSO`, `PAPERLESS_SOCIALACCOUNT_ALLOW_SIGNUPS`, group sync and default groups, goes into `env`. See the [Paperless-ngx configuration](https://docs.paperless-ngx.com/configuration/#authentication).
- **Other providers:** for providers that do not speak OpenID Connect, e.g. GitHub, set the whole configuration yourself: `env.PAPERLESS_SOCIALACCOUNT_PROVIDERS` with `valueFrom` (a Secret with the JSON) replaces the chart's JSON, and `env.PAPERLESS_APPS` the provider app, e.g. `allauth.socialaccount.providers.github`. `sso.providers` is ignored then. See the [Paperless-ngx docs](https://docs.paperless-ngx.com/advanced_usage/#openid-connect-and-social-authentication).

## WebDAV

`webdav.enabled` deploys a WebDAV server on the consumption volume: documents dropped there are consumed. Its user is `webdav.user.username` (default `admin`), and its password `webdav.user.password` is generated by default (read it with the command in the notes of `helm install`, from the Secret `<release>-webdav-password`). Both pods mount the `ReadWriteOnce` consumption volume, so they must run on the same node, or `persistence.consumption.accessModes` must be `ReadWriteMany`. `webdav.persistence.data.existingClaim` must name the consumption volume: rendering fails otherwise, e.g. with `nameOverride`, `fullnameOverride` or `persistence.consumption.existingClaim`, and names the value to set.

## AI features

`ai.enabled` turns on suggestions, document chat and the retrieval index. `embeddings.enabled` deploys a [Text Embeddings Inference](https://github.com/huggingface/text-embeddings-inference) server for the embeddings and points Paperless-ngx at it. With `embeddings.auth.enabled`, the subchart requires an API key (generated by default), and the chart passes the same key to Paperless-ngx as `PAPERLESS_AI_LLM_EMBEDDING_API_KEY`: from `embeddings.auth.apiKey.secretKeyRef`, the Secret `<release>-embeddings` (with `value`) or `<release>-embeddings-api-key`. If you set the key with `embeddings.env.API_KEY` instead, set `PAPERLESS_AI_LLM_EMBEDDING_API_KEY` in `env` as well.

## Values

### General

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| replicaCount | int | `1` | Number of pod replicas. Must be `1`: the consumer, the task scheduler and a SQLite database run once per pod |
| image.repository | string | `"ghcr.io/paperless-ngx/paperless-ngx"` | Container image repository |
| image.pullPolicy | string | `"IfNotPresent"` | Image pull policy |
| image.tag | string | `""` | Image tag. Defaults to the chart's `appVersion` if not set |
| imagePullSecrets | list | `[]` | Secrets for pulling images from a private registry |
| nameOverride | string | `""` | Override the chart name |
| fullnameOverride | string | `""` | Override the full resource name |
| serviceAccount.create | bool | `true` | Specifies whether a service account should be created |
| serviceAccount.automount | bool | `false` | Automatically mount the service account's API credentials. Paperless-ngx does not need access to the Kubernetes API |
| serviceAccount.annotations | object | `{}` | Annotations to add to the service account |
| serviceAccount.name | string | `""` | Name of the service account to use. If not set and `create` is `true`, a name is generated using the fullname template |
| podAnnotations | object | `{}` | Annotations to add to the pod |
| podLabels | object | `{}` | Labels to add to the pod |

### Security

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| podSecurityContext | object | `{"fsGroup":1000,"fsGroupChangePolicy":"OnRootMismatch"}` | Pod-level security context. See [Value shapes](#value-shapes) |
| securityContext | object | `{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]},"readOnlyRootFilesystem":true,"runAsGroup":1000,"runAsNonRoot":true,"runAsUser":1000,"seccompProfile":{"type":"RuntimeDefault"}}` | Container-level security context. The root filesystem is read-only: Paperless-ngx writes to `/run` (s6-overlay), `/tmp` and the volumes only. A non-root user cannot install OCR languages at start (`PAPERLESS_OCR_LANGUAGES`). See [Value shapes](#value-shapes) |

### Networking

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| service.type | string | `"ClusterIP"` | Kubernetes Service type |
| service.annotations | object | `{}` | Annotations to add to the Service |
| service.port | int | `8000` | Service port. Paperless-ngx listens on port `8000` in the container, whatever this is |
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
| resources | object | `{"limits":{"cpu":"2","memory":"2Gi"},"requests":{"cpu":"250m","memory":"1Gi"}}` | CPU and memory requests and limits of the container. Measured with Docker under these settings (one web and one task worker): 0.55-0.58 GiB idle, a start peak of 0.6 GiB and an OCR peak of 1.54 GiB (cgroup `memory.peak`, a 10-page 300 dpi scan), with OCR using both CPUs. The chart sets `PAPERLESS_THREADS_PER_WORKER` from the CPU limit. Raise the limits for more task workers or threads, large scans or `ai.llm.embedding.backend: huggingface`. See [Value shapes](#value-shapes) |
| startupProbe | object | `{"failureThreshold":60,"httpGet":{"httpHeaders":[{"name":"Host","value":"localhost"}],"path":"/accounts/login/","port":"http"},"periodSeconds":10,"timeoutSeconds":5}` | Startup probe configuration. `null` disables the probe. The port opens after the database migrations: 33-47 s measured, longer after an upgrade with migrations, so the probe allows up to 10 minutes. See [Value shapes](#value-shapes) |
| livenessProbe | object | `{"httpGet":{"httpHeaders":[{"name":"Host","value":"localhost"}],"path":"/accounts/login/","port":"http"},"timeoutSeconds":5}` | Liveness probe configuration. `null` disables the probe. Paperless-ngx has no health endpoint: the probe requests the login page, which answers `200` without authentication. See [Value shapes](#value-shapes) |
| readinessProbe | object | `{"httpGet":{"httpHeaders":[{"name":"Host","value":"localhost"}],"path":"/accounts/login/","port":"http"},"timeoutSeconds":5}` | Readiness probe configuration. `null` disables the probe. See [Value shapes](#value-shapes) |

### Environment

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| env | object | `{}` | Additional environment variables as a map of variable name to a value, or to a Kubernetes `valueFrom` object, e.g. `MY_SECRET: {secretKeyRef: {name: my-secret, key: my-key}}`. An entry replaces the chart's variable of the same name. See the [Paperless-ngx configuration](https://docs.paperless-ngx.com/configuration/) |
| envFrom | list | `[]` | Additional environment variables from ConfigMaps or Secrets, using the Kubernetes `envFrom` list syntax |

### Storage

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| persistence.data.enabled | bool | `true` | Create a PersistentVolumeClaim for this volume. If `false` and `existingClaim` is not set, an `emptyDir` is used. Mounted at `/volumes/data`, it holds the search index, the classification model, the settings and, with `postgres.enabled: false` and no `postgres.host`, the SQLite database |
| persistence.data.existingClaim | string | `""` | Name of an existing PersistentVolumeClaim to use instead of creating one. Rendered with `tpl` |
| persistence.data.annotations | object | `{}` | Annotations to add to the PersistentVolumeClaim, e.g. `helm.sh/resource-policy: keep` to keep it when the release is uninstalled |
| persistence.data.labels | object | `{}` | Labels to add to the PersistentVolumeClaim |
| persistence.data.storageClass | string | `""` | Storage class of the PersistentVolumeClaim. Empty omits the field, `-` sets `storageClassName: ""` |
| persistence.data.accessModes | list | `["ReadWriteOnce"]` | Access modes of the PersistentVolumeClaim. Never `ReadWriteMany` with SQLite |
| persistence.data.size | string | `"1Gi"` | Size of the PersistentVolumeClaim |
| persistence.data.sizeLimit | string | `"1Gi"` | Size limit of the `emptyDir` used if `enabled` is `false` and `existingClaim` is not set |
| persistence.media.enabled | bool | `true` | Create a PersistentVolumeClaim for this volume. If `false` and `existingClaim` is not set, an `emptyDir` is used. Mounted at `/volumes/media`, it holds the original and archived documents and their thumbnails |
| persistence.media.existingClaim | string | `""` | Name of an existing PersistentVolumeClaim to use instead of creating one. Rendered with `tpl` |
| persistence.media.annotations | object | `{}` | Annotations to add to the PersistentVolumeClaim, e.g. `helm.sh/resource-policy: keep` to keep it when the release is uninstalled |
| persistence.media.labels | object | `{}` | Labels to add to the PersistentVolumeClaim |
| persistence.media.storageClass | string | `""` | Storage class of the PersistentVolumeClaim. Empty omits the field, `-` sets `storageClassName: ""` |
| persistence.media.accessModes | list | `["ReadWriteOnce"]` | Access modes of the PersistentVolumeClaim |
| persistence.media.size | string | `"8Gi"` | Size of the PersistentVolumeClaim |
| persistence.media.sizeLimit | string | `"8Gi"` | Size limit of the `emptyDir` used if `enabled` is `false` and `existingClaim` is not set |
| persistence.consumption.enabled | bool | `true` | Create a PersistentVolumeClaim for this volume. If `false` and `existingClaim` is not set, an `emptyDir` is used; with `webdav.enabled`, rendering fails instead, because WebDAV mounts the same volume. Mounted at `/volumes/consumption`, it holds the documents waiting to be consumed |
| persistence.consumption.existingClaim | string | `""` | Name of an existing PersistentVolumeClaim to use instead of creating one. Rendered with `tpl` |
| persistence.consumption.annotations | object | `{}` | Annotations to add to the PersistentVolumeClaim, e.g. `helm.sh/resource-policy: keep` to keep it when the release is uninstalled |
| persistence.consumption.labels | object | `{}` | Labels to add to the PersistentVolumeClaim |
| persistence.consumption.storageClass | string | `""` | Storage class of the PersistentVolumeClaim. Empty omits the field, `-` sets `storageClassName: ""` |
| persistence.consumption.accessModes | list | `["ReadWriteOnce"]` | Access modes of the PersistentVolumeClaim. Use `ReadWriteMany` when `webdav.enabled` and the WebDAV and Paperless-ngx pods may run on different nodes |
| persistence.consumption.size | string | `"512Mi"` | Size of the PersistentVolumeClaim |
| persistence.consumption.sizeLimit | string | `"512Mi"` | Size limit of the `emptyDir` used if `enabled` is `false` and `existingClaim` is not set |
| tmpSizeLimit | string | `"2Gi"` | Size limit of the `emptyDir` mounted at `/tmp`. Empty for no limit. It holds the scratch files of the consumer and OCR (138 MiB measured for a 10-page scan) and, with `ai.llm.embedding.backend: huggingface`, the downloaded embedding model (`HF_HOME`). Raise it for large scans |
| volumes | list | `[]` | Additional volumes, using the Kubernetes `volumes` syntax |
| volumeMounts | list | `[]` | Additional volume mounts, using the Kubernetes `volumeMounts` syntax |

### Database

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| postgres.enabled | bool | `true` | Deploy a bundled CloudNativePG `Cluster`. If `false`, an external database configured with the keys below is used, or SQLite on the data volume if `host` is empty |
| postgres.annotations | object | `{}` | Annotations to add to the CNPG Cluster, e.g. `helm.sh/resource-policy: keep` to keep it when the release is uninstalled |
| postgres.inheritedMetadata | object | `{}` | Labels and annotations that CloudNativePG propagates to the resources it creates, in the CNPG `inheritedMetadata` format (`labels`, `annotations`) |
| postgres.host | string | `""` | Host of the external database (`PAPERLESS_DBHOST`). Ignored if `enabled` is `true`. If `enabled` is `false`, empty uses SQLite on the data volume |
| postgres.port | int | `5432` | Port of the external database |
| postgres.username | object | `paperless` | Database user (`PAPERLESS_DBUSER`). Owns the database in the CNPG cluster, so only `value` is supported with the bundled `Cluster`. See [Value shapes](#value-shapes) |
| postgres.database | string | `"paperless"` | Name of the database |
| postgres.password | object | not set | Database password (`PAPERLESS_DBPASS`). Required for an external database; optional for the bundled `Cluster`, which generates one if not set (CloudNativePG stores it in the `<fullname>-postgresql-app` Secret). With the bundled `Cluster`, a `secretKeyRef` Secret also bootstraps the database: it must be of type `kubernetes.io/basic-auth` with the keys `username` (equal to `postgres.username.value`) and `password`, so `key` must be `password`. See [Value shapes](#value-shapes) |
| postgres.sslMode | string | `""` | TLS mode of the database connection, one of the libpq `sslmode` values `disable`, `allow`, `prefer`, `require`, `verify-ca` and `verify-full`, passed as `sslmode` in `PAPERLESS_DB_OPTIONS` (which overrides the deprecated `PAPERLESS_DBSSLMODE`). Empty uses `verify-full` with the bundled cluster and `require` with an external database. Set `disable` for an external database without TLS |
| postgres.caSecretKeyRef | object | `{"key":"","name":""}` | Secret with the CA certificate (PEM) of the database server, as `name` and `key` (default `ca.crt`). Empty uses the CNPG CA Secret `<fullname>-postgresql-ca` with the bundled cluster. Required for `verify-ca` with an external database; `verify-full` without it needs a publicly trusted certificate |
| postgres.bootstrapSecretOverride | string | `""` | Name of an existing Secret of type `kubernetes.io/basic-auth` with `username` and `password` keys, used to bootstrap the CNPG cluster and as the Paperless-ngx database password. Takes precedence over `password` |
| postgres.image.repository | string | `"ghcr.io/cloudnative-pg/postgresql"` | PostgreSQL image repository of the CNPG cluster instances |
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

### Cache

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| redis.host | string | `""` | Host of the Redis-compatible server. Empty uses the bundled Valkey |
| redis.port | int | `6379` | Port of the Redis-compatible server |
| redis.dbindex | int | `0` | Database index of the Redis-compatible server |
| redis.username | object | not set | Redis user (`REDIS_USERNAME`, composed into `PAPERLESS_REDIS`). Not set uses the `default` user. The bundled Valkey only has the user `default` unless you add the user under `valkey.auth.aclUsers`. Must be URL-safe. See [Value shapes](#value-shapes) |
| redis.password | object | generated | Redis password (`REDIS_PASSWORD`, composed into `PAPERLESS_REDIS`). The bundled Valkey reads the same Secret (`valkey.auth`) but is not restarted when it changes: after changing it, restart Valkey (`kubectl rollout restart deployment <release>-valkey`). Not generated for an external server (`host` set). Must be URL-safe. A generated password is created once and kept; delete its Secret to rotate it, then restart Valkey. See [Value shapes](#value-shapes) |
| valkey.enabled | bool | `true` | Deploy the bundled Valkey subchart. If `false`, set `redis.host` |
| valkey.auth | object | on, `default` user with the key `password` of `<fullname>-valkey-password` | Valkey ACL authentication. The `default` user reads its password from the Secret of `redis.password`: `usersExistingSecret` (rendered with `tpl`) and `aclUsers.default.passwordKey` must name it. The default names the generated Secret `<fullname>-valkey-password` (key `password`); rendering fails with the values to set if they do not match `redis.password` |
| valkey.resources | object | `{"limits":{"cpu":"1","memory":"256Mi"},"requests":{"cpu":"50m","memory":"128Mi"}}` | CPU and memory requests and limits of the Valkey container. Idle Valkey used 6 MiB (measured with Docker); the task queue stays small, so raise the memory limit only for very large consumption runs. See [Value shapes](#value-shapes) |
| valkey.initResources | object | `{"limits":{"cpu":"1","memory":"32Mi"},"requests":{"cpu":"10m","memory":"16Mi"}}` | CPU and memory requests and limits of the Valkey init container. See [Value shapes](#value-shapes) |
| valkey.podSecurityContext | object | `{"fsGroup":1000,"runAsGroup":1000,"runAsNonRoot":true,"runAsUser":1000,"seccompProfile":{"type":"RuntimeDefault"}}` | Pod-level security context of Valkey. See [Value shapes](#value-shapes) |
| valkey.securityContext | object | `{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]},"readOnlyRootFilesystem":true,"runAsGroup":1000,"runAsNonRoot":true,"runAsUser":1000,"seccompProfile":{"type":"RuntimeDefault"}}` | Container-level security context of the Valkey container and its init container. See [Value shapes](#value-shapes) |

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
| url | string | `""` | Public URL of Paperless-ngx (`PAPERLESS_URL`), e.g. `https://paperless.example.com`. Required. Django checks the origin of form submissions against it, so it must match the Ingress or HTTPRoute host. Rendered with `tpl` |
| secretKey | object | generated | Django secret key (`PAPERLESS_SECRET_KEY`) that signs sessions and tokens; changing it signs every user out. `value` is rendered with `tpl`. A generated secret is created once and kept; delete its Secret to rotate it. See [Value shapes](#value-shapes) |
| workerTimeout | int | not set | Celery task hard time limit in seconds (`PAPERLESS_WORKER_TIMEOUT`). Paperless defaults to 1800 s. It also limits the LLM index build (`llmindex_index`); large embedding models on CPU can exceed it on the first build. Unset or `0` keeps the default |

### SMTP

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| smtp.enabled | bool | `false` | Send email, e.g. for password resets and workflow notifications |
| smtp.host | string | `""` | SMTP server host name (`PAPERLESS_EMAIL_HOST`). Required if `enabled` is `true` |
| smtp.port | int | `25` | SMTP server port (`PAPERLESS_EMAIL_PORT`) |
| smtp.useTLS | bool | `false` | Use STARTTLS (`PAPERLESS_EMAIL_USE_TLS`) |
| smtp.useSSL | bool | `false` | Use implicit TLS (`PAPERLESS_EMAIL_USE_SSL`) |
| smtp.emailFrom | string | `""` | Sender address (`PAPERLESS_EMAIL_FROM`) |
| smtp.username | object | not set | SMTP user (`PAPERLESS_EMAIL_HOST_USER`). Not set sends without authentication. `value` is rendered with `tpl`. See [Value shapes](#value-shapes) |
| smtp.password | object | not set | SMTP password (`PAPERLESS_EMAIL_HOST_PASSWORD`). `value` is rendered with `tpl`. See [Value shapes](#value-shapes) |

### SSO

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| sso.enabled | bool | `false` | Enable single sign-on with OpenID Connect. Sets `PAPERLESS_APPS` to the OpenID Connect provider app and builds `PAPERLESS_SOCIALACCOUNT_PROVIDERS` from `providers`, unless `env` sets them. Requires `providers` or `env.PAPERLESS_SOCIALACCOUNT_PROVIDERS` |
| sso.autoSignup | bool | `false` | Create user accounts on the first SSO login (`PAPERLESS_SOCIAL_AUTO_SIGNUP`) |
| sso.providers | object | `{}` | OpenID Connect providers, keyed by their allauth `provider_id`. Each has `serverUrl` (the issuer URL), `clientId` and `clientSecret` (secret settings without `generate`), and optionally `name` (the button label, default the key) and `settings` (further allauth app settings, e.g. `scope`). See [Single sign-on](#single-sign-on) |

### Documents

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| ocr.languages | list | `["eng"]` | OCR languages (`PAPERLESS_OCR_LANGUAGE`, Tesseract codes such as `deu`). The image includes `eng`, `deu`, `fra`, `ita` and `spa`; other languages need a custom image, as `PAPERLESS_OCR_LANGUAGES` cannot install them in this rootless, read-only container. See [Tesseract language data](https://tesseract-ocr.github.io/tessdoc/Data-Files-in-different-versions.html) |
| parser.datetime | list | `["en"]` | Date parsing locales (`PAPERLESS_DATE_PARSER_LANGUAGES`). See [dateparser supported locales](https://dateparser.readthedocs.io/en/latest/supported_locales.html) |
| tika.enabled | bool | `true` | Deploy the Apache Tika subchart and parse Office documents and emails with it (`PAPERLESS_TIKA_ENABLED`). Office documents also need `gotenberg.enabled` |
| gotenberg.enabled | bool | `true` | Deploy the Gotenberg subchart |

### Consumption

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| webdav.enabled | bool | `false` | Deploy the WebDAV subchart on the consumption volume. Its user is `webdav.user.username` (default `admin`) with a generated password (`webdav.user.password`). Both pods mount the `ReadWriteOnce` consumption volume, so they must run on the same node, or the volume must be `ReadWriteMany` |
| webdav.persistence.data.existingClaim | string | `<fullname>-consumption` | Name of the consumption PVC mounted into WebDAV. Rendered with `tpl` in the webdav subchart, so it mirrors this chart's fullname (including its 63-character truncation) from the release name. Rendering fails if it does not name the consumption volume of this chart: set it to `<fullname>-consumption` when `nameOverride` or `fullnameOverride` is set, or to `persistence.consumption.existingClaim` |

### AI

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| ai.enabled | bool | `false` | Enable the AI features: suggestions, document chat and the retrieval index (`PAPERLESS_AI_ENABLED`) |
| ai.llm.backend | string | `""` | LLM backend (`PAPERLESS_AI_LLM_BACKEND`), `openai-like` or `ollama` |
| ai.llm.model | string | `""` | LLM model (`PAPERLESS_AI_LLM_MODEL`). Empty uses the backend's default (`gpt-3.5-turbo` for OpenAI-compatible, `llama3.1` for Ollama) |
| ai.llm.apiKey | object | not set | API key of the LLM backend (`PAPERLESS_AI_LLM_API_KEY`), required by OpenAI-compatible backends. `value` is rendered with `tpl`. See [Value shapes](#value-shapes) |
| ai.llm.endpoint | string | `""` | Endpoint URL of the LLM backend (`PAPERLESS_AI_LLM_ENDPOINT`). Required for Ollama, optional for OpenAI-compatible backends |
| ai.llm.outputLanguage | string | `""` | Language of the AI suggestions (`PAPERLESS_AI_LLM_OUTPUT_LANGUAGE`). Empty uses the user's UI language |
| ai.llm.contextSize | int | `8192` | Context size of the AI prompts and the retrieval (`PAPERLESS_AI_LLM_CONTEXT_SIZE`) |
| ai.llm.requestTimeout | int | `120` | Timeout in seconds of requests to the AI backend (`PAPERLESS_AI_LLM_REQUEST_TIMEOUT`) |
| ai.llm.allowInternalEndpoints | bool | `true` | Allow AI endpoint URLs that resolve to private or loopback addresses (`PAPERLESS_AI_LLM_ALLOW_INTERNAL_ENDPOINTS`). Must stay `true` with `embeddings.enabled` |
| ai.llm.extraParams | object | `{}` | Extra parameters passed to the LLM backend as JSON (`PAPERLESS_AI_LLM_EXTRA_PARAMS`), e.g. `{reasoning_effort: none}` |
| ai.llm.embedding.backend | string | `""` | Embedding backend of the retrieval index (`PAPERLESS_AI_LLM_EMBEDDING_BACKEND`): `openai-like`, `huggingface` or `ollama`. Instead of `huggingface`, consider `embeddings.enabled`: the model stays out of the pod and is not reloaded on every query. Must stay empty with `embeddings.enabled` |
| ai.llm.embedding.model | string | `""` | Embedding model (`PAPERLESS_AI_LLM_EMBEDDING_MODEL`). Empty uses the backend's default, or `embeddings.model.id` with `embeddings.enabled`. Paperless rebuilds the index when it changes |
| ai.llm.embedding.endpoint | string | `""` | Embedding endpoint URL (`PAPERLESS_AI_LLM_EMBEDDING_ENDPOINT`). Empty uses the LLM endpoint. Must stay empty with `embeddings.enabled`: the chart points it at the embeddings server |
| ai.llm.embedding.chunkSize | int | `1024` | Chunk size of the document text for the embeddings (`PAPERLESS_AI_LLM_EMBEDDING_CHUNK_SIZE`) |
| ai.indexTaskCron | string | `"10 2 * * *"` | Cron schedule of the AI index update (`PAPERLESS_LLM_INDEX_TASK_CRON`) |
| embeddings.enabled | bool | `false` | Deploy the Text Embeddings Inference subchart and use it for the AI embeddings (`openai-like` backend). Requires `ai.enabled`. The served model is `embeddings.model.id` (default `sentence-transformers/all-MiniLM-L6-v2`); for multilingual documents use e.g. `BAAI/bge-m3` with `embeddings.extraArgs: [--max-batch-tokens=2048]` and about `4Gi` memory (`embeddings.resources`). The model is cached on the PVC `<release>-embeddings-data`. With `embeddings.auth.enabled`, the chart passes the API key the subchart uses to Paperless-ngx |

## Upgrading to v8.0.0

No PVC or `Cluster` changes: no keep step is needed.

The bundled webdav chart moves from 3.0.5 to 4.0.2, which runs webdav v6. Without `webdav.enabled` (the default) nothing changes. Its [upgrade note](https://github.com/walnuss0815/helm-charts/tree/main/charts/webdav#upgrading-to-v400) applies to the `webdav` key. In short:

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

## Upgrading to v7.0.0

No PVC or `Cluster` changes: no keep step is needed.

`sso.providers` is now a map of OpenID Connect providers with plain keys instead of a secret setting holding the JSON of `PAPERLESS_SOCIALACCOUNT_PROVIDERS` (see [Single sign-on](#single-sign-on)). Rendering fails for the old `sso.providers.value` and `sso.providers.secretKeyRef`. Move each app of the old JSON to its own entry:

| Old JSON (`openid_connect.APPS[]`) | New key |
|------------------------------------|---------|
| `provider_id` | the map key, `sso.providers.<provider_id>` |
| `name` | `sso.providers.<provider_id>.name` |
| `client_id` | `sso.providers.<provider_id>.clientId` (a secret setting) |
| `secret` | `sso.providers.<provider_id>.clientSecret` (a secret setting) |
| `settings.server_url` | `sso.providers.<provider_id>.serverUrl` |
| other `settings` | `sso.providers.<provider_id>.settings` |
| `openid_connect.SCOPE`, `AUTH_PARAMS`, `OAUTH_PKCE_ENABLED`, `VERIFIED_EMAIL`, `EMAIL_AUTHENTICATION` (for all apps) | `settings.scope`, `auth_params`, `oauth_pkce_enabled`, `verified_email`, `email_authentication` of each provider |

- Keep the old `provider_id` as the key: allauth stores linked accounts under it, and it is part of the callback URL registered at the provider.
- Providers that do not speak OpenID Connect, e.g. GitHub, keep their JSON: set `env.PAPERLESS_SOCIALACCOUNT_PROVIDERS` with `valueFrom` and `env.PAPERLESS_APPS`.
- With `value`, the Secret `<fullname>-sso` holds `<key>-client-id` and `<key>-client-secret` instead of `providers`.
- `sso.enabled` and `sso.autoSignup` are unchanged.

## Upgrading to v6.0.0

The chart runs Paperless-ngx 3.5.1 (3.4.2 before). No key or volume changed: the PVCs and the `Cluster` are unchanged, so no `keep` step is needed.

- **Allowed host names.** Since 3.5.0, Paperless-ngx accepts only the hosts of `PAPERLESS_ALLOWED_HOSTS`, `localhost` and the host of `url` as soon as `PAPERLESS_URL` is set, which the chart always does. Version 3.4.2 accepted any host. Other host names get `400 Bad Request` (`DisallowedHost`). The chart now sets `PAPERLESS_ALLOWED_HOSTS` to the Service names `<fullname>`, `<fullname>.<namespace>`, `<fullname>.<namespace>.svc` and `<fullname>.<namespace>.svc.cluster.local`, every `ingress.hosts[].host` while `ingress.enabled`, and every `httpRoute.hostnames` entry while `httpRoute.enabled` (a leading `*.` becomes `.`, Django's form for subdomains). Clients that use other names, e.g. a cluster domain other than `cluster.local`, a node IP or the host name of another Ingress controller, must be listed: set `env.PAPERLESS_ALLOWED_HOSTS` with the full list, which replaces the chart's value, e.g. `env: {PAPERLESS_ALLOWED_HOSTS: "paperless.example.com,paperless-ngx.docs.svc.example.org"}`. `*` allows every host.
- **Probes and test pod.** The probes and the test pod send `Host: localhost`, which Paperless-ngx always accepts, because the pod IP and the Service name are not host names of the application. Helm replaces lists: if you set `httpHeaders` on a probe, include `Host: localhost`, otherwise the probe gets `400`.
- **Database migrations.** 3.5.0 migrates the database schema (migrations `0028` to `0030`, e.g. `0028` replaces the `tn_*` tree fields of tags) on the first start, which the `startupProbe` allows. A rollback to 3.4.2 needs a database backup taken before upgrading (see [Backups and recovery](#backups-and-recovery)).
- Nothing else the chart sets was removed or renamed in 3.5.0 and 3.5.1. 3.5.0 adds `PAPERLESS_SESSION_CLEANUP_TASK_CRON` (default `0 3 * * *`, expired sessions are removed daily).

Sources: [3.5.0 release notes](https://github.com/paperless-ngx/paperless-ngx/releases/tag/v3.5.0), [3.5.1 release notes](https://github.com/paperless-ngx/paperless-ngx/releases/tag/v3.5.1) and the [`PAPERLESS_ALLOWED_HOSTS` documentation](https://docs.paperless-ngx.com/configuration/#PAPERLESS_ALLOWED_HOSTS).

## Upgrading to v5.0.0

Before upgrading, keep the volumes. `persistence.<name>.keep` was `true` by default and set `helm.sh/resource-policy: keep` on the three PersistentVolumeClaims. The keys are removed, so the next upgrade drops the annotations, and `helm uninstall` (or an Argo CD prune) would delete your documents. To keep the old behaviour, set them in your values before you upgrade, and keep the new database `Cluster` the same way:

```yaml
persistence:
  data:
    annotations:
      helm.sh/resource-policy: keep
  media:
    annotations:
      helm.sh/resource-policy: keep
  consumption:
    annotations:
      helm.sh/resource-policy: keep
postgres:
  annotations:
    helm.sh/resource-policy: keep
```

### Your existing data is in SQLite

Unless you used an external database (`database.enabled: true`), version 4 stored everything except the files in SQLite on the data volume. Version 5 uses a new, empty CloudNativePG database by default. **Without one of the two paths below, Paperless-ngx starts with an empty database**: no documents, users or settings are shown. No documents or database data are deleted: the SQLite file stays on the data volume and the documents stay on the media volume. Only the classifier model (`classification_model.pickle` on the data volume) is deleted by the hourly training task on the empty database; it is retrained once the data is back. You can still take one of the paths afterwards; for path (b), first set `postgres.enabled: false` and upgrade (back on SQLite), then start with step 1, or step 1 exports the empty PostgreSQL database.

**(a) Stay on SQLite.** Set this before upgrading; no CloudNativePG is needed:

```yaml
postgres:
  enabled: false
```

**(b) Move to the bundled PostgreSQL.** Export the database (not the files, which stay on the media volume) before upgrading, upgrade, then import it into the new database. Documents consumed between step 1 and step 3 land in the empty database and make the import fail, so stop all uploads for the move: empty the consumption folder (`/volumes/consumption`), pause scanners and mail rules, and disable WebDAV (`webdav.enabled: false`) until the import is done.

The export goes to the data volume (`1Gi` by default), which also holds the SQLite database and the search index. Check its free space first with `kubectl exec -n <namespace> deployment/<fullname> -- df -h /volumes/data /volumes/media`; for large installs export to the media volume instead, i.e. replace `/volumes/data/export` with `/volumes/media/export` in both commands (the sanity checker then reports the export files as orphaned in the media directory until you delete the export).

```bash
# 1. Before upgrading: export the database into the data volume
kubectl exec -n <namespace> deployment/<fullname> -- sh -c 'mkdir -p /volumes/data/export && document_exporter /volumes/data/export --data-only'
# 2. Upgrade to version 5 with postgres.enabled: true (the default) and wait until the pod is ready
# 3. Import into the new database
kubectl exec -n <namespace> deployment/<fullname> -- document_importer /volumes/data/export --data-only
```

The importer needs an empty database. Check the result with `kubectl exec -n <namespace> deployment/<fullname> -- document_sanity_checker`. The export stays on the volume until you delete it (`kubectl exec -n <namespace> deployment/<fullname> -- rm -r /volumes/data/export`). If the import fails, set `postgres.enabled: false` to get back to SQLite.

If you used an external database, move its keys as the table below shows and set `postgres.enabled: false`.

### Keys

| Old key | New key |
|---------|---------|
| `persistence.<name>.keep: true` | `persistence.<name>.annotations: {helm.sh/resource-policy: keep}` |
| `database.enabled: false` (SQLite) | `postgres.enabled: false` (see above) |
| `database.enabled: true` | `postgres.enabled: false` with `postgres.host` |
| `database.host` / `database.port` | `postgres.host` / `postgres.port` |
| `database.name` | `postgres.database` |
| `database.username` / `database.password` | `postgres.username` / `postgres.password` (secret settings; the password has no default any more, it was `paperless`) |
| `database.engine` | removed: PostgreSQL only; for MariaDB set the `PAPERLESS_DB*` variables in `env` with SQLite's `postgres.enabled: false` |
| `valkeyKV.url` | `redis.host`, `redis.port`, `redis.dbindex`, `redis.username`, `redis.password` |
| `host` and `ingress.host` | `ingress.hosts` (a list with `host` and `paths`) and `url` |
| `url` (defaulted to `https://{{ .Values.host }}`) | `url`, required |
| `envFrom` (a map of name to `valueFrom`) | `env` (same entries); `envFrom` is now the Kubernetes `envFrom` list |
| `sso.config` (a map) | `sso.providers`, a map of OpenID Connect providers (see [Single sign-on](#single-sign-on) and [Upgrading to v7.0.0](#upgrading-to-v700)) |
| `embeddings.apiKey` | `embeddings.auth.enabled: true` and `embeddings.auth.apiKey` |
| `embeddings.persistence.enabled` | `embeddings.persistence.data.enabled` (on by default) |

The values are now validated by `values.schema.json`: rendering fails for removed keys such as `persistence.data.keep`, `database` or `valkeyKV`, for unknown keys and for wrong types, for example `envFrom` as a map. The subcharts validate their own keys, e.g. `embeddings.apiKey` fails. Quote numbers in string fields, e.g. a secret `value: "12345"`. The PVC names `<fullname>-data`, `<fullname>-media` and `<fullname>-consumption`, their sizes and access modes, the Service names and the subchart Secrets are unchanged. Names of resources new in this version: the CloudNativePG `Cluster` `<fullname>-postgresql` (`8Gi`), the Secrets `<fullname>` (with `secretKey.value`), `<fullname>-postgresql-credentials`, `<fullname>-redis-password`, `<fullname>-smtp`, `<fullname>-sso` and `<fullname>-ai` (each only with a `value`), and `<fullname>-secret-key` and `<fullname>-valkey-password` (`Password`, `ExternalSecret` and the generated Secret).

### Behaviour changes

- The bundled CloudNativePG `Cluster` is the default database (see above); the CloudNativePG operator is required unless `postgres.enabled: false`. With an external database, `postgres.sslMode` empty means `require`, which fails if the server has no TLS: set `postgres.sslMode: disable` for it.
- `secretKey.generate` is `true`: if neither `value` nor `secretKeyRef` is set, the External Secrets Operator generates `PAPERLESS_SECRET_KEY`. The key was required before, so existing releases set one and nothing changes for them. Its `value` is stored in the Secret `<fullname>` and no longer written into the pod spec; so are the SMTP credentials, the AI API key and the database credentials (in their own Secrets, see above). A `secretKeyRef.name` without `key` fails rendering instead of falling back to `value`.
- Valkey requires a password now: `redis.password` is generated and Valkey reads the same Secret. The External Secrets Operator is required unless you set `redis.password.value` or `secretKeyRef` (with `valkey.auth.usersExistingSecret` naming its Secret) or use an external `redis.host`. Valkey and Paperless-ngx restart; queued tasks in Valkey are lost.
- `url` is required and `host` is gone: set `url` to the public URL.
- `sso.enabled` requires `sso.providers`; `embeddings.enabled` requires `ai.enabled`; `smtp.enabled` requires `smtp.host`. The SMTP user and password are set only if configured (they were always set, possibly empty).
- `replicaCount` above `1` fails rendering (see [Running Paperless-ngx](#running-paperless-ngx)).
- `resources.limits.cpu` is `2` (there was no CPU limit), and `PAPERLESS_THREADS_PER_WORKER` follows it: OCR used as many threads as the node has cores before. Raise the limit for faster OCR on large nodes.
- The probes request `/accounts/login/` instead of `/`; a `startupProbe` replaces `initialDelaySeconds`, and `null` (not `{}`) disables a probe.
- `/run` is limited to `64Mi` and `/tmp` to `tmpSizeLimit` (`2Gi`); a pod that exceeds an `emptyDir` limit is evicted.
- The container port is always `8000`; `service.port` only changes the port of the Service (before, a `service.port` other than `8000` broke the pod).
- The pod sets `automountServiceAccountToken` from `serviceAccount.automount`, which is now `false`.
- `persistence.<name>.enabled: false` mounts an `emptyDir`; `existingClaim` mounts an existing PVC. With `webdav.enabled`, the consumption volume cannot be an `emptyDir`, and `webdav.persistence.data.existingClaim` must match it, also for `persistence.consumption.existingClaim`.
- `env` entries may be `valueFrom` objects, and an entry replaces the chart's variable of the same name instead of adding a duplicate.
- `httpRoute.hostnames` are rendered with `tpl`; the Ingress takes `ingress.hosts` with paths.
- A test pod requests the login page.
- New keys: `startupProbe`, `tmpSizeLimit`, `volumes`, `volumeMounts`, `service.annotations`, `persistence.<name>.{enabled,existingClaim,labels,sizeLimit}`, `initContainers`, `topologySpreadConstraints`, `priorityClassName`, `terminationGracePeriodSeconds`, `postgres.*`, `redis.*`, `valkey.auth`, `valkey.initResources`, `valkey.podSecurityContext`, `valkey.securityContext`.

### Subcharts

The subcharts move to new major versions. Their changes apply to your release; read their upgrade notes:

- Apache Tika 1.0.0 ([upgrade note](https://github.com/walnuss0815/helm-charts/tree/main/charts/tika#upgrading-to-v100)): the memory request equals the limit of `2Gi` (it was `512Mi`), with a CPU limit of `2`, a read-only root filesystem and a startup probe. With Tika, Gotenberg, Valkey, PostgreSQL and Paperless-ngx, the default install now requests about 4.6 GiB of memory (3.6 GiB without PostgreSQL).
- Gotenberg 1.0.0 ([upgrade note](https://github.com/walnuss0815/helm-charts/tree/main/charts/gotenberg#upgrading-to-v100)): a CPU limit of `2`, a read-only root filesystem and a grace period of 60 s.
- WebDAV 3.0.2 ([upgrade note](https://github.com/walnuss0815/helm-charts/tree/main/charts/webdav#upgrading-to-v300)), if `webdav.enabled`: `webdav.user.password` is generated if not set (External Secrets Operator), `webdav.user.username` defaults to `admin`, TCP probes and a CPU limit of `1`. `webdav.persistence.data.keep` is gone; the chart mounts the consumption volume of Paperless-ngx, whose `keep` step is above.
- Text Embeddings Inference 2.0.0 ([upgrade note v2](https://github.com/walnuss0815/helm-charts/tree/main/charts/text-embeddings-inference#upgrading-to-v200), [v1](https://github.com/walnuss0815/helm-charts/tree/main/charts/text-embeddings-inference#upgrading-to-v100)), if `embeddings.enabled`: `embeddings.apiKey` becomes `embeddings.auth`, the model cache PVC `<release>-embeddings-data` (`5Gi`) is created by default, and the memory limit is `512Mi` (it was `1Gi`): larger models such as `BAAI/bge-m3` need `embeddings.resources` with about `4Gi`.

## Upgrading to v4.0.0

The optional webdav subchart moves to 2.x.

| Old key | New key |
|---------|---------|
| `webdav.persistence.data.claimName` | `webdav.persistence.data.existingClaim` |

Rendering fails if the old key is set. Only values that override the key (e.g. together with `nameOverride` or `fullnameOverride`) need to be renamed; the default still mounts the `consumption` PVC of this chart. Behaviour changes in the webdav subchart, if `webdav.enabled` is `true`:

- `webdav.user.username.value` and `webdav.user.password.value` are stored in the Secret `<release>-webdav` and referenced through `secretKeyRef`, no longer written into the pod spec. A `secretKeyRef.name` without `key` fails rendering.
- `webdav.serviceAccount.automount` is now `false`, and `webdav.resources` has default requests and a memory limit.

See the webdav chart's own upgrade note for details.

----------------------------------------------
Autogenerated from chart metadata using [helm-docs v1.16.1](https://github.com/norwoodj/helm-docs/releases/v1.16.1)
