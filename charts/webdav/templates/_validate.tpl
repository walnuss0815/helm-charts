{{/*
Fail on removed or retyped values instead of silently ignoring them.
Included once from the main workload template.
*/}}
{{- define "webdav.validateValues" -}}
{{- if hasKey .Values.persistence.data "claimName" }}
{{- fail "persistence.data.claimName was removed: use persistence.data.existingClaim (see Upgrading in the chart README)" }}
{{- end }}
{{- end }}
