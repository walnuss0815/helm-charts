# Repository Guidance for AI Agents

This repository contains Helm charts for self-hosted applications. Every chart follows the same pattern, so someone who knows one chart can configure any other. Charts are tool-agnostic: they must not contain Argo CD-specific configuration (no `argocd.argoproj.io/*` annotations, no sync waves, no hooks for Argo CD). Shared logic is copied between charts (there is no library chart), so keep copies identical.

## 1. Chart Creation Protocol
- **Foundation:** All new Helm charts **must** be generated using the default Helm starter template (`helm create <chart-name>`). Do not use custom starters or write templates from scratch unless absolutely necessary.
- **Modifications:** Modify the starter templates only to add necessary features or fix GitOps-related issues. Keep the standard Helm structure intact.
- **Starter files:** Keep every starter file, except `templates/hpa.yaml` (keep it only if the workload scales horizontally, i.e. is stateless) and the files listed under 7.1 as conditional.
- **Starter defaults to replace:** `resources: {}`, the comment "We usually recommend not to specify default resources", `serviceAccount.automount: true`, and `kubernetes.io/ingress.class` examples (use `className`).
- **Image versions:** `image.tag` stays empty, so the image tag is the `appVersion` of `Chart.yaml`. Renovate updates `appVersion` only through a `# renovate: image=<image>` line directly above it. Other image tags in `values.yaml` use a `# renovate: datasource=docker depName=<image>` line above their `# --` block (see 4).

## 2. GitOps & Compatibility
- **Deterministic Output:** Templates must render deterministically. Never use `randAlphaNum` or `lookup`: GitOps tools render without cluster access, so `lookup` returns nothing and random values change on every render. Passwords come from the user or from an operator (e.g. CloudNativePG `<cluster>-app`).
- **Namespaces:** Never set `metadata.namespace` in templates. `.Release.Namespace` is fine inside `NOTES.txt` and in references (e.g. DNS names).
- **Hooks:** The only Helm hooks allowed are test pods (`helm.sh/hook: test`). For ordering, use tool-agnostic means: init containers and application retries.

## 3. Sensible Defaults
- The `values.yaml` file must contain **only sensible defaults**.
- **Security:** Non-root by default: `runAsNonRoot: true`, `capabilities.drop: [ALL]`, `seccompProfile.type: RuntimeDefault`, `allowPrivilegeEscalation: false`. Deviate only if the image cannot run as non-root. Then the `# --` description of `podSecurityContext`/`securityContext` states the reason, and the chart's `README.md.gotmpl` has a section explaining it.
- **Service account:** `serviceAccount.automount: false` (no chart talks to the Kubernetes API).
- **Resources:** Every container has CPU and memory requests and a memory limit, and no CPU limit. Values are small and based on upstream documentation or measurement.
- **Probes:** An empty object (`{}`) disables a probe.
- **Persistence:** Data volumes are on by default and follow 7.3.
- **Add-ons:** Ingress, HTTPRoute, ServiceMonitor, PodMonitor, HPA, PDB and NetworkPolicy exist only where they apply to the app and are `enabled: false` by default (a PDB for a bundled database is rendered only for more than one instance, see 7.6).
- **Required values and bundled dependencies:** see 7.5.

## 4. Best Practices & Compatibility
- **Kubernetes Support:** Charts must be compatible with the **last 3 minor versions** of Kubernetes. Check locally, for each of the three versions `v`, with `kubeconform` (CRD schemas make CloudNativePG `Cluster`, `ServiceMonitor`, `PodMonitor` and `HTTPRoute` validated):
  ```bash
  helm template t charts/<chart> -f charts/<chart>/ci/base-values.yaml | kubeconform -strict -summary -kubernetes-version "$v" -schema-location default -schema-location 'https://raw.githubusercontent.com/datreeio/CRDs-catalog/main/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json'
  ```
  The expected result is `Invalid: 0, Errors: 0`. The rendered output must be identical on Helm 3 and Helm 4. CI runs both checks for every `ci/*-values.yaml` with `.github/scripts/check-chart.sh`, which also runs locally: `KUBERNETES_VERSIONS="1.35.0 1.36.0 1.37.0" .github/scripts/check-chart.sh charts/<chart>` (set `HELM3` to a Helm 3 binary for the Helm 3/4 diff).
