{{/*
Checks the values schema cannot express. Included once from the main
workload template.
*/}}
{{- define "webdav.validateValues" -}}
{{- if gt (int .Values.replicaCount) 1 }}
{{- fail "replicaCount must be 1: the WebDAV server keeps file locks in memory per pod" }}
{{- end }}
{{- end }}
