{{/*
Checks the values schema cannot express. Included once from the main
workload template.
*/}}
{{- define "text-embeddings-inference.validateValues" -}}
{{- if gt (int .Values.replicaCount) 1 }}
{{- fail "replicaCount must be 1: the model cache volume is ReadWriteOnce and replicas cannot share it (run one release per replica)" }}
{{- end }}
{{- if and (not .Values.auth.enabled) (or .Values.auth.apiKey.value (.Values.auth.apiKey.secretKeyRef | default dict).name) }}
{{- fail "auth.apiKey is set but auth.enabled is false: set auth.enabled: true to protect the server" }}
{{- end }}
{{- end }}