- **API Versions:** Always use up-to-date Kubernetes API versions. Avoid deprecated APIs (e.g. Ingress uses `networking.k8s.io/v1`, CloudNativePG uses the Barman Cloud plugin, not the deprecated in-tree `barmanObjectStore` or `monitoring.enablePodMonitor`).
- **Linting:** Before every PR run `helm lint --strict charts/<chart>` and `ct lint --config ct.yaml --charts charts/<chart>` (run `helm dependency build charts/<chart>` first if the chart has dependencies). CI also runs `ct install` once per `ci/*-values.yaml`, so the chart must install with each of these files. All templates must render valid YAML with the standard labels.
- **Dependencies:** Register the Helm repository of every chart dependency in `ct.yaml` (`chart-repos`) and in the "Add Helm repositories" step of `.github/workflows/release.yaml`. A chart can depend only on a version of a sibling chart that is already released. CI installs the operators a chart needs for `ct install`, and enforces the chart's Pod Security level, from `charts/<chart>/ci/cluster.yaml` (`podSecurity`: `restricted` by default or `baseline`; `operators`: Helm charts or manifest URLs in install order; listed in `.helmignore`).
- **Renovate:** A chart with `# renovate: datasource=` hints in its `values.yaml` must be listed in the values manager of `.github/renovate.json` (the `helm-values` manager is disabled).
- **Breaking changes:** A change is breaking if it renames, removes or retypes a key, or changes behaviour for existing releases. It needs the removed-key guard and the upgrade note from 7.8.

