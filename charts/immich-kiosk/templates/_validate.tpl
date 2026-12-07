{{/*
Checks the values schema cannot express. Included once from the main
workload template.
*/}}
{{- define "immich-kiosk.validateValues" -}}
{{- if not .Values.immich.url }}
{{- fail "immich.url is required: set it to the URL of your Immich server, e.g. http://immich-server.immich.svc:2283" }}
{{- end }}
{{- if not (include "immich-kiosk.secretConfigured" .Values.immich.apiKey) }}
{{- fail "immich.apiKey is required: set immich.apiKey.value or immich.apiKey.secretKeyRef.name and .key" }}
{{- end }}
{{- if and (not .Values.auth.enabled) (or .Values.auth.password.value (.Values.auth.password.secretKeyRef | default dict).name) }}
{{- fail "auth.password is set but auth.enabled is false: set auth.enabled: true to protect the kiosk" }}
{{- end }}
{{- if and .Values.auth.enabled (not (include "immich-kiosk.secretConfigured" .Values.auth.password)) }}
{{- fail "auth.password is required: set auth.password.generate, auth.password.value or auth.password.secretKeyRef.name and .key" }}
{{- end }}
{{- if and (gt (int .Values.replicaCount) 1) (include "immich-kiosk.claimName" (dict "root" $ "name" "offline-assets")) }}
{{- fail "replicaCount must be 1 with persistence.offline-assets: the volume is ReadWriteOnce and the kiosk keeps its videos per pod" }}
{{- end }}
{{- end }}
