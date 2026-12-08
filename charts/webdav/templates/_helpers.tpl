{{/*
Expand the name of the chart.
*/}}
{{- define "webdav.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
We truncate at 63 chars because some Kubernetes name fields are limited to this (by the DNS naming spec).
If release name contains chart name it will be used as a full name.
*/}}
{{- define "webdav.fullname" -}}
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
{{- define "webdav.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels
*/}}
{{- define "webdav.labels" -}}
helm.sh/chart: {{ include "webdav.chart" . }}
{{ include "webdav.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Selector labels
*/}}
{{- define "webdav.selectorLabels" -}}
app.kubernetes.io/name: {{ include "webdav.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
Create the name of the service account to use
*/}}
{{- define "webdav.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "webdav.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}


{{/*
Container env entries from a map of name to value. A map value is a
Kubernetes valueFrom object, anything else is rendered with tpl.
Usage: include "webdav.env" (dict "env" .Values.env "root" $)
*/}}
{{- define "webdav.env" -}}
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
Usage: include "webdav.secretConfigured" .Values.x
*/}}
{{- define "webdav.secretConfigured" -}}
{{- if or .generate .value (.secretKeyRef | default dict).name }}true{{ end }}
{{- end }}

{{/*
"true" if the Secret is generated: generate is set and neither value nor secretKeyRef.name is.
Usage: include "webdav.secretGenerated" .Values.x
*/}}
{{- define "webdav.secretGenerated" -}}
{{- if and .generate (not .value) (not (.secretKeyRef | default dict).name) }}true{{ end }}
{{- end }}

{{/*
Name of the Secret, Password and ExternalSecret generated for a purpose:
<fullname>-<purpose>.
Usage: include "webdav.generatedSecretName" (dict "root" $ "purpose" "password")
*/}}
{{- define "webdav.generatedSecretName" -}}
{{ include "webdav.fullname" .root }}-{{ .purpose }}
{{- end }}

{{/*
valueFrom.secretKeyRef for a {generate, value, secretKeyRef: {name, key}} object:
the user's Secret, else the chart-managed Secret (value is set), else the generated Secret.
"key" is the key of the value in the chart-managed and the generated Secret.
Usage: include "webdav.secretKeyRef" (dict "root" $ "secret" .Values.x "path" "x" "key" "x" "generatedName" (include "webdav.generatedSecretName" (dict "root" $ "purpose" "x")))
*/}}
{{- define "webdav.secretKeyRef" -}}
{{- $ref := .secret.secretKeyRef | default dict -}}
secretKeyRef:
  {{- if $ref.name }}
  name: {{ tpl (toString $ref.name) .root | quote }}
  key: {{ tpl (toString (required (printf "%s.secretKeyRef.key is required when %s.secretKeyRef.name is set" .path .path) $ref.key)) .root | quote }}
  {{- else if .secret.value }}
  name: {{ include "webdav.fullname" .root }}
  key: {{ .key | quote }}
  {{- else }}
  name: {{ .generatedName }}
  key: {{ .key | quote }}
  {{- end }}
{{- end }}

{{/*
"true" if config.users references {env}<var> and env does not set <var>.
Usage: include "webdav.credentialNeeded" (dict "root" $ "var" "USER_PASSWORD")
*/}}
{{- define "webdav.credentialNeeded" -}}
{{- if and (contains (printf "{env}%s" .var) (toYaml .root.Values.config.users)) (not (hasKey (.root.Values.env | default dict) .var)) }}true{{ end }}
{{- end }}

{{/*
Claim name of a persistence entry; empty when it falls back to an emptyDir.
Usage: include "webdav.claimName" (dict "root" $ "name" "data")
*/}}
{{- define "webdav.claimName" -}}
{{- $p := index .root.Values.persistence .name -}}
{{- if $p.existingClaim -}}
{{ tpl (toString $p.existingClaim) .root }}
{{- else if $p.enabled -}}
{{ include "webdav.fullname" .root }}-{{ .name }}
{{- end -}}
{{- end }}

{{/*
Pod volume source of a persistence entry. A shared volume fails instead of
falling back to an emptyDir.
Usage: include "webdav.volumeSource" (dict "root" $ "name" "data" "shared" false)
*/}}
{{- define "webdav.volumeSource" -}}
{{- $p := index .root.Values.persistence .name -}}
{{- $claim := include "webdav.claimName" . -}}
{{- if $claim -}}
persistentVolumeClaim:
  claimName: {{ $claim | quote }}
{{- else if .shared -}}
{{- fail (printf "persistence.%s needs enabled: true or existingClaim: the volume is shared by several pods" .name) -}}
{{- else -}}
emptyDir: {{ ternary (dict "sizeLimit" $p.sizeLimit) (dict) (not (empty $p.sizeLimit)) | toJson }}
{{- end -}}
{{- end }}
