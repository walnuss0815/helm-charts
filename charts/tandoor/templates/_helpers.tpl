{{/*
Expand the name of the chart.
*/}}
{{- define "tandoor.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
We truncate at 63 chars because some Kubernetes name fields are limited to this (by the DNS naming spec).
If release name contains chart name it will be used as a full name.
*/}}
{{- define "tandoor.fullname" -}}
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
{{- define "tandoor.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels
*/}}
{{- define "tandoor.labels" -}}
helm.sh/chart: {{ include "tandoor.chart" . }}
{{ include "tandoor.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Selector labels
*/}}
{{- define "tandoor.selectorLabels" -}}
app.kubernetes.io/name: {{ include "tandoor.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
Selector labels of the Tandoor pods. The component label keeps other pods of
the release (e.g. the Helm test pod) out of the Service.
*/}}
{{- define "tandoor.serverSelectorLabels" -}}
{{ include "tandoor.selectorLabels" . }}
app.kubernetes.io/component: server
{{- end }}

{{/*
Create the name of the service account to use
*/}}
{{- define "tandoor.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "tandoor.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}


{{/*
Container env entries from a map of name to value. A map value is a
Kubernetes valueFrom object, anything else is rendered with tpl.
Usage: include "tandoor.env" (dict "env" .Values.env "root" $)
*/}}
{{- define "tandoor.env" -}}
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
Claim name of a persistence entry; empty when it falls back to an emptyDir.
Usage: include "tandoor.claimName" (dict "root" $ "name" "data")
*/}}
{{- define "tandoor.claimName" -}}
{{- $p := index .root.Values.persistence .name -}}
{{- if $p.existingClaim -}}
{{ tpl (toString $p.existingClaim) .root }}
{{- else if $p.enabled -}}
{{ include "tandoor.fullname" .root }}-{{ .name }}
{{- end -}}
{{- end }}

{{/*
Pod volume source of a persistence entry. A shared volume fails instead of
falling back to an emptyDir.
Usage: include "tandoor.volumeSource" (dict "root" $ "name" "data" "shared" false)
*/}}
{{- define "tandoor.volumeSource" -}}
{{- $p := index .root.Values.persistence .name -}}
{{- $claim := include "tandoor.claimName" . -}}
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
Usage: include "tandoor.emptyDir" .Values.tmpSizeLimit
*/}}
{{- define "tandoor.emptyDir" -}}
{{- if . -}}
emptyDir:
  sizeLimit: {{ . }}
{{- else -}}
emptyDir: {}
{{- end -}}
{{- end }}

{{/*
Comma-separated ALLOWED_HOSTS without the pod IP: the Service names, the
Ingress hosts and the HTTPRoute hostnames, with a leading `*.` written as `.`
(Django's subdomain wildcard), plus the loopback names for kubectl
port-forward. Unlike Paperless-ngx, Tandoor does not add the loopback names
itself.
*/}}
{{- define "tandoor.allowedHosts" -}}
{{- $name := include "tandoor.fullname" . -}}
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
{{- join "," (uniq (concat $hosts (list "localhost" "127.0.0.1" "[::1]"))) -}}
{{- end }}

{{/*
"true" if a {generate, value, secretKeyRef: {name, key}} object is set in any way.
Usage: include "tandoor.secretConfigured" .Values.x
*/}}
{{- define "tandoor.secretConfigured" -}}
{{- if or .generate .value (.secretKeyRef | default dict).name }}true{{ end }}
{{- end }}

{{/*
"true" if the Secret is generated: generate is set and neither value nor secretKeyRef.name is.
Usage: include "tandoor.secretGenerated" .Values.x
*/}}
{{- define "tandoor.secretGenerated" -}}
{{- if and .generate (not .value) (not (.secretKeyRef | default dict).name) }}true{{ end }}
{{- end }}

{{/*
Name of the Secret, Password and ExternalSecret generated for a purpose:
<fullname>-<purpose>.
Usage: include "tandoor.generatedSecretName" (dict "root" $ "purpose" "secret-key")
*/}}
{{- define "tandoor.generatedSecretName" -}}
{{ include "tandoor.fullname" .root }}-{{ .purpose }}
{{- end }}

