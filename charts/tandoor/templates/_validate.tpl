{{/*
Checks the values schema cannot express. Included once from the main
workload template.
*/}}
{{- define "tandoor.validateValues" -}}
{{- if gt (int .Values.replicaCount) 1 }}
{{- fail "replicaCount must be 1: Tandoor runs database migrations on every start and keeps media on a ReadWriteOnce volume" }}
{{- end }}
{{- if hasKey (.Values.env | default dict) "TANDOOR_PORT" }}
{{- fail "env.TANDOOR_PORT is not supported: the container port, the Service and the probes use 8080" }}
{{- end }}
{{- end }}
