{{/*
Checks the values schema cannot express. Included once from the main
workload template.
*/}}
{{- define "immich-upload-optimizer.validateValues" -}}
{{- if not .Values.upstream }}
{{- fail "upstream must be set to the Immich server URL (e.g. http://immich-server:2283)" }}
{{- end }}
{{- if not .Values.config.tasks }}
{{- fail "config.tasks must define at least one task (name/command/extensions)" }}
{{- end }}
{{- if not (regexMatch ":[0-9]+$" .Values.listen) }}
{{- fail "listen must end in a port, e.g. :2283" }}
{{- end }}
{{- end }}