{{/*
valueFrom.secretKeyRef for a {generate, value, secretKeyRef: {name, key}} object:
the user's Secret, else the chart-managed Secret "managedName" (value is set),
else the generated Secret "generatedName" (identities have none).
"key" is the key of the value in the chart-managed and the generated Secret.
Usage: include "tandoor.secretKeyRef" (dict "root" $ "secret" .Values.x "path" "x" "key" "x" "managedName" (include "tandoor.fullname" $) "generatedName" (include "tandoor.generatedSecretName" (dict "root" $ "purpose" "x")))
*/}}
{{- define "tandoor.secretKeyRef" -}}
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
Name of the CNPG Cluster.
*/}}
{{- define "tandoor.databaseClusterName" -}}
{{- include "tandoor.fullname" . }}-postgresql
{{- end }}

{{/*
Database host: the read-write Service of the bundled cluster or the external host.
*/}}
{{- define "tandoor.databaseHost" -}}
{{- if .Values.postgres.enabled -}}
{{- printf "%s-rw" (include "tandoor.databaseClusterName" .) -}}
{{- else -}}
{{- .Values.postgres.host -}}
{{- end -}}
{{- end }}

{{/*
Database port.
*/}}
{{- define "tandoor.databasePort" -}}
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
{{- define "tandoor.databaseCredentialName" -}}
{{- include "tandoor.fullname" . }}-postgresql-credentials
{{- end }}

{{/*
Returns "true" when a database password source is configured.
*/}}
{{- define "tandoor.databasePasswordProvided" -}}
{{- if or .Values.postgres.password.value (.Values.postgres.password.secretKeyRef | default dict).name .Values.postgres.bootstrapSecretOverride -}}true{{- end -}}
{{- end }}

{{/*
Name of the Secret that bootstraps the CNPG cluster role (`username`/`password`).
*/}}
{{- define "tandoor.bootstrapSecretName" -}}
{{- if .Values.postgres.bootstrapSecretOverride -}}
{{- .Values.postgres.bootstrapSecretOverride -}}
{{- else if (.Values.postgres.password.secretKeyRef | default dict).name -}}
{{- tpl .Values.postgres.password.secretKeyRef.name . -}}
{{- else -}}
{{- include "tandoor.databaseCredentialName" . -}}
{{- end -}}
{{- end }}

{{/*
valueFrom block of the database password. Falls back to the Secret
CloudNativePG generates for the application role.
*/}}
{{- define "tandoor.databasePasswordEnv" -}}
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
    name: {{ include "tandoor.databaseCredentialName" . }}
    key: password
{{- else -}}
valueFrom:
  secretKeyRef:
    name: {{ include "tandoor.databaseClusterName" . }}-app
    key: password
{{- end }}
{{- end }}

{{/*
valueFrom block of the database username. With the bundled cluster it comes
from the Secret the password comes from. With an external database it comes
from the username's own secret setting.
*/}}
{{- define "tandoor.databaseUsernameEnv" -}}
{{- if not .Values.postgres.enabled -}}
valueFrom:
  {{- include "tandoor.secretKeyRef" (dict "root" . "secret" .Values.postgres.username "path" "postgres.username" "key" "username" "managedName" (include "tandoor.databaseCredentialName" .)) | nindent 2 }}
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
    name: {{ include "tandoor.databaseCredentialName" . }}
    key: username
{{- else -}}
valueFrom:
  secretKeyRef:
    name: {{ include "tandoor.databaseClusterName" . }}-app
    key: username
{{- end }}
{{- end }}

{{/*
Effective libpq sslmode of the database connection. Empty verifies the
bundled cluster and requires TLS for an external database.
*/}}
{{- define "tandoor.databaseSslMode" -}}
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
{{- define "tandoor.databaseCaSecretName" -}}
{{- if .Values.postgres.caSecretKeyRef.name -}}
{{- tpl .Values.postgres.caSecretKeyRef.name . -}}
{{- else if .Values.postgres.enabled -}}
{{- include "tandoor.databaseClusterName" . }}-ca
{{- end -}}
{{- end }}

{{- define "tandoor.databaseCaSecretKey" -}}
{{- .Values.postgres.caSecretKeyRef.key | default "ca.crt" -}}
{{- end }}

{{/*
Returns "true" when the CA certificate is mounted into the Tandoor container.
*/}}
{{- define "tandoor.databaseCaMounted" -}}
{{- if and (has (include "tandoor.databaseSslMode" .) (list "verify-ca" "verify-full")) (include "tandoor.databaseCaSecretName" .) -}}true{{- end -}}
{{- end }}

