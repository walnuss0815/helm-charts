# tandoor

![Version: 0.1.8](https://img.shields.io/badge/Version-0.1.8-informational?style=flat-square) ![Type: application](https://img.shields.io/badge/Type-application-informational?style=flat-square) ![AppVersion: 2.7.12](https://img.shields.io/badge/AppVersion-2.7.12-informational?style=flat-square)

A Helm chart for Tandoor Recipes, a recipe manager, meal planner and shopping list

**Homepage:** <https://tandoor.dev>

## Maintainers

| Name | Email | URL |
| ---- | ------ | --- |
| walnuss0815 | <walnuss0815@gmail.com> | <https://github.com/walnuss0815> |

## Source Code

* <https://github.com/TandoorRecipes/recipes>
* <https://github.com/walnuss0815/helm-charts/tree/main/charts/tandoor>

## Requirements

| Repository | Name | Version |
|------------|------|---------|
| https://valkey.io/valkey-helm/ | valkey | 1.1.1 |

[Tandoor Recipes](https://github.com/TandoorRecipes/recipes) 2.x manages recipes, meal plans and shopping lists. The chart runs it as a single pod with a bundled CloudNativePG database and Valkey. S3 media storage, SMTP, OpenID Connect single sign-on and Prometheus metrics are optional.

## Prerequisites

### Required with the default values

| Operator | Needed for | Avoid it with |
|----------|------------|---------------|
| [CloudNativePG](https://cloudnative-pg.io/) | the bundled PostgreSQL `Cluster` | `postgres.enabled: false` (external PostgreSQL 14 to 18) |
| [External Secrets Operator](https://external-secrets.io/) 2.8 or newer | the generated `secretKey` and `redis.password` | `secretKey.value` or `secretKey.secretKeyRef` and `redis.password.value` or `redis.password.secretKeyRef` (or `generate: false` together with one of them), or `valkey.enabled: false` for the Redis password |

### Optional

| Operator or CRDs | Needed for |
|------------------|------------|
| [Prometheus Operator](https://prometheus-operator.dev/) CRDs | `serviceMonitor.enabled`, `postgres.podMonitor.enabled` |
| [Barman Cloud Plugin](https://cloudnative-pg.io/plugin-barman-cloud/) | `postgres.backup` with `method: plugin` and recovery from an object store |
| [VolumeSnapshot](https://kubernetes-csi.github.io/docs/snapshot-controller.html) CRDs | `postgres.backup` with `method: volumeSnapshot` and `postgres.recovery.volumeSnapshots` |
| [Gateway API](https://gateway-api.sigs.k8s.io/) CRDs | `httpRoute.enabled` |

## Value shapes

### Secret settings

A secret setting has the keys `generate` (only where the values table shows a generated default), `value` and `secretKeyRef` (`name` and `key`). The first one that is set wins:

1. `secretKeyRef.name`: the chart reads the key `secretKeyRef.key` of your Secret. `key` is required, `name` and `key` are rendered with `tpl`.
2. `value`: plain text, stored in a Secret the chart manages and referenced through `secretKeyRef`. It is never written into the pod spec.
3. `generate: true`: the External Secrets Operator generates a random alphanumeric value of 32 characters once and stores it in the Secret `<fullname>-<purpose>` (for example `<fullname>-secret-key`). Read it with `kubectl get secret <fullname>-<purpose> -o jsonpath='{.data.<key>}' | base64 -d`. Deleting the Secret generates a new value (rotation); the Secret survives `helm uninstall`.

If none is set, rendering fails and names the key and the three options. Prefer `secretKeyRef`: a `value` is stored in the Helm release.

### Probes

`livenessProbe`, `readinessProbe` and `startupProbe` (where the chart has them) take a Kubernetes probe object and are documented once as a whole. `null` disables a probe; an empty object (`{}`) does not, because Helm merges it into the default. Helm merges maps, so a probe type in your values is added to the default one: set the default type to `null` to replace it.

### Resources

`resources` takes the Kubernetes `resources` object. The defaults set requests and limits, with a CPU limit of whole cores (at least `1`). Set a key to `null` to remove it.

### Security contexts

`podSecurityContext` and `securityContext` take the Kubernetes security context objects. The defaults run as a non-root user with all capabilities dropped and the `RuntimeDefault` seccomp profile. Helm merges maps: set a key to `null` to remove it, or the whole value to `null`.

## Quick start

Nothing is required. The External Secrets Operator generates `SECRET_KEY` and the Valkey password, and CloudNativePG creates the database and its password:

```yaml
ingress:
  enabled: true
  className: nginx
  annotations:
    nginx.ingress.kubernetes.io/proxy-body-size: 512m
  hosts:
    - host: recipes.example.com
      paths:
        - path: /
          pathType: Prefix
  tls:
    - secretName: recipes-example-com-tls
      hosts:
        - recipes.example.com
```

Tandoor has no default user. Open `/setup/` on the first start to create one, through the Ingress or HTTPRoute host or with `kubectl port-forward svc/<fullname> 8080:80` and `http://localhost:8080/setup/`.

The pod accepts the host names of the Service, of `ingress.hosts` and `httpRoute.hostnames`, `localhost`, `127.0.0.1`, `[::1]` and its own IP (`ALLOWED_HOSTS`); other names get `400 Bad Request`. Set `env.ALLOWED_HOSTS` to replace the list, and keep `$(POD_IP),[$(POD_IP)]` in it: without them the readiness probe gets `400` and the pod never becomes ready.

## Running Tandoor

- One pod only: `replicaCount` above `1` fails rendering. Tandoor runs the database migrations on every start and keeps media on a `ReadWriteOnce` volume, so the Deployment uses the `Recreate` strategy.
- The root filesystem is read-only. Tandoor writes to the media volume (`/opt/recipes/mediafiles`) and to `emptyDir` volumes for `/tmp` (uploads and imports in flight, limited by `tmpSizeLimit`), `/opt/recipes/staticfiles` (rebuilt on every start) and `/opt/recipes/http.d` (the nginx configuration, copied from the image by an init container). A pod that exceeds an `emptyDir` limit is evicted.
- The image starts nginx on port `8080` in front of Gunicorn. The port is fixed: `env.TANDOOR_PORT` fails rendering.
- The start takes about 45 s on a fresh database and 15 to 20 s afterwards. The `startupProbe` checks a static asset and allows up to 10 minutes. Liveness checks the same asset, so a database outage does not restart the pod; readiness requests the login page, which needs the database.
- Python counts the CPUs of the node, not the CPU limit. The chart sets `PYTHON_CPU_COUNT` from `resources.limits.cpu` and runs two Gunicorn workers (`GUNICORN_WORKERS`); each takes about 300 MiB.
- Behind an Ingress or HTTPRoute of this chart, Tandoor trusts two proxies in `X-Forwarded-For` (`ALLAUTH_TRUSTED_PROXY_COUNT`), otherwise one. Set `env.ALLAUTH_TRUSTED_PROXY_COUNT: "2"` behind a proxy the chart does not manage (outside Ingress and HTTPRoute, e.g. a tunnel in front of a `LoadBalancer`).
- Booleans in `env` must be `0` or `1`: Tandoor parses them with `int()` and crashes on `true`. The chart renders its own booleans that way.
- Every setting of the [Tandoor configuration](https://docs.tandoor.dev/system/configuration/) that is not a chart key goes into `env`, with `valueFrom` for credentials, or into `envFrom`. An `env` entry replaces the chart's variable of the same name.

## Database

By default the chart creates the CloudNativePG `Cluster` `<fullname>-postgresql`, and Tandoor connects to its read-write Service `<fullname>-postgresql-rw`. A `wait-for-database` init container waits until it accepts connections. The connection is encrypted and the server certificate is verified against the CNPG CA (Secret `<fullname>-postgresql-ca`, mounted at `/etc/tandoor/db-ca`; `postgres.sslMode` empty, i.e. `verify-full`). The database user `postgres.username` owns the database, so only `value` is supported.

The database password comes from, in this order:

1. `postgres.bootstrapSecretOverride`: an existing Secret with `username` and `password`,
2. `postgres.password.secretKeyRef`: an existing Secret of type `kubernetes.io/basic-auth` with `username` and `password` (`key` must be `password`),
3. `postgres.password.value`: stored in the Secret `<fullname>-postgresql-credentials`,
4. otherwise the Secret `<fullname>-postgresql-app` generated by CloudNativePG.

The PostgreSQL major version is pinned by `postgres.image.tag`. Changing it starts a CNPG major upgrade.

### External database

```yaml
postgres:
  enabled: false
  host: postgres.example.com
  database: tandoor
  username:
    value: tandoor
  password:
    secretKeyRef:
      name: tandoor-db
      key: password
  sslMode: verify-full
  caSecretKeyRef:
    name: postgres-ca
    key: ca.crt
```

The database owner must be able to create the extensions `pg_trgm` and `unaccent`: Tandoor's migrations create them. `postgres.username` is a secret setting too: with an external database, `secretKeyRef` reads the user name from a Secret, independently of the source of the password. Tandoor waits for the database for about 100 s at start and then exits, so the external database must be reachable by then (the `wait-for-database` init container only covers the bundled `Cluster`).

### TLS

Tandoor reads `PGSSLMODE` and `PGSSLROOTCERT` through libpq, for Django and for the `pg_isready` check of the start script, so a wrong CA makes the pod crash-loop visibly instead of answering with errors:

| `postgres.sslMode` | `PGSSLMODE` and `PGSSLROOTCERT` |
|--------------------|---------------------------------|
| empty, bundled `Cluster` | `verify-full`, `/etc/tandoor/db-ca/ca.crt` |
| empty, external database | `require` |
| `disable`, `allow`, `prefer`, `require` | as set |
| `verify-ca`, `verify-full` with a CA (bundled, or `caSecretKeyRef`) | as set, `/etc/tandoor/db-ca/ca.crt` |
| `verify-full` external without `caSecretKeyRef` | `verify-full`, `system` (the public CAs of the image; needs libpq 16 or newer) |

`verify-ca` with an external database requires `caSecretKeyRef`. An external database without TLS needs `postgres.sslMode: disable`.

### Retention

The chart sets no retention policy: deleting the release or the `Cluster` deletes the PVCs of the database. To keep the `Cluster` when the release is uninstalled, annotate it through `postgres.annotations`:

```yaml
postgres:
  annotations:
    helm.sh/resource-policy: keep
```

The PVCs belong to the Cluster and stay with it. Reinstalling under the same release name and namespace adopts the Cluster again. GitOps tools have their own annotations for the same purpose, e.g. Argo CD's `argocd.argoproj.io/sync-options: Delete=false`. The same holds for the media volume (`persistence.media.annotations`).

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
        destinationPath: s3://backups/tandoor
        endpointURL: https://s3.example.com
        s3Credentials:
          accessKeyId:
            name: tandoor-backup-s3
            key: ACCESS_KEY_ID
          secretAccessKey:
            name: tandoor-backup-s3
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

The database holds the recipes, meal plans and users; the uploaded images are in the media volume (`persistence.media`) or the S3 bucket and need their own backup. Test the restore regularly.

## Persistence and S3

The media volume (`persistence.media`, `5Gi`) holds uploaded images and files. With `persistence.media.enabled: false` and no `existingClaim` it is an `emptyDir`, and the uploads are lost when the pod restarts: `helm install` prints a warning.

With `s3.enabled`, Tandoor stores the media in an S3-compatible bucket instead, so set `persistence.media.enabled: false` as well: the media volume then only holds a small error file. `s3.bucketName`, `s3.accessKey` and `s3.secretAccessKey` are required; set `s3.endpointUrl` for services other than AWS and `s3.customDomain` to serve media from a CDN. Only the media goes to S3: the static files stay in the pod.

```yaml
persistence:
  media:
    enabled: false
s3:
  enabled: true
  bucketName: tandoor
  endpointUrl: https://s3.example.com
  accessKey:
    secretKeyRef: {name: tandoor-s3, key: access-key}
  secretAccessKey:
    secretKeyRef: {name: tandoor-s3, key: secret-access-key}
```

## Cache

Tandoor keeps sessions and the cache of export downloads in Redis. The bundled Valkey requires a password: `redis.password` is generated by default, and Valkey reads the same Secret. Tandoor only takes a user and a password, and builds a URL from them. Kubernetes cannot percent-encode these values, so the user name and the password must be URL-safe: use letters and digits. The generated password has no symbols. Tandoor ignores the password without a user, so the chart sets `REDIS_USERNAME` to `redis.username`, or to `default` (the user of the bundled Valkey) as soon as a password is configured.

With your own password, set `valkey.auth.usersExistingSecret` and `valkey.auth.aclUsers.default.passwordKey` to the Secret and key of `redis.password`: rendering fails with the values to set if they differ. The Secret of `redis.password.value` is `<fullname>-redis` with the key `password`. For an external server set `redis.host` and `valkey.enabled: false`; nothing is generated then. With `valkey.enabled: false` and no `redis.host`, Tandoor falls back to a cache in each Gunicorn worker: this works, but export downloads return `404` when another worker serves them.

The admin page `/system/` connects to Redis without credentials and returns `500` against a Valkey with authentication (an upstream bug); the other pages are not affected.

## AI

`ai.enabled` turns on the AI features of Tandoor. The AI providers, models and API keys are configured in the Tandoor UI, not in the chart: the chart only sets the limits (`ai.creditsMonthly`, `ai.rateLimit`, `ai.allowedUrls`). `ai.localModelCostMap` makes litellm use its bundled price map instead of fetching it from GitHub in every process on start, which helps in clusters without internet access.

## Single sign-on

Tandoor logs users in through OpenID Connect providers, e.g. Keycloak, Authentik, Zitadel, Google, Microsoft Entra ID or GitLab. Each entry of `sso.providers` is one provider, keyed by its allauth `provider_id`; only the client ID and the client secret are secret settings:

```yaml
sso:
  enabled: true
  providers:
    keycloak:
      name: Company SSO
      serverUrl: https://sso.example.com/realms/example
      settings:
        scope: [openid, profile, email]
        oauth_pkce_enabled: true
      clientId:
        secretKeyRef: {name: tandoor-sso, key: keycloak-client-id}
      clientSecret:
        secretKeyRef: {name: tandoor-sso, key: keycloak-client-secret}
    google:
      name: Google
      serverUrl: https://accounts.google.com
      clientId:
        value: 1234.apps.googleusercontent.com
      clientSecret:
        secretKeyRef: {name: tandoor-sso, key: google-client-secret}
env:
  ENABLE_SIGNUP: "1"
```

```bash
kubectl create secret generic tandoor-sso --from-literal=keycloak-client-id=tandoor --from-literal=keycloak-client-secret='<client secret>' --from-literal=google-client-secret='<client secret>'
```

- **Keys:** `serverUrl` is the issuer URL; allauth reads `<serverUrl>/.well-known/openid-configuration`. `name` is the label of the login button and defaults to the key. `settings` takes further [allauth app settings](https://docs.allauth.org/en/latest/socialaccount/providers/openid_connect.html), e.g. `scope`, `oauth_pkce_enabled` or `token_auth_method`.
- **Callback URL:** register `https://<host>/accounts/oidc/<key>/login/callback/` at the provider, e.g. `https://recipes.example.com/accounts/oidc/keycloak/login/callback/`. allauth stores linked accounts under the key, so never change it.
- **Order:** allauth sorts the login buttons by `name` (which defaults to the key), upper case before lower case.
- **Sign-up:** a new user can only sign in with SSO if sign-up is enabled: set `env.ENABLE_SIGNUP: "1"`. Without it only users that already exist (and are linked, e.g. by the same email address) can sign in.
- **Secrets:** the chart passes the client ID and secret as `SSO_<n>_CLIENT_ID` and `SSO_<n>_CLIENT_SECRET` (`<n>` counts the providers from 0 in the sorted order of their keys, upper case before lower case) and builds `SOCIALACCOUNT_PROVIDERS` with `$(SSO_<n>_CLIENT_ID)` and `$(SSO_<n>_CLIENT_SECRET)`. Kubernetes inserts them without escaping, and Tandoor parses the result as a Python literal or, if that fails, as JSON after replacing every `'` with `"`. The client ID and secret must therefore not contain `"`, `'`, `\` or line breaks (watch for the trailing newline of a Secret created with `--from-file`). Rendering fails for such a `value`, but a value read from a Secret with `secretKeyRef` is not checked: a bad one makes Tandoor fail to start. For the same reason a `name` or a string in `settings` with `'` is escaped by the chart, but other quote characters in them are your responsibility. A `value` is stored in the Secret `<fullname>-sso` under `<key>-client-id` and `<key>-client-secret`.
- **Other providers:** for providers that do not speak OpenID Connect, e.g. GitHub, set the whole configuration yourself: `env.SOCIALACCOUNT_PROVIDERS` (with `valueFrom` for a Secret with the JSON) replaces the chart's JSON, and `env.SOCIAL_PROVIDERS` the list of provider apps, e.g. `allauth.socialaccount.providers.github`. `sso.providers` is ignored then. See the [Tandoor docs](https://docs.tandoor.dev/features/authentication/).

## Exposing Tandoor

- Tandoor accepts uploads and imports of up to 512 MB. Ingress controllers limit the request body (ingress-nginx: 1 MB by default), so raise the limit, e.g. `nginx.ingress.kubernetes.io/proxy-body-size: 512m`.
- `metrics.enabled` serves Prometheus metrics at `/metrics`. The endpoint has no authentication and is reachable through the Ingress or HTTPRoute like every other path. Scrape it through the Service (`serviceMonitor.enabled`) and block it on the public host, e.g. for ingress-nginx with the annotation `nginx.ingress.kubernetes.io/configuration-snippet: 'if ($request_uri ~ "^/metrics") { return 404; }'` (if your controller allows snippets). The chart adds a backend to every `httpRoute.rules` entry, so for an HTTPRoute block the path at the gateway.

## Known issues

- On nodes booted with `ipv6.disable=1`, nginx cannot bind `[::]:8080` (hard-coded in the image) and does not listen at all, but the pod keeps running. Use a node with IPv6 enabled.
- The logs contain harmless messages: an nginx alert about its error log, a warning about the `user` directive and `chmod: Operation not permitted`.
- The `Secure` flag of the cookies cannot be set.
- `/system/` returns `500` with Valkey authentication (see [Cache](#cache)), and a Valkey outage makes most requests return `500`.
- nginx starts one worker per CPU of the node (about 1 MiB each); it cannot be configured.
- The memory limit (`1536Mi`) is below the peak of four parallel uploads of 48 MP photos (about 1640 MiB), which can get the container OOM-killed. One upload (about 860 MiB) fits. Raise `resources.limits.memory` if users upload in parallel.
- `/tmp` holds about twice the size of every upload in flight and of an import: imports over about 250 MB exceed `tmpSizeLimit` (`512Mi`) and evict the pod. Raise `tmpSizeLimit` (about 1 GiB for a 512 MB import).
- Export zips stay cached in Valkey for 10 minutes. The bundled Valkey caps its memory at `200mb` (`valkey.extraConfig`) with a `256Mi` limit; raise both for large libraries.
- `/setup/` returns `500` as soon as a user exists (an upstream bug); use it only for the first user.
- `env.ALLOWED_HOSTS` must keep `$(POD_IP),[$(POD_IP)]`, and booleans in `env` must be `0` or `1` (see above).

## Values

### General

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| replicaCount | int | `1` | Number of pod replicas. Must be `1`: Tandoor runs database migrations on every start and keeps media on a ReadWriteOnce volume |
| image.repository | string | `"ghcr.io/tandoorrecipes/recipes"` | Container image repository |
| image.pullPolicy | string | `"IfNotPresent"` | Image pull policy |
| image.tag | string | `""` | Image tag. Defaults to the chart's `appVersion` if not set |
| imagePullSecrets | list | `[]` | Secrets for pulling images from a private registry |
| nameOverride | string | `""` | Override the chart name |
| fullnameOverride | string | `""` | Override the full resource name |
| serviceAccount.create | bool | `true` | Specifies whether a service account should be created |
| serviceAccount.automount | bool | `false` | Automatically mount the service account's API credentials. Tandoor does not need access to the Kubernetes API |
| serviceAccount.annotations | object | `{}` | Annotations to add to the service account |
| serviceAccount.name | string | `""` | Name of the service account to use. If not set and `create` is `true`, a name is generated using the fullname template |
| podAnnotations | object | `{}` | Annotations to add to the pod |
| podLabels | object | `{}` | Labels to add to the pod |

### Security

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| podSecurityContext | object | `{"fsGroup":1000,"fsGroupChangePolicy":"OnRootMismatch","runAsGroup":1000,"runAsNonRoot":true,"runAsUser":1000,"seccompProfile":{"type":"RuntimeDefault"}}` | Pod-level security context. Runs as UID and GID `1000`; `fsGroup` makes the media volume writable for that user. Helm merges maps: set a key to `null` to remove it, or the whole value to `null`. See [Value shapes](#value-shapes) |
| securityContext | object | `{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]},"readOnlyRootFilesystem":true,"runAsGroup":1000,"runAsNonRoot":true,"runAsUser":1000,"seccompProfile":{"type":"RuntimeDefault"}}` | Container-level security context. The image runs as UID and GID `1000` with a read-only root filesystem; every path Tandoor writes to is a volume. See [Value shapes](#value-shapes) |

### Networking

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| service.type | string | `"ClusterIP"` | Kubernetes Service type |
| service.port | int | `80` | Service port. It targets the container port `http` (`8080`) |
| service.annotations | object | `{}` | Annotations to add to the Service |
| ingress.enabled | bool | `false` | Specifies whether an Ingress should be created |
| ingress.className | string | `""` | Ingress class name |
| ingress.annotations | object | `{}` | Annotations to add to the Ingress |
| ingress.hosts | list | `[{"host":"chart-example.local","paths":[{"path":"/","pathType":"Prefix"}]}]` | Ingress hosts and their paths |
| ingress.tls | list | `[]` | Ingress TLS configuration |
| httpRoute.enabled | bool | `false` | Specifies whether a Gateway API HTTPRoute should be created |
| httpRoute.annotations | object | `{}` | Annotations to add to the HTTPRoute |
| httpRoute.parentRefs | list | `[{"name":"gateway","sectionName":"http"}]` | Gateways the HTTPRoute attaches to |
| httpRoute.hostnames | list | `["chart-example.local"]` | Hostnames the HTTPRoute matches. Each entry is rendered with `tpl` |
| httpRoute.rules | list | `[{"matches":[{"path":{"type":"PathPrefix","value":"/"}}]}]` | HTTPRoute rules, e.g. path matches and filters |

### Resources

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| resources | object | `{"limits":{"cpu":"3","memory":"1536Mi"},"requests":{"cpu":"100m","memory":"640Mi"}}` | CPU and memory requests and limits of the container. Measured with two Gunicorn workers: about 570 MiB idle and about 300 MiB per worker, 860 MiB for one 48 MP upload and 1640 MiB for four in parallel. CPU peaks at about 2 cores during start-up and mixed load and at 3.7 cores with four parallel uploads; the CPU limit covers the first two with headroom, and the memory limit is below the peak of four parallel uploads (see [Known issues](#known-issues)). See [Value shapes](#value-shapes) |
| startupProbe | object | `{"failureThreshold":60,"httpGet":{"path":"/static/vue3/manifest.json","port":"http"},"periodSeconds":10}` | Startup probe configuration. `null` disables the probe. Checks a static asset that answers once Gunicorn runs, because a fresh database takes about 45 s to migrate. See [Value shapes](#value-shapes) |
| livenessProbe | object | `{"failureThreshold":3,"httpGet":{"path":"/static/vue3/manifest.json","port":"http"},"periodSeconds":30}` | Liveness probe configuration. `null` disables the probe. Checks a static asset, so a database outage does not restart the pod. See [Value shapes](#value-shapes) |
| readinessProbe | object | `{"failureThreshold":3,"httpGet":{"path":"/account/login/","port":"http"},"periodSeconds":10}` | Readiness probe configuration. `null` disables the probe. Checks the login page, which needs the database and passes the host check through `$(POD_IP)`. See [Value shapes](#value-shapes) |

### Environment

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| env | object | `{}` | Additional environment variables as a map of variable name to a value, or to a Kubernetes `valueFrom` object, e.g. `MY_SECRET: {secretKeyRef: {name: my-secret, key: my-key}}`. A variable the chart sets is replaced by the entry of the same name |
| envFrom | list | `[]` | Additional environment variables from ConfigMaps or Secrets, using the Kubernetes `envFrom` list syntax |

### Storage

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| persistence.media.enabled | bool | `true` | Create a PersistentVolumeClaim for this volume. If `false` and `existingClaim` is not set, an `emptyDir` is used |
| persistence.media.existingClaim | string | `""` | Name of an existing PersistentVolumeClaim to use instead of creating one. Rendered with `tpl` |
| persistence.media.annotations | object | `{}` | Annotations to add to the PersistentVolumeClaim, e.g. `helm.sh/resource-policy: keep` to keep it when the release is uninstalled |
| persistence.media.labels | object | `{}` | Labels to add to the PersistentVolumeClaim |
| persistence.media.storageClass | string | `""` | Storage class of the PersistentVolumeClaim. Empty omits the field, `-` sets `storageClassName: ""` |
| persistence.media.accessModes | list | `["ReadWriteOnce"]` | Access modes of the PersistentVolumeClaim |
| persistence.media.size | string | `"5Gi"` | Size of the PersistentVolumeClaim |
| persistence.media.sizeLimit | string | `"1Gi"` | Size limit of the `emptyDir` used if `enabled` is `false` and `existingClaim` is not set |
| tmpSizeLimit | string | `"512Mi"` | Size limit of the `emptyDir` mounted at `/tmp`. Empty for no limit. Every upload in flight takes about twice its size here, and an import needs roughly twice the size of the archive |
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
| postgres.username | object | `tandoor` | Database user (`POSTGRES_USER`). Owns the database in the CNPG cluster, so only `value` is supported with the bundled `Cluster`. See [Value shapes](#value-shapes) |
| postgres.database | string | `"tandoor"` | Name of the database |
| postgres.password | object | not set | Database password (`POSTGRES_PASSWORD`). Required for an external database; optional for the bundled `Cluster`, which generates one if not set (CloudNativePG stores it in the `<fullname>-postgresql-app` Secret). With the bundled `Cluster`, a `secretKeyRef` Secret also bootstraps the database: it must be of type `kubernetes.io/basic-auth` with the keys `username` (equal to `postgres.username.value`) and `password`, so `key` must be `password`. See [Value shapes](#value-shapes) |
| postgres.sslMode | string | `""` | TLS mode of the database connection, one of the libpq `sslmode` values `disable`, `allow`, `prefer`, `require`, `verify-ca` and `verify-full`. Empty uses `verify-full` with the bundled cluster and `require` with an external database. Set `disable` for an external database without TLS |
| postgres.caSecretKeyRef | object | `{"key":"","name":""}` | Secret with the CA certificate (PEM) of the database server, as `name` and `key` (default `ca.crt`). Empty uses the CNPG CA Secret `<fullname>-postgresql-ca` with the bundled cluster. Required for `verify-ca` with an external database; `verify-full` without it needs a publicly trusted certificate |
| postgres.bootstrapSecretOverride | string | `""` | Name of an existing Secret of type `kubernetes.io/basic-auth` with `username` and `password` keys, used to bootstrap the CNPG cluster and as the Tandoor database password. Takes precedence over `password` |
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
| redis.host | string | `""` | Host of the Redis-compatible server. Empty uses the bundled Valkey; with `valkey.enabled: false` it leaves Tandoor on its per-worker in-memory cache, where export downloads return 404 when another worker serves them |
| redis.port | int | `6379` | Port of the Redis-compatible server |
| redis.dbindex | int | `0` | Database index of the Redis-compatible server. Must be `0`: Tandoor always uses database 0 |
| redis.username | object | not set | Redis user (`REDIS_USERNAME`). Not set uses the literal `default` as soon as a password is configured, because Tandoor ignores a password without a user. The bundled Valkey only has the user `default` unless you add the user under `valkey.auth.aclUsers`. See [Value shapes](#value-shapes) |
| redis.password | object | generated | Redis password (`REDIS_PASSWORD`). The bundled Valkey reads the same Secret (`valkey.auth`) but is not restarted when it changes: after changing it, restart Valkey (`kubectl rollout restart deployment <release>-valkey`). Not generated for an external server (`host` set). Must be URL-safe: Tandoor builds a URL from it. A generated password is created once and kept; delete its Secret to rotate it, then restart Valkey. See [Value shapes](#value-shapes) |
| valkey.enabled | bool | `true` | Deploy the bundled Valkey subchart. If `false`, set `redis.host`, or Tandoor uses its per-worker in-memory cache |
| valkey.auth | object | on, `default` user with the key `password` of `<fullname>-valkey-password` | Valkey ACL authentication. The `default` user reads its password from the Secret of `redis.password`: `usersExistingSecret` (rendered with `tpl`) and `aclUsers.default.passwordKey` must name it. The default names the generated Secret `<fullname>-valkey-password` (key `password`); rendering fails with the values to set if they do not match `redis.password` |
| valkey.extraConfig | string | `"maxmemory 200mb\nmaxmemory-policy allkeys-lru\n"` | Valkey configuration file content. The default caps the memory at 200 MB and evicts the least recently used keys, so the cache (including export zips, which Tandoor keeps for 10 minutes) cannot exceed the container limit; raise both for large libraries |
| valkey.resources | object | `{"limits":{"cpu":"1","memory":"256Mi"},"requests":{"cpu":"50m","memory":"128Mi"}}` | CPU and memory requests and limits of the Valkey container. Not measured: Tandoor stores sessions and cached exports only, so they are sized for the `maxmemory` of `extraConfig`. See [Value shapes](#value-shapes) |
| valkey.initResources | object | `{"limits":{"cpu":"1","memory":"32Mi"},"requests":{"cpu":"10m","memory":"16Mi"}}` | CPU and memory requests and limits of the Valkey init container. See [Value shapes](#value-shapes) |
| valkey.podSecurityContext | object | `{"fsGroup":1000,"runAsGroup":1000,"runAsNonRoot":true,"runAsUser":1000,"seccompProfile":{"type":"RuntimeDefault"}}` | Pod-level security context of Valkey. See [Value shapes](#value-shapes) |
| valkey.securityContext | object | `{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]},"readOnlyRootFilesystem":true,"runAsGroup":1000,"runAsNonRoot":true,"runAsUser":1000,"seccompProfile":{"type":"RuntimeDefault"}}` | Container-level security context of the Valkey container and its init container. See [Value shapes](#value-shapes) |

### Monitoring

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| serviceMonitor.enabled | bool | `false` | Specifies whether a Prometheus Operator ServiceMonitor should be created. Requires `metrics.enabled` |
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
| topologySpreadConstraints | list | `[]` | Topology spread constraints for pod assignment |
| priorityClassName | string | `""` | Priority class name of the pod |
| terminationGracePeriodSeconds | int | `30` | Seconds the pod gets to shut down before it is killed |

### Extras

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| initContainers | list | `[]` | Additional init containers, using the Kubernetes `initContainers` syntax. The list is rendered with `tpl` and runs after the chart's own init containers |
| extraManifests | list | `[]` | Extra Kubernetes manifests to deploy alongside the chart. Each entry is a string or a map and is rendered with `tpl` |

### Application

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| secretKey | object | generated | Django secret key (`SECRET_KEY`) that signs sessions and tokens; changing it signs every user out. `value` is rendered with `tpl`. A generated secret is created once and kept; delete its Secret to rotate it. See [Value shapes](#value-shapes) |
| metrics.enabled | bool | `false` | Expose Prometheus metrics at `/metrics` (`ENABLE_METRICS`). The endpoint has no authentication and is reachable through the Ingress and HTTPRoute |

### SMTP

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| smtp.enabled | bool | `false` | Send email, e.g. for password resets and invitations |
| smtp.host | string | `""` | SMTP server host name (`EMAIL_HOST`). Required if `enabled` is `true` |
| smtp.port | int | `25` | SMTP server port (`EMAIL_PORT`) |
| smtp.useTLS | bool | `false` | Use STARTTLS (`EMAIL_USE_TLS`) |
| smtp.useSSL | bool | `false` | Use implicit TLS (`EMAIL_USE_SSL`) |
| smtp.emailFrom | string | `""` | Sender address (`DEFAULT_FROM_EMAIL`) |
| smtp.username | object | not set | SMTP user (`EMAIL_HOST_USER`). Not set sends without authentication. `value` is rendered with `tpl`. See [Value shapes](#value-shapes) |
| smtp.password | object | not set | SMTP password (`EMAIL_HOST_PASSWORD`). `value` is rendered with `tpl`. See [Value shapes](#value-shapes) |

### S3

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| s3.enabled | bool | `false` | Store uploaded media in an S3-compatible bucket instead of on the media volume. Set `persistence.media.enabled: false` with it |
| s3.bucketName | string | `""` | Bucket name (`S3_BUCKET_NAME`). Required if `enabled` is `true` |
| s3.regionName | string | `""` | Region (`S3_REGION_NAME`). Empty does not set it |
| s3.endpointUrl | string | `""` | Endpoint URL of an S3-compatible service (`S3_ENDPOINT_URL`). Empty does not set it |
| s3.customDomain | string | `""` | Custom domain the media is served from (`S3_CUSTOM_DOMAIN`). Empty does not set it |
| s3.querystringAuth | bool | `true` | Sign media URLs (`S3_QUERYSTRING_AUTH`) |
| s3.accessKey | object | not set | Access key ID (`S3_ACCESS_KEY`). Required if `enabled` is `true`. `value` is rendered with `tpl`. See [Value shapes](#value-shapes) |
| s3.secretAccessKey | object | not set | Secret access key (`S3_SECRET_ACCESS_KEY`). Required if `enabled` is `true`. `value` is rendered with `tpl`. See [Value shapes](#value-shapes) |

### SSO

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| sso.enabled | bool | `false` | Enable single sign-on with OpenID Connect. Sets `SOCIAL_PROVIDERS` to the OpenID Connect provider app and builds `SOCIALACCOUNT_PROVIDERS` from `providers`, unless `env` sets them. Requires `providers` or `env.SOCIALACCOUNT_PROVIDERS` |
| sso.providers | object | `{}` | OpenID Connect providers, keyed by their allauth `provider_id`. Each has `serverUrl` (the issuer URL), `clientId` and `clientSecret` (secret settings without `generate`), and optionally `name` (the button label, default the key) and `settings` (further allauth app settings, e.g. `scope`). See [Single sign-on](#single-sign-on) |

### AI

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| ai.enabled | bool | `true` | Enable the AI features (`SPACE_AI_ENABLED`). Providers and API keys are configured in the Tandoor UI |
| ai.creditsMonthly | string | not set | Monthly AI credits per space (`SPACE_AI_CREDITS_MONTHLY`). Not set keeps the Tandoor default |
| ai.rateLimit | string | `""` | Rate limit of the AI requests (`AI_RATELIMIT`), e.g. `10/hour`. Empty keeps the Tandoor default |
| ai.allowedUrls | string | `""` | URLs AI providers may use (`AI_ALLOWED_URLS`), e.g. `https://ai.example.com/v1/`. Empty keeps the Tandoor default |
| ai.localModelCostMap | bool | `false` | Use the price map shipped with litellm (`LITELLM_LOCAL_MODEL_COST_MAP`) instead of fetching it from GitHub on every start |

----------------------------------------------
Autogenerated from chart metadata using [helm-docs v1.16.1](https://github.com/norwoodj/helm-docs/releases/v1.16.1)
