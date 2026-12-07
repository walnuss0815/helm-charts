{{/*
Checks the values schema cannot express. Included once from the main
workload template.
*/}}
{{- define "paperless-ai.validateValues" -}}
{{- if gt (int .Values.replicaCount) 1 }}
{{- fail "replicaCount must be 1: paperless-ai keeps its SQLite database, job queue and rate limits in one process" }}
{{- end }}
{{- end }}
