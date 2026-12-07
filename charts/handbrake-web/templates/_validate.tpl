{{/*
Checks the values schema cannot express. Included once from the server
deployment.
*/}}
{{- define "handbrake-web.validateValues" -}}
{{- if gt (int .Values.server.replicaCount) 1 }}
{{- fail "server.replicaCount must be 1: the server keeps its SQLite database, job queue and worker connections in one process" }}
{{- end }}
{{- /*
The default claim of webdav is rendered by the subchart, which cannot see
nameOverride, fullnameOverride and persistence.video.existingClaim.
*/}}
{{- $defaultClaim := `{{ if contains "handbrake-web" .Release.Name }}{{ .Release.Name }}{{ else }}{{ .Release.Name }}-handbrake-web{{ end }}-video` }}
{{- if and .Values.webdav.enabled (eq .Values.webdav.persistence.data.existingClaim $defaultClaim) }}
{{- $claim := include "handbrake-web.claimName" (dict "root" . "name" "video") | default (printf "%s-video" (include "handbrake-web.fullname" .)) }}
{{- range $key := list "nameOverride" "fullnameOverride" }}
{{- if index $.Values $key }}
{{- fail (printf "webdav.persistence.data.existingClaim still uses its default expression, which does not account for %s: set it to the name of the video claim, %s" $key $claim) }}
{{- end }}
{{- end }}
{{- if .Values.persistence.video.existingClaim }}
{{- fail "webdav.persistence.data.existingClaim still uses its default expression, which does not account for persistence.video.existingClaim: set it to the same claim" }}
{{- end }}
{{- end }}
{{- end }}
