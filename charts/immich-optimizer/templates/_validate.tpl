{{/*
Checks the values schema cannot express. Included once from the main
workload template.
*/}}
{{- define "immich-optimizer.validateValues" -}}
{{- if gt (int .Values.replicaCount) 1 }}
{{- fail "replicaCount must be 1: the undone folder and audit log live on one volume, and library mode must not run twice" }}
{{- end }}
{{- if not .Values.modes }}
{{- fail "modes must list at least one of proxy, library, watcher" }}
{{- end }}
{{- range .Values.modes }}
{{- if not (has . (list "proxy" "library" "watcher")) }}
{{- fail (printf "modes contains %q: allowed modes are proxy, library and watcher" .) }}
{{- end }}
{{- end }}
{{- if and (not (hasKey (.Values.env | default dict) "IO_IMMICH_URL")) (not .Values.immich.url) }}
{{- fail "immich.url is required, e.g. http://immich-server:2283" }}
{{- end }}
{{- if not (include "immich-optimizer.hasMode" (dict "root" . "mode" "proxy")) }}
{{- if .Values.ingress.enabled }}
{{- fail "ingress.enabled needs proxy in modes: only the proxy listens on a port" }}
{{- end }}
{{- if .Values.httpRoute.enabled }}
{{- fail "httpRoute.enabled needs proxy in modes: only the proxy listens on a port" }}
{{- end }}
{{- end }}
{{- end }}
