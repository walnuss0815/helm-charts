{{/*
Checks the values schema cannot express. Included once from the main
workload template.
*/}}
{{- define "openchamber.validateValues" -}}
{{- if gt (int .Values.replicaCount) 1 }}
{{- fail "replicaCount must be 1: OpenChamber keeps its databases and settings on local disk, so a second pod would corrupt them" }}
{{- end }}
{{- if and (not .Values.auth.enabled) (or .Values.auth.uiPassword.value (.Values.auth.uiPassword.secretKeyRef | default dict).name) }}
{{- fail "auth.uiPassword is set but auth.enabled is false: set auth.enabled: true to protect the UI" }}
{{- end }}
{{- if and .Values.auth.enabled (not (include "openchamber.secretConfigured" .Values.auth.uiPassword)) }}
{{- fail "auth.uiPassword is required: set auth.uiPassword.generate, auth.uiPassword.value or auth.uiPassword.secretKeyRef.name and .key. To run without a UI password, set auth.enabled: false" }}
{{- end }}
{{- if and (not .Values.auth.jwt.enabled) (or .Values.auth.jwt.secret.value (.Values.auth.jwt.secret.secretKeyRef | default dict).name) }}
{{- fail "auth.jwt.secret is set but auth.jwt.enabled is false: set auth.jwt.enabled: true to pin the signing secret" }}
{{- end }}
{{- if and .Values.auth.jwt.enabled (not (include "openchamber.secretConfigured" .Values.auth.jwt.secret)) }}
{{- fail "auth.jwt.secret is required: set auth.jwt.secret.generate, auth.jwt.secret.value or auth.jwt.secret.secretKeyRef.name and .key" }}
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
