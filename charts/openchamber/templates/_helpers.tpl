{{/*
Expand the name of the chart.
*/}}
{{- define "openchamber.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
We truncate at 63 chars because some Kubernetes name fields are limited to this (by the DNS naming spec).
If release name contains chart name it will be used as a full name.
*/}}
{{- define "openchamber.fullname" -}}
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
{{- define "openchamber.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels
*/}}
{{- define "openchamber.labels" -}}
helm.sh/chart: {{ include "openchamber.chart" . }}
{{ include "openchamber.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Selector labels
*/}}
{{- define "openchamber.selectorLabels" -}}
app.kubernetes.io/name: {{ include "openchamber.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
Create the name of the service account to use
*/}}
{{- define "openchamber.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "openchamber.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{/*
Home directory of the user in the image
*/}}
{{- define "openchamber.home" -}}
/home/openchamber
{{- end }}

{{/*
Container env entries from a map of name to value. A map value is a
Kubernetes valueFrom object, anything else is rendered with tpl.
Usage: include "openchamber.env" (dict "env" .Values.env "root" $)
*/}}
{{- define "openchamber.env" -}}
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
Usage: include "openchamber.claimName" (dict "root" $ "name" "data")
*/}}
{{- define "openchamber.claimName" -}}
{{- $p := index .root.Values.persistence .name -}}
{{- if $p.existingClaim -}}
{{ tpl (toString $p.existingClaim) .root }}
{{- else if $p.enabled -}}
{{ include "openchamber.fullname" .root }}-{{ .name }}
{{- end -}}
{{- end }}

{{/*
Pod volume source of a persistence entry. A shared volume fails instead of
falling back to an emptyDir.
Usage: include "openchamber.volumeSource" (dict "root" $ "name" "data" "shared" false)
*/}}
{{- define "openchamber.volumeSource" -}}
{{- $p := index .root.Values.persistence .name -}}
{{- $claim := include "openchamber.claimName" . -}}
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
"true" if a {generate, value, secretKeyRef: {name, key}} object is set in any way.
Usage: include "openchamber.secretConfigured" .Values.x
*/}}
{{- define "openchamber.secretConfigured" -}}
{{- if or .generate .value (.secretKeyRef | default dict).name }}true{{ end }}
{{- end }}

{{/*
"true" if the Secret is generated: generate is set and neither value nor secretKeyRef.name is.
Usage: include "openchamber.secretGenerated" .Values.x
*/}}
{{- define "openchamber.secretGenerated" -}}
{{- if and .generate (not .value) (not (.secretKeyRef | default dict).name) }}true{{ end }}
{{- end }}

{{/*
Name of the Secret, Password and ExternalSecret generated for a purpose:
<fullname>-<purpose>.
Usage: include "openchamber.generatedSecretName" (dict "root" $ "purpose" "ui-password")
*/}}
{{- define "openchamber.generatedSecretName" -}}
{{ include "openchamber.fullname" .root }}-{{ .purpose }}
{{- end }}

{{/*
valueFrom.secretKeyRef for a {generate, value, secretKeyRef: {name, key}} object:
the user's Secret, else the chart-managed Secret (value is set), else the generated Secret.
"key" is the key of the value in the chart-managed and the generated Secret.
Usage: include "openchamber.secretKeyRef" (dict "root" $ "secret" .Values.x "path" "x" "key" "x" "generatedName" (include "openchamber.generatedSecretName" (dict "root" $ "purpose" "x")))
*/}}
{{- define "openchamber.secretKeyRef" -}}
{{- $ref := .secret.secretKeyRef | default dict -}}
secretKeyRef:
  {{- if $ref.name }}
  name: {{ tpl (toString $ref.name) .root | quote }}
  key: {{ tpl (toString (required (printf "%s.secretKeyRef.key is required when %s.secretKeyRef.name is set" .path .path) $ref.key)) .root | quote }}
  {{- else if .secret.value }}
  name: {{ include "openchamber.fullname" .root }}
  key: {{ .key | quote }}
  {{- else }}
  name: {{ .generatedName }}
  key: {{ .key | quote }}
  {{- end }}
{{- end }}

