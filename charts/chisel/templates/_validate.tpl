{{/*
Checks the values schema cannot express. Included once from the main
workload template.
*/}}
{{- define "chisel.validateValues" -}}
{{- if gt (int .Values.replicaCount) 1 }}
{{- fail "replicaCount must be 1: a chisel server accepts each reverse port from one client only" }}
{{- end }}
{{- if not .Values.rules }}
{{- fail "rules is required: set at least one reverse port-forwarding rule, e.g. {local: {port: 80}, remote: {host: traefik.traefik.svc, port: 80}}" }}
{{- end }}
{{- range $i, $rule := .Values.rules }}
{{- if not (kindIs "map" $rule) }}
{{- fail (printf "rules[%d] must be a map with local and remote, e.g. {local: {port: 80}, remote: {host: traefik.traefik.svc, port: 80}}" $i) }}
{{- end }}
{{- $local := $rule.local | default dict }}
{{- $remote := $rule.remote | default dict }}
{{- if not $local.port }}
{{- fail (printf "rules[%d].local.port is required: set the port the chisel server listens on, e.g. 80" $i) }}
{{- end }}
{{- if not $remote.host }}
{{- fail (printf "rules[%d].remote.host is required: set the host in the cluster to forward to, e.g. traefik.traefik.svc" $i) }}
{{- end }}
{{- if not $remote.port }}
{{- fail (printf "rules[%d].remote.port is required: set the port of the host to forward to, e.g. 80" $i) }}
{{- end }}
{{- if not (has ($rule.protocol | default "tcp") (list "tcp" "udp")) }}
{{- fail (printf "rules[%d].protocol must be tcp or udp, got %v" $i $rule.protocol) }}
{{- end }}
{{- end }}
{{- end }}
