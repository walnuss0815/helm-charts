{{/*
Expand the name of the chart.
*/}}
{{- define "paperless-ngx.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
We truncate at 63 chars because some Kubernetes name fields are limited to this (by the DNS naming spec).
If release name contains chart name it will be used as a full name.
*/}}
{{- define "paperless-ngx.fullname" -}}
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
{{- define "paperless-ngx.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels
*/}}
{{- define "paperless-ngx.labels" -}}
helm.sh/chart: {{ include "paperless-ngx.chart" . }}
{{ include "paperless-ngx.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Selector labels
*/}}
{{- define "paperless-ngx.selectorLabels" -}}
app.kubernetes.io/name: {{ include "paperless-ngx.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
Create the name of the service account to use
*/}}
{{- define "paperless-ngx.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "paperless-ngx.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{/*
Container env entries from a map of name to value. A map value is a
Kubernetes valueFrom object, anything else is rendered with tpl.
Usage: include "paperless-ngx.env" (dict "env" .Values.env "root" $)
*/}}
{{- define "paperless-ngx.env" -}}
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
Comma-separated PAPERLESS_ALLOWED_HOSTS: the Service names, the Ingress hosts
and the HTTPRoute hostnames, with a leading `*.` written as `.` (Django's
subdomain wildcard). Paperless-ngx adds localhost and the host of `url`.
*/}}
{{- define "paperless-ngx.allowedHosts" -}}
{{- $name := include "paperless-ngx.fullname" . -}}
{{- $svc := printf "%s.%s" $name .Release.Namespace -}}
{{- $hosts := list $name $svc (printf "%s.svc" $svc) (printf "%s.svc.cluster.local" $svc) -}}
{{- if .Values.ingress.enabled -}}
{{- range .Values.ingress.hosts -}}
{{- $hosts = append $hosts (regexReplaceAll "^\\*\\." .host ".") -}}
{{- end -}}
{{- end -}}
{{- if .Values.httpRoute.enabled -}}
{{- range .Values.httpRoute.hostnames -}}
{{- $hosts = append $hosts (regexReplaceAll "^\\*\\." (tpl . $) ".") -}}
{{- end -}}
{{- end -}}
{{- join "," (uniq $hosts) -}}
{{- end }}

{{/*
"true" if a {generate, value, secretKeyRef: {name, key}} object is set in any way.
Usage: include "paperless-ngx.secretConfigured" .Values.x
*/}}
{{- define "paperless-ngx.secretConfigured" -}}
{{- if or .generate .value (.secretKeyRef | default dict).name }}true{{ end }}
{{- end }}

{{/*
"true" if the Secret is generated: generate is set and neither value nor secretKeyRef.name is.
Usage: include "paperless-ngx.secretGenerated" .Values.x
*/}}
{{- define "paperless-ngx.secretGenerated" -}}
{{- if and .generate (not .value) (not (.secretKeyRef | default dict).name) }}true{{ end }}
{{- end }}

{{/*
Name of the Secret, Password and ExternalSecret generated for a purpose.
Usage: include "paperless-ngx.generatedSecretName" (dict "root" $ "purpose" "bootstrap-admin")
*/}}
{{- define "paperless-ngx.generatedSecretName" -}}
{{ include "paperless-ngx.fullname" .root }}-{{ .purpose }}-generated
{{- end }}

{{/*
valueFrom.secretKeyRef for a {generate, value, secretKeyRef: {name, key}} object:
the user's Secret, else the chart-managed Secret "managedName" (value is set),
else the generated Secret "generatedName" (identities have none).
"key" is the key of the value in the chart-managed and the generated Secret.
Usage: include "paperless-ngx.secretKeyRef" (dict "root" $ "secret" .Values.x "path" "x" "key" "x" "managedName" (include "paperless-ngx.bootstrapAdminSecretName" $) "generatedName" (include "paperless-ngx.generatedSecretName" (dict "root" $ "purpose" "x")))
*/}}
{{- define "paperless-ngx.secretKeyRef" -}}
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
Usage: include "paperless-ngx.claimName" (dict "root" $ "name" "data")
*/}}
{{- define "paperless-ngx.claimName" -}}
{{- $p := index .root.Values.persistence .name -}}
{{- if $p.existingClaim -}}
{{ tpl (toString $p.existingClaim) .root }}
{{- else if $p.enabled -}}
{{ include "paperless-ngx.fullname" .root }}-{{ .name }}
{{- end -}}
{{- end }}

