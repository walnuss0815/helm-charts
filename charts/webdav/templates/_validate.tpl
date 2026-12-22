{{/*
Checks the values schema cannot express. Included once from the main
workload template.
*/}}
{{- define "webdav.validateValues" -}}
{{- if gt (int .Values.replicaCount) 1 }}
{{- fail "replicaCount must be 1: the WebDAV server keeps file locks in memory per pod" }}
{{- end }}
{{- /* webdav v6 rejects these v5 keys at startup; fail at render instead of crash-looping */}}
{{- $renamed := dict "noSniff" "no_sniff" "noPassword" "no_password" "behindProxy" "behind_proxy" "rulesBehavior" "rules_behavior" }}
{{- range $old, $new := $renamed }}
{{- if hasKey $.Values.config $old }}
{{- fail (printf "config.%s was renamed to config.%s in webdav v6" $old $new) }}
{{- end }}
{{- end }}
{{- if hasKey (.Values.config.cors | default dict) "allowed_hosts" }}
{{- fail "config.cors.allowed_hosts was renamed to config.cors.allowed_origins in webdav v6" }}
{{- end }}
{{- range $i, $user := .Values.config.users }}
{{- range $old, $new := $renamed }}
{{- if and (kindIs "map" $user) (hasKey $user $old) }}
{{- fail (printf "config.users[%d].%s was renamed to config.users[%d].%s in webdav v6" $i $old $i $new) }}
{{- end }}
{{- end }}
{{- end }}
{{- end }}
