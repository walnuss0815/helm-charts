{{/*
Expand the name of the chart.
*/}}
{{- define "immich-optimizer.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
We truncate at 63 chars because some Kubernetes name fields are limited to this (by the DNS naming spec).
If release name contains chart name it will be used as a full name.
*/}}
{{- define "immich-optimizer.fullname" -}}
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
{{- define "immich-optimizer.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels
*/}}
{{- define "immich-optimizer.labels" -}}
helm.sh/chart: {{ include "immich-optimizer.chart" . }}
{{ include "immich-optimizer.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Selector labels
*/}}
{{- define "immich-optimizer.selectorLabels" -}}
app.kubernetes.io/name: {{ include "immich-optimizer.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
Create the name of the service account to use
*/}}
{{- define "immich-optimizer.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "immich-optimizer.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}


{{/*
Container env entries from a map of name to value. A map value is a
Kubernetes valueFrom object, anything else is rendered with tpl.
Usage: include "immich-optimizer.env" (dict "env" .Values.env "root" $)
*/}}
{{- define "immich-optimizer.env" -}}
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
"true" if the mode is in .Values.modes.
Usage: include "immich-optimizer.hasMode" (dict "root" $ "mode" "proxy")
*/}}
{{- define "immich-optimizer.hasMode" -}}
{{- if has .mode (.root.Values.modes | default list) }}true{{ end }}
{{- end }}

{{/*
"true" if a {value, secretKeyRef: {name, key}} object is set in any way.
Usage: include "immich-optimizer.secretConfigured" .Values.x
*/}}
{{- define "immich-optimizer.secretConfigured" -}}
{{- if or .value (.secretKeyRef | default dict).name }}true{{ end }}
{{- end }}

{{/*
valueFrom.secretKeyRef for a {value, secretKeyRef: {name, key}} object:
the user's Secret, else the chart-managed Secret (value is set).
"key" is the key of the value in the chart-managed Secret.
Usage: include "immich-optimizer.secretKeyRef" (dict "root" $ "secret" .Values.x "path" "x" "key" "x")
*/}}
{{- define "immich-optimizer.secretKeyRef" -}}
{{- $ref := .secret.secretKeyRef | default dict -}}
secretKeyRef:
  {{- if $ref.name }}
  name: {{ tpl (toString $ref.name) .root | quote }}
  key: {{ tpl (toString (required (printf "%s.secretKeyRef.key is required when %s.secretKeyRef.name is set" .path .path) $ref.key)) .root | quote }}
  {{- else }}
  name: {{ include "immich-optimizer.apiKeysSecretName" .root }}
  key: {{ .key | quote }}
  {{- end }}
{{- end }}

{{/*
Name of the chart-managed Secret with the Immich API keys.
*/}}
{{- define "immich-optimizer.apiKeysSecretName" -}}
{{- include "immich-optimizer.fullname" . }}-immich
{{- end }}

{{/*
"true" if the API keys are passed to the container: library or watcher mode,
keys configured, and env does not set the file variable.
Usage: include "immich-optimizer.apiKeysMounted" .
*/}}
{{- define "immich-optimizer.apiKeysMounted" -}}
{{- if and (or (include "immich-optimizer.hasMode" (dict "root" . "mode" "library")) (include "immich-optimizer.hasMode" (dict "root" . "mode" "watcher"))) (include "immich-optimizer.secretConfigured" .Values.immich.apiKeys) (not (hasKey (.Values.env | default dict) "IO_IMMICH_API_KEY_FILE")) }}true{{ end }}
{{- end }}

{{/*
Claim name of a persistence entry; empty when it falls back to an emptyDir.
Usage: include "immich-optimizer.claimName" (dict "root" $ "name" "undone")
*/}}
{{- define "immich-optimizer.claimName" -}}
{{- $p := index .root.Values.persistence .name -}}
{{- if $p.existingClaim -}}
{{ tpl (toString $p.existingClaim) .root }}
{{- else if $p.enabled -}}
{{ include "immich-optimizer.fullname" .root }}-{{ .name }}
{{- end -}}
{{- end }}

{{/*
Pod volume source of a persistence entry. A shared volume fails instead of
falling back to an emptyDir.
Usage: include "immich-optimizer.volumeSource" (dict "root" $ "name" "undone" "shared" false)
*/}}
{{- define "immich-optimizer.volumeSource" -}}
{{- $p := index .root.Values.persistence .name -}}
{{- $claim := include "immich-optimizer.claimName" . -}}
{{- if $claim -}}
persistentVolumeClaim:
  claimName: {{ $claim | quote }}
{{- else if .shared -}}
{{- fail (printf "persistence.%s needs enabled: true or existingClaim: the volume is shared by several pods" .name) -}}
{{- else -}}
emptyDir: {{ ternary (dict "sizeLimit" $p.sizeLimit) (dict) (not (empty $p.sizeLimit)) | toJson }}
{{- end -}}
{{- end }}
