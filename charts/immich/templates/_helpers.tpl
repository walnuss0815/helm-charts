{{/*
Expand the name of the chart.
*/}}
{{- define "immich.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
We truncate at 63 chars because some Kubernetes name fields are limited to this (by the DNS naming spec).
If release name contains chart name it will be used as a full name.
*/}}
{{- define "immich.fullname" -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- $name := default .Chart.Name .Values.nameOverride }}
{{- if contains $name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}
{{- end }}

{{/*
Create chart name and version as used by the chart label.
*/}}
{{- define "immich.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels
*/}}
{{- define "immich.labels" -}}
helm.sh/chart: {{ include "immich.chart" . }}
{{ include "immich.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Selector labels
*/}}
{{- define "immich.selectorLabels" -}}
app.kubernetes.io/name: {{ include "immich.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
Selector labels scoped to a workload component (server, microservices, machine-learning).
Usage: include "immich.componentSelectorLabels" (dict "root" $ "component" "server")
*/}}
{{- define "immich.componentSelectorLabels" -}}
{{ include "immich.selectorLabels" .root }}
app.kubernetes.io/component: {{ .component }}
{{- end }}

{{/*
Create the name of the service account to use
*/}}
{{- define "immich.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "immich.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{/*
Container image of a workload: its own repository and tag, else the global
`image`, else the chart appVersion, plus the optional tag suffix.
Usage: include "immich.image" (dict "root" $ "workload" $sub)
*/}}
{{- define "immich.image" -}}
{{- $root := .root -}}
{{- $workload := .workload -}}
{{- $repository := $workload.image.repository | default $root.Values.image.repository -}}
{{- $tag := $workload.image.tag | default $root.Values.image.tag | default $root.Chart.AppVersion -}}
{{- $suffix := $workload.image.tagSuffix | default "" -}}
{{- printf "%s:%s%s" $repository $tag $suffix -}}
{{- end }}

{{/*
Container env entries from a map of name to value. A map value is a
Kubernetes valueFrom object, anything else is rendered with tpl.
Usage: include "immich.env" (dict "env" .Values.server.env "root" $)
*/}}
{{- define "immich.env" -}}
{{- range $name, $value := .env }}
- name: {{ $name | quote }}
  {{- if kindIs "map" $value }}
  valueFrom:
    {{- toYaml $value | nindent 4 }}
  {{- else }}
  value: {{ tpl (toString $value) $.root | quote }}
  {{- end }}
{{- end }}
{{- end }}

{{/*
"true" if a {generate, value, secretKeyRef: {name, key}} object is set in any way.
Usage: include "immich.secretConfigured" .Values.x
*/}}
{{- define "immich.secretConfigured" -}}
{{- if or .generate .value (.secretKeyRef | default dict).name }}true{{ end }}
{{- end }}

{{/*
"true" if the Secret is generated: generate is set and neither value nor secretKeyRef.name is.
Usage: include "immich.secretGenerated" .Values.x
*/}}
{{- define "immich.secretGenerated" -}}
{{- if and .generate (not .value) (not (.secretKeyRef | default dict).name) }}true{{ end }}
{{- end }}

{{/*
Name of the Secret, Password and ExternalSecret generated for a purpose:
<fullname>-<purpose>.
Usage: include "immich.generatedSecretName" (dict "root" $ "purpose" "valkey-password")
*/}}
{{- define "immich.generatedSecretName" -}}
{{ include "immich.fullname" .root }}-{{ .purpose }}
{{- end }}

{{/*
valueFrom.secretKeyRef for a {generate, value, secretKeyRef: {name, key}} object:
the user's Secret, else the chart-managed Secret "managedName" (value is set),
else the generated Secret "generatedName" (identities have none).
"key" is the key of the value in the chart-managed and the generated Secret.
Usage: include "immich.secretKeyRef" (dict "root" $ "secret" .Values.x "path" "x" "key" "x" "managedName" "..." "generatedName" "...")
*/}}
{{- define "immich.secretKeyRef" -}}
{{- $ref := .secret.secretKeyRef | default dict -}}
secretKeyRef:
  {{- if $ref.name }}
  name: {{ tpl (toString $ref.name) .root | quote }}
  key: {{ tpl (toString (required (printf "%s.secretKeyRef.key is required when %s.secretKeyRef.name is set" .path .path) $ref.key)) .root | quote }}
  {{- else if .secret.value }}
  name: {{ .managedName }}
  key: {{ .key | quote }}
  {{- else }}
  name: {{ .generatedName }}
  key: {{ .key | quote }}
  {{- end }}
{{- end }}

{{/*
Claim name of a persistence entry; empty when it falls back to an emptyDir.
The model cache PVC keeps its historic name.
Usage: include "immich.claimName" (dict "root" $ "name" "media")
*/}}
{{- define "immich.claimName" -}}
{{- $p := index .root.Values.persistence .name -}}
{{- if $p.existingClaim -}}
{{ tpl (toString $p.existingClaim) .root }}
{{- else if $p.enabled -}}
{{ include "immich.fullname" .root }}-{{ get (dict "modelCache" "machine-learning-cache") .name | default .name }}
{{- end -}}
{{- end }}

{{/*
Pod volume source of a persistence entry. A shared volume fails instead of
falling back to an emptyDir.
Usage: include "immich.volumeSource" (dict "root" $ "name" "media" "shared" true)
*/}}
{{- define "immich.volumeSource" -}}
{{- $p := index .root.Values.persistence .name -}}
{{- $claim := include "immich.claimName" . -}}
{{- if $claim -}}
persistentVolumeClaim:
  claimName: {{ $claim | quote }}
{{- else if .shared -}}
{{- fail (printf "persistence.%s needs enabled: true or existingClaim: the volume is shared by several pods" .name) -}}
{{- else -}}
emptyDir: {{ ternary (dict "sizeLimit" $p.sizeLimit) (dict) (not (empty $p.sizeLimit)) | toJson }}
{{- end -}}
{{- end }}

{{/*
Name of the CNPG Cluster.
*/}}
{{- define "immich.databaseClusterName" -}}
{{- include "immich.fullname" . }}-postgresql
{{- end }}

{{/*
Database host: the read-write Service of the bundled cluster or the external host.
*/}}
{{- define "immich.databaseHost" -}}
{{- if .Values.postgres.enabled -}}
{{- printf "%s-rw" (include "immich.databaseClusterName" .) -}}
{{- else -}}
{{- .Values.postgres.host -}}
{{- end -}}
{{- end }}

{{/*
Database port.
*/}}
{{- define "immich.databasePort" -}}
{{- if .Values.postgres.enabled -}}
{{- "5432" -}}
{{- else -}}
{{- .Values.postgres.port | default 5432 | toString -}}
{{- end -}}
{{- end }}

{{/*
Name of the chart-managed Secret with the database credentials (`username` and
`password`). Created when `postgres.password.value` is set, or for the
username of an external database.
*/}}
{{- define "immich.databaseCredentialName" -}}
{{- include "immich.fullname" . }}-postgresql-credentials
{{- end }}

{{/*
Returns "true" when a database password source is configured.
*/}}
{{- define "immich.databasePasswordProvided" -}}
{{- if or .Values.postgres.password.value (.Values.postgres.password.secretKeyRef | default dict).name .Values.postgres.bootstrapSecretOverride -}}true{{- end -}}
{{- end }}

{{/*
Name of the Secret that bootstraps the CNPG cluster role (`username`/`password`).
*/}}
{{- define "immich.bootstrapSecretName" -}}
{{- if .Values.postgres.bootstrapSecretOverride -}}
{{- .Values.postgres.bootstrapSecretOverride -}}
{{- else if (.Values.postgres.password.secretKeyRef | default dict).name -}}
{{- tpl .Values.postgres.password.secretKeyRef.name . -}}
{{- else -}}
{{- include "immich.databaseCredentialName" . -}}
{{- end -}}
{{- end }}

{{/*
valueFrom block of the database password. Falls back to the Secret
CloudNativePG generates for the application role.
*/}}
{{- define "immich.databasePasswordEnv" -}}
{{- if .Values.postgres.bootstrapSecretOverride -}}
valueFrom:
  secretKeyRef:
    name: {{ .Values.postgres.bootstrapSecretOverride }}
    key: password
{{- else if (.Values.postgres.password.secretKeyRef | default dict).name -}}
valueFrom:
  secretKeyRef:
    name: {{ tpl .Values.postgres.password.secretKeyRef.name . }}
    key: {{ tpl .Values.postgres.password.secretKeyRef.key . }}
{{- else if .Values.postgres.password.value -}}
valueFrom:
  secretKeyRef:
    name: {{ include "immich.databaseCredentialName" . }}
    key: password
{{- else -}}
valueFrom:
  secretKeyRef:
    name: {{ include "immich.databaseClusterName" . }}-app
    key: password
{{- end }}
{{- end }}

{{/*
valueFrom block of the database username. With the bundled cluster it comes
from the Secret the password comes from. With an external database it comes
from the username's own secret setting.
*/}}
{{- define "immich.databaseUsernameEnv" -}}
{{- if not .Values.postgres.enabled -}}
valueFrom:
  {{- include "immich.secretKeyRef" (dict "root" . "secret" .Values.postgres.username "path" "postgres.username" "key" "username" "managedName" (include "immich.databaseCredentialName" .)) | nindent 2 }}
{{- else if .Values.postgres.bootstrapSecretOverride -}}
valueFrom:
  secretKeyRef:
    name: {{ .Values.postgres.bootstrapSecretOverride }}
    key: username
{{- else if (.Values.postgres.password.secretKeyRef | default dict).name -}}
valueFrom:
  secretKeyRef:
    name: {{ tpl .Values.postgres.password.secretKeyRef.name . }}
    key: username
{{- else if .Values.postgres.password.value -}}
valueFrom:
  secretKeyRef:
    name: {{ include "immich.databaseCredentialName" . }}
    key: username
{{- else -}}
valueFrom:
  secretKeyRef:
    name: {{ include "immich.databaseClusterName" . }}-app
    key: username
{{- end }}
{{- end }}

{{/*
Effective sslmode of the database connection (`DB_SSL_MODE`). Empty verifies
the bundled cluster and requires TLS for an external database.
*/}}
{{- define "immich.databaseSslMode" -}}
{{- if .Values.postgres.sslMode -}}
{{- .Values.postgres.sslMode -}}
{{- else if .Values.postgres.enabled -}}
verify-full
{{- else -}}
require
{{- end -}}
{{- end }}

{{/*
Secret name and key of the database CA certificate.
*/}}
{{- define "immich.databaseCaSecretName" -}}
{{- if .Values.postgres.caSecretKeyRef.name -}}
{{- tpl .Values.postgres.caSecretKeyRef.name . -}}
{{- else if .Values.postgres.enabled -}}
{{- include "immich.databaseClusterName" . }}-ca
{{- end -}}
{{- end }}

{{- define "immich.databaseCaSecretKey" -}}
{{- .Values.postgres.caSecretKeyRef.key | default "ca.crt" -}}
{{- end }}

{{/*
Returns "true" when the CA certificate is mounted and passed to Immich with
NODE_EXTRA_CA_CERTS. Immich only verifies certificates with verify-full.
*/}}
{{- define "immich.databaseCaMounted" -}}
{{- if and (eq (include "immich.databaseSslMode" .) "verify-full") (include "immich.databaseCaSecretName" .) -}}true{{- end -}}
{{- end }}

{{/*
PostgreSQL image of the CNPG cluster. It is always pinned so the PostgreSQL
major version cannot change with an operator upgrade.
*/}}
{{- define "immich.databaseImage" -}}
{{- printf "%s:%s" (required "postgres.image.repository is required" .Values.postgres.image.repository) (required "postgres.image.tag is required" (toString .Values.postgres.image.tag)) -}}
{{- end }}

{{/*
PostgreSQL major version, parsed from the leading digits of `postgres.image.tag`.
It is the single source for the `vchord` image tag and extension paths.
*/}}
{{- define "immich.databaseMajor" -}}
{{- $major := regexFind "^[0-9]+" (toString .Values.postgres.image.tag) -}}
{{- if not $major -}}
{{- fail (printf "postgres.image.tag %q must start with the PostgreSQL major version (e.g. 18.7-standard-trixie)" (toString .Values.postgres.image.tag)) -}}
{{- end -}}
{{- $major -}}
{{- end }}

{{/*
CNPG ImageVolume extension entry for `vchord`, matching the PostgreSQL major.
*/}}
{{- define "immich.vchordExtension" -}}
{{- $major := include "immich.databaseMajor" . -}}
- name: vchord
  image:
    reference: {{ printf "%s:pg%s-v%s" .Values.postgres.vchord.repository $major (toString .Values.postgres.vchord.version) }}
  dynamic_library_path:
    - /usr/lib/postgresql/{{ $major }}/lib
  extension_control_path:
    - /usr/share/postgresql/{{ $major }}/
{{- end }}

{{/*
Name of the Barman Cloud ObjectStore used for WAL archiving and base backups.
*/}}
{{- define "immich.backupObjectStoreName" -}}
{{- if .Values.postgres.backup.objectStore.create -}}
{{- include "immich.databaseClusterName" . -}}
{{- else -}}
{{- .Values.postgres.backup.objectStore.name -}}
{{- end -}}
{{- end }}

{{/*
Returns "true" when the chart creates the Barman Cloud ObjectStore.
*/}}
{{- define "immich.backupObjectStoreCreate" -}}
{{- $bk := .Values.postgres.backup -}}
{{- if and .Values.postgres.enabled $bk.objectStore.create $bk.objectStore.configuration (or $bk.enabled .Values.postgres.recovery.enabled) -}}true{{- end -}}
{{- end }}

{{/*
Returns "true" when WAL archiving through the Barman Cloud Plugin is enabled:
always for `method: plugin`, and for `method: volumeSnapshot` when an object
store is configured.
*/}}
{{- define "immich.walArchivingEnabled" -}}
{{- $bk := .Values.postgres.backup -}}
{{- if and .Values.postgres.enabled $bk.enabled -}}
{{- if or (eq $bk.method "plugin") (and $bk.objectStore.create $bk.objectStore.configuration) (and (not $bk.objectStore.create) $bk.objectStore.name) -}}true{{- end -}}
{{- end -}}
{{- end }}

{{/*
Redis host: `redis.host`, else the Service of the bundled Valkey.
*/}}
{{- define "immich.redisHost" -}}
{{- .Values.redis.host | default (printf "%s-valkey" .Release.Name) -}}
{{- end }}

{{/*
Returns "true" when the Redis password is generated. Never for an external
server (`redis.host` set).
*/}}
{{- define "immich.redisPasswordGenerated" -}}
{{- if and (not .Values.redis.host) (include "immich.secretGenerated" .Values.redis.password) -}}true{{- end -}}
{{- end }}

{{/*
Returns "true" when REDIS_PASSWORD is set.
*/}}
{{- define "immich.redisPasswordConfigured" -}}
{{- $pw := .Values.redis.password -}}
{{- if or $pw.value ($pw.secretKeyRef | default dict).name (include "immich.redisPasswordGenerated" .) -}}true{{- end -}}
{{- end }}

{{/*
Name of the chart-managed Secret with the Redis `password` and `username`.
*/}}
{{- define "immich.redisPasswordName" -}}
{{- include "immich.fullname" . }}-redis-password
{{- end }}

{{/*
valueFrom.secretKeyRef of REDIS_PASSWORD and REDIS_USERNAME.
*/}}
{{- define "immich.redisPasswordRef" -}}
{{- include "immich.secretKeyRef" (dict "root" . "secret" .Values.redis.password "path" "redis.password" "key" "password" "managedName" (include "immich.redisPasswordName" .) "generatedName" (include "immich.generatedSecretName" (dict "root" . "purpose" "valkey-password"))) }}
{{- end }}

{{- define "immich.redisUsernameRef" -}}
{{- include "immich.secretKeyRef" (dict "root" . "secret" .Values.redis.username "path" "redis.username" "key" "username" "managedName" (include "immich.redisPasswordName" .)) }}
{{- end }}

{{/*
Name of the shared non-sensitive environment ConfigMap (loaded via `envFrom`).
*/}}
{{- define "immich.envConfigName" -}}
{{- include "immich.fullname" . }}-env
{{- end }}

{{/*
Name of the ConfigMap carrying the config file template and the substitution
script. Only rendered when the config file is enabled.
*/}}
{{- define "immich.configFileConfigMapName" -}}
{{- include "immich.fullname" . }}-config-file
{{- end }}

{{/*
Name of the chart-managed Secret with the `config.env` values.
*/}}
{{- define "immich.configEnvSecretName" -}}
{{- include "immich.fullname" . }}-config-env
{{- end }}

{{/*
Returns "true" when the Immich config file is enabled, i.e. `config.content`
is not empty. Setting `IMMICH_CONFIG_FILE` makes the admin settings UI
read-only, so the file is strictly opt-in.
*/}}
{{- define "immich.configFileEnabled" -}}
{{- if .Values.config.content -}}true{{- end -}}
{{- end }}

{{/*
valueFrom of one `config.env` entry: its secretKeyRef, else its configMapRef,
else the chart-managed Secret that stores its value.
Usage: include "immich.configEnvVar" (dict "root" $ "token" $token "entry" $entry)
*/}}
{{- define "immich.configEnvVar" -}}
{{- $secret := .entry.secretKeyRef | default dict -}}
{{- $cm := .entry.configMapRef | default dict -}}
{{- if $secret.name -}}
valueFrom:
  secretKeyRef:
    name: {{ tpl (toString $secret.name) .root | quote }}
    key: {{ tpl (toString $secret.key) .root | quote }}
{{- else if $cm.name -}}
valueFrom:
  configMapKeyRef:
    name: {{ tpl (toString $cm.name) .root | quote }}
    key: {{ tpl (toString $cm.key) .root | quote }}
{{- else -}}
valueFrom:
  secretKeyRef:
    name: {{ include "immich.configEnvSecretName" .root }}
    key: {{ .token | quote }}
{{- end -}}
{{- end }}

{{/*
Fixed filename of the rendered Immich config file inside the container.
*/}}
{{- define "immich.configFilename" -}}
immich.yaml
{{- end }}

{{/*
Fixed container path of the final config file, exposed to the server
via `IMMICH_CONFIG_FILE`.
*/}}
{{- define "immich.configFilePath" -}}
/config/{{ include "immich.configFilename" . }}
{{- end }}

{{/*
Mount path of the database CA certificate.
*/}}
{{- define "immich.databaseCaPath" -}}
/etc/immich/db-ca
{{- end }}

{{/*
Name of the optimizer subchart's Service and Deployment: the fullname logic
of the subchart with its alias as chart name. Parent templates cannot include
the subchart helper because .Chart.Name and .Values differ.
*/}}
{{- define "immich.optimizerFullname" -}}
{{- $o := .Values.optimizer -}}
{{- if $o.fullnameOverride }}
{{- $o.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- $name := default "optimizer" $o.nameOverride }}
{{- if contains $name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}
{{- end }}
