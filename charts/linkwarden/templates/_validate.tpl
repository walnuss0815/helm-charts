{{/*
Fail on removed or retyped values instead of silently ignoring them.
Included once from the main workload template.
*/}}
{{- define "linkwarden.validateValues" -}}
{{- $pg := .Values.postgres -}}

{{- if hasKey .Values "database" }}
{{- fail "database was removed: use postgres (see Upgrading in the chart README)" }}
{{- end }}
{{- if hasKey $pg "secret" }}
{{- fail "postgres.secret was removed: use postgres.password or postgres.bootstrapSecretOverride (see Upgrading in the chart README)" }}
{{- end }}
{{- if hasKey $pg "persistence" }}
{{- fail "postgres.persistence was removed: the bundled PostgreSQL subchart was replaced by CloudNativePG, use postgres.storage (see Upgrading in the chart README)" }}
{{- end }}
{{- if hasKey $pg "service" }}
{{- fail "postgres.service was removed: the bundled PostgreSQL subchart was replaced by CloudNativePG, whose Service is <fullname>-postgresql-rw (see Upgrading in the chart README)" }}
{{- end }}
{{- range $key, $_ := $pg.initdb }}
{{- if contains "." $key }}
{{- fail (printf "postgres.initdb.%s looks like an init script of the removed PostgreSQL subchart: use postgres.initdb.postInitApplicationSQL (see Upgrading in the chart README)" $key) }}
{{- end }}
{{- end }}
{{- if and $pg.enabled (hasKey (.Values.env | default dict) "DATABASE_URL") }}
{{- fail "env.DATABASE_URL is set while postgres.enabled is true: set postgres.enabled: false to use your own database" }}
{{- end }}

{{- if not (include "linkwarden.secretConfigured" .Values.nextauth.secret) }}
{{- fail "nextauth.secret is required: set nextauth.secret.value or nextauth.secret.secretKeyRef.name and nextauth.secret.secretKeyRef.key" }}
{{- end }}

{{- range $name, $entry := dict "nextauth.secret" .Values.nextauth.secret "postgres.password" $pg.password -}}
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
