{{/*
Checks the values schema cannot express. Included once from the main
workload template.
*/}}
{{- define "paperless-ngx.validateValues" -}}
{{- $pg := .Values.postgres -}}
{{- $env := .Values.env | default dict -}}

{{- if gt (int .Values.replicaCount) 1 -}}
{{- fail "replicaCount must be 1: the consumer, the task scheduler and a SQLite database run once per pod" -}}
{{- end -}}
{{- if and (not .Values.url) (not (hasKey $env "PAPERLESS_URL")) -}}
{{- fail "url is required: set the public URL of Paperless-ngx, e.g. https://paperless.example.com" -}}
{{- end -}}

{{- range $name, $entry := dict "secretKey" .Values.secretKey "postgres.username" $pg.username "postgres.password" $pg.password "redis.username" .Values.redis.username "redis.password" .Values.redis.password "smtp.username" .Values.smtp.username "smtp.password" .Values.smtp.password "ai.llm.apiKey" .Values.ai.llm.apiKey -}}
{{- $ref := ($entry | default dict).secretKeyRef | default dict -}}
{{- if and $ref.name (not $ref.key) -}}
{{- fail (printf "%s.secretKeyRef.key is required when %s.secretKeyRef.name is set" $name $name) -}}
{{- end -}}
{{- if and $ref.key (not $ref.name) -}}
{{- fail (printf "%s.secretKeyRef.name is required when %s.secretKeyRef.key is set" $name $name) -}}
{{- end -}}
{{- end -}}
{{- if and (not (hasKey $env "PAPERLESS_SECRET_KEY")) (not (include "paperless-ngx.secretConfigured" .Values.secretKey)) -}}
{{- fail "secretKey is required: set secretKey.generate, secretKey.value or secretKey.secretKeyRef.name and .key" -}}
{{- end -}}
{{- if and .Values.smtp.enabled (not .Values.smtp.host) -}}
{{- fail "smtp.host is required when smtp.enabled is true" -}}
{{- end -}}
{{- /* Single sign-on: the chart builds PAPERLESS_SOCIALACCOUNT_PROVIDERS unless env sets it */ -}}
{{- if and .Values.sso.enabled (not (hasKey $env "PAPERLESS_SOCIALACCOUNT_PROVIDERS")) -}}
{{- if not .Values.sso.providers -}}
{{- fail "sso.providers is required when sso.enabled is true: add a provider, e.g. sso.providers.keycloak with serverUrl, clientId and clientSecret, or set env.PAPERLESS_SOCIALACCOUNT_PROVIDERS" -}}
{{- end -}}
{{- range $id, $p := .Values.sso.providers -}}
{{- if not (regexMatch "^[A-Za-z0-9._-]+$" $id) -}}
{{- fail (printf "sso.providers key %q must match ^[A-Za-z0-9._-]+$: it is the allauth provider_id and part of Secret keys" $id) -}}
{{- end -}}
{{- $path := printf "sso.providers.%s" $id -}}
{{- if not $p.serverUrl -}}
{{- fail (printf "%s.serverUrl is required, e.g. https://sso.example.com/realms/example" $path) -}}
{{- end -}}
{{- if hasKey ($p.settings | default dict) "server_url" -}}
{{- fail (printf "%s.settings.server_url is not allowed: set %s.serverUrl" $path $path) -}}
{{- end -}}
{{- range $field := list "clientId" "clientSecret" -}}
{{- $secret := index $p $field | default dict -}}
{{- $ref := $secret.secretKeyRef | default dict -}}
{{- if and $ref.name (not $ref.key) -}}
{{- fail (printf "%s.%s.secretKeyRef.key is required when %s.%s.secretKeyRef.name is set" $path $field $path $field) -}}
{{- end -}}
{{- if and $ref.key (not $ref.name) -}}
{{- fail (printf "%s.%s.secretKeyRef.name is required when %s.%s.secretKeyRef.key is set" $path $field $path $field) -}}
{{- end -}}
{{- if not (include "paperless-ngx.secretConfigured" $secret) -}}
{{- fail (printf "%s.%s is required: set %s.%s.value or %s.%s.secretKeyRef.name and .key" $path $field $path $field $path $field) -}}
{{- end -}}
{{- /* Kubernetes inserts the value into the JSON with $(VAR), without escaping */ -}}
{{- if and $secret.value (not $ref.name) (regexMatch `["\\\x00-\x1f]` (toString $secret.value)) -}}
{{- fail (printf `%s.%s.value must not contain ", \ or line breaks: it is inserted into JSON unescaped` $path $field) -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- if and .Values.embeddings.enabled (not .Values.ai.enabled) -}}
{{- fail "embeddings.enabled requires ai.enabled: true (the embeddings server is only used by the AI features)" -}}
{{- end -}}
{{- if and .Values.ai.enabled .Values.embeddings.enabled -}}
{{- if or .Values.ai.llm.embedding.backend .Values.ai.llm.embedding.endpoint -}}
{{- fail "ai.llm.embedding.backend and ai.llm.embedding.endpoint must be unset when embeddings.enabled is true" -}}
{{- end -}}
{{- if not .Values.ai.llm.allowInternalEndpoints -}}
{{- fail "ai.llm.allowInternalEndpoints must be true when embeddings.enabled is true" -}}
{{- end -}}
{{- end -}}