{{/*
Secret-backed values that are configured, as a dict of
<chart Secret key> => {env, path, item}. Only enabled features are included.
The key is also the purpose of the generated Secret.
*/}}
{{- define "openchamber.secretItems" -}}
{{- $items := dict }}
{{- if .Values.auth.enabled }}
{{- $_ := set $items "ui-password" (dict "env" "OPENCHAMBER_UI_PASSWORD" "path" "auth.uiPassword" "item" .Values.auth.uiPassword) }}
{{- end }}
{{- if .Values.auth.jwt.enabled }}
{{- $_ := set $items "jwt-secret" (dict "env" "OPENCODE_JWT_SECRET" "path" "auth.jwt.secret" "item" .Values.auth.jwt.secret) }}
{{- end }}
{{- if .Values.tunnel.enabled }}
{{- $_ := set $items "tunnel-token" (dict "env" "OPENCHAMBER_TUNNEL_TOKEN" "path" "tunnel.token" "item" .Values.tunnel.token) }}
{{- $_ := set $items "ngrok-authtoken" (dict "env" "NGROK_AUTHTOKEN" "path" "tunnel.ngrokAuthToken" "item" .Values.tunnel.ngrokAuthToken) }}
{{- end }}
{{- if .Values.enterprise.enabled }}
{{- $_ := set $items "jev-api-key" (dict "env" "OPENCHAMBER_JEV_API_KEY" "path" "enterprise.jev.apiKey" "item" .Values.enterprise.jev.apiKey) }}
{{- end }}
{{- $configured := dict }}
{{- range $key, $entry := $items }}
{{- if include "openchamber.secretConfigured" $entry.item }}
{{- $_ := set $configured $key $entry }}
{{- end }}
{{- end }}
{{- toYaml $configured }}
{{- end }}

{{/*
Environment variables for secret-backed values. Inline values are read from
the chart-managed Secret, references from the referenced Secret.
*/}}
{{- define "openchamber.secretEnv" -}}
{{- $items := include "openchamber.secretItems" . | fromYaml }}
{{- range $key, $entry := $items }}
- name: {{ $entry.env }}
  valueFrom:
    {{- include "openchamber.secretKeyRef" (dict "root" $ "secret" $entry.item "path" $entry.path "key" $key "generatedName" (include "openchamber.generatedSecretName" (dict "root" $ "purpose" $key))) | nindent 4 }}
{{- end }}
{{- end }}

{{/*
External URL used for pairing links (OPENCHAMBER_LAN_URL)
*/}}
{{- define "openchamber.lanUrl" -}}
{{- if .Values.openchamber.lanUrl }}
{{- .Values.openchamber.lanUrl }}
{{- else if and .Values.ingress.enabled .Values.ingress.hosts }}
{{- $host := (first .Values.ingress.hosts).host }}
{{- /* A wildcard host is not a reachable origin; set openchamber.lanUrl instead */}}
{{- if and $host (not (hasPrefix "*" $host)) }}
{{- $tls := false }}
{{- range .Values.ingress.tls }}
{{- if has $host .hosts }}{{ $tls = true }}{{ end }}
{{- end }}
{{- printf "%s://%s" (ternary "https" "http" $tls) $host }}
{{- end }}
{{- end }}
{{- end }}

{{/*
`emptyDir` volume source with an optional size limit.
Usage: include "openchamber.emptyDir" "1Gi"
*/}}
{{- define "openchamber.emptyDir" -}}
{{- if . -}}
emptyDir:
  sizeLimit: {{ . }}
{{- else -}}
emptyDir: {}
{{- end -}}
{{- end }}

{{/*
Environment variables the chart sets itself, before the user's env.
*/}}
{{- define "openchamber.chartEnv" -}}
{{- $lanUrl := include "openchamber.lanUrl" . }}
- name: OPENCHAMBER_HOST
  value: "0.0.0.0"