{{/*
Pod volume source of a persistence entry. A shared volume fails instead of
falling back to an emptyDir.
Usage: include "paperless-ngx.volumeSource" (dict "root" $ "name" "data" "shared" false)
*/}}
{{- define "paperless-ngx.volumeSource" -}}
{{- $p := index .root.Values.persistence .name -}}
{{- $claim := include "paperless-ngx.claimName" . -}}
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
`emptyDir` volume source with an optional size limit.
Usage: include "paperless-ngx.emptyDir" .Values.tmpSizeLimit
*/}}
{{- define "paperless-ngx.emptyDir" -}}
{{- if . -}}
emptyDir:
  sizeLimit: {{ . }}
{{- else -}}
emptyDir: {}
{{- end -}}
{{- end }}

{{/*
Name of the CNPG Cluster.
*/}}
{{- define "paperless-ngx.databaseClusterName" -}}
{{- include "paperless-ngx.fullname" . }}-postgresql
{{- end }}

{{/*
Database host: the read-write Service of the bundled cluster or the external host.
*/}}
{{- define "paperless-ngx.databaseHost" -}}
{{- if .Values.postgres.enabled -}}
{{- printf "%s-rw" (include "paperless-ngx.databaseClusterName" .) -}}
{{- else -}}
{{- .Values.postgres.host -}}
{{- end -}}
{{- end }}

{{/*
Database port.
*/}}
{{- define "paperless-ngx.databasePort" -}}
{{- if .Values.postgres.enabled -}}
{{- "5432" -}}
{{- else -}}
{{- .Values.postgres.port | default 5432 | toString -}}
{{- end -}}
{{- end }}

{{/*
Name of the chart-managed Secret with the database credentials (`username` and
`password`). Created when `postgres.password.value` is set.
*/}}
{{- define "paperless-ngx.databaseCredentialName" -}}
{{- include "paperless-ngx.fullname" . }}-postgresql-credentials
{{- end }}

{{/*
Returns "true" when a database password source is configured.
*/}}
{{- define "paperless-ngx.databasePasswordProvided" -}}
{{- if or .Values.postgres.password.value (.Values.postgres.password.secretKeyRef | default dict).name .Values.postgres.bootstrapSecretOverride -}}true{{- end -}}
{{- end }}

{{/*
Name of the Secret that bootstraps the CNPG cluster role (`username`/`password`).
*/}}
{{- define "paperless-ngx.bootstrapSecretName" -}}
{{- if .Values.postgres.bootstrapSecretOverride -}}
{{- .Values.postgres.bootstrapSecretOverride -}}
{{- else if (.Values.postgres.password.secretKeyRef | default dict).name -}}
{{- tpl .Values.postgres.password.secretKeyRef.name . -}}
{{- else -}}
{{- include "paperless-ngx.databaseCredentialName" . -}}
{{- end -}}
{{- end }}

{{/*
valueFrom block of the database password. Falls back to the Secret
CloudNativePG generates for the application role.
*/}}
{{- define "paperless-ngx.databasePasswordEnv" -}}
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
    name: {{ include "paperless-ngx.databaseCredentialName" . }}
    key: password
{{- else -}}
valueFrom:
  secretKeyRef:
    name: {{ include "paperless-ngx.databaseClusterName" . }}-app
    key: password
{{- end }}
{{- end }}