## 5. Documentation Standard (`helm-docs`)
- **Format:** The `values.yaml` file **must** be documented using the [helm-docs](https://github.com/norwoodj/helm-docs) format. Every key has a `# --` description, and every key (or its parent) has a `# @section --`.
- **Comments:** Document each key with a `# -- <description>` comment directly above it. The description may continue over several `#` lines; `helm-docs` joins them with spaces into a single table cell. Do not use `## @param`/`## @extra`; that is the syntax of Bitnami's readme-generator and is ignored by `helm-docs`.
- **Parser rules:** The marker must be exactly `# --` (one space before `--`); `#   --` is not recognised and the description is lost. Only the last comment group starting with `# --` above a key counts, and comment lines above it in the same block are dropped. Put unrelated comments (e.g. `# renovate:` hints) above the `# --` line, never below it. Do not put `# --` comments on list items (e.g. inside `ingress.hosts`); they only add noise rows.
- **Nested keys:** Describing a non-empty map or list hides its undocumented children in the README. Either describe only the parent, or describe the parent and every child that needs its own row.
- **Annotations:** Lines must follow the description in this order: `# @default -- <text>` when the literal default would be misleading (e.g. `not set` for secret objects; never repeat the literal default), then `# @section -- <name>`. Use `# @ignored` to hide internal keys. Do not use `# @raw`; it inserts line breaks that break the Markdown values table.
- **Examples:** Descriptions may contain short inline examples in backticks (e.g. `` `nvidia.com/gpu: "1"` ``). Never put fenced code blocks or multi-line YAML in a `# --` block; they render as one broken line. Put longer examples in the chart's `README.md.gotmpl`. Keep commented-out example values on the lines *below* the key, not inside the `# --` block. Ingress examples use `className`, never `kubernetes.io/ingress.class`.
- **Style:** No trailing period in descriptions. Links are inline Markdown links, never `# ref:` lines.
- **Sections:** Group the README values table with `# @section -- <name>` (exact spacing) after a key's description. Keys without a section are listed under "Other Values", which must stay empty. `## @section <name>` lines are optional, human-only headings in `values.yaml`; `helm-docs` ignores them. Use only these names, in this order, both for the sections and for the blocks of `values.yaml` from top to bottom:

  | Section | Keys |
  |---------|------|
  | `General` | `replicaCount`, `image`, `imagePullSecrets`, `nameOverride`, `fullnameOverride`, `serviceAccount`, `podAnnotations`, `podLabels` |
  | `Application` | app settings; a chart may split them into further named sections such as `SSO` or `SMTP` |
  | `Security` | `podSecurityContext`, `securityContext` |
  | `Networking` | `service`, `ingress`, `httpRoute`, `networkPolicy` |
  | `Resources` | `resources`, probes, `autoscaling` |
  | `Environment` | `env`, `envFrom` |
  | `Storage` | `persistence`, `volumes`, `volumeMounts` |
  | `Database` | `postgres` (including `postgres.podMonitor`) |
  | `Cache` | `redis`, `valkey` |
  | `Monitoring` | `serviceMonitor`, `podMonitor` |
  | `Scheduling` | `nodeSelector`, `tolerations`, `affinity`, `topologySpreadConstraints`, `podDisruptionBudget` |
  | `Extras` | `extraManifests` |

- **Order:** CI runs `helm-docs` with `--sort-values-order=file`, so the README lists sections and rows in the order of `values.yaml`.

- **Standard wording:** Describe recurring keys the same way in every chart, copying the text verbatim. A chart may append a chart-specific fact (e.g. `image.tag`: "..., prefixed with `v`").

  | Key | Description |
  |-----|-------------|
  | `replicaCount` | Number of pod replicas |
  | `image.repository` | Container image repository |
  | `image.pullPolicy` | Image pull policy |
  | `image.tag` | Image tag. Defaults to the chart's `appVersion` if not set |
  | `imagePullSecrets` | Secrets for pulling images from a private registry |
  | `nameOverride` / `fullnameOverride` | Override the chart name / the full resource name |
  | `serviceAccount.create` | Specifies whether a service account should be created |
  | `serviceAccount.automount` | Automatically mount the service account's API credentials |
  | `serviceAccount.annotations` | Annotations to add to the service account |
  | `serviceAccount.name` | Name of the service account to use. If not set and `create` is `true`, a name is generated using the fullname template |
  | `podAnnotations` | Annotations to add to the pod |
  | `podLabels` | Labels to add to the pod |
  | `podSecurityContext` | Pod-level security context |
  | `securityContext` | Container-level security context |
  | `service.type` | Kubernetes Service type |
  | `service.port` | Service port |
  | `ingress.enabled` | Specifies whether an Ingress should be created |
  | `ingress.className` | Ingress class name |
  | `ingress.annotations` | Annotations to add to the Ingress |
  | `ingress.hosts` | Ingress hosts and their paths |
  | `ingress.tls` | Ingress TLS configuration |
  | `httpRoute.enabled` | Specifies whether a Gateway API HTTPRoute should be created |
  | `httpRoute.annotations` | Annotations to add to the HTTPRoute |
  | `httpRoute.parentRefs` | Gateways the HTTPRoute attaches to |
  | `httpRoute.hostnames` | Hostnames the HTTPRoute matches |
  | `httpRoute.rules` | HTTPRoute rules, e.g. path matches and filters |
  | `resources` | CPU and memory requests and the memory limit of the container |
  | `autoscaling.*` | Horizontal Pod Autoscaler: `enabled` creates it, `minReplicas` / `maxReplicas` bound the replica count, `targetCPUUtilizationPercentage` is the CPU target |
  | `livenessProbe` / `readinessProbe` / `startupProbe` | Liveness / readiness / startup probe configuration. Empty (`{}`) disables the probe |
  | `env` | Additional environment variables as a map of variable name to a value, or to a Kubernetes `valueFrom` object, e.g. `` `MY_SECRET: {secretKeyRef: {name: my-secret, key: my-key}}` `` |
  | `envFrom` | Additional environment variables from ConfigMaps or Secrets, using the Kubernetes `envFrom` list syntax |
  | `volumes` | Additional volumes, using the Kubernetes `volumes` syntax |
  | `volumeMounts` | Additional volume mounts, using the Kubernetes `volumeMounts` syntax |
  | `persistence.<name>.enabled` | Create a PersistentVolumeClaim for this volume. If `false` and `existingClaim` is not set, an `emptyDir` is used |
  | `persistence.<name>.existingClaim` | Name of an existing PersistentVolumeClaim to use instead of creating one. Rendered with `tpl` |
  | `persistence.<name>.keep` | Keep the created PersistentVolumeClaim when the release is uninstalled (`helm.sh/resource-policy: keep`) |
  | `persistence.<name>.annotations` | Annotations to add to the PersistentVolumeClaim |
  | `persistence.<name>.storageClass` | Storage class of the PersistentVolumeClaim. Empty omits the field, `-` sets `storageClassName: ""` |
  | `persistence.<name>.accessModes` | Access modes of the PersistentVolumeClaim |
  | `persistence.<name>.size` | Size of the PersistentVolumeClaim |
  | `nodeSelector` | Node labels for pod assignment |
  | `tolerations` | Tolerations for pod assignment |
  | `affinity` | Affinity rules for pod assignment |
  | `serviceMonitor.enabled` | Specifies whether a Prometheus Operator ServiceMonitor should be created |
  | `postgres.enabled` | Deploy a bundled CloudNativePG `Cluster`. If `false`, an external database configured with the keys below is used |
  | `postgres.host` | Host of the external database. Ignored if `enabled` is `true` |
  | `postgres.port` | Port of the external database |
  | `postgres.database` | Name of the database |
  | `postgres.username` | Database user |
  | `postgres.password` | Database password. Required for an external database; optional for the bundled `Cluster`, which generates one if not set |
  | `postgres.instances` | Number of instances of the bundled `Cluster`. A PodDisruptionBudget is created if greater than 1 |
  | `postgres.storage.size` | Storage size of each instance of the bundled `Cluster` |
  | `redis.host` | Host of the Redis-compatible server. Empty uses the bundled Valkey |
  | `<secret>.value` | Plain-text value, stored in a chart-managed Secret and referenced through `secretKeyRef`, never written into the pod spec. Ignored if `secretKeyRef.name` is set. Prefer `secretKeyRef` |
  | `<secret>.secretKeyRef.name` / `.key` | Name of an existing Secret / Key within the Secret. Required if `name` is set |
  | `extraManifests` | Extra Kubernetes manifests to deploy alongside the chart. Each entry is a string or a map and is rendered with `tpl` |

- **Key names:** Never use YAML 1.1 boolean words (`no`, `yes`, `on`, `off`, `y`, `n`) as keys. Helm parses them as booleans, so templates cannot look them up.
- **README:** `README.md` is generated from `README.md.gotmpl` by `helm-docs` (CI regenerates it). Never edit or commit `README.md` by hand. Every chart has a `README.md.gotmpl` that starts from the header templates (lines 1-14) and the `{{ template "chart.valuesSection" . }}` line of `charts/keycloak/README.md.gotmpl`; longer examples and upgrade notes go there. Check locally with `helm-docs --dry-run -c charts/<chart>`: there must be no row without a description (`helm-docs --dry-run -c charts/<chart> | grep -E '\|  \|$'` prints nothing) and no "Other Values" section. Do not rely on `helm-docs -x`: it only recognises the old `# key -- text` comment style and reports `# --` comments as missing.

## 6. Branches, Commits, Pull Requests and Versioning
- **Branch Naming:** Use the [conventional branch](https://conventional-branch.github.io/#specification) specification with the types `feat/`, `fix/` and `chore/` (CI, docs and refactor work go under `chore/`). `renovate/*` and `gh-pages` are documented extensions.
- **Commit Messages:** Use [conventional commits](https://www.conventionalcommits.org/en/v1.0.0/#specification) with the chart name as scope, e.g. `feat(webdav): add httpRoute`. Pull requests are rebase-merged, so every commit lands on `main` as written.
- **Pull Request/Merge Request Titles:** Use [conventional commits](https://www.conventionalcommits.org/en/v1.0.0/#specification). If a related issue exists, add it at the end of the title in parentheses and prefixed with a hash, e.g. `(#123)`.
- **Versioning:** Never edit `version` in `Chart.yaml`. On every push to `main`, CI bumps each changed chart from the commits since its last tag: `!` or a `BREAKING CHANGE:` footer is major, `feat` is minor, anything else is patch. All breaking changes of one chart go into one PR, otherwise the chart gets several majors.
- **Sibling chart bumps:** A Renovate PR that bumps a sibling chart to a new major inside a parent chart is closed, not merged. The parent needs passthrough value changes and a `!` commit, done by hand in its own PR.

## 7. Shared chart pattern

### 7.1 Files
Every chart has the `helm create` files, with these rules:

| File | Rule |
|------|------|
| `Chart.yaml` | Real `description` (not "A Helm chart for Kubernetes"); `# renovate: image=<image>` directly above `appVersion` |
| `.helmignore` | Always |
| `README.md.gotmpl` | Always, see 5 |
| `templates/NOTES.txt` | Always |
| `templates/tests/test-connection.yaml` | Every chart with a Service |
| `templates/ingress.yaml`, `templates/httproute.yaml` | Every chart with an HTTP Service, `enabled: false` |
| `templates/hpa.yaml` | Only where the workload scales horizontally; otherwise delete it |
| `templates/extra-manifests.yaml` | Always; renders every `extraManifests` entry, a string or a map, with `tpl` |
| `templates/servicemonitor.yaml` | Where the app exposes Prometheus metrics, `enabled: false` |
| `ci/base-values.yaml` | Always (sets every required value); plus one `ci/*-values.yaml` per notable feature toggle |

A chart without a Service has no Ingress, HTTPRoute or test pod.

- `templates/httproute.yaml` is identical in every chart; copy `charts/webdav/templates/httproute.yaml` (it passes every rule field except `backendRefs` through).
- The test pod uses the pinned `busybox:1.36.1` image, the restricted `securityContext` and `automountServiceAccountToken: false`, as in `charts/tika/templates/tests/test-connection.yaml`. It runs `wget -q -T 10` against an endpoint that returns 2xx, or `nc -z -w 10` if the app has no unauthenticated 2xx endpoint.

### 7.2 Env and volumes
Every chart has all four keys, even if empty. Multi-component charts use the same keys per component (e.g. `server.env`).

| Key | Type | Meaning |
|-----|------|---------|
| `env` | map | Variable name to a string value, or to a Kubernetes `valueFrom` object |
| `envFrom` | list | Kubernetes `envFrom` list (`configMapRef` / `secretRef`) |
| `volumes` | list | Kubernetes `volumes`, as in `helm create` |
| `volumeMounts` | list | Kubernetes `volumeMounts`, as in `helm create` |

- A `_helpers.tpl` define `<chart>.env` renders `env`: a map value is rendered as `valueFrom`; any other value (numbers and booleans included) is rendered with `tpl`, then as a quoted string. `envFrom` is rendered with `toYaml`.
- The chart's own variables come first, then the user `env` entries. A chart variable is skipped if `env` sets the same name (`{{- if not (hasKey (.Values.env | default dict) "<NAME>") }}`), so a same-name `env` entry replaces it and no container has a duplicate env name.
- Never use `extraEnv`, `extraEnvFrom`, a map-typed `envFrom`, `extraVolumes` or `extraVolumeMounts`.

### 7.3 Persistence
```yaml
persistence:
  <name>:
    enabled: true        # data volumes: true; caches may default to false
    existingClaim: ""
    keep: true
    annotations: {}
    storageClass: ""
    accessModes: [...]
    size: ...
```
- PVC names (`<fullname>-<name>`, unless the chart already names them differently), `accessModes` and `size` defaults never change in an existing chart, so an upgrade adopts the existing PVC and never patches immutable fields.
- `existingClaim` set: mount it and create no PVC, whatever `enabled` says. It is rendered with `tpl` (parent charts pass template strings).
- `enabled: false` and no `existingClaim`: mount an `emptyDir` (with an optional `sizeLimit`). A volume shared by several pods fails rendering instead, naming the key.
- The PVC is rendered only if `enabled` and no `existingClaim`. `keep` sets `helm.sh/resource-policy: keep`. `storageClass`: empty omits the field, `-` renders `storageClassName: ""`. Copy the template from `charts/webdav/templates/pvc.yaml` (one volume) or `charts/paperless-ai/templates/pvc.yaml` (a `range` over several volumes). Every PVC template takes its name from `<chart>.claimName`, never from a separate `printf`.
- Two `_helpers.tpl` defines resolve a volume: `<chart>.claimName` (the `existingClaim` rendered with `tpl`, else the PVC name if enabled, else empty) and `<chart>.volumeSource` (the `persistentVolumeClaim`, the shared-volume failure, or the `emptyDir`).

### 7.4 Secrets
- A secret object is `{value, secretKeyRef: {name, key}}`. `value` is plain text; if the chart used `tpl` on it before, it still does, before storing it.
- A chart-managed Secret (`templates/secret.yaml`) is rendered only for values that are set and have no `secretKeyRef.name`. The Secret is `Opaque` with `data` base64-encoded. The pod reads it through `secretKeyRef`; the value is never written into the pod spec. Reference: `charts/webdav/templates/secret.yaml`.
- Two `_helpers.tpl` defines handle a secret object, copied from `charts/webdav/templates/_helpers.tpl`: `<chart>.secretConfigured` (true if `value` or `secretKeyRef.name` is set) and `<chart>.secretKeyRef` (the user's Secret if `secretKeyRef.name` is set, else the chart-managed one). A chart with a single secret may inline the same logic (`charts/text-embeddings-inference`).
- `secretKeyRef.name` set: use that Secret (`name` and `key` rendered with `tpl`). `key` is then required: rendering fails with `<path>.secretKeyRef.key is required when <path>.secretKeyRef.name is set`, and never falls back to `.value`.
- An env entry for a secret is rendered only if `<chart>.secretConfigured` is true, as `valueFrom:` followed by `<chart>.secretKeyRef`. A required secret keeps its `fail` message, checked with the same helper.
- Existing chart-managed Secrets keep their names, because renaming changes `bootstrap.initdb.secret.name` on existing `Cluster`s. New ones are named `<fullname>` or `<fullname>-<purpose>`.
- Pods that consume a chart-managed Secret carry `checksum/secret: {{ include (print $.Template.BasePath "/secret.yaml") . | sha256sum }}`.
- Exception: an env value that only composes other variables with `$(VAR)` (e.g. a database URL) stays a plain `value:`, because Kubernetes expands `$(VAR)` only there. It contains no secret itself.
- Exception: an app that reads its secrets from files (`*_FILE` variables, e.g. `charts/immich-kiosk`) mounts the same Secrets as files instead of using `secretKeyRef`.

### 7.5 Required values and bundled dependencies
- A value without a sensible default (credentials, hostnames, upstream URLs) is required: the chart fails with a message naming the key and giving an example (`required` or `fail`). `ci/base-values.yaml` sets these.
- Dependencies the app needs to run are bundled and on by default: a CloudNativePG `Cluster`, Valkey, and sibling charts the app needs. A chart with a bundled `Cluster` therefore requires the CloudNativePG operator.

### 7.6 Database (CloudNativePG)
Every chart that needs PostgreSQL renders its own CloudNativePG `Cluster` (no dependency on a PostgreSQL chart, no official `cluster` subchart). `charts/keycloak` is the reference: copy `templates/postgres-cluster.yaml`, `postgres-backup.yaml`, `postgres-podmonitor.yaml`, the database part of `secret.yaml` (basic-auth Secret `<fullname>-postgresql-credentials`), the database helpers in `_helpers.tpl` (`databaseClusterName`, `databaseHost`, `databasePort`, `databaseCredentialName`, `databasePasswordProvided`, `bootstrapSecretName`, `databasePasswordEnv`, `databaseImage`, `backupObjectStoreName`, `backupObjectStoreCreate`, `walArchivingEnabled`), the database checks in `_validate.tpl` and the `postgres` block of `values.yaml`. Leave out the keycloak-only keys (`tls`, `urlProperties`, `poolMaxSize`); chart-specific keys stay in their chart (e.g. immich `vchord`, `extraExtensions`, `sslMode`, `superuser`).

```yaml
postgres:
  enabled: true            # bundled Cluster; false = external database
  keep: true               # helm.sh/resource-policy: keep on the Cluster
  annotations: {}
  host: ""                 # external only
  port: 5432
  database: <app>
  username: <app>
  password:                # external: required; bundled: optional, else operator-generated
    value: ""
    secretKeyRef: {name: "", key: ""}
  bootstrapSecretOverride: ""  # existing basic-auth Secret used as initdb.secret instead of the chart-managed one
  image: {repository: ghcr.io/cloudnative-pg/postgresql, tag: "18.6-standard-trixie"}
  instances: 1
  storage: {storageClass: "", size: 8Gi}
  resources: {...}         # small requests and a memory limit, e.g. 100m/256Mi, limit 1Gi
  parameters: {}
  initdb: {}               # passed to bootstrap.initdb except database/owner/secret
  podSecurityContext: {}
  securityContext: {}
  nodeSelector: {}
  tolerations: []
  affinity: {}
  backup: {...}            # as in keycloak: plugin or volumeSnapshot, off by default
  recovery: {...}          # as in keycloak
  podMonitor: {enabled: false, labels: {}}
```

- `enablePDB` is rendered as `gt (int $pg.instances) 1`; there is no `postgres.enablePDB` key.
- `nodeSelector` and `tolerations` are separate keys, merged into `spec.affinity` and rejected if also set inside `postgres.affinity` (see `charts/keycloak/templates/postgres-cluster.yaml` and `_validate.tpl`).
- Credentials: if a password is supplied, the chart-managed Secret (or the user's Secret) is the `initdb.secret` and the app reads from it, so CloudNativePG creates no `<cluster>-app`; otherwise the app reads `<cluster>-app`. The host is `<cluster>-rw` if bundled, `postgres.host` if external. An app that needs a URL builds it with `$(VAR)` (see 7.4).
- `managed.roles`, where used, renders every defaulted field (`ensure`, `connectionLimit`, `inherit`, `login`, `superuser`); otherwise the API server defaults cause permanent diffs.
- The `Cluster` name and `storage.size` of an existing chart never change. New charts use `8Gi`.
- The image tag carries a `# renovate: datasource=docker depName=ghcr.io/cloudnative-pg/postgresql` line above its `# --` block. PostgreSQL major upgrades stay manual.
- Deleting a `Cluster` deletes its PVCs; this is why `keep: true` is the default.

### 7.7 Valkey
Charts that need Redis use the Valkey subchart toggle `valkey.enabled: true` and the connection keys `redis.host` (empty = bundled), `redis.port`, `redis.dbindex`, `redis.username` and `redis.password.{value,secretKeyRef}`, as `charts/immich` does. The chart builds any URL the app needs from these keys.

### 7.8 Upgrade safety
Helm silently ignores unknown values, and for volumes and databases that means empty data. Therefore:
- **Removed-key guard:** a breaking chart fails rendering if a removed, renamed or retyped key is set, naming the new key. Put one `if` per old key in `templates/_validate.tpl` inside the define `<chart>.validateValues`, checking the highest removed node (`.Values.database`, not `.Values.database.host`) with `hasKey` on its parent map (`hasKey .Values "database"`, `hasKey .Values.postgres "persistence"`), so an empty or falsy old value fails too; the parent maps must still exist in `values.yaml`. The message format is `<old> was removed: use <new> (see Upgrading in the chart README)`. Include the define on the first line of the main workload template: `{{- include "<chart>.validateValues" . }}`. Charts that already have `_validate.tpl` add their guards there. Keep a guard for at least one major. Reference: `charts/webdav/templates/_validate.tpl` (and `charts/keycloak/templates/_validate.tpl`).
- **Upgrade note:** a breaking chart's `README.md.gotmpl` has a section `## Upgrading to vN.0.0` (N = current major in `Chart.yaml` + 1) with an old key to new key table and every behaviour change. If an upgrade can delete data (e.g. an old bundled database), the note tells the user the backup step to run before upgrading.
- **Upgrade check:** render the last released chart (`git archive origin/main charts/<chart>`) and the new one with equivalent values: PVC names and specs, Secret names, `Cluster` names and `postgres.storage.size` must be identical, except for Secrets added on purpose. Rendering with each old key set must fail with the new-key hint.
- **Commits:** breaking commits use `!` and a `BREAKING CHANGE:` footer, see 6.
