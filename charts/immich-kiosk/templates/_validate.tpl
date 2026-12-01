{{/*
Fail on removed or retyped values instead of silently ignoring them.
Included once from the main workload template.
*/}}
{{- define "immich-kiosk.validateValues" -}}
{{- if kindIs "map" .Values.envFrom }}
{{- fail "envFrom is now a Kubernetes envFrom list: move NAME: valueFrom entries to env (see Upgrading in the chart README)" }}
{{- end }}
{{- end }}