{{/*
PostgreSQL image of the CNPG cluster. It is always pinned so the PostgreSQL
major version cannot change with an operator upgrade.
*/}}
{{- define "tandoor.databaseImage" -}}
{{- printf "%s:%s" (required "postgres.image.repository is required" .Values.postgres.image.repository) (required "postgres.image.tag is required" (toString .Values.postgres.image.tag)) -}}
{{- end }}

{{/*
Name of the Barman Cloud ObjectStore used for WAL archiving and base backups.
*/}}
{{- define "tandoor.backupObjectStoreName" -}}
{{- if .Values.postgres.backup.objectStore.create -}}
{{- include "tandoor.databaseClusterName" . -}}
{{- else -}}
{{- .Values.postgres.backup.objectStore.name -}}
{{- end -}}
{{- end }}

{{/*
Returns "true" when the chart creates the Barman Cloud ObjectStore.
*/}}
{{- define "tandoor.backupObjectStoreCreate" -}}
{{- $bk := .Values.postgres.backup -}}
{{- if and .Values.postgres.enabled $bk.objectStore.create $bk.objectStore.configuration (or $bk.enabled .Values.postgres.recovery.enabled) -}}true{{- end -}}
{{- end }}

{{/*
Returns "true" when WAL archiving through the Barman Cloud Plugin is enabled:
always for `method: plugin`, and for `method: volumeSnapshot` when an object
store is configured.
*/}}
{{- define "tandoor.walArchivingEnabled" -}}
{{- $bk := .Values.postgres.backup -}}
{{- if and .Values.postgres.enabled $bk.enabled -}}
{{- if or (eq $bk.method "plugin") (and $bk.objectStore.create $bk.objectStore.configuration) (and (not $bk.objectStore.create) $bk.objectStore.name) -}}true{{- end -}}
{{- end -}}
{{- end }}

{{/*
Redis host: `redis.host`, else the Service of the bundled Valkey. Empty
without both: Tandoor then uses its per-worker in-memory cache (unlike
Paperless-ngx, which needs Redis).
*/}}
{{- define "tandoor.redisHost" -}}
{{- if .Values.redis.host -}}
{{- .Values.redis.host -}}
{{- else if .Values.valkey.enabled -}}
{{- printf "%s-valkey" .Release.Name -}}
{{- end -}}
{{- end }}

{{/*
Returns "true" when the Redis password is generated. Never for an external
server (`redis.host` set), and not without Valkey (no Redis at all).
*/}}
{{- define "tandoor.redisPasswordGenerated" -}}
{{- if and (not .Values.redis.host) .Values.valkey.enabled (include "tandoor.secretGenerated" .Values.redis.password) -}}true{{- end -}}
{{- end }}

{{/*
Returns "true" when REDIS_PASSWORD is set.
*/}}
{{- define "tandoor.redisPasswordConfigured" -}}
{{- $pw := .Values.redis.password -}}
{{- if or $pw.value ($pw.secretKeyRef | default dict).name (include "tandoor.redisPasswordGenerated" .) -}}true{{- end -}}
{{- end }}

{{/*
Name of the chart-managed Secret with the Redis `password` and `username`.
Named after the concern, not the value: the Paperless-ngx copy has `-password`.
*/}}
{{- define "tandoor.redisPasswordName" -}}
{{- include "tandoor.fullname" . }}-redis
{{- end }}

{{/*
valueFrom.secretKeyRef of REDIS_PASSWORD and REDIS_USERNAME.
*/}}
{{- define "tandoor.redisPasswordRef" -}}
{{- include "tandoor.secretKeyRef" (dict "root" . "secret" .Values.redis.password "path" "redis.password" "key" "password" "managedName" (include "tandoor.redisPasswordName" .) "generatedName" (include "tandoor.generatedSecretName" (dict "root" . "purpose" "valkey-password"))) }}
{{- end }}

{{- define "tandoor.redisUsernameRef" -}}
{{- include "tandoor.secretKeyRef" (dict "root" . "secret" .Values.redis.username "path" "redis.username" "key" "username" "managedName" (include "tandoor.redisPasswordName" .)) }}
{{- end }}
