{{/*
Fail on removed or retyped values instead of silently ignoring them.
Included once from the main workload template.
*/}}
{{- define "text-embeddings-inference.validateValues" -}}
{{- range $key := list "enabled" "existingClaim" "annotations" "storageClass" "accessModes" "size" "sizeLimit" }}
{{- if hasKey $.Values.persistence $key }}
{{- fail (printf "persistence.%s was removed: use persistence.data.%s (see Upgrading in the chart README)" $key $key) }}
{{- end }}
{{- end }}
{{- if kindIs "map" .Values.envFrom }}
{{- fail "envFrom is now a Kubernetes envFrom list: move NAME: valueFrom entries to env (see Upgrading in the chart README)" }}
{{- end }}
{{- end }}
