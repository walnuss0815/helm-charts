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
{{- range $name, $entry := dict "secretKey" .Values.secretKey }}
{{- $ref := ($entry | default dict).secretKeyRef | default dict }}
{{- if and $ref.name (not $ref.key) }}
{{- fail (printf "%s.secretKeyRef.key is required when %s.secretKeyRef.name is set" $name $name) }}
{{- end }}
{{- if and $ref.key (not $ref.name) }}
{{- fail (printf "%s.secretKeyRef.name is required when %s.secretKeyRef.key is set" $name $name) }}
{{- end }}
{{- end }}
{{- if and (not (hasKey (.Values.env | default dict) "SECRET_KEY")) (not (include "tandoor.secretConfigured" .Values.secretKey)) }}
{{- fail "secretKey is required: set secretKey.generate, secretKey.value or secretKey.secretKeyRef.name and .key" }}
{{- end }}
{{- end }}