{{/*
valueFrom block of the database username. With the bundled cluster it comes
from the Secret the password comes from. With an external database it comes
from the username's own secret setting.
*/}}
{{- define "paperless-ngx.databaseUsernameEnv" -}}
{{- if not .Values.postgres.enabled -}}
valueFrom:
  {{- include "paperless-ngx.secretKeyRef" (dict "root" . "secret" .Values.postgres.username "path" "postgres.username" "key" "username" "managedName" (include "paperless-ngx.databaseCredentialName" .)) | nindent 2 }}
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
    name: {{ include "paperless-ngx.databaseCredentialName" . }}
    key: username
{{- else -}}
valueFrom:
  secretKeyRef:
    name: {{ include "paperless-ngx.databaseClusterName" . }}-app
    key: username
{{- end }}
{{- end }}

{{/*
Effective libpq sslmode of the database connection. Empty verifies the
bundled cluster and requires TLS for an external database.
*/}}
{{- define "paperless-ngx.databaseSslMode" -}}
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
{{- define "paperless-ngx.databaseCaSecretName" -}}
{{- if .Values.postgres.caSecretKeyRef.name -}}
{{- tpl .Values.postgres.caSecretKeyRef.name . -}}
{{- else if .Values.postgres.enabled -}}
{{- include "paperless-ngx.databaseClusterName" . }}-ca
{{- end -}}
{{- end }}

{{- define "paperless-ngx.databaseCaSecretKey" -}}
{{- .Values.postgres.caSecretKeyRef.key | default "ca.crt" -}}
{{- end }}

{{/*
Returns "true" when the CA certificate is mounted into the app container.
*/}}
{{- define "paperless-ngx.databaseCaMounted" -}}
{{- if and (has (include "paperless-ngx.databaseSslMode" .) (list "verify-ca" "verify-full")) (include "paperless-ngx.databaseCaSecretName" .) -}}true{{- end -}}
{{- end }}

{{/*
PostgreSQL image of the CNPG cluster. It is always pinned so the PostgreSQL
major version cannot change with an operator upgrade.
*/}}
{{- define "paperless-ngx.databaseImage" -}}
{{- printf "%s:%s" (required "postgres.image.repository is required" .Values.postgres.image.repository) (required "postgres.image.tag is required" (toString .Values.postgres.image.tag)) -}}
{{- end }}

{{/*
Name of the Barman Cloud ObjectStore used for WAL archiving and base backups.
*/}}
{{- define "paperless-ngx.backupObjectStoreName" -}}
{{- if .Values.postgres.backup.objectStore.create -}}
{{- include "paperless-ngx.databaseClusterName" . -}}
{{- else -}}
{{- .Values.postgres.backup.objectStore.name -}}
{{- end -}}
{{- end }}

{{/*
Returns "true" when the chart creates the Barman Cloud ObjectStore.
*/}}
{{- define "paperless-ngx.backupObjectStoreCreate" -}}
{{- $bk := .Values.postgres.backup -}}
{{- if and .Values.postgres.enabled $bk.objectStore.create $bk.objectStore.configuration (or $bk.enabled .Values.postgres.recovery.enabled) -}}true{{- end -}}
{{- end }}

{{/*
Returns "true" when WAL archiving through the Barman Cloud Plugin is enabled:
always for `method: plugin`, and for `method: volumeSnapshot` when an object
store is configured.
*/}}
{{- define "paperless-ngx.walArchivingEnabled" -}}
{{- $bk := .Values.postgres.backup -}}
{{- if and .Values.postgres.enabled $bk.enabled -}}
{{- if or (eq $bk.method "plugin") (and $bk.objectStore.create $bk.objectStore.configuration) (and (not $bk.objectStore.create) $bk.objectStore.name) -}}true{{- end -}}
{{- end -}}
{{- end }}

{{/*
Returns "true" when Paperless-ngx uses PostgreSQL: the bundled cluster or an
external database (`postgres.host`). Otherwise it uses SQLite on the data
volume.
*/}}
{{- define "paperless-ngx.postgresUsed" -}}
{{- if or .Values.postgres.enabled .Values.postgres.host -}}true{{- end -}}
{{- end }}

