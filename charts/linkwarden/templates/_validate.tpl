{{/*
Checks the values schema cannot express. Included once from the main
workload template.
*/}}
{{- define "linkwarden.validateValues" -}}
{{- $pg := .Values.postgres -}}
{{- $env := .Values.env | default dict -}}

{{- if gt (int .Values.replicaCount) 1 -}}
{{- fail "replicaCount must be 1: the worker has no lock on the links it archives, so a second pod would archive the same links" -}}
{{- end -}}

{{- if and (not .Values.nextauth.url) (not (hasKey $env "NEXTAUTH_URL")) -}}
{{- fail "nextauth.url is required: set the public URL of the NextAuth endpoint, e.g. https://links.example.com/api/v1/auth" -}}
{{- end -}}
{{- if and (not (hasKey $env "NEXTAUTH_SECRET")) (not (include "linkwarden.secretConfigured" .Values.nextauth.secret)) -}}
{{- fail "nextauth.secret is required: set nextauth.secret.generate, nextauth.secret.value or nextauth.secret.secretKeyRef.name and .key" -}}
{{- end -}}
{{- if and $pg.enabled (hasKey $env "DATABASE_URL") -}}
{{- fail "env.DATABASE_URL is set while postgres.enabled is true: set postgres.enabled: false to use your own database" -}}
{{- end -}}

{{- range $name, $entry := dict "nextauth.secret" .Values.nextauth.secret "postgres.username" $pg.username "postgres.password" $pg.password -}}
{{- $ref := ($entry | default dict).secretKeyRef | default dict -}}
{{- if and $ref.name (not $ref.key) -}}
{{- fail (printf "%s.secretKeyRef.key is required when %s.secretKeyRef.name is set" $name $name) -}}
{{- end -}}
{{- if and $ref.key (not $ref.name) -}}
{{- fail (printf "%s.secretKeyRef.name is required when %s.secretKeyRef.key is set" $name $name) -}}
{{- end -}}
{{- end -}}
{{- range $field := list "nodeSelector" "tolerations" -}}
{{- if and (index $pg $field) (index ($pg.affinity | default dict) $field) -}}
{{- fail (printf "postgres.%s and postgres.affinity.%s are both set: set only one. postgres.%s is merged into the CloudNativePG spec.affinity" $field $field $field) -}}
{{- end -}}
{{- end -}}

{{- if not (include "linkwarden.secretConfigured" $pg.username) -}}
{{- fail "postgres.username is required: set value or secretKeyRef" -}}
{{- end -}}
{{- if and $pg.enabled (or (not $pg.username.value) ($pg.username.secretKeyRef | default dict).name) -}}
{{- fail "postgres.username: only value is supported with the bundled CloudNativePG cluster (it is the database owner)" -}}
{{- end -}}
{{- /* With env.DATABASE_URL and an external database, the user owns the connection */ -}}
{{- if and (not $pg.enabled) (include "linkwarden.databaseManaged" .) -}}
{{- if not $pg.host -}}
{{- fail "postgres.host is required when postgres.enabled is false (or set env.DATABASE_URL)" -}}
{{- end -}}
{{- if not (include "linkwarden.databasePasswordProvided" .) -}}
{{- fail "postgres.password (value or secretKeyRef) or postgres.bootstrapSecretOverride is required when postgres.enabled is false (or set env.DATABASE_URL)" -}}
{{- end -}}
{{- end -}}
{{- if and $pg.enabled ($pg.password.secretKeyRef | default dict).name (ne (toString $pg.password.secretKeyRef.key) "password") -}}
{{- fail "postgres.password.secretKeyRef.key must be \"password\" with the bundled CNPG cluster: the Secret also bootstraps the database and needs the keys username and password" -}}
{{- end -}}
{{- /* postgres.sslMode is ignored when env.DATABASE_URL owns the connection */ -}}
{{- if include "linkwarden.databaseManaged" . -}}
{{- if not (has (include "linkwarden.databaseSslMode" .) (list "disable" "allow" "prefer" "require" "verify-ca" "verify-full")) -}}
{{- fail (printf "postgres.sslMode must be one of disable, allow, prefer, require, verify-ca, verify-full or empty, got %q" (toString $pg.sslMode)) -}}
{{- end -}}
{{- if and (eq (include "linkwarden.databaseSslMode" .) "verify-ca") (not (include "linkwarden.databaseCaSecretName" .)) -}}
{{- fail "postgres.caSecretKeyRef.name is required for postgres.sslMode verify-ca with an external database" -}}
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
{{- if and $rec.enabled (not $rec.volumeSnapshots) (not $rec.objectStoreName) (not (include "linkwarden.backupObjectStoreCreate" .)) (not $bk.objectStore.name) -}}
{{- fail "postgres.recovery requires recovery.objectStoreName, recovery.volumeSnapshots or a backup object store" -}}
{{- end -}}
{{- /* A WAL archive must start empty: never archive into the folder the cluster is restored from */ -}}
{{- if and $rec.enabled (not $rec.volumeSnapshots) (include "linkwarden.walArchivingEnabled" .) -}}
{{- $recStore := $rec.objectStoreName | default (include "linkwarden.backupObjectStoreName" .) -}}
{{- $recServer := $rec.serverName | default (include "linkwarden.databaseClusterName" .) -}}
{{- $bkServer := $bk.objectStore.serverName | default (include "linkwarden.databaseClusterName" .) -}}
{{- if and (eq $recStore (include "linkwarden.backupObjectStoreName" .)) (eq $recServer $bkServer) -}}
{{- fail "postgres.recovery restores from the folder the backup archives to: set postgres.backup.objectStore.serverName to a new folder name (e.g. <fullname>-postgresql-2)" -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- end }}
