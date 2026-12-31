# Repository Guidance for AI Agents

This repository contains Helm charts for self-hosted applications. Every chart follows the same pattern, so someone who knows one chart can configure any other. Charts are tool-agnostic: they must not contain Argo CD-specific configuration (no `argocd.argoproj.io/*` annotations, no sync waves, no hooks for Argo CD); docs may name tool-specific annotations as examples. Shared logic is copied between charts (there is no library chart), so keep copies identical.

`charts/webdav` and `charts/keycloak` are the reference charts: every "copy from" below points at one of them.

**Migration:** a chart counts as migrated once it has `values.schema.json`. Changes to an unmigrated chart follow that chart's existing patterns. Only the chart's dedicated migration PR applies the rules below, all at once, so the chart gets exactly one major (see 7.8).

## 1. Chart Creation Protocol
- **Foundation:** All new Helm charts **must** be generated using the default Helm starter template (`helm create <chart-name>`). Do not use custom starters or write templates from scratch unless absolutely necessary.
- **Modifications:** Modify the starter templates only to add necessary features or fix GitOps-related issues. Keep the standard Helm structure intact.
- **Starter files:** Keep every starter file, except `templates/hpa.yaml` (keep it only if the workload scales horizontally, i.e. is stateless) and the files listed under 7.1 as conditional.
- **Starter defaults to replace:** `resources: {}`, the comment "We usually recommend not to specify default resources", `serviceAccount.automount: true`, and `kubernetes.io/ingress.class` examples (use `className`).
- **Image versions:** `image.tag` stays empty, so the image tag is the `appVersion` of `Chart.yaml`. Renovate updates `appVersion` only through a `# renovate: image=<image>` line directly above it. Other image tags in `values.yaml` use a `# renovate: datasource=docker depName=<image>` line above their `# --` block (see 4); image tags in templates (test pods) use the same line directly above their `image:` line.

## 2. GitOps & Compatibility
- **Deterministic Output:** Templates must render deterministically. Never use `randAlphaNum` or `lookup`: GitOps tools render without cluster access, so `lookup` returns nothing and random values change on every render. Passwords come from the user, from an operator (e.g. CloudNativePG `<cluster>-app`) or from the External Secrets Operator (see 7.4).
- **Namespaces:** Never set `metadata.namespace` in templates. `.Release.Namespace` is fine inside `NOTES.txt` and in references (e.g. DNS names).
- **Hooks:** The only Helm hooks allowed are test pods (`helm.sh/hook: test`). For ordering, use tool-agnostic means: init containers and application retries.

## 3. Sensible Defaults
- The `values.yaml` file must contain **only sensible defaults**.
- **Security:** Non-root by default: `runAsNonRoot: true`, `capabilities.drop: [ALL]`, `seccompProfile.type: RuntimeDefault`, `allowPrivilegeEscalation: false`, `readOnlyRootFilesystem: true` with an `emptyDir` (with `sizeLimit`) for every path the app writes. Deviate only if the image cannot run that way. Then the `# --` description of `podSecurityContext`/`securityContext` states the reason, and the chart's `README.md.gotmpl` has a section explaining it.
- **Service account:** `serviceAccount.automount: false` (no chart talks to the Kubernetes API). The pod spec renders `automountServiceAccountToken: {{ .Values.serviceAccount.automount }}`, so the setting also applies with `serviceAccount.create: false`.
- **Resources:** Every container (main, init, sidecars, test pod, CNPG instances and the Barman Cloud sidecar, subcharts) has CPU and memory requests and limits.
  - Requests are the steady state.
  - CPU limits are whole cores, at least `"1"`, at least `"2"` for JVM, ML, OCR and transcoding workloads, and at least 1.5 times the peak including startup. This holds for init containers and test pods too.
  - Memory limit = peak × 1.25 to 1.5 and at most 4 times the request. JVM containers and CloudNativePG instances set the memory request equal to the limit.
  - Values come from upstream documentation or measurement; the `resources` description says which, where they are not measured.
  - A runtime that sizes its threads from the node's CPUs instead of the cgroup limit gets its thread-count variable from `limits.cpu` via `resourceFieldRef`, skipped if `env` sets it. Go ≥ 1.25 and the JVM read the cgroup limit and need none.
