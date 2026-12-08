{{/*
Expand the name of the chart.
*/}}
{{- define "text-embeddings-inference.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
We truncate at 63 chars because some Kubernetes name fields are limited to this (by the DNS naming spec).
If release name contains chart name it will be used as a full name.
*/}}
{{- define "text-embeddings-inference.fullname" -}}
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
{{- define "text-embeddings-inference.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels
*/}}
{{- define "text-embeddings-inference.labels" -}}
helm.sh/chart: {{ include "text-embeddings-inference.chart" . }}
{{ include "text-embeddings-inference.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Selector labels
*/}}
{{- define "text-embeddings-inference.selectorLabels" -}}
app.kubernetes.io/name: {{ include "text-embeddings-inference.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
Create the name of the service account to use
*/}}
{{- define "text-embeddings-inference.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "text-embeddings-inference.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{/*
Container env entries from a map of name to value. A map value is a
Kubernetes valueFrom object, anything else is rendered with tpl.
Usage: include "text-embeddings-inference.env" (dict "env" .Values.env "root" $)
*/}}
{{- define "text-embeddings-inference.env" -}}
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
Usage: include "text-embeddings-inference.secretConfigured" .Values.x
*/}}
{{- define "text-embeddings-inference.secretConfigured" -}}
{{- if or .generate .value (.secretKeyRef | default dict).name }}true{{ end }}
{{- end }}

{{/*
"true" if the Secret is generated: generate is set and neither value nor secretKeyRef.name is.
Usage: include "text-embeddings-inference.secretGenerated" .Values.x
*/}}
{{- define "text-embeddings-inference.secretGenerated" -}}
{{- if and .generate (not .value) (not (.secretKeyRef | default dict).name) }}true{{ end }}
{{- end }}

{{/*
Name of the Secret, Password and ExternalSecret generated for a purpose:
<fullname>-<purpose>.
Usage: include "text-embeddings-inference.generatedSecretName" (dict "root" $ "purpose" "password")
*/}}
{{- define "text-embeddings-inference.generatedSecretName" -}}
{{ include "text-embeddings-inference.fullname" .root }}-{{ .purpose }}
{{- end }}

{{/*
valueFrom.secretKeyRef for a {generate, value, secretKeyRef: {name, key}} object:
the user's Secret, else the chart-managed Secret (value is set), else the generated Secret.
"key" is the key of the value in the chart-managed and the generated Secret.
Usage: include "text-embeddings-inference.secretKeyRef" (dict "root" $ "secret" .Values.x "path" "x" "key" "x" "generatedName" (include "text-embeddings-inference.generatedSecretName" (dict "root" $ "purpose" "x")))
*/}}
{{- define "text-embeddings-inference.secretKeyRef" -}}
{{- $ref := .secret.secretKeyRef | default dict -}}
secretKeyRef:
  {{- if $ref.name }}
  name: {{ tpl (toString $ref.name) .root | quote }}
  key: {{ tpl (toString (required (printf "%s.secretKeyRef.key is required when %s.secretKeyRef.name is set" .path .path) $ref.key)) .root | quote }}
  {{- else if .secret.value }}
  name: {{ include "text-embeddings-inference.fullname" .root }}
  key: {{ .key | quote }}
  {{- else }}
  name: {{ .generatedName }}
  key: {{ .key | quote }}
  {{- end }}
{{- end }}

{{/*
"true" if auth.enabled is set and env does not set API_KEY.
Usage: include "text-embeddings-inference.apiKeyNeeded" .
*/}}
{{- define "text-embeddings-inference.apiKeyNeeded" -}}
{{- if and .Values.auth.enabled (not (hasKey (.Values.env | default dict) "API_KEY")) }}true{{ end }}
{{- end }}

{{/*
Claim name of a persistence entry; empty when it falls back to an emptyDir.
Usage: include "text-embeddings-inference.claimName" (dict "root" $ "name" "data")
*/}}
{{- define "text-embeddings-inference.claimName" -}}
{{- $p := index .root.Values.persistence .name -}}
{{- if $p.existingClaim -}}
{{ tpl (toString $p.existingClaim) .root }}
{{- else if $p.enabled -}}
{{ include "text-embeddings-inference.fullname" .root }}-{{ .name }}
{{- end -}}
{{- end }}

{{/*
Pod volume source of a persistence entry. A shared volume fails instead of
falling back to an emptyDir.
Usage: include "text-embeddings-inference.volumeSource" (dict "root" $ "name" "data" "shared" false)
*/}}
{{- define "text-embeddings-inference.volumeSource" -}}
{{- $p := index .root.Values.persistence .name -}}
{{- $claim := include "text-embeddings-inference.claimName" . -}}
{{- if $claim -}}
persistentVolumeClaim:
  claimName: {{ $claim | quote }}
{{- else if .shared -}}
{{- fail (printf "persistence.%s needs enabled: true or existingClaim: the volume is shared by several pods" .name) -}}
{{- else -}}
emptyDir: {{ ternary (dict "sizeLimit" $p.sizeLimit) (dict) (not (empty $p.sizeLimit)) | toJson }}
{{- end -}}
{{- end }}