{{- /* WebDAV writes into the consumption volume of this chart */ -}}
{{- if .Values.webdav.enabled -}}
{{- $want := include "paperless-ngx.claimName" (dict "root" . "name" "consumption") -}}
{{- $got := tpl (toString .Values.webdav.persistence.data.existingClaim) . -}}
{{- if and $want (ne $want $got) -}}
{{- fail (printf "webdav.persistence.data.existingClaim must name the consumption volume of this chart: set it to %q (got %q)" $want $got) -}}
{{- end -}}
{{- end -}}

{{- /* Database */ -}}
{{- range $field := list "nodeSelector" "tolerations" -}}
{{- if and (index $pg $field) (index ($pg.affinity | default dict) $field) -}}
{{- fail (printf "postgres.%s and postgres.affinity.%s are both set: set only one. postgres.%s is merged into the CloudNativePG spec.affinity" $field $field $field) -}}
{{- end -}}
{{- end -}}
{{- if include "paperless-ngx.postgresUsed" . -}}
{{- if not (include "paperless-ngx.secretConfigured" $pg.username) -}}
{{- fail "postgres.username is required: set value or secretKeyRef" -}}
{{- end -}}
{{- if and $pg.enabled (or (not $pg.username.value) ($pg.username.secretKeyRef | default dict).name) -}}
{{- fail "postgres.username: only value is supported with the bundled CloudNativePG cluster (it is the database owner)" -}}
{{- end -}}
{{- if and (not $pg.enabled) (not (include "paperless-ngx.databasePasswordProvided" .)) -}}
{{- fail "postgres.password (value or secretKeyRef) or postgres.bootstrapSecretOverride is required when postgres.host is set" -}}
{{- end -}}
{{- if and $pg.enabled ($pg.password.secretKeyRef | default dict).name (ne (toString $pg.password.secretKeyRef.key) "password") -}}
{{- fail "postgres.password.secretKeyRef.key must be \"password\" with the bundled CNPG cluster: the Secret also bootstraps the database and needs the keys username and password" -}}
{{- end -}}
{{- if not (has (include "paperless-ngx.databaseSslMode" .) (list "disable" "allow" "prefer" "require" "verify-ca" "verify-full")) -}}
{{- fail (printf "postgres.sslMode must be one of disable, allow, prefer, require, verify-ca, verify-full or empty, got %q" (toString $pg.sslMode)) -}}
{{- end -}}
{{- if and (eq (include "paperless-ngx.databaseSslMode" .) "verify-ca") (not (include "paperless-ngx.databaseCaSecretName" .)) -}}
{{- fail "postgres.caSecretKeyRef.name is required for postgres.sslMode verify-ca with an external database" -}}
{{- end -}}
{{- else -}}
{{- /* SQLite: a password without a host is a forgotten host, not a wish for SQLite */ -}}
{{- if include "paperless-ngx.databasePasswordProvided" . -}}
{{- fail "postgres.host is required for an external database: postgres.password or postgres.bootstrapSecretOverride is set, but postgres.host is empty (leave both unset to use SQLite)" -}}
{{- end -}}
{{- if and (not (hasKey $env "PAPERLESS_DBENGINE")) (not (hasKey $env "PAPERLESS_DBHOST")) (has "ReadWriteMany" .Values.persistence.data.accessModes) -}}
{{- fail "persistence.data.accessModes must not contain ReadWriteMany while SQLite is used (postgres.enabled: false without postgres.host): SQLite locks do not work across nodes" -}}
{{- end -}}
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
{{- if and $rec.enabled (not $rec.volumeSnapshots) (not $rec.objectStoreName) (not (include "paperless-ngx.backupObjectStoreCreate" .)) (not $bk.objectStore.name) -}}
{{- fail "postgres.recovery requires recovery.objectStoreName, recovery.volumeSnapshots or a backup object store" -}}
{{- end -}}
{{- /* A WAL archive must start empty: never archive into the folder the cluster is restored from */ -}}
{{- if and $rec.enabled (not $rec.volumeSnapshots) (include "paperless-ngx.walArchivingEnabled" .) -}}
{{- $recStore := $rec.objectStoreName | default (include "paperless-ngx.backupObjectStoreName" .) -}}
{{- $recServer := $rec.serverName | default (include "paperless-ngx.databaseClusterName" .) -}}
{{- $bkServer := $bk.objectStore.serverName | default (include "paperless-ngx.databaseClusterName" .) -}}
{{- if and (eq $recStore (include "paperless-ngx.backupObjectStoreName" .)) (eq $recServer $bkServer) -}}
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
{{- $configured := include "paperless-ngx.redisPasswordConfigured" . -}}
{{- if and $auth.enabled (not $configured) -}}
{{- fail "redis.password is required: set redis.password.generate, redis.password.value or redis.password.secretKeyRef.name and .key" -}}
{{- end -}}
{{- if and (not $auth.enabled) $configured -}}
{{- fail "redis.password is set but valkey.auth.enabled is false: set valkey.auth.enabled: true, or redis.password.generate: false without value and secretKeyRef" -}}
{{- end -}}
{{- if $auth.enabled -}}
{{- $pw := .Values.redis.password -}}
{{- $ref := $pw.secretKeyRef | default dict -}}
{{- $wantName := include "paperless-ngx.generatedSecretName" (dict "root" . "purpose" "valkey-password") -}}
{{- $wantKey := "password" -}}
{{- if $ref.name -}}
{{- $wantName = tpl (toString $ref.name) . -}}
{{- $wantKey = tpl (toString $ref.key) . -}}
{{- else if $pw.value -}}
{{- $wantName = include "paperless-ngx.redisPasswordName" . -}}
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
{{- end }}
