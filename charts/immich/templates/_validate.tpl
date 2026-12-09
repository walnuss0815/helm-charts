{{/*
Checks the values schema cannot express. Included once from the server
Deployment, which is always rendered.
*/}}
{{- define "immich.validateValues" -}}
{{- $pg := .Values.postgres -}}

{{- range $name, $entry := dict "postgres.username" $pg.username "postgres.password" $pg.password "redis.username" .Values.redis.username "redis.password" .Values.redis.password -}}
{{- $ref := ($entry | default dict).secretKeyRef | default dict -}}
{{- if and $ref.name (not $ref.key) -}}
{{- fail (printf "%s.secretKeyRef.key is required when %s.secretKeyRef.name is set" $name $name) -}}
{{- end -}}
{{- if and $ref.key (not $ref.name) -}}
{{- fail (printf "%s.secretKeyRef.name is required when %s.secretKeyRef.key is set" $name $name) -}}
{{- end -}}
{{- end -}}

{{- /* Database */ -}}
{{- range $field := list "nodeSelector" "tolerations" -}}
{{- if and (index $pg $field) (index ($pg.affinity | default dict) $field) -}}
{{- fail (printf "postgres.%s and postgres.affinity.%s are both set: set only one. postgres.%s is merged into the CloudNativePG spec.affinity" $field $field $field) -}}
{{- end -}}
{{- end -}}
{{- if not (include "immich.secretConfigured" $pg.username) -}}
{{- fail "postgres.username is required: set value or secretKeyRef" -}}
{{- end -}}
{{- if and $pg.enabled (or (not $pg.username.value) ($pg.username.secretKeyRef | default dict).name) -}}
{{- fail "postgres.username: only value is supported with the bundled CloudNativePG cluster (it is the database owner)" -}}
{{- end -}}
{{- if not $pg.enabled -}}
{{- if not $pg.host -}}
{{- fail "postgres.host is required when postgres.enabled is false" -}}
{{- end -}}
{{- if not (include "immich.databasePasswordProvided" .) -}}
{{- fail "postgres.password (value or secretKeyRef) or postgres.bootstrapSecretOverride is required when postgres.enabled is false" -}}
{{- end -}}
{{- end -}}
{{- if and $pg.enabled ($pg.password.secretKeyRef | default dict).name (ne (toString $pg.password.secretKeyRef.key) "password") -}}
{{- fail "postgres.password.secretKeyRef.key must be \"password\" with the bundled CNPG cluster: the Secret also bootstraps the database and needs the keys username and password" -}}
{{- end -}}
{{- if eq (include "immich.databaseSslMode" .) "verify-ca" -}}
{{- fail "postgres.sslMode: immich supports verify-full, not verify-ca" -}}
{{- end -}}
{{- if not (has (include "immich.databaseSslMode" .) (list "disable" "allow" "prefer" "require" "verify-full")) -}}
{{- fail (printf "postgres.sslMode must be one of disable, allow, prefer, require, verify-full or empty, got %q" (toString $pg.sslMode)) -}}
{{- end -}}
{{- if hasKey ($pg.initdb | default dict) "postInitApplicationSQL" -}}
{{- fail "postgres.initdb.postInitApplicationSQL is not used: set postgres.postInitApplicationSQL (its default creates the extensions Immich needs)" -}}
{{- end -}}

