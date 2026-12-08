{{/*
Expand the name of the chart.
*/}}
{{- define "immich-kiosk.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
We truncate at 63 chars because some Kubernetes name fields are limited to this (by the DNS naming spec).
If release name contains chart name it will be used as a full name.
*/}}
{{- define "immich-kiosk.fullname" -}}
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
{{- define "immich-kiosk.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels
*/}}
{{- define "immich-kiosk.labels" -}}
helm.sh/chart: {{ include "immich-kiosk.chart" . }}
{{ include "immich-kiosk.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Selector labels
*/}}
{{- define "immich-kiosk.selectorLabels" -}}
app.kubernetes.io/name: {{ include "immich-kiosk.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
Create the name of the service account to use
*/}}
{{- define "immich-kiosk.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "immich-kiosk.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{/*
Container env entries from a map of name to value. A map value is a
Kubernetes valueFrom object, anything else is rendered with tpl.
Usage: include "immich-kiosk.env" (dict "env" .Values.env "root" $)
*/}}
{{- define "immich-kiosk.env" -}}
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
Usage: include "immich-kiosk.secretConfigured" .Values.x
*/}}
{{- define "immich-kiosk.secretConfigured" -}}
{{- if or .generate .value (.secretKeyRef | default dict).name }}true{{ end }}
{{- end }}

{{/*
"true" if the Secret is generated: generate is set and neither value nor secretKeyRef.name is.
Usage: include "immich-kiosk.secretGenerated" .Values.x
*/}}
{{- define "immich-kiosk.secretGenerated" -}}
{{- if and .generate (not .value) (not (.secretKeyRef | default dict).name) }}true{{ end }}
{{- end }}

{{/*
Name of the Secret, Password and ExternalSecret generated for a purpose:
<fullname>-<purpose>.
Usage: include "immich-kiosk.generatedSecretName" (dict "root" $ "purpose" "auth-password")
*/}}
{{- define "immich-kiosk.generatedSecretName" -}}
{{ include "immich-kiosk.fullname" .root }}-{{ .purpose }}
{{- end }}

{{/*
valueFrom.secretKeyRef for a {generate, value, secretKeyRef: {name, key}} object:
the user's Secret, else the chart-managed Secret "managedName" (value is set),
else the generated Secret "generatedName" (identities have none).
"key" is the key of the value in the chart-managed and the generated Secret.
Usage: include "immich-kiosk.secretKeyRef" (dict "root" $ "secret" .Values.x "path" "x" "key" "x" "managedName" (printf "%s-x" (include "immich-kiosk.fullname" $)) "generatedName" (include "immich-kiosk.generatedSecretName" (dict "root" $ "purpose" "x")))
*/}}
{{- define "immich-kiosk.secretKeyRef" -}}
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
The secrets mounted as files, as a JSON list of {name, var, secretName, key}.
The kiosk reads each one through its *_FILE variable. A secret is left out if
it is not configured, if auth.enabled is false (password), or if env sets the
variable.
Usage: include "immich-kiosk.secretFiles" . | fromJsonArray
*/}}
{{- define "immich-kiosk.secretFiles" -}}
{{- $env := .Values.env | default dict -}}
{{- $fullname := include "immich-kiosk.fullname" . -}}
{{- $files := list -}}
{{- range $f := list
  (dict "name" "immich-api-key" "purpose" "immich-api-key" "var" "KIOSK_IMMICH_API_KEY_FILE" "path" "immich.apiKey" "secret" .Values.immich.apiKey "on" true)
  (dict "name" "password" "purpose" "auth-password" "var" "KIOSK_PASSWORD_FILE" "path" "auth.password" "secret" .Values.auth.password "on" .Values.auth.enabled)
  (dict "name" "weather-api-key" "purpose" "weather-api-key" "var" "KIOSK_WEATHER_API_KEY_FILE" "path" "weather.apiKey" "secret" .Values.weather.apiKey "on" true) -}}
{{- if and $f.on (include "immich-kiosk.secretConfigured" $f.secret) (not (hasKey $env $f.var)) -}}
{{- $ref := (include "immich-kiosk.secretKeyRef" (dict "root" $ "secret" $f.secret "path" $f.path "key" $f.name "managedName" (printf "%s-%s" $fullname $f.name) "generatedName" (include "immich-kiosk.generatedSecretName" (dict "root" $ "purpose" $f.purpose))) | fromYaml).secretKeyRef -}}
{{- $files = append $files (dict "name" $f.name "var" $f.var "secretName" $ref.name "key" $ref.key) -}}
{{- end -}}
{{- end -}}
{{- toJson $files -}}
{{- end }}

{{/*
`emptyDir` volume source with an optional size limit.
Usage: include "immich-kiosk.emptyDir" .Values.tmpSizeLimit
*/}}
{{- define "immich-kiosk.emptyDir" -}}
{{- if . -}}
emptyDir:
  sizeLimit: {{ . }}
{{- else -}}
emptyDir: {}
{{- end -}}
{{- end }}

{{/*
Claim name of a persistence entry; empty when it falls back to an emptyDir.
Usage: include "immich-kiosk.claimName" (dict "root" $ "name" "offline-assets")
*/}}
{{- define "immich-kiosk.claimName" -}}
{{- $p := index .root.Values.persistence .name -}}
{{- if $p.existingClaim -}}
{{ tpl (toString $p.existingClaim) .root }}
{{- else if $p.enabled -}}
{{ include "immich-kiosk.fullname" .root }}-{{ .name }}
{{- end -}}
{{- end }}

{{/*
Pod volume source of a persistence entry. A shared volume fails instead of
falling back to an emptyDir.
Usage: include "immich-kiosk.volumeSource" (dict "root" $ "name" "offline-assets" "shared" false)
*/}}
{{- define "immich-kiosk.volumeSource" -}}
{{- $p := index .root.Values.persistence .name -}}
{{- $claim := include "immich-kiosk.claimName" . -}}
{{- if $claim -}}
persistentVolumeClaim:
  claimName: {{ $claim | quote }}
{{- else if .shared -}}
{{- fail (printf "persistence.%s needs enabled: true or existingClaim: the volume is shared by several pods" .name) -}}
{{- else -}}
emptyDir: {{ ternary (dict "sizeLimit" $p.sizeLimit) (dict) (not (empty $p.sizeLimit)) | toJson }}
{{- end -}}
{{- end }}
