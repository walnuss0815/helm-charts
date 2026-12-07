{{/*
Checks the values schema cannot express. Included once from the main
workload template.
*/}}
{{- define "kavita.validateValues" -}}
{{- if gt (int .Values.replicaCount) 1 }}
{{- fail "replicaCount must be 1: Kavita keeps its state in a SQLite database on a ReadWriteOnce volume" }}
{{- end }}
{{- end }}