{{- if $pg.enabled -}}
{{- $bk := $pg.backup -}}
{{- $rec := $pg.recovery -}}
{{- if not (has (toString $bk.method) (list "plugin" "volumeSnapshot")) -}}
{{- fail (printf "postgres.backup.method must be plugin or volumeSnapshot, got %q" (toString $bk.method)) -}}
{{- end -}}
{{- if and $bk.enabled (eq $bk.method "plugin") $bk.objectStore.create (not $bk.objectStore.configuration) -}}
{{- fail "postgres.backup.objectStore.configuration is required for postgres.backup.method plugin (or set objectStore.create to false and objectStore.name)" -}}
{{- end -}}
{{- if and $bk.enabled (not $bk.objectStore.create) (eq $bk.method "plugin") (not $bk.objectStore.name) -}}
{{- fail "postgres.backup.objectStore.name is required when postgres.backup.objectStore.create is false" -}}
{{- end -}}
{{- if and $bk.enabled (eq $bk.method "volumeSnapshot") (not $bk.volumeSnapshot.className) -}}
{{- fail "postgres.backup.volumeSnapshot.className is required for postgres.backup.method volumeSnapshot" -}}
{{- end -}}
{{- if and $rec.enabled (not $rec.volumeSnapshots) (not $rec.objectStoreName) (not (include "immich.backupObjectStoreCreate" .)) (not $bk.objectStore.name) -}}
{{- fail "postgres.recovery requires recovery.objectStoreName, recovery.volumeSnapshots or a backup object store" -}}
{{- end -}}
{{- /* A WAL archive must start empty: never archive into the folder the cluster is restored from */ -}}
{{- if and $rec.enabled (not $rec.volumeSnapshots) (include "immich.walArchivingEnabled" .) -}}
{{- $recStore := $rec.objectStoreName | default (include "immich.backupObjectStoreName" .) -}}
{{- $recServer := $rec.serverName | default (include "immich.databaseClusterName" .) -}}
{{- $bkServer := $bk.objectStore.serverName | default (include "immich.databaseClusterName" .) -}}
{{- if and (eq $recStore (include "immich.backupObjectStoreName" .)) (eq $recServer $bkServer) -}}
{{- fail "postgres.recovery restores from the folder the backup archives to: set postgres.backup.objectStore.serverName to a new folder name (e.g. <fullname>-postgresql-2)" -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{- /* Redis and the bundled Valkey */ -}}
{{- if and (not .Values.redis.host) (not .Values.valkey.enabled) -}}
{{- fail "redis.host is required when valkey.enabled is false" -}}
{{- end -}}
{{- if and .Values.redis.host .Values.valkey.enabled -}}
{{- fail "redis.host is set: set valkey.enabled: false (the bundled Valkey is not used with an external Redis)" -}}
{{- end -}}
{{- if and (not .Values.redis.host) .Values.valkey.enabled -}}
{{- $auth := .Values.valkey.auth | default dict -}}
{{- $configured := include "immich.redisPasswordConfigured" . -}}
{{- if and $auth.enabled (not $configured) -}}
{{- fail "redis.password is required: set redis.password.generate, redis.password.value or redis.password.secretKeyRef.name and .key" -}}
{{- end -}}
{{- if and (not $auth.enabled) $configured -}}
{{- fail "redis.password is set but valkey.auth.enabled is false: set valkey.auth.enabled: true, or redis.password.generate: false without value and secretKeyRef" -}}
{{- end -}}
{{- if $auth.enabled -}}
{{- $pw := .Values.redis.password -}}
{{- $ref := $pw.secretKeyRef | default dict -}}
{{- $wantName := include "immich.generatedSecretName" (dict "root" . "purpose" "valkey-password") -}}
{{- $wantKey := "password" -}}
{{- if $ref.name -}}
{{- $wantName = tpl (toString $ref.name) . -}}
{{- $wantKey = tpl (toString $ref.key) . -}}
{{- else if $pw.value -}}
{{- $wantName = include "immich.redisPasswordName" . -}}
{{- end -}}
{{- $gotName := tpl (toString ($auth.usersExistingSecret | default "")) . -}}
{{- $gotKey := toString ((($auth.aclUsers | default dict).default | default dict).passwordKey | default "default") -}}
{{- if ne $gotName $wantName -}}
{{- fail (printf "valkey.auth.usersExistingSecret must name the Secret of redis.password: set it to %q (got %q)" $wantName $gotName) -}}
{{- end -}}
{{- if ne $gotKey $wantKey -}}
{{- fail (printf "valkey.auth.aclUsers.default.passwordKey must be the key of redis.password: set it to %q (got %q)" $wantKey $gotKey) -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{- /* Metrics */ -}}
{{- if and .Values.serviceMonitor.enabled (not .Values.metrics.enabled) -}}
{{- fail "serviceMonitor.enabled requires metrics.enabled: true" -}}
{{- end -}}

{{- /*
The default upstream of the optimizer is rendered by the subchart, which cannot
see nameOverride, fullnameOverride and server.service.port.
*/ -}}
{{- $defaultUrl := `http://{{ if contains "immich" .Release.Name }}{{ .Release.Name }}{{ else }}{{ .Release.Name }}-immich{{ end }}:2283` -}}
{{- if and .Values.optimizer.enabled (eq (.Values.optimizer.immich | default dict).url $defaultUrl) -}}
{{- $reason := "" -}}
{{- if .Values.nameOverride -}}
{{- $reason = "nameOverride" -}}
{{- else if .Values.fullnameOverride -}}
{{- $reason = "fullnameOverride" -}}
{{- else if ne (int .Values.server.service.port) 2283 -}}
{{- $reason = "server.service.port" -}}
{{- end -}}
{{- if $reason -}}
{{- fail (printf "optimizer.immich.url still uses its default expression, which does not account for %s: set it to the Service of the server, http://%s:%v" $reason (include "immich.fullname" .) .Values.server.service.port) -}}
{{- end -}}
{{- end -}}

{{- /* Config file */ -}}
{{- if and .Values.config.env (not (include "immich.configFileEnabled" .)) -}}
{{- fail "config.env is set but config.content is empty: the placeholders are only used by the config file" -}}
{{- end -}}
{{- range $token, $entry := .Values.config.env -}}
{{- $entry = $entry | default dict -}}
{{- range $kind := list "secretKeyRef" "configMapRef" -}}
{{- $ref := (index $entry $kind) | default dict -}}
{{- if and $ref.name (not $ref.key) -}}
{{- fail (printf "config.env.%s.%s.key is required when config.env.%s.%s.name is set" $token $kind $token $kind) -}}
{{- end -}}
{{- end -}}
{{- if not (or $entry.value ($entry.secretKeyRef | default dict).name ($entry.configMapRef | default dict).name) -}}
{{- fail (printf "config.env.%s must set value, secretKeyRef or configMapRef" $token) -}}
{{- end -}}
{{- end -}}
{{- end }}
