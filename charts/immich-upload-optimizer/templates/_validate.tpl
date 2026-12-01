{{/*
Fail on removed or retyped values instead of silently ignoring them.
Included once from the main workload template.
*/}}
{{- define "immich-upload-optimizer.validateValues" -}}
{{- if hasKey .Values "extraEnv" }}
{{- fail "extraEnv was removed: use env (see Upgrading in the chart README)" }}
{{- end }}
{{- if hasKey .Values "extraEnvFrom" }}
{{- fail "extraEnvFrom was removed: use env (see Upgrading in the chart README)" }}
{{- end }}
{{- if hasKey .Values "extraVolumes" }}
{{- fail "extraVolumes was removed: use volumes (see Upgrading in the chart README)" }}
{{- end }}
{{- if hasKey .Values "extraVolumeMounts" }}
{{- fail "extraVolumeMounts was removed: use volumeMounts (see Upgrading in the chart README)" }}
{{- end }}
{{- end }}