{{/*
Redis host: `redis.host`, else the Service of the bundled Valkey.
*/}}
{{- define "paperless-ngx.redisHost" -}}
{{- .Values.redis.host | default (printf "%s-valkey" .Release.Name) -}}
{{- end }}

{{/*
Returns "true" when the Redis password is generated. Never for an external
server (`redis.host` set).
*/}}
{{- define "paperless-ngx.redisPasswordGenerated" -}}
{{- if and (not .Values.redis.host) (include "paperless-ngx.secretGenerated" .Values.redis.password) -}}true{{- end -}}
{{- end }}

{{/*
Returns "true" when REDIS_PASSWORD is set.
*/}}
{{- define "paperless-ngx.redisPasswordConfigured" -}}
{{- $pw := .Values.redis.password -}}
{{- if or $pw.value ($pw.secretKeyRef | default dict).name (include "paperless-ngx.redisPasswordGenerated" .) -}}true{{- end -}}
{{- end }}

{{/*
Name of the chart-managed Secret with the Redis `password` and `username`.
*/}}
{{- define "paperless-ngx.redisPasswordName" -}}
{{- include "paperless-ngx.fullname" . }}-redis-password
{{- end }}

{{/*
valueFrom.secretKeyRef of REDIS_PASSWORD and REDIS_USERNAME.
*/}}
{{- define "paperless-ngx.redisPasswordRef" -}}
{{- include "paperless-ngx.secretKeyRef" (dict "root" . "secret" .Values.redis.password "path" "redis.password" "key" "password" "managedName" (include "paperless-ngx.redisPasswordName" .) "generatedName" (include "paperless-ngx.generatedSecretName" (dict "root" . "purpose" "redis-password"))) }}
{{- end }}

{{- define "paperless-ngx.redisUsernameRef" -}}
{{- include "paperless-ngx.secretKeyRef" (dict "root" . "secret" .Values.redis.username "path" "redis.username" "key" "username" "managedName" (include "paperless-ngx.redisPasswordName" .)) }}
{{- end }}

{{/*
Name of the embeddings subchart Service and Secret. Mirrors the
text-embeddings-inference fullname helper, whose chart name is the
"embeddings" alias.
*/}}
{{- define "paperless-ngx.embeddings.fullname" -}}
{{- $values := .Values.embeddings }}
{{- if $values.fullnameOverride }}
{{- $values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- $name := default "embeddings" $values.nameOverride }}
{{- if contains $name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}
{{- end }}

{{/*
Name of the webdav subchart Service and Secrets, as the subchart computes it.
*/}}
{{- define "paperless-ngx.webdav.fullname" -}}
{{- $values := .Values.webdav }}
{{- if $values.fullnameOverride }}
{{- $values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- $name := default "webdav" $values.nameOverride }}
{{- if contains $name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}
{{- end }}

{{/*
valueFrom.secretKeyRef of the API key the embeddings subchart uses: the
user's Secret, else the subchart-managed Secret `<embeddings fullname>`, else
the generated Secret `<embeddings fullname>-api-key-generated`, as the
subchart resolves `auth.apiKey`.
*/}}
{{- define "paperless-ngx.embeddingsApiKeyRef" -}}
{{- $key := .Values.embeddings.auth.apiKey -}}
{{- $ref := $key.secretKeyRef | default dict -}}
{{- $fullname := include "paperless-ngx.embeddings.fullname" . -}}
secretKeyRef:
  {{- if $ref.name }}
  name: {{ tpl (toString $ref.name) . | quote }}
  key: {{ tpl (toString (required "embeddings.auth.apiKey.secretKeyRef.key is required when embeddings.auth.apiKey.secretKeyRef.name is set" $ref.key)) . | quote }}
  {{- else if $key.value }}
  name: {{ $fullname }}
  key: api-key
  {{- else }}
  name: {{ $fullname }}-api-key-generated
  key: api-key
  {{- end }}
{{- end }}
