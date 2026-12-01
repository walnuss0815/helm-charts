{{/*
Expand the name of the chart.
*/}}
{{- define "linkwarden.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
We truncate at 63 chars because some Kubernetes name fields are limited to this (by the DNS naming spec).
If release name contains chart name it will be used as a full name.
*/}}
{{- define "linkwarden.fullname" -}}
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
{{- define "linkwarden.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels
*/}}
{{- define "linkwarden.labels" -}}
helm.sh/chart: {{ include "linkwarden.chart" . }}
{{ include "linkwarden.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Selector labels
*/}}
{{- define "linkwarden.selectorLabels" -}}
app.kubernetes.io/name: {{ include "linkwarden.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
Create the name of the service account to use
*/}}
{{- define "linkwarden.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "linkwarden.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{/*
Container env entries from a map of name to value. A map value is a
Kubernetes valueFrom object, anything else is rendered with tpl.
Usage: include "linkwarden.env" (dict "env" .Values.env "root" $)
*/}}
{{- define "linkwarden.env" -}}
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

{{- define "linkwarden.secretConfigured" -}}
{{- if or .value (.secretKeyRef | default dict).name }}true{{ end }}
{{- end }}

{{/*
valueFrom.secretKeyRef for a {value, secretKeyRef: {name, key}} object.
"key" is the key of the value in the chart-managed Secret.
Usage: include "linkwarden.secretKeyRef" (dict "root" $ "secret" .Values.x "path" "x" "key" "x")
*/}}
{{- define "linkwarden.secretKeyRef" -}}
{{- $ref := .secret.secretKeyRef | default dict -}}
secretKeyRef:
  {{- if $ref.name }}
  name: {{ tpl (toString $ref.name) .root | quote }}
  key: {{ tpl (toString (required (printf "%s.secretKeyRef.key is required when %s.secretKeyRef.name is set" .path .path) $ref.key)) .root | quote }}
  {{- else }}
  name: {{ include "linkwarden.fullname" .root }}
  key: {{ .key | quote }}
  {{- end }}
{{- end }}

{{/*
Claim name of a persistence entry; empty when it falls back to an emptyDir.
Usage: include "linkwarden.claimName" (dict "root" $ "name" "data")
*/}}
{{- define "linkwarden.claimName" -}}
{{- $p := index .root.Values.persistence .name -}}
{{- if $p.existingClaim -}}
{{ tpl (toString $p.existingClaim) .root }}
{{- else if $p.enabled -}}
{{ include "linkwarden.fullname" .root }}-{{ .name }}
{{- end -}}
{{- end }}

{{/*
Pod volume source of a persistence entry. A shared volume fails instead of
falling back to an emptyDir.
Usage: include "linkwarden.volumeSource" (dict "root" $ "name" "data" "shared" false)
*/}}
{{- define "linkwarden.volumeSource" -}}
{{- $p := index .root.Values.persistence .name -}}
{{- $claim := include "linkwarden.claimName" . -}}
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
Returns "true" when a secret entry references an existing Secret.
*/}}
{{- define "linkwarden.secretRefSet" -}}
{{- if and .secretKeyRef .secretKeyRef.name .secretKeyRef.key -}}true{{- end -}}
{{- end }}

{{/*
Returns "true" when the chart renders the DATABASE_* variables, the database
wait and the database checks: always with the bundled cluster, and with an
external database unless `env.DATABASE_URL` is set.
*/}}
{{- define "linkwarden.databaseManaged" -}}
{{- if or .Values.postgres.enabled (not (hasKey (.Values.env | default dict) "DATABASE_URL")) -}}true{{- end -}}
{{- end }}

{{/*
Name of the CNPG Cluster.
*/}}
{{- define "linkwarden.databaseClusterName" -}}
{{- include "linkwarden.fullname" . }}-postgresql
{{- end }}

{{/*
Database host: the read-write Service of the bundled cluster or the external host.
*/}}
{{- define "linkwarden.databaseHost" -}}
{{- if .Values.postgres.enabled -}}
{{- printf "%s-rw" (include "linkwarden.databaseClusterName" .) -}}
{{- else -}}
{{- .Values.postgres.host -}}
{{- end -}}
{{- end }}

