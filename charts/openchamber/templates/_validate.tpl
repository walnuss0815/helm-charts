{{/*
Fail on removed or retyped values and on unsafe or incomplete configuration
instead of silently ignoring them. Included once from the main workload
template.
*/}}
{{- define "openchamber.validateValues" -}}
{{- if kindIs "slice" .Values.env }}
{{- fail "env is now a map of name to value or valueFrom (see Upgrading in the chart README)" }}
{{- end }}
{{- range $old, $new := dict "extraVolumes" "volumes" "extraVolumeMounts" "volumeMounts" "extraInitContainers" "initContainers" }}
{{- if hasKey $.Values $old }}
{{- fail (printf "%s was removed: use %s (see Upgrading in the chart README)" $old $new) }}
{{- end }}
{{- end }}
{{- if and .Values.auth.uiPassword.enabled (not (include "openchamber.secretConfigured" .Values.auth.uiPassword)) }}
{{- fail "auth.uiPassword.enabled=true requires auth.uiPassword.value or auth.uiPassword.secretKeyRef (name and key). To run without a UI password, explicitly set auth.uiPassword.enabled=false." }}
{{- end }}
{{- if and .Values.opencode.external.enabled (not .Values.opencode.external.host) }}
{{- fail "opencode.external.enabled=true requires opencode.external.host (e.g. http://opencode:4096)." }}
{{- end }}
{{- if and .Values.tunnel.enabled (eq .Values.tunnel.mode "managed-remote") }}
{{- if or (not .Values.tunnel.hostname) (not (include "openchamber.secretConfigured" .Values.tunnel.token)) }}
{{- fail "tunnel.mode=managed-remote requires tunnel.hostname and tunnel.token (value or secretKeyRef)." }}
{{- end }}
{{- end }}
{{- if and .Values.policy.enabled (not .Values.policy.existingSecret.name) (not .Values.policy.content) }}
{{- fail "policy.enabled=true requires policy.content or policy.existingSecret.name." }}
{{- end }}
{{- if and .Values.ssh.privateKey.secretKeyRef.name (not .Values.ssh.privateKey.secretKeyRef.key) }}
{{- fail "ssh.privateKey.secretKeyRef.key is required when ssh.privateKey.secretKeyRef.name is set" }}
{{- end }}
{{- end }}