- name: GIT_CONFIG_GLOBAL
  value: {{ include "openchamber.home" . }}/.config/openchamber/gitconfig
{{- if not .Values.auth.enabled }}
- name: OPENCHAMBER_ALLOW_UNAUTHENTICATED_LAN
  value: "true"
{{- end }}
{{- with include "openchamber.secretEnv" . | trim }}
{{ . }}
{{- end }}
{{- with .Values.auth.sessionTtlHours }}
- name: OPENCHAMBER_UI_SESSION_TTL_HOURS
  value: {{ . | quote }}
{{- end }}
{{- with .Values.auth.trustedSessionTtlDays }}
- name: OPENCHAMBER_UI_TRUSTED_SESSION_TTL_DAYS
  value: {{ . | quote }}
{{- end }}
{{- with $lanUrl }}
- name: OPENCHAMBER_LAN_URL
  value: {{ . | quote }}
{{- end }}
{{- if .Values.openchamber.apiOnly }}
- name: OPENCHAMBER_API_ONLY
  value: "true"
{{- end }}
{{- with .Values.openchamber.frameAncestors }}
- name: OPENCHAMBER_FRAME_ANCESTORS
  value: {{ . | quote }}
{{- end }}
{{- with .Values.openchamber.compressApi }}
- name: OPENCHAMBER_COMPRESS_API
  value: {{ . | quote }}
{{- end }}
{{- if .Values.openchamber.verboseRequestLogs }}
- name: OPENCHAMBER_VERBOSE_REQUEST_LOGS
  value: "true"
{{- end }}
{{- with .Values.openchamber.terminalShell }}
- name: OPENCHAMBER_TERMINAL_SHELL
  value: {{ . | quote }}
{{- end }}
{{- with .Values.openchamber.proxy.httpProxy }}
- name: HTTP_PROXY
  value: {{ . | quote }}
{{- end }}
{{- with .Values.openchamber.proxy.httpsProxy }}
- name: HTTPS_PROXY
  value: {{ . | quote }}
{{- end }}
{{- with .Values.openchamber.proxy.noProxy }}
- name: NO_PROXY
  value: {{ . | quote }}
{{- end }}
{{- if .Values.opencode.config }}
- name: OPENCODE_CONFIG
  value: /etc/opencode/opencode.json
{{- end }}
{{- if .Values.opencode.external.enabled }}
- name: OPENCODE_HOST
  value: {{ .Values.opencode.external.host | quote }}
- name: OPENCODE_SKIP_START
  value: "true"
{{- end }}
{{- if .Values.tunnel.enabled }}
- name: OPENCHAMBER_TUNNEL_PROVIDER
  value: {{ .Values.tunnel.provider | quote }}
- name: OPENCHAMBER_TUNNEL_MODE
  value: {{ .Values.tunnel.mode | quote }}
{{- with .Values.tunnel.hostname }}
- name: OPENCHAMBER_TUNNEL_HOSTNAME
  value: {{ . | quote }}
{{- end }}
{{- with .Values.tunnel.configPath }}
- name: OPENCHAMBER_TUNNEL_CONFIG
  value: {{ . | quote }}
{{- end }}
{{- end }}
{{- if .Values.enterprise.enabled }}
- name: OPENCHAMBER_ENTERPRISE_MODE
  value: "1"
{{- if .Values.enterprise.allowNetworkAccess }}
- name: OPENCHAMBER_ALLOW_NETWORK_ACCESS
  value: "1"
{{- end }}
{{- with .Values.enterprise.relayUrl }}
- name: OPENCHAMBER_RELAY_URL
  value: {{ . | quote }}
{{- end }}
{{- with .Values.enterprise.allowedExtensions }}
- name: OPENCHAMBER_ALLOWED_EXTENSIONS
  value: {{ join "," . | quote }}
{{- end }}
{{- if .Values.enterprise.allowLocalExtensions }}
- name: OPENCHAMBER_ALLOW_LOCAL_EXTENSIONS
  value: "1"
{{- end }}
{{- with .Values.enterprise.jev.url }}
- name: OPENCHAMBER_JEV_URL
  value: {{ . | quote }}
{{- end }}
{{- with .Values.enterprise.jev.model }}
- name: OPENCHAMBER_JEV_MODEL
  value: {{ . | quote }}
{{- end }}
{{- end }}
{{- end }}