{{/*
Database port.
*/}}
{{- define "linkwarden.databasePort" -}}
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
{{- define "linkwarden.databaseCredentialName" -}}
{{- include "linkwarden.fullname" . }}-postgresql-credentials
{{- end }}

{{/*
Returns "true" when a database password source is configured.
*/}}
{{- define "linkwarden.databasePasswordProvided" -}}
{{- if or .Values.postgres.password.value (include "linkwarden.secretRefSet" .Values.postgres.password) .Values.postgres.bootstrapSecretOverride -}}true{{- end -}}
{{- end }}

{{/*
Name of the Secret that bootstraps the CNPG cluster role (`username`/`password`).
*/}}
{{- define "linkwarden.bootstrapSecretName" -}}
{{- if .Values.postgres.bootstrapSecretOverride -}}
{{- .Values.postgres.bootstrapSecretOverride -}}
{{- else if include "linkwarden.secretRefSet" .Values.postgres.password -}}
{{- tpl .Values.postgres.password.secretKeyRef.name . -}}
{{- else -}}
{{- include "linkwarden.databaseCredentialName" . -}}
{{- end -}}
{{- end }}

{{/*
valueFrom block of the database password. Falls back to the Secret
CloudNativePG generates for the application role.
*/}}
{{- define "linkwarden.databasePasswordEnv" -}}
{{- if .Values.postgres.bootstrapSecretOverride -}}
valueFrom:
  secretKeyRef:
    name: {{ .Values.postgres.bootstrapSecretOverride }}
    key: password
{{- else if include "linkwarden.secretRefSet" .Values.postgres.password -}}
valueFrom:
  secretKeyRef:
    name: {{ tpl .Values.postgres.password.secretKeyRef.name . }}
    key: {{ tpl .Values.postgres.password.secretKeyRef.key . }}
{{- else if .Values.postgres.password.value -}}
valueFrom:
  secretKeyRef:
    name: {{ include "linkwarden.databaseCredentialName" . }}
    key: password
{{- else -}}
valueFrom:
  secretKeyRef:
    name: {{ include "linkwarden.databaseClusterName" . }}-app
    key: password
{{- end }}
{{- end }}

{{/*
PostgreSQL image of the CNPG cluster. It is always pinned so the PostgreSQL
major version cannot change with an operator upgrade.
*/}}
{{- define "linkwarden.databaseImage" -}}
{{- printf "%s:%s" (required "postgres.image.repository is required" .Values.postgres.image.repository) (required "postgres.image.tag is required" (toString .Values.postgres.image.tag)) -}}
{{- end }}

{{/*
Name of the Barman Cloud ObjectStore used for WAL archiving and base backups.
*/}}
{{- define "linkwarden.backupObjectStoreName" -}}
{{- if .Values.postgres.backup.objectStore.create -}}
{{- include "linkwarden.databaseClusterName" . -}}
{{- else -}}
{{- .Values.postgres.backup.objectStore.name -}}
{{- end -}}
{{- end }}

{{/*
Returns "true" when the chart creates the Barman Cloud ObjectStore.
*/}}
{{- define "linkwarden.backupObjectStoreCreate" -}}
{{- $bk := .Values.postgres.backup -}}
{{- if and .Values.postgres.enabled $bk.objectStore.create $bk.objectStore.configuration (or $bk.enabled .Values.postgres.recovery.enabled) -}}true{{- end -}}
{{- end }}

{{/*
Returns "true" when WAL archiving through the Barman Cloud Plugin is enabled:
always for `method: plugin`, and for `method: volumeSnapshot` when an object
store is configured.
*/}}
{{- define "linkwarden.walArchivingEnabled" -}}
{{- $bk := .Values.postgres.backup -}}
{{- if and .Values.postgres.enabled $bk.enabled -}}
{{- if or (eq $bk.method "plugin") (and $bk.objectStore.create $bk.objectStore.configuration) (and (not $bk.objectStore.create) $bk.objectStore.name) -}}true{{- end -}}
{{- end -}}
{{- end }}