- **Probes:** Every long-running container has a liveness and a readiness probe, plus a `startupProbe` if its start time varies. Probe target, in order of preference: a health endpoint, an unauthenticated 2xx/3xx path, `tcpSocket`, `exec` (webdav uses `tcpSocket` because every path requires authentication). Liveness probes may check dependencies. `null` disables a probe; an empty object (`{}`) does not, because Helm merges it into the default. A default of `{}` (no probe) needs the reason in its `# --` text.
- **Persistence:** User data, app state, derived data needed at start and caches go on PVCs with `enabled: true` (see 7.3); disabled, they fall back to an `emptyDir` with `sizeLimit`. Never `ReadWriteMany` for SQLite. Scratch space is always an `emptyDir` with `sizeLimit`; growing scratch directories (e.g. `/tmp`) get a `tmpSizeLimit` key. Exception: an app whose back-pressure reads the file system's free space uses a generic ephemeral volume of fixed size instead (`charts/immich-optimizer`). Existing PersistentVolumes are used only via `existingClaim`. No backup-tool defaults (labels or annotations).
- **Single-writer apps:** `strategy: Recreate`, a Deployment with a PVC (no StatefulSet, no HPA), and rendering fails if `replicaCount > 1` (`charts/webdav/templates/_validate.tpl`).
- **Secrets:** Secrets the chart owns default to `generate: true`: the chart may choose the value, because everyone else reads it from the Secret (signing keys, passwords of bundled components, the app's own admin or API password). Secrets issued outside the chart (SMTP or LLM credentials, OIDC client secrets) and identities never have `generate` (see 7.4).
- **Add-ons:** Ingress, HTTPRoute, ServiceMonitor, PodMonitor, HPA, PDB and NetworkPolicy exist only where they apply to the app and are `enabled: false` by default (a PDB for a bundled database is rendered only for more than one instance, see 7.6).
- **Required values and bundled dependencies:** see 7.5.

## 4. Best Practices & Compatibility
- **Kubernetes Support:** Charts must be compatible with the **last 3 minor versions** of Kubernetes, and the rendered output must be identical on Helm 3 and Helm 4. `.github/scripts/check-chart.sh` checks a chart without a cluster: for every `ci/*-values.yaml` the Helm 3/4 diff and `kubeconform -strict` for each version (with the CRD schemas of datreeio's CRDs-catalog, so CloudNativePG, Prometheus Operator, Gateway API and External Secrets resources are validated; expected `Invalid: 0, Errors: 0`), then the `values.schema.json` drift and `jq` checks and `helm unittest`. CI runs it for every changed chart; locally: `KUBERNETES_VERSIONS="1.35.0 1.36.0 1.37.0" HELM3=<helm 3 binary> HELM4=<helm 4 binary> .github/scripts/check-chart.sh charts/<chart>` (`HELM4` defaults to `helm`, so without it the diff compares `HELM3` with whatever `helm` is on the `PATH`; without `HELM3` the diff is skipped).
- **API Versions:** Always use up-to-date Kubernetes API versions. Avoid deprecated APIs (e.g. Ingress uses `networking.k8s.io/v1`, CloudNativePG uses the Barman Cloud plugin, not the deprecated in-tree `barmanObjectStore` or `monitoring.enablePodMonitor`; ESO uses `external-secrets.io/v1` and `generators.external-secrets.io/v1alpha1`).
- **Linting:** Before every PR run `helm lint --strict charts/<chart>` and `ct lint --config ct.yaml --charts charts/<chart>` (run `helm dependency build charts/<chart>` first if the chart has dependencies). CI also runs `ct install` once per `ci/*-values.yaml` in a kind cluster, with `--upgrade` for changed charts unless a commit is breaking, so the chart must install with each of these files. All templates must render valid YAML with the standard labels.
- **Values schema:** Every chart has a committed `values.schema.json`, generated from the repository root with `helm schema -f charts/<chart>/values.yaml -o charts/<chart>/values.schema.json` ([helm-values-schema-json](https://github.com/losisin/helm-values-schema-json), settings in `.schema.yaml`: unknown keys are rejected, `null` is not added to the types). Helm validates values against it before rendering, so removed, renamed and retyped keys fail with the key's path. Annotations go on the key's own line, two spaces before `#` (see `charts/webdav/values.yaml`):
  - `# @schema additionalProperties: true; skipProperties` on every pass-through or free-form map: all `annotations` and `labels`, `podAnnotations`, `podLabels`, `env`, `nodeSelector`, `affinity`, every `resources`, probes, `podSecurityContext`, `securityContext`, `strategy`, app config maps, CNPG pass-throughs (`parameters`, `initdb`, `inheritedMetadata`, backup and recovery maps), `autoscaling.behavior`. CI fails if the schema closes an empty map.
  - `# @schema itemAdditionalProperties: true` on lists of objects users extend (`httpRoute.parentRefs`, `httpRoute.rules`, `ingress.hosts`, `ingress.tls`, ...), and `# @schema hidden` on the nested `httpRoute.rules[].matches`.
  - Explicit types where inference fails: `# @schema type:[integer,string]` for values that default to `""` but take numbers (`podDisruptionBudget.minAvailable`, autoscaling targets), `[integer, null]` for `null` defaults.
  - Values in `ci/*-values.yaml` must match the schema types (quote strings that look like numbers).
- **Unit tests:** `charts/<chart>/tests/*_test.yaml` ([helm-unittest](https://github.com/helm-unittest/helm-unittest)), run by `check-chart.sh`, with a case for every `fail` and `required` (`failedTemplate.errorMessage`), every removed or retyped key (the schema error, `failedTemplate.errorPattern`), and the three branches of every secret setting (Secret name and key, the ESO pair only for `generate`, the chart-managed Secret only with `value` keys). Reference: `charts/webdav/tests/chart_test.yaml`, `charts/webdav/tests/secrets_test.yaml`.
- **CI values:** `ci/base-values.yaml` sets only the required values (a comment-only file if nothing is required). Every further use case is a self-contained `ci/<use-case>-values.yaml`; fixtures (Secrets, PVCs, an external database) come from `extraManifests`. Where they apply, these files are mandatory: `ci/secret-refs-values.yaml` (every secret setting, identities included, via `secretKeyRef` to Secrets created in `extraManifests`), `ci/secret-values-values.yaml` (every secret setting with `generate: false` and `value`) and `ci/external-db-values.yaml` (an external fixture database, `postgres.sslMode: disable`).
- **Test cluster:** `charts/<chart>/ci/cluster.yaml` (listed in `.helmignore`) describes what CI provides for `ct install`: `podSecurity` (`restricted` by default, or `baseline`), enforced for the release namespace, and `operators` in install order, each with `name` and either `repo`, `version` and `namespace` (Helm chart) or `url` (manifest). List only operators some ci file needs; `optional: true` marks operators that only opt-in features need, matching the "Optional" table of the README Prerequisites. References: `charts/webdav/ci/cluster.yaml` (ESO), `charts/keycloak/ci/cluster.yaml` (CloudNativePG and ESO).
- **Dependencies:** Register the Helm repository of every chart dependency in `ct.yaml` (`chart-repos`). A chart can depend only on a version of a sibling chart that is already released. A chart that a sibling chart uses as a dependency has `enabled: true` as its first `values.yaml` key, with `# @ignored` above its `# --` line (copy from `charts/webdav/values.yaml`): Helm passes the parent's `condition` key `<alias>.enabled` into the subchart values, and the strict schema would reject it.
- **Renovate:** A chart with `# renovate: datasource=` hints in its `values.yaml` must be listed in the values manager of `.github/renovate.json` (the `helm-values` manager is disabled). Test pod images (`templates/tests/*.yaml`) and `ci/cluster.yaml` versions have their own managers.
- **Breaking changes:** A change is breaking if it renames, removes or retypes a key, or changes behaviour for existing releases. It needs the upgrade note from 7.8.

## 5. Documentation Standard (`helm-docs`)
- **Format:** The `values.yaml` file **must** be documented using the [helm-docs](https://github.com/norwoodj/helm-docs) format. Every documented key has a `# --` description and its own `# @section --`.
- **Comments:** Document each key with a `# -- <description>` comment directly above it. The description may continue over several `#` lines; `helm-docs` joins them with spaces into a single table cell. Do not use `## @param`/`## @extra`; that is the syntax of Bitnami's readme-generator and is ignored by `helm-docs`.
- **Parser rules:** The marker must be exactly `# --` (one space before `--`); `#   --` is not recognised and the description is lost. Only the last comment group starting with `# --` above a key counts, and comment lines above it in the same block are dropped. Put unrelated comments (e.g. `# renovate:` hints) above the `# --` line, never below it. Do not put `# --` comments on list items (e.g. inside `ingress.hosts`); they only add noise rows.
- **Nested keys:** Describing a non-empty map or list hides its undocumented children in the README. Either describe only the parent, or describe the parent and every child that needs its own row.
- **Fixed-shape objects:** Secret settings, probes, every `resources`, `podSecurityContext` and `securityContext` get one row: describe the parent only, never its children, and end the description with `See [Value shapes](#value-shapes)`. The shapes are explained once in the README block "Value shapes".
- **Annotations:** Lines must follow the description in this order: `# @default -- <text>` when the literal default would be misleading (never repeat the literal default), then `# @section -- <name>`. Secret settings always have `@default`: `generated` with `generate: true`, `not set` if empty, otherwise the literal value (e.g. `` `admin` ``). Use `# @ignored` to hide internal keys. Do not use `# @raw`; it inserts line breaks that break the Markdown values table. `# @schema` annotations go on the key's line (see 4).
- **Examples:** Descriptions may contain short inline examples in backticks (e.g. `` `nvidia.com/gpu: "1"` ``). Never put fenced code blocks or multi-line YAML in a `# --` block; they render as one broken line. Put longer examples in the chart's `README.md.gotmpl`. Keep commented-out example values on the lines *below* the key, not inside the `# --` block. Ingress examples use `className`, never `kubernetes.io/ingress.class`.
- **Style:** No trailing period in descriptions. Links are inline Markdown links, never `# ref:` lines.
- **Sections:** Group the README values table with `# @section -- <name>` (exact spacing) after a key's description. Keys without a section are listed under "Other Values", which must stay empty. `## @section <name>` lines are optional, human-only headings in `values.yaml`; `helm-docs` ignores them. Each top-level key belongs to exactly one section. Use these sections, in this order, both for the sections and for the blocks of `values.yaml` from top to bottom (skip the ones a chart does not have):

  | Section | Keys |
  |---------|------|
  | `General` | `replicaCount`, `strategy`, `image`, `imagePullSecrets`, `nameOverride`, `fullnameOverride`, `serviceAccount`, `podAnnotations`, `podLabels` |
  | `Security` | `podSecurityContext`, `securityContext` |
  | `Networking` | `service`, `ingress`, `httpRoute`, `networkPolicy` |
  | `Resources` | `resources`, probes, `autoscaling` |
  | `Environment` | `env`, `envFrom` |
  | `Storage` | `persistence`, `tmpSizeLimit`, `volumes`, `volumeMounts` |
  | `Database` | `postgres` (including `postgres.podMonitor`) |
  | `Cache` | `redis`, `valkey` |
  | `Monitoring` | `serviceMonitor`, `podMonitor` |
  | `Scheduling` | `nodeSelector`, `tolerations`, `affinity`, `topologySpreadConstraints`, `priorityClassName`, `terminationGracePeriodSeconds`, `runtimeClassName`, `podDisruptionBudget` |
  | `Extras` | `initContainers`, `extraManifests` |
  | `Application` | app settings and credentials |
  | Protocol sections | `SMTP`, `S3`, `LDAP`, ... |
  | Feature sections | e.g. `SSO`, `OCR`, `AI`, keycloak's `TLS` and `Themes` |

- **Order:** CI runs `helm-docs` with `--sort-values-order file --sort-sections-order file`, so the README lists sections and rows in the order of `values.yaml`.

- **Standard wording:** Describe recurring keys the same way in every chart, copying the text verbatim. A chart may append a chart-specific fact (e.g. `image.tag`: "..., prefixed with `v`"). Fixed-shape objects append `See [Value shapes](#value-shapes)`.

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
  | `service.annotations` | Annotations to add to the Service |
  | `ingress.enabled` | Specifies whether an Ingress should be created |
  | `ingress.className` | Ingress class name |
  | `ingress.annotations` | Annotations to add to the Ingress |
  | `ingress.hosts` | Ingress hosts and their paths |
  | `ingress.tls` | Ingress TLS configuration |
  | `httpRoute.enabled` | Specifies whether a Gateway API HTTPRoute should be created |
  | `httpRoute.annotations` | Annotations to add to the HTTPRoute |
  | `httpRoute.parentRefs` | Gateways the HTTPRoute attaches to |
  | `httpRoute.hostnames` | Hostnames the HTTPRoute matches. Each entry is rendered with `tpl` |
  | `httpRoute.rules` | HTTPRoute rules, e.g. path matches and filters |
  | `resources` | CPU and memory requests and limits of the container |
  | `livenessProbe` / `readinessProbe` / `startupProbe` | Liveness / readiness / startup probe configuration. `null` disables the probe |
  | `autoscaling.enabled` | Specifies whether a Horizontal Pod Autoscaler should be created |
  | `autoscaling.minReplicas` / `.maxReplicas` | Minimum / Maximum number of replicas |
  | `autoscaling.targetCPUUtilizationPercentage` | Target average CPU utilization in percent |
  | `env` | Additional environment variables as a map of variable name to a value, or to a Kubernetes `valueFrom` object, e.g. `MY_SECRET: {secretKeyRef: {name: my-secret, key: my-key}}` |
  | `envFrom` | Additional environment variables from ConfigMaps or Secrets, using the Kubernetes `envFrom` list syntax |
  | `persistence.<name>.enabled` | Create a PersistentVolumeClaim for this volume. If `false` and `existingClaim` is not set, an `emptyDir` is used |
  | `persistence.<name>.existingClaim` | Name of an existing PersistentVolumeClaim to use instead of creating one. Rendered with `tpl` |
  | `persistence.<name>.annotations` | Annotations to add to the PersistentVolumeClaim, e.g. `helm.sh/resource-policy: keep` to keep it when the release is uninstalled |
  | `persistence.<name>.labels` | Labels to add to the PersistentVolumeClaim |
  | `persistence.<name>.storageClass` | Storage class of the PersistentVolumeClaim. Empty omits the field, `-` sets `storageClassName: ""` |
  | `persistence.<name>.accessModes` | Access modes of the PersistentVolumeClaim |
  | `persistence.<name>.size` | Size of the PersistentVolumeClaim |
  | `persistence.<name>.sizeLimit` | Size limit of the `emptyDir` used if `enabled` is `false` and `existingClaim` is not set |
  | `tmpSizeLimit` | Size limit of the `emptyDir` mounted at `/tmp`. Empty for no limit |
  | `volumes` | Additional volumes, using the Kubernetes `volumes` syntax |
  | `volumeMounts` | Additional volume mounts, using the Kubernetes `volumeMounts` syntax |
  | `postgres.enabled` | Deploy a bundled CloudNativePG `Cluster`. If `false`, an external database configured with the keys below is used |
  | `postgres.annotations` | Annotations to add to the CNPG Cluster, e.g. `helm.sh/resource-policy: keep` to keep it when the release is uninstalled |
  | `postgres.inheritedMetadata` | Labels and annotations that CloudNativePG propagates to the resources it creates, in the CNPG `inheritedMetadata` format (`labels`, `annotations`) |
  | `postgres.host` | Host of the external database. Ignored if `enabled` is `true`. Required if `enabled` is `false` |
  | `postgres.port` | Port of the external database |
  | `postgres.database` | Name of the database |
  | `postgres.username` | Database user. Owns the database in the CNPG cluster, so only `value` is supported with the bundled `Cluster` |
  | `postgres.password` | Database password. Required for an external database; optional for the bundled `Cluster`, which generates one if not set |
  | `postgres.sslMode` | TLS mode of the database connection, one of the libpq `sslmode` values `disable`, `allow`, `prefer`, `require`, `verify-ca` and `verify-full`. Empty uses `verify-full` with the bundled cluster and `require` with an external database. Set `disable` for an external database without TLS |
  | `postgres.caSecretKeyRef` | Secret with the CA certificate (PEM) of the database server, as `name` and `key` (default `ca.crt`). Empty uses the CNPG CA Secret `<fullname>-postgresql-ca` with the bundled cluster. Required for `verify-ca` with an external database; `verify-full` without it needs a publicly trusted certificate |
  | `postgres.instances` | Number of instances of the bundled `Cluster`. A PodDisruptionBudget is created if greater than 1 |
  | `postgres.storage.size` | Storage size of each instance of the bundled `Cluster` |
  | `redis.host` | Host of the Redis-compatible server. Empty uses the bundled Valkey |
  | `serviceMonitor.enabled` | Specifies whether a Prometheus Operator ServiceMonitor should be created |
  | `serviceMonitor.annotations` | Annotations to add to the ServiceMonitor |
  | `serviceMonitor.labels` | Extra labels to add to the ServiceMonitor |
  | `serviceMonitor.interval` | Scrape interval |
  | `serviceMonitor.scrapeTimeout` | Scrape timeout |
  | `serviceMonitor.relabelings` | Relabeling rules applied to the targets before scraping, in the Prometheus Operator `relabelings` format |
  | `serviceMonitor.metricRelabelings` | Relabeling rules applied to the samples before ingestion, in the Prometheus Operator `metricRelabelings` format |
  | `nodeSelector` | Node labels for pod assignment |
  | `tolerations` | Tolerations for pod assignment |
  | `affinity` | Affinity rules for pod assignment |
  | `topologySpreadConstraints` | Topology spread constraints for pod assignment |
  | `priorityClassName` | Priority class name of the pod |
  | `terminationGracePeriodSeconds` | Seconds the pod gets to shut down before it is killed |
  | `initContainers` | Additional init containers, using the Kubernetes `initContainers` syntax. The list is rendered with `tpl` |
  | `extraManifests` | Extra Kubernetes manifests to deploy alongside the chart. Each entry is a string or a map and is rendered with `tpl` |
  | `<secret>` (secret setting) | What the value is (and the env variable it becomes) and what changing it does |
  | `<secret>` with `generate: true` | As above, plus: A generated password is created once and kept; delete its Secret to rotate it (with the value's noun instead of `password`, e.g. `secret`) |

- **Key names:** Never use YAML 1.1 boolean words (`no`, `yes`, `on`, `off`, `y`, `n`) as keys. Helm parses them as booleans, so templates cannot look them up.
- **README:** `README.md` is generated from `README.md.gotmpl` by `helm-docs` (CI regenerates it). Never edit or commit `README.md` by hand. Every chart's `README.md.gotmpl` starts with the header templates (lines 1-14 of `charts/webdav/README.md.gotmpl`), then a short introduction and these shared blocks, copied verbatim from `charts/webdav/README.md.gotmpl`:
  - `## Prerequisites`: a table "Required with the default values" (Operator | Needed for | Avoid it with) and a table "Optional" (Operator or CRDs | Needed for), matching the `optional` marks of `ci/cluster.yaml`. The "Avoid it with" cell of a generated secret names `value` or `secretKeyRef` (or `generate: false` together with one of them), never `generate: false` alone, which fails rendering (wording: `charts/keycloak/README.md.gotmpl`). Other requirements (app versions, required values) go below the tables.
  - `## Value shapes`: secret settings (precedence, generated Secret name, how to read it, rotation), probes, resources, security contexts.
  - `{{ template "chart.valuesSectionMd" . }}`. Chart-specific sections come before or after it; the upgrade notes (7.8) come after it.

  A chart that builds a URL with `$(VAR)` from a password states in its README that the password must be URL-safe. A chart that builds JSON with `$(VAR)` from a secret states in its README that the secret must not contain `"` or `\`. Check locally with `helm-docs --dry-run -c charts/<chart> --sort-values-order file --sort-sections-order file`: there must be no row without a description (piping it to `grep -E '\|  \|$'` prints nothing) and no "Other Values" section. Do not rely on `helm-docs -x`: it only recognises the old `# key -- text` comment style and reports `# --` comments as missing.

## 6. Branches, Commits, Pull Requests and Versioning
- **Branch Naming:** Use the [conventional branch](https://conventional-branch.github.io/#specification) specification with the types `feat/`, `fix/` and `chore/` (CI, docs and refactor work go under `chore/`). `renovate/*`, `release-please--*` and `gh-pages` are documented extensions.
- **Commit Messages:** Use [conventional commits](https://www.conventionalcommits.org/en/v1.0.0/#specification) with the chart name as scope, e.g. `feat(webdav): add httpRoute`. Pull requests are rebase-merged, so every commit lands on `main` as written. A commit belongs to every chart whose files it changes and appears in the changelog of each. The hidden types `docs`, `test`, `ci`, `build` and `style` neither appear there nor release a chart unless they are breaking; commits that change only a chart's `ci/` or `tests/` never do.
- **Pull Request/Merge Request Titles:** Use [conventional commits](https://www.conventionalcommits.org/en/v1.0.0/#specification). If a related issue exists, add it at the end of the title in parentheses and prefixed with a hash, e.g. `(#123)`.
- **Versioning:** Never edit `version` in `Chart.yaml`, a `CHANGELOG.md` or an existing version in `.release-please-manifest.json`. release-please opens one release PR per chart; merging it releases the chart. Merge it only after the latest `Release Charts` run has finished, otherwise newer commits ship under the old version and without a changelog entry. `!` or a `BREAKING CHANGE:` footer is major, `feat` is minor, any other type visible in the changelog (`changelog-sections` in `release-please-config.json`) is patch. Image and `appVersion` updates must always release, so `chore` and `fix` stay visible there. All breaking changes of one chart go into one PR, otherwise the chart can get several majors.
- **Adding or removing a chart:** A new chart needs an entry in `release-please-config.json` (with `exclude-paths` like the others) and `0.0.0` in `.release-please-manifest.json`; its first release is `0.1.0`. Removing a chart removes both entries.
- **Publishing:** Every run of the `Release Charts` workflow (push to `main` or by hand) publishes each chart whose current version is tagged but missing in the `gh-pages` index. The next run therefore repairs a failed publish; run the workflow by hand to do it sooner.
- **Sibling chart bumps:** A Renovate PR that bumps a sibling chart to a new major inside a parent chart is closed, not merged. The parent needs passthrough value changes and a `!` commit, done by hand in its own PR.
- **Deprecation:** A chart is released once with `deprecated: true` in `Chart.yaml` and a notice in its README, then removed.

## 7. Shared chart pattern

### 7.1 Files
Every chart has the `helm create` files, with these rules:

| File | Rule |
|------|------|
| `Chart.yaml` | Real `description` (not "A Helm chart for Kubernetes"); `home` and `sources`; `# renovate: image=<image>` directly above `appVersion` |
| `.helmignore` | Always; lists `tests/*_test.yaml` and `ci/cluster.yaml` (see `charts/webdav/.helmignore`) |
| `README.md.gotmpl` | Always, see 5 |
| `values.schema.json` | Always, generated, see 4 |
| `tests/*_test.yaml` | Always, see 4 |
| `templates/NOTES.txt` | Always; the service address and how to read generated secrets (`charts/webdav/templates/NOTES.txt`) |
| `templates/_validate.tpl` | Only for checks the schema cannot express (key combinations, `replicaCount > 1`, value formats); define `<chart>.validateValues`, included on the first line of the main workload template |
| `templates/secret.yaml` | Where a secret setting can take a `value`, see 7.4 |
| `templates/generated-secrets.yaml` | Where a secret setting has `generate`, see 7.4 |
| `templates/tests/test-connection.yaml` | Every chart with a Service |
| `templates/ingress.yaml`, `templates/httproute.yaml` | Every chart with an HTTP Service, `enabled: false` |
| `templates/hpa.yaml` | Only where the workload scales horizontally; otherwise delete it |
| `templates/extra-manifests.yaml` | Always; renders every `extraManifests` entry, a string or a map, with `tpl` |
| `templates/servicemonitor.yaml` | Where the app exposes Prometheus metrics, `enabled: false`; keys `enabled`, `annotations`, `labels`, `interval`, `scrapeTimeout`, `relabelings`, `metricRelabelings` (`charts/keycloak/templates/servicemonitor.yaml`) |
| `templates/networkpolicy.yaml` | Optional; where present, in the shape of `charts/keycloak/templates/networkpolicy.yaml` and its `networkPolicy` values |
| `ci/base-values.yaml` | Always (sets only the required values); plus one `ci/*-values.yaml` per use case, see 4 |
| `ci/cluster.yaml` | Where CI needs an operator or Pod Security `baseline`, see 4 |

A chart without a Service has no Ingress, HTTPRoute or test pod.

- `templates/httproute.yaml` is identical in every chart; copy `charts/webdav/templates/httproute.yaml` (it passes every rule field except `backendRefs` through and renders `hostnames` with `tpl`). Exception: `charts/keycloak/templates/httproute.yaml` takes the backend port from `keycloak.backendPort` (HTTP or HTTPS) and adds its component label.
- The test pod copies `charts/webdav/templates/tests/test-connection.yaml`: the pinned `busybox` image with a `# renovate: datasource=docker depName=busybox` line directly above `image:`, `automountServiceAccountToken: false`, the restricted pod and container `securityContext` with `readOnlyRootFilesystem: true`, and resources (requests `10m`/`16Mi`, limits `cpu: "1"`, `memory: 32Mi`). It runs `wget -q -T 10` against an endpoint that returns 2xx, or `nc -z -w 10` if the app has no unauthenticated 2xx endpoint. Only an app that serves its health endpoint over TLS only may use `curlimages/curl` instead (busybox's TLS client cannot negotiate), as `charts/keycloak/templates/tests/test-connection.yaml` does.
- Every pod spec renders `automountServiceAccountToken`, `priorityClassName`, `terminationGracePeriodSeconds`, `topologySpreadConstraints` and `initContainers` (rendered with `tpl`), and every Service `service.annotations` (see `charts/webdav/templates/deployment.yaml`). GPU charts add `runtimeClassName`. Extra containers are native sidecars in `initContainers` (`restartPolicy: Always`); there is no `extraContainers`.
- Helpers in `_helpers.tpl` never render a whole container, volume list or resource. Snippets (e.g. a `secretKeyRef` or a volume source), computed `toYaml` dumps and scalars are fine.

### 7.2 Env and volumes
Every chart has all four keys, even if empty. Multi-component charts use the same keys per component (e.g. `server.env`).

| Key | Type | Meaning |
|-----|------|---------|
| `env` | map | Variable name to a string value, or to a Kubernetes `valueFrom` object |
| `envFrom` | list | Kubernetes `envFrom` list (`configMapRef` / `secretRef`) |
| `volumes` | list | Kubernetes `volumes`, as in `helm create` |
| `volumeMounts` | list | Kubernetes `volumeMounts`, as in `helm create` |

- A `_helpers.tpl` define `<chart>.env` renders `env`: a map value is rendered as `valueFrom`; any other value (numbers and booleans included) is rendered with `tpl`, then as a quoted string. Copy it from `charts/webdav/templates/_helpers.tpl`. `envFrom` is rendered with `toYaml`.
- The chart's own variables come first, then the user `env` entries. A chart variable is skipped if `env` sets the same name (`{{- if not (hasKey (.Values.env | default dict) "<NAME>") }}`), so a same-name `env` entry replaces it and no container has a duplicate env name.
- Never use `extraEnv`, `extraEnvFrom`, a map-typed `envFrom`, `extraVolumes` or `extraVolumeMounts`.

### 7.3 Persistence
```yaml
persistence:
  <name>:
    enabled: true        # data volumes: true
    existingClaim: ""
    annotations: {}      # e.g. helm.sh/resource-policy: keep
    labels: {}
    storageClass: ""
    accessModes: [...]
    size: ...
    sizeLimit: ...       # emptyDir limit if enabled: false and no existingClaim
```
- Names never change: the PVC is `<fullname>-<name>` (unless the chart already names it differently), the pod volume is named like the persistence key. `accessModes` and `size` defaults never change in an existing chart either, so an upgrade adopts the existing PVC and never patches immutable fields.
- `existingClaim` set: mount it and create no PVC, whatever `enabled` says. It is rendered with `tpl` (parent charts pass template strings).
- `enabled: false` and no `existingClaim`: mount an `emptyDir` with `sizeLimit`. A volume shared by several pods fails rendering instead, naming the key.
- The PVC is rendered only if `enabled` and no `existingClaim`, with the chart labels plus `labels` and with `annotations`. `storageClass`: empty omits the field, `-` renders `storageClassName: ""`. Copy the template from `charts/webdav/templates/pvc.yaml`; with several volumes, `range` over `persistence` with the same body. Every PVC template takes its name from `<chart>.claimName`, never from a separate `printf`.
- Two `_helpers.tpl` defines resolve a volume, copied from `charts/webdav/templates/_helpers.tpl`: `<chart>.claimName` (the `existingClaim` rendered with `tpl`, else the PVC name if enabled, else empty) and `<chart>.volumeSource` (the `persistentVolumeClaim`, the shared-volume failure, or the `emptyDir`).

### 7.4 Secrets
- A secret setting is `{generate, value, secretKeyRef: {name, key}}`; `generate` exists only where the chart owns the secret (see 3), never on secrets issued outside the chart or identities. `value` is plain text; if the chart used `tpl` on it before, it still does, before storing it.
- Every credential identity (username, client ID) is a secret setting too. If the app, a subchart or an operator can read an identity from a Secret, the chart uses that path. The owner of a bundled CloudNativePG `Cluster` accepts only `value` (see 7.6).
- **Literals only.** A secret setting points at exactly one key of a Secret, and that key holds exactly one literal: a credential (password, token, key, client secret) or a credential identity (username, client ID). Structured data (JSON, YAML, config files, URLs, maps, lists) never goes into it, even if it contains a credential. The chart models its non-secret parts (URLs, issuers, names, scopes, flags) as plain keys, builds the structure from them and inserts the literals with `$(VAR)` or file placeholders (`charts/immich` `config.env`). Setups the keys do not cover (e.g. non-OIDC providers) set the app's variable in `env` with `valueFrom`, which replaces the chart's variable (see 7.2).
- Precedence: `secretKeyRef.name` > `value` > `generate`. None set: rendering fails, naming the key and its options (e.g. `user.password is required: set user.password.generate, user.password.value or user.password.secretKeyRef.name and .key`). `secretKeyRef.name` set: use that Secret (`name` and `key` rendered with `tpl`); `key` is then required: rendering fails with `<path>.secretKeyRef.key is required when <path>.secretKeyRef.name is set`, and never falls back to `.value`.
- Helpers, copied from `charts/webdav/templates/_helpers.tpl`: `<chart>.secretConfigured` (true if `generate`, `value` or `secretKeyRef.name` is set), `<chart>.secretGenerated` (true if `generate` is the active branch), `<chart>.generatedSecretName` (`<fullname>-<purpose>`) and `<chart>.secretKeyRef` (the `secretKeyRef: {name, key}` snippet: the user's Secret, else the chart-managed Secret, else the generated Secret). A chart with several chart-managed Secrets passes the Secret name as `managedName`, as `charts/keycloak/templates/_helpers.tpl` does.
- **Chart-managed Secret** (`value`): one Secret per concern, `<fullname>-<concern>` (e.g. keycloak's `<fullname>-bootstrap-admin` and `<fullname>-bootstrap-client`); app-internal secrets go into `<fullname>`. It is rendered only for values that are set and have no `secretKeyRef.name`, `Opaque` with `data` base64-encoded. The pod reads it through `secretKeyRef`; the value is never written into the pod spec. References: `charts/webdav/templates/secret.yaml` (one Secret), `charts/keycloak/templates/secret.yaml` (several).
- **Generated Secret** (`generate`): the External Secrets Operator (2.8 or newer, for `CreateOrMerge`) creates it. `templates/generated-secrets.yaml` writes out, per generated value whose `generate` branch is active, one `Password` generator and one `ExternalSecret`, both named `<fullname>-<purpose>` like the Secret. Copy the pair from `charts/webdav/templates/generated-secrets.yaml` (several pairs: `charts/keycloak/templates/generated-secrets.yaml`):
  - `Password` (`generators.external-secrets.io/v1alpha1`): `length: 32`, `symbols: 0` (alphanumeric, safe in env vars, URLs and config files), `noUpper: false`, `allowRepeat: true` (required by the CRD schema).
  - `ExternalSecret` (`external-secrets.io/v1`): `refreshPolicy: CreatedOnce`, `target.creationPolicy: CreateOrMerge`, `target.immutable: true`, `target.template: {engineVersion: v2, data: {<key>: {{ "{{ .password }}" | quote }}}}`, `dataFrom[0].sourceRef.generatorRef` pointing at the `Password`. ESO template expressions are escaped as Helm strings. Encryption keys use `{{ "{{ randBytes 32 }}" }}`-style template data instead of `.password`.
  - `target.template` is always set and `template.metadata` stays empty: otherwise ESO copies the ExternalSecret's labels (Helm and GitOps tracking labels such as `app.kubernetes.io/instance`) onto the Secret, and a GitOps tool could prune it.
  - The Secret has no ownerReference, is not part of the release, survives uninstall, reinstall and deletion of the ExternalSecret, and is never re-templated. Deleting it generates a new value (rotation); switching to `value` or `secretKeyRef` orphans it.
  - It holds only the generated value, under the key the chart-managed Secret uses for the same value, so the env wiring is the same in both branches. Identities are never copied into it (ESO writes it once, so a later change would be ignored).
  - Nothing of ESO renders if the user set `value` or `secretKeyRef`, or if the value is not used.
- Secret names are unique in the release, whichever branch is active: a generated Secret never takes the name of a chart-managed Secret, of a Secret an operator creates for the chart (e.g. CloudNativePG's `<cluster>-app`), or of a Secret an earlier release of the chart created (ESO would merge into the Helm-owned Secret during the upgrade, and Helm would then delete it). Chart-managed Secrets are named after their concern (`<fullname>-smtp`), generated Secrets after their value (`<fullname>-bootstrap-admin-password`, `<fullname>-valkey-password`).
- An env entry for a secret is rendered only if `<chart>.secretConfigured` is true (and the app uses it), as `valueFrom:` followed by `<chart>.secretKeyRef`. Values the app needs together (username and password, client ID and secret) render together.
- Existing chart-managed Secrets keep their names, because renaming changes `bootstrap.initdb.secret.name` on existing `Cluster`s. The CloudNativePG bootstrap Secret keeps its name.
- Pods that consume a chart-managed Secret carry `checksum/secret: {{ include (print $.Template.BasePath "/secret.yaml") . | sha256sum }}`.
- Exception: an env value that only composes other variables with `$(VAR)` (e.g. a database URL) stays a plain `value:`, because Kubernetes expands `$(VAR)` only there. It contains no secret itself.
- Exception: an app that reads its secrets from files (`*_FILE` variables, e.g. `charts/immich-kiosk`) mounts the same Secrets as files instead of using `secretKeyRef`.

### 7.5 Required values and bundled dependencies
- A value without a sensible default (external credentials, hostnames, upstream URLs) is required: the chart fails with a message naming the key and giving an example (`required` or `fail`). `ci/base-values.yaml` sets these.
- Dependencies the app needs to run are bundled and on by default: a CloudNativePG `Cluster`, Valkey, and sibling charts the app needs. A chart with a bundled `Cluster` therefore requires the CloudNativePG operator, and a chart with a generated secret the External Secrets Operator; the README Prerequisites name the key that avoids each.

### 7.6 Database (CloudNativePG)
Every chart that needs PostgreSQL renders its own CloudNativePG `Cluster` (no dependency on a PostgreSQL chart, no official `cluster` subchart). `charts/keycloak` is the reference: copy `templates/postgres-cluster.yaml`, `postgres-backup.yaml`, `postgres-podmonitor.yaml`, the database part of `secret.yaml` (basic-auth Secret `<fullname>-postgresql-credentials`), the database helpers in `_helpers.tpl` (`databaseClusterName`, `databaseHost`, `databasePort`, `databaseCredentialName`, `databasePasswordProvided`, `bootstrapSecretName`, `databasePasswordEnv`, `databaseUsernameEnv`, `databaseSslMode`, `databaseCaSecretName`, `databaseCaSecretKey`, `databaseCaMounted`, `databaseImage`, `backupObjectStoreName`, `backupObjectStoreCreate`, `walArchivingEnabled`), the database checks in `_validate.tpl` and the `postgres` block of `values.yaml`. Leave out the keycloak-only keys (`urlProperties`, `poolMaxSize`) and `databaseUrlProperties`; chart-specific keys stay in their chart (e.g. immich `vchord`, `extraExtensions`, `superuser`).

```yaml
postgres:
  enabled: true            # bundled Cluster; false = external database
  annotations: {}          # e.g. helm.sh/resource-policy: keep
  inheritedMetadata: {}    # Cluster.spec.inheritedMetadata
  host: ""                 # external only
  port: 5432
  username:                # identity: no generate; bundled: value only
    value: <app>
    secretKeyRef: {name: "", key: ""}
  database: <app>
  password:                # external: required; bundled: optional, else operator-generated
    value: ""
    secretKeyRef: {name: "", key: ""}
  sslMode: ""              # libpq sslmode; empty = verify-full (bundled) / require (external)
  caSecretKeyRef: {name: "", key: ""}  # empty = <cluster>-ca / ca.crt when bundled
  bootstrapSecretOverride: ""  # existing basic-auth Secret used as initdb.secret instead of the chart-managed one
  image: {repository: ghcr.io/cloudnative-pg/postgresql, tag: "18.7-standard-trixie"}
  instances: 1
  parameters: {}
  initdb: {}               # passed to bootstrap.initdb except database/owner/secret
  resources: {...}         # memory request = limit, e.g. 100m/1Gi, limits cpu "1", memory 1Gi
  podSecurityContext: {}
  securityContext: {}
  nodeSelector: {}
  tolerations: []
  affinity: {}
  storage: {storageClass: "", size: 8Gi}
  backup: {...}            # as in keycloak: plugin or volumeSnapshot, off by default, Barman sidecar resources
  recovery: {...}          # as in keycloak
  podMonitor: {enabled: false, labels: {}}
```

- `enablePDB` is rendered as `gt (int $pg.instances) 1`; there is no `postgres.enablePDB` key.
- `nodeSelector` and `tolerations` are separate keys, merged into `spec.affinity` and rejected if also set inside `postgres.affinity` (see `charts/keycloak/templates/postgres-cluster.yaml` and `_validate.tpl`).
- Credentials: PostgreSQL needs no `generate`. If a password is supplied, the chart-managed Secret (or the user's Secret) is the `initdb.secret` and the app reads from it, so CloudNativePG creates no `<cluster>-app`; otherwise the app reads `<cluster>-app`. With the bundled `Cluster` a user Secret must be of type `kubernetes.io/basic-auth` and `secretKeyRef.key` must be `password`. The username comes from the Secret the password comes from with the bundled `Cluster`, and from its own secret setting with an external database (`databaseUsernameEnv`). The host is `<cluster>-rw` if bundled, `postgres.host` if external. An app that needs a URL builds it with `$(VAR)` (see 7.4).
- TLS: `postgres.sslMode` takes the six libpq values; anything else fails rendering. Empty means `verify-full` against the bundled `Cluster`'s CA where the app can verify a server certificate (otherwise `require`), and `require` for an external database; users of an external database without TLS set `disable`. `verify-ca` with an external database requires `caSecretKeyRef`. The CA is mounted only for `verify-ca` and `verify-full` (`databaseCaMounted`). The chart maps `sslMode` to the app's own settings; keycloak's mapping (`KC_DB_TLS_MODE`, `databaseUrlProperties`) is in its README.
- `managed.roles`, where used, renders every defaulted field (`ensure`, `connectionLimit`, `inherit`, `login`, `superuser`); otherwise the API server defaults cause permanent diffs.
- The `Cluster` name (`<fullname>-postgresql`) and `storage.size` of an existing chart never change. New charts use `8Gi`.
- The image tag carries a `# renovate: datasource=docker depName=ghcr.io/cloudnative-pg/postgresql` line above its `# --` block. PostgreSQL major upgrades stay manual.
- Deleting a `Cluster` deletes its PVCs; `postgres.annotations` with `helm.sh/resource-policy: keep` keeps it on uninstall.

### 7.7 Valkey
Charts that need Redis use the Valkey subchart toggle `valkey.enabled: true` and the connection keys `redis.host` (empty = bundled), `redis.port`, `redis.dbindex`, `redis.username` and `redis.password` (a secret setting), as `charts/immich` does. The chart builds any URL the app needs from these keys. The bundled Valkey uses authentication, and the parent chart sets its resources and security contexts.

### 7.8 Upgrade safety
Helm silently ignores unknown values only without a schema; for volumes and databases that would mean empty data. Therefore:
- **Strict schema instead of guards:** a migrated chart's `values.schema.json` rejects unknown keys and wrong types before rendering, naming the path (e.g. `at '/persistence/data': additional properties 'keep' not allowed`, `at '/user/username': got string, want object`). Removed, renamed and retyped keys need no guard in `_validate.tpl`; delete the existing guards for old keys when a chart is migrated. `_validate.tpl` holds only checks the schema cannot express. Every removed or retyped key gets a unit test (see 4).
- **Upgrade note:** a breaking chart's `README.md.gotmpl` has a section `## Upgrading to vN.0.0` (N = current major in `Chart.yaml` + 1). If the chart has PVCs or a bundled `Cluster`, the note starts with the keep step: set `persistence.<name>.annotations` / `postgres.annotations` to `{helm.sh/resource-policy: keep}` before upgrading (the removed `keep` keys set it). Then an old key to new key table, and every behaviour change. If an upgrade can delete data (e.g. an old bundled database), the note tells the user the backup step to run before upgrading. References: `charts/webdav/README.md.gotmpl`, `charts/keycloak/README.md.gotmpl`.
- **Upgrade check:** render the last released chart (`git archive <chart>-<version> charts/<chart>`, the release tag) and the new one with equivalent values: PVC names and specs, Secret names, `Cluster` names and `postgres.storage.size` must be identical, except for Secrets added on purpose. Rendering with each old key set must fail with the schema error.
- **Commits:** breaking commits use `!` and a `BREAKING CHANGE:` footer, see 6.
