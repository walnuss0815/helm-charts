# immich

![Version: 2.1.7](https://img.shields.io/badge/Version-2.1.7-informational?style=flat-square) ![Type: application](https://img.shields.io/badge/Type-application-informational?style=flat-square) ![AppVersion: v4.0.1](https://img.shields.io/badge/AppVersion-v4.0.1-informational?style=flat-square)

A Helm chart for Immich, the high performance self-hosted photo and video management solution.

**Homepage:** <https://immich.app>

## Maintainers

| Name | Email | URL |
| ---- | ------ | --- |
| walnuss0815 | <walnuss0815@gmail.com> | <https://github.com/walnuss0815> |

## Source Code

* <https://github.com/immich-app/immich>
* <https://github.com/walnuss0815/helm-charts/tree/main/charts/immich>

## Requirements

| Repository | Name | Version |
|------------|------|---------|
| https://valkey.io/valkey-helm/ | valkey | 1.1.1 |
| https://walnuss0815.github.io/helm-charts | optimizer(immich-optimizer) | 0.1.2 |

Immich runs as three workloads: `server` (web UI and API), `microservices` (background jobs such as thumbnails, metadata extraction and transcoding) and `machine-learning` (smart search, face recognition, OCR). The chart bundles a CloudNativePG database and Valkey.

## Prerequisites

### Required with the default values

| Operator | Needed for | Avoid it with |
|----------|------------|---------------|
| [CloudNativePG](https://cloudnative-pg.io/) 1.30 or newer | the bundled PostgreSQL `Cluster` (the `vchord` ImageVolume extension also needs Kubernetes 1.35 or newer with containerd 2.1 or newer) | `postgres.enabled: false` (external PostgreSQL 14 to 19 with `vchord`) |
| [External Secrets Operator](https://external-secrets.io/) 2.8 or newer | the generated `redis.password` | `redis.password.value` or `redis.password.secretKeyRef` (or `generate: false` together with one of them), or an external Redis (`redis.host`) |

### Optional

| Operator or CRDs | Needed for |
|------------------|------------|
| [Prometheus Operator](https://prometheus-operator.dev/) CRDs | `serviceMonitor.enabled`, `postgres.podMonitor.enabled` |
| [Barman Cloud Plugin](https://cloudnative-pg.io/plugin-barman-cloud/) | `postgres.backup` with `method: plugin` and recovery from an object store |
| [VolumeSnapshot](https://kubernetes-csi.github.io/docs/snapshot-controller.html) CRDs | `postgres.backup` with `method: volumeSnapshot` and `postgres.recovery.volumeSnapshots` |
| [Gateway API](https://gateway-api.sigs.k8s.io/) CRDs | `server.httpRoute.enabled`, `optimizer.httpRoute.enabled` |

Other requirements:

- Storage with `ReadWriteMany` for the media volume and the model cache, unless all pods run on one node or you use `existingClaim` (see [Persistence](#persistence)).
- An Ingress controller or a Gateway that allows large uploads (see [Reverse proxy](#reverse-proxy)).
- A StorageClass that provisions volumes for `optimizer.enabled`: the optimizer's `/tmp` is a per-pod volume (`optimizer.tmpVolume.storageClass`, see [Upload optimizer](#upload-optimizer)).
- [metrics-server](https://github.com/kubernetes-sigs/metrics-server) for the Horizontal Pod Autoscalers, and GPU device plugins for hardware acceleration.

## Value shapes

### Secret settings

A secret setting has the keys `generate` (only where the values table shows a generated default), `value` and `secretKeyRef` (`name` and `key`). The first one that is set wins:

1. `secretKeyRef.name`: the chart reads the key `secretKeyRef.key` of your Secret. `key` is required, `name` and `key` are rendered with `tpl`.
2. `value`: plain text, stored in a Secret the chart manages and referenced through `secretKeyRef`. It is never written into the pod spec.
3. `generate: true`: the External Secrets Operator generates a random alphanumeric value of 32 characters once and stores it in the Secret `<fullname>-<purpose>` (for example `<fullname>-valkey-password`). Read it with `kubectl get secret <fullname>-<purpose> -o jsonpath='{.data.<key>}' | base64 -d`. Deleting the Secret generates a new value (rotation); the Secret survives `helm uninstall`.

If none is set, rendering fails and names the key and the three options. Prefer `secretKeyRef`: a `value` is stored in the Helm release.

### Probes

`livenessProbe`, `readinessProbe` and `startupProbe` (where the chart has them) take a Kubernetes probe object and are documented once as a whole. `null` disables a probe; an empty object (`{}`) does not, because Helm merges it into the default. Helm merges maps, so a probe type in your values is added to the default one: set the default type to `null` to replace it.

### Resources

`resources` takes the Kubernetes `resources` object. The defaults set requests and limits, with a CPU limit of whole cores (at least `1`). Set a key to `null` to remove it.

### Security contexts

`podSecurityContext` and `securityContext` take the Kubernetes security context objects. The defaults run as a non-root user with all capabilities dropped and the `RuntimeDefault` seccomp profile. Helm merges maps: set a key to `null` to remove it, or the whole value to `null`.

## Quick start

The chart has no required values. CloudNativePG creates the database and its password, and the External Secrets Operator generates the Valkey password. Set what exposes Immich:

```yaml
server:
  ingress:
    enabled: true
    hosts:
      - host: immich.example.com
        paths:
          - path: /
            pathType: Prefix
```

Most ingress controllers limit the request body size by default, which breaks video uploads; see [Reverse proxy](#reverse-proxy) for the required settings.

## Running Immich

- The root filesystem of every container is read-only. The server and microservices write to the media volume (`/data`: uploads, thumbnails, encoded videos and the database dumps) and to a `/tmp` `emptyDir` (temporary files of HDR photos), limited to `64Mi` for the server and to `microservices.tmpSizeLimit` for microservices. Do not mount another volume at `/tmp` with `volumes` and `volumeMounts`: Kubernetes rejects a second mount at the same path. Machine learning writes to the model cache (`/cache`) and a `/tmp` `emptyDir` limited to `64Mi`. The CPU images were measured; if a hardware-accelerated machine-learning image needs another writable path, add an `emptyDir` with `machineLearning.volumes` and `machineLearning.volumeMounts`.
- The microservices worker has no endpoint, so it has no probes by default. A crashed worker exits and Kubernetes restarts the pod.
- `MACHINE_LEARNING_REQUEST_THREADS` follows the CPU limit of machine learning (Python counts the CPUs of the node, not the limit). The server and microservices size their thread pools from the CPU limit themselves. FFmpeg uses the admin setting *Video Transcoding Settings > Threads* (`0` uses every CPU of the node).
- Machine learning listens on `machineLearning.service.port` (`IMMICH_PORT`).

## Reverse proxy

Immich must be served on the root path of a (sub)domain; sub-paths such as `/immich` are not supported. The proxy in front of the server must allow large uploads, long requests and WebSockets, and forward the `Host`, `X-Real-IP`, `X-Forwarded-Proto` and `X-Forwarded-For` headers ([Immich docs](https://docs.immich.app/administration/reverse-proxy)). Otherwise photos upload but videos fail, or the web UI shows *Server Offline*.

Set `server.trustedProxies` to the addresses of the proxy (e.g. the pod CIDR of the ingress controller), so Immich uses the forwarded client IP.

Ingress (example annotations for ingress-nginx; other controllers have equivalents):

```yaml
server:
  trustedProxies:
    - 10.244.0.0/16
  ingress:
    enabled: true
    className: nginx
    annotations:
      nginx.ingress.kubernetes.io/proxy-body-size: "0"
      nginx.ingress.kubernetes.io/proxy-request-buffering: "off"
      nginx.ingress.kubernetes.io/proxy-read-timeout: "600"
      nginx.ingress.kubernetes.io/proxy-send-timeout: "600"
    hosts:
      - host: immich.example.com
        paths:
          - path: /
            pathType: Prefix
    tls:
      - secretName: immich-tls
        hosts:
          - immich.example.com
```

Gateway API (request body limits are implementation-specific, e.g. a `ClientTrafficPolicy` in Envoy Gateway):

```yaml
server:
  httpRoute:
    enabled: true
    parentRefs:
      - name: gateway
        sectionName: https
    hostnames:
      - immich.example.com
    rules:
      - matches:
          - path:
              type: PathPrefix
              value: /
        timeouts:
          request: 600s
```

If the proxy uses the Let's Encrypt `http-01` challenge, make sure `/.well-known/immich` is still routed to Immich; the mobile app relies on it.

## Hardware acceleration

Both the machine-learning workload (smart search, face recognition) and the microservices workload (video transcoding) can be hardware accelerated. Each manufacturer uses a dedicated image tag suffix for machine learning and a matching backend for transcoding:

| Manufacturer | ML image suffix | ML backend | Transcoding backend |
|--------------|-----------------|------------|---------------------|
| NVIDIA       | `-cuda`         | CUDA       | `nvenc`             |
| AMD          | `-rocm`         | ROCm       | `vaapi`             |
| Intel        | `-openvino`     | OpenVINO   | `qsv` (or `vaapi`)  |
| Rockchip     | `-rknn`         | RKNN       | `rkmpp`             |
| ARM Mali     | `-armnn`        | ARM NN     | `vaapi`             |

`machineLearning.runtimeClassName` and `microservices.runtimeClassName` select a RuntimeClass, e.g. `nvidia` for the NVIDIA Container Toolkit. The hardware-accelerated images were not tested with the read-only root filesystem (see [Running Immich](#running-immich)).

### Machine learning per manufacturer

Single out the accelerator, request its device resource, pin the pods to GPU nodes and tolerate node taints.

> The device resource names below are vendor-specific examples. `nvidia.com/gpu` is the standard NVIDIA resource; `amd.com/gpu`, `gpu.intel.com/i915`, `rockchip.com/rknpu` and `mali.com/gpu` are only available if the matching device plugin/operator is installed in your cluster. If no plugin advertises a resource, leave it out of `resources`: selecting a node via `nodeSelector` and `tolerations` is then sufficient.

```yaml
# NVIDIA
machineLearning:
  image:
    tagSuffix: "-cuda" # requires compute capability >= 5.2
  runtimeClassName: nvidia
  resources:
    limits:
      nvidia.com/gpu: "1"
  nodeSelector:
    nvidia.com/gpu.present: "true"
  tolerations:
    - key: "nvidia.com/gpu"
      operator: "Exists"
```

```yaml
# AMD (ROCm)
machineLearning:
  image:
    tagSuffix: "-rocm" # requires an AMDGPU driver and ~35GiB free disk space
  resources:
    limits:
      amd.com/gpu: "1"
  nodeSelector:
    feature.gpu.availability: "amd-roc"
  tolerations:
    - key: "amd.com/gpu"
      operator: "Exists"
```

```yaml
# Intel (OpenVINO)
machineLearning:
  image:
    tagSuffix: "-openvino" # for Iris Xe, Arc and iGPUs
  resources:
    limits:
      gpu.intel.com/i915: "1"
  nodeSelector:
    hardware-type: "intel"
  tolerations:
    - key: "intel-gpu"
      operator: "Exists"
```

```yaml
# Rockchip (RKNN)
machineLearning:
  image:
    tagSuffix: "-rknn" # RK3566, RK3568, RK3576 or RK3588 (RKNPU driver >= 0.9.8)
  resources:
    limits:
      rockchip.com/rknpu: "1"
  env:
    MACHINE_LEARNING_RKNN_THREADS: "3"
```

```yaml
# ARM Mali (ARM NN)
machineLearning:
  image:
    tagSuffix: "-armnn" # /dev/mali0 required on the host
  resources:
    limits:
      mali.com/gpu: "1"
  env:
    MACHINE_LEARNING_ANN_FP16_TURBO: "true"
```

For multiple GPUs, pin device IDs and spawn a worker per device via `MACHINE_LEARNING_DEVICE_IDS` and `MACHINE_LEARNING_WORKERS`. Each worker loads its own copy of the models, so raise the memory limit too:

```yaml
machineLearning:
  image:
    tagSuffix: "-cuda"
  env:
    MACHINE_LEARNING_DEVICE_IDS: "0,1"
    MACHINE_LEARNING_WORKERS: "2"
```

### Transcoding per manufacturer

Video transcoding is executed by the microservices worker. Hardware transcoding needs two things:

1. Device access for the microservices pods, usually through a device plugin resource (e.g. the NVIDIA GPU Operator or the Intel GPU plugin). The pod may also need the GID of the host `render` group in `microservices.podSecurityContext.supplementalGroups`.
2. The acceleration API, selected in the admin UI (*Administration > Settings > Video Transcoding Settings > Hardware Acceleration*) or, when the config file is used, via `config.content.ffmpeg.accel` (`nvenc`, `qsv`, `vaapi` or `rkmpp`).

```yaml
# Intel (Quick Sync) with the Intel GPU device plugin
microservices:
  resources:
    limits:
      gpu.intel.com/i915: "1"
```

```yaml
# NVIDIA (NVENC) with the NVIDIA GPU Operator, configured via the config file
microservices:
  runtimeClassName: nvidia
  resources:
    limits:
      nvidia.com/gpu: "1"
config:
  content:
    ffmpeg:
      accel: nvenc
      accelDecode: true
```

> Setting `config.content` makes the whole admin settings UI read-only (see [Configuration file](#configuration-file)). Prefer the admin UI if you do not manage the remaining settings through the config file.

For prerequisites, vendor-specific setup (e.g. `/dev/dri` access, NVIDIA Container Toolkit, libmali firmware) and supported codecs, see the [Immich hardware transcoding docs](https://docs.immich.app/features/hardware-transcoding).

## External libraries

[External libraries](https://docs.immich.app/features/libraries) import existing photo folders without copying them. Mount the folder into both the server and the microservices workloads at the same path with `volumes`/`volumeMounts`, then add that path as an import path in the admin UI:

```yaml
server:
  volumes: &photos
    - name: photos
      nfs:
        server: nas.example.com
        path: /volume1/photos
  volumeMounts: &photosMount
    - name: photos
      mountPath: /mnt/photos
      readOnly: true
microservices:
  volumes: *photos
  volumeMounts: *photosMount
```

## Scaling machine learning

The machine-learning workload is stateless: the server reaches all replicas through a single Service, which spreads the requests. It can therefore run several replicas on different nodes, scaled manually (`replicaCount`) or by the HorizontalPodAutoscaler (`autoscaling`). The model cache must not be bound to a node:

| `persistence.modelCache` | Volume | Trade-off |
|--------------------------|--------|-----------|
| `enabled: true` (default) | `ReadWriteMany` PVC shared by all replicas | Models are downloaded once; requires RWX storage (e.g. NFS, CephFS) |
| `enabled: false` | `emptyDir` per pod, up to `sizeLimit` | Works on any cluster; each new pod downloads the models again |

```yaml
machineLearning:
  autoscaling:
    enabled: true
    minReplicas: 1
    maxReplicas: 4
  podDisruptionBudget:
    enabled: true
  topologySpreadConstraints:
    - maxSkew: 1
      topologyKey: kubernetes.io/hostname
      whenUnsatisfiable: ScheduleAnyway
      labelSelector:
        matchLabels:
          app.kubernetes.io/component: machine-learning
persistence:
  modelCache:
    enabled: false
```

Keep in mind:

- **Job concurrency limits throughput.** Each microservices replica processes only as many ML jobs in parallel as configured (defaults: `smartSearch: 2`, `faceDetection: 2`, `ocr: 1`), so more ML replicas only help if the job concurrency (*Administration > Settings > Job Settings* or `config.content.job`) or the number of microservices replicas is raised too.
- **Scale on CPU.** Loaded models stay in memory until `MACHINE_LEARNING_MODEL_TTL` (default 300 s) expires, so memory-based scaling rarely scales down. The default `behavior` delays scale-down by 10 minutes.
- **Cold starts.** A new replica loads (and with `emptyDir` downloads) models on its first request. Preload them via `machineLearning.env`, e.g. `MACHINE_LEARNING_PRELOAD__CLIP__TEXTUAL: ViT-B-32__openai`.
- **GPUs.** CPU utilization does not reflect GPU load. Scale GPU replicas manually or with external metrics (e.g. KEDA with DCGM metrics).

See the [Immich environment variables](https://docs.immich.app/install/environment-variables#machine-learning) for all machine-learning tuning options.

## Configuration file

Immich features that are not exposed as dedicated values (e.g. `oauth`, `ffmpeg`, `job` concurrency, `notifications.smtp`, `machineLearning` tuning, `theme`, `trash`, ...) can be provided through the [Immich config file](https://docs.immich.app/install/config-file). Configure the base settings in `config.content` as a YAML map. The base config is stored in a plaintext ConfigMap, so sensitive values must not be written there: write them as `${UPPER_SNAKE_CASE}` placeholders and provide the matching values under `config.env`:

```yaml
config:
  content:
    oauth:
      enabled: true
      clientId: "<client-id>"
      clientSecret: ${OAUTH_CLIENT_SECRET}      # placeholder, not the value
      issuerUrl: "https://idp.example.com"
    notifications:
      smtp:
        enabled: true
        from: "immich@example.com"
        transport:
          host: "smtp.example.com"
          password: ${SMTP_PASSWORD}            # placeholder, not the value
  env:
    OAUTH_CLIENT_SECRET:
      value: "<client-secret>"                  # stored in the Secret <fullname>-config-env
    SMTP_PASSWORD:
      secretKeyRef:                             # existing Kubernetes Secret
        name: smtp-secret
        key: password
    THEME_CSS:
      configMapRef:                             # existing ConfigMap
        name: theme-cm
        key: brand
```

> Setting `config.content` sets `IMMICH_CONFIG_FILE`, which makes the admin settings UI read-only: every setting is then managed through `config.content` (unset keys use the Immich defaults). Leave `config.content` empty (the default) to configure Immich through the web UI instead.

At pod start the init container `config-init` in both the server and the microservices pods replaces every `${TOKEN}` placeholder with the value of the matching environment variable (`config.env` provides those variables) and writes the final file to an in-memory volume (`emptyDir` with `medium: Memory`) that Immich reads via `IMMICH_CONFIG_FILE` at the fixed path `/config/immich.yaml`. The ConfigMap therefore never contains secrets. A `value` is stored in the chart-managed Secret `<fullname>-config-env` and read through `secretKeyRef`, like every other secret value. Both workloads need the file: the microservices worker runs the jobs (e.g. `ffmpeg`, `machineLearning`, `notifications`) that read these settings. Placeholders must occupy an entire YAML scalar (e.g. `clientSecret: ${OAUTH_CLIENT_SECRET}`); the value is YAML-quoted on substitution. A `${TOKEN}` with no matching `config.env` entry is left unresolved.

> Prefer `secretKeyRef`/`configMapRef` for real secrets. A `value` ends up in your chart values and the Helm release.

## Metrics

`metrics.enabled` sets `IMMICH_TELEMETRY_INCLUDE=all`, opens the port `metrics-api` (8081) on the server Service and creates the Service `<fullname>-microservices` with the port `metrics-ms` (8082). `serviceMonitor.enabled` creates a ServiceMonitor for each (Prometheus Operator CRDs required).

Immich v3.4.2 answers every request on the metrics ports with `400 Bad Request` while it listens on `::`, its default ([immich#33466](https://github.com/immich-app/immich/issues/33466), fixed by [immich#33480](https://github.com/immich-app/immich/pull/33480), also backported to `release/v3.4`). The chart does not work around it. With v3.4.2, let Immich listen on IPv4 (not for IPv6-only clusters); drop this once `appVersion` is past v3.4.2:

```yaml
metrics:
  enabled: true
server:
  env:
    IMMICH_HOST: "0.0.0.0"
microservices:
  env:
    IMMICH_HOST: "0.0.0.0"
```

## Persistence

The media volume (`persistence.media`, mounted at `/data`) holds the original photos and videos, the thumbnails, the encoded videos and the database dumps. The server and microservices pods share it, so `persistence.media.enabled: false` requires `existingClaim`. Pods on several nodes need `ReadWriteMany` storage.

The chart sets no retention policy: `helm uninstall` deletes the PVCs it created. To keep them, annotate them through `persistence.<name>.annotations`:

```yaml
persistence:
  media:
    annotations:
      helm.sh/resource-policy: keep
```

GitOps tools have their own annotations for the same purpose, e.g. Argo CD's `argocd.argoproj.io/sync-options: Delete=false`, and for prune protection when a resource disappears from the rendered manifests (`argocd.argoproj.io/sync-options: Prune=false`). The annotation protects the PVC object, not the underlying volume: as a second layer, provision the media volume from a StorageClass with `reclaimPolicy: Retain`.

## Database

By default the chart deploys a CloudNativePG `Cluster` (`postgres.enabled: true`).

### Retention

Deleting the release or the `Cluster` deletes the PVCs of the database. To keep the `Cluster` when the release is uninstalled, annotate it through `postgres.annotations`:

```yaml
postgres:
  annotations:
    helm.sh/resource-policy: keep
```

The PVCs belong to the Cluster and stay with it. Reinstalling under the same release name and namespace adopts the Cluster again.

- A kept `Cluster` keeps running, but the `ScheduledBackup` is deleted with the release, and so is the `ObjectStore` if the chart created it (`postgres.backup.objectStore.create`). While WAL archiving is enabled (`postgres.backup.enabled` with `method: plugin`, or with an object store for `method: volumeSnapshot`), the kept `Cluster` still archives into that deleted `ObjectStore`. Every attempt fails, and PostgreSQL keeps the WAL files on the database volume until it is full. To avoid this, set `postgres.backup.enabled: false` and upgrade before uninstalling, or archive into an `ObjectStore` managed outside the release (`postgres.backup.objectStore.create: false` and `postgres.backup.objectStore.name`). Otherwise reinstall or delete the kept `Cluster` promptly.
- Delete the Cluster manually when it is no longer needed: `kubectl delete cluster.postgresql.cnpg.io <fullname>-postgresql`.

### Bundled CloudNativePG cluster

The chart creates the CloudNativePG `Cluster` `<fullname>-postgresql`, and Immich connects to its read-write Service `<fullname>-postgresql-rw`. The connection is encrypted and the server certificate is verified against the CNPG CA (Secret `<fullname>-postgresql-ca`, mounted at `/etc/immich/db-ca` and passed with `NODE_EXTRA_CA_CERTS`; `postgres.sslMode` empty, i.e. `verify-full`). The database user `postgres.username` owns the database, so only `value` is supported.

`DB_USERNAME` and `DB_PASSWORD` come from, in this order:

1. `postgres.bootstrapSecretOverride`: an existing Secret with `username` and `password`,
2. `postgres.password.secretKeyRef`: an existing Secret with `username` and `password` (`key` must be `password`),
3. `postgres.password.value`: stored in the Secret `<fullname>-postgresql-credentials`,
4. otherwise the Secret `<fullname>-postgresql-app` generated by CloudNativePG.

The Secret `<fullname>-postgresql-credentials` is of type `Opaque`, unlike the `kubernetes.io/basic-auth` Secret of other charts in this repository: Kubernetes does not allow changing the type of an existing Secret, so switching would break every upgrade of a release that sets `postgres.password.value`. CloudNativePG reads it all the same.

### External database

```yaml
postgres:
  enabled: false
  host: postgres.example.com
  database: immich
  username:
    value: immich
  password:
    secretKeyRef:
      name: immich-db
      key: password
  sslMode: verify-full
  caSecretKeyRef:
    name: postgres-ca
    key: ca.crt
```

Immich needs PostgreSQL 14 to 19 with the `vchord` extension; see the [Immich docs](https://docs.immich.app/administration/postgres-standalone/). `postgres.username` is a secret setting too: with an external database, `secretKeyRef` reads the user name from a Secret, independently of the source of the password.

### TLS

`postgres.sslMode` sets `DB_SSL_MODE`. Immich (postgres.js) knows `disable`, `allow`, `prefer`, `require` and `verify-full`, and refuses to start with `verify-ca`, so the chart fails rendering for it:

| `postgres.sslMode` | Bundled `Cluster` | External database |
|--------------------|-------------------|-------------------|
| empty (default) | `verify-full` against the CNPG CA | `require` |
| `disable`, `allow`, `prefer` | as set | as set |
| `require` | encrypted, not verified | encrypted, not verified |
| `verify-ca` | fails rendering: use `verify-full` | fails rendering: use `verify-full` |
| `verify-full` | verifies the CA and the host name | verifies against `caSecretKeyRef` (mounted and passed with `NODE_EXTRA_CA_CERTS`), or a publicly trusted certificate |

An external database without TLS needs `postgres.sslMode: disable`. The database dumps of Immich (`pg_dumpall`) do not get these settings: they connect with the libpq default `prefer`, encrypted but not verified.

### PostgreSQL and VectorChord versions

The PostgreSQL major version is declared exactly once, as the leading number of `postgres.image.tag`. The `vchord` ImageVolume extension image (`<postgres.vchord.repository>:pg<major>-v<postgres.vchord.version>`) and its library/control paths are derived from it, so the PostgreSQL image and the extension always match:

```yaml
postgres:
  image:
    tag: "18.7-standard-trixie"   # PostgreSQL 18 -> vchord-scratch:pg18-v1.1.1
  vchord:
    version: "1.1.1"
```

Both values are tracked by Renovate:

- PostgreSQL minor/patch updates are proposed; major updates are disabled, because changing the major version makes CloudNativePG perform an offline in-place major upgrade. Bump the major version deliberately; `vchord` follows automatically.
- `vchord` updates are limited to `< 2.0`, the range Immich supports.

### Superuser

Immich expects superuser privileges in its database ([Immich docs](https://docs.immich.app/administration/postgres-standalone/)): its built-in daily database dump uses `pg_dumpall`, and after a `vchord` upgrade it runs `ALTER EXTENSION vchord UPDATE` and reindexes automatically. The chart therefore grants the `postgres.username` role superuser privileges through CNPG declarative role management (`postgres.superuser: true`). The role is dedicated to this cluster.

With `postgres.superuser: false`, Immich's database backups fail and you must run the following after every `vchord` upgrade:

```sql
ALTER EXTENSION vchord UPDATE;
REINDEX INDEX face_index;
REINDEX INDEX clip_index;
```

### Backups and recovery

Immich creates a daily logical dump of its database in `/data/backups` on the media volume by default (*Administration > Settings > Database Dump Settings*). It requires `postgres.superuser: true`. Back up the media volume (at least `library`, `upload`, `profile` and `backups`) with your storage or backup tooling; see the [Immich backup docs](https://docs.immich.app/administration/backup-and-restore).

For point-in-time recovery, enable physical CNPG backups. With `method: plugin` the chart creates a Barman Cloud `ObjectStore`, enables WAL archiving and schedules base backups with a `ScheduledBackup`. This requires the [Barman Cloud Plugin](https://cloudnative-pg.io/plugin-barman-cloud/docs/installation/) next to the CNPG operator:

```yaml
postgres:
  backup:
    enabled: true
    method: plugin
    schedule: "0 0 3 * * *"   # six fields, including seconds
    objectStore:
      retentionPolicy: 30d
      configuration:
        destinationPath: s3://immich-backups/
        endpointURL: https://s3.example.com
        s3Credentials:
          accessKeyId:
            name: immich-s3
            key: ACCESS_KEY_ID
          secretAccessKey:
            name: immich-s3
            key: ACCESS_SECRET_KEY
        wal:
          compression: gzip
```

With `method: volumeSnapshot` the chart schedules CSI volume snapshots instead (set `postgres.backup.volumeSnapshot.className`). If `postgres.backup.objectStore.configuration` is set as well, WAL archiving to the object store is enabled for point-in-time recovery.

To restore, bootstrap a new cluster from the backup. Recovery only applies when the `Cluster` is created, so delete the existing `Cluster` first (its PVCs go with it; an uninstall alone does not delete it if it is annotated with `helm.sh/resource-policy: keep`) or install a new release. Archive the new cluster's WAL to a different `serverName`, because CloudNativePG refuses to write into a non-empty archive:

```yaml
postgres:
  backup:
    objectStore:
      serverName: immich-postgresql-v2   # new archive folder
  recovery:
    enabled: true
    serverName: immich-postgresql        # folder of the backup to restore
    # recoveryTarget:
    #   targetTime: "2026-01-01 00:00:00+00"
```

Restore the media volume from the same point in time. If they differ, a database that is older than the media volume is the safer state (see [backup ordering](https://docs.immich.app/administration/backup-and-restore#backup-ordering)).

## Redis

Immich keeps its job queues in Redis. By default the chart deploys the bundled [Valkey subchart](https://github.com/valkey-io/valkey-helm) with authentication: the External Secrets Operator generates the password into the Secret `<fullname>-valkey-password`, Immich reads it as `REDIS_PASSWORD`, and Valkey reads the same Secret through `valkey.auth.usersExistingSecret` and `valkey.auth.aclUsers.default.passwordKey`. The subchart cannot see `redis.password`, so these two values name the Secret themselves; rendering fails with the values to set if they do not match `redis.password`. The default of `usersExistingSecret` assumes the default `nameOverride`/`fullnameOverride`.

With your own password, point Valkey at the same Secret:

```yaml
redis:
  password:
    secretKeyRef:
      name: immich-redis
      key: password
valkey:
  auth:
    usersExistingSecret: immich-redis
    aclUsers:
      default:
        passwordKey: password
```

With `redis.password.value`, the Secret is `<fullname>-redis-password` with the key `password`. The Valkey data lives on an `emptyDir`: a restarted Valkey loses the queued jobs, which Immich queues again with its nightly jobs or *Administration > Jobs*.

Valkey reads its password only when it starts, and its pod is not restarted when the Secret changes. After changing `redis.password`, or after rotating the generated password by deleting the Secret `<fullname>-valkey-password` (the External Secrets Operator creates a new one), restart Valkey and Immich:

```sh
kubectl rollout restart deployment <release>-valkey
kubectl rollout restart deployment <fullname> <fullname>-microservices
```

Otherwise Immich and Valkey use different passwords and Immich fails with `WRONGPASS`.

For an external Redis, set `redis.host` and `valkey.enabled: false` (rendering fails if `redis.host` is set while `valkey.enabled` is `true`). Nothing is generated then: set `redis.password` (and `redis.username` for an ACL user) only if the server requires them.

The Valkey subchart's test pod `<release>-valkey-test-auth-existing` has no resources (the subchart offers no setting for them); it only runs with `helm test`.

## Upload optimizer

`optimizer.enabled: true` deploys the [immich-optimizer chart](https://github.com/walnuss0815/helm-charts/tree/main/charts/immich-optimizer) next to Immich. The optimizer converts photos and videos to smaller formats on their way to Immich (`proxy` mode), and can shrink the assets already in the library (`library` mode). It is off by default and changes nothing for existing releases.

Every key of the optimizer chart goes under `optimizer` and is validated by that chart's schema. Its README documents the modes, the tasks file, the API keys, the `/tmp` volume and the measured resources.

```yaml
optimizer:
  enabled: true
```

The optimizer reaches Immich at the Service of the server, `http://<fullname>:2283`, which is the default of `optimizer.immich.url`. The subchart renders that default and cannot see `nameOverride`, `fullnameOverride` or `server.service.port`: if one of them is set, rendering fails and names the URL to set, for example `optimizer.immich.url: http://photos:2283`.

### Route every client through the optimizer

A converted file has a different checksum than the original. The official apps decide what to back up by that checksum, and the proxy tells them the checksums of the originals. A client that reaches Immich **directly**, even only part of the time, uploads the converted photos again. So the web app, the phones and every other client must reach Immich only through the optimizer.

`server.ingress` and `server.httpRoute` keep pointing at the server. Enable the route of the optimizer for the host name your clients already use, and turn the route of the server off for that host:

```yaml
server:
  ingress:
    enabled: false
optimizer:
  enabled: true
  ingress:
    enabled: true
    className: nginx
    annotations:
      nginx.ingress.kubernetes.io/proxy-body-size: "0"
    hosts:
      - host: immich.example.com
        paths:
          - path: /
            pathType: Prefix
```

`optimizer.httpRoute` works the same way. To keep a direct route to Immich as a fallback, leave `server.ingress` (or `server.httpRoute`) enabled with a different host name that no phone uses. The settings of [Reverse proxy](#reverse-proxy) (body size, timeouts, `server.trustedProxies`) apply to the route of the optimizer. While the optimizer is the main route, a restart of its pod briefly interrupts Immich for clients.

The direct peer of Immich is the optimizer pod, not the ingress controller. `server.trustedProxies` must therefore also cover the optimizer pods (for example the pod CIDR of the cluster, as in the example of [Reverse proxy](#reverse-proxy)), otherwise Immich logs the IP of the optimizer pod as the client IP.

The optimizer keeps the originals of failed conversions in the PersistentVolumeClaim `<release>-optimizer-undone` (with the default names). Setting `optimizer.enabled: false` or running `helm uninstall` deletes it with the files in it. Before you do, set `optimizer.persistence.undone.annotations` to `{helm.sh/resource-policy: keep}`, or empty `/undone` first.

### Library mode

`library` mode converts the assets that are already in Immich, once you tag them. It needs Immich 3.2 or later and one API key per user (all permissions), one key per line:

```yaml
optimizer:
  enabled: true
  modes: [proxy, library]
  immich:
    apiKeys:
      secretKeyRef:
        name: immich-optimizer-keys
        key: api-keys
```

Library mode moves the originals to the trash of Immich. Read the warnings in the [optimizer chart's README](https://github.com/walnuss0815/helm-charts/tree/main/charts/immich-optimizer#modes-and-api-keys) before you tag anything.

## Values

### General

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| image.repository | string | `"ghcr.io/immich-app/immich-server"` | Container image repository of the server and microservices workloads |
| image.pullPolicy | string | `"IfNotPresent"` | Image pull policy of all Immich containers |
| image.tag | string | `""` | Image tag. Defaults to the chart's `appVersion` if not set |
| imagePullSecrets | list | `[]` | Secrets for pulling images from a private registry |
| nameOverride | string | `""` | Override the chart name |
| fullnameOverride | string | `""` | Override the full resource name |
| serviceAccount.create | bool | `true` | Specifies whether a service account should be created |
| serviceAccount.automount | bool | `false` | Automatically mount the service account's API credentials. Immich does not need the Kubernetes API |
| serviceAccount.annotations | object | `{}` | Annotations to add to the service account |
| serviceAccount.name | string | `""` | Name of the service account to use. If not set and `create` is `true`, a name is generated using the fullname template |

### Storage

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| persistence.media.enabled | bool | `true` | Create a PersistentVolumeClaim for the media volume, mounted at `/data` by the server and microservices workloads. It holds the original photos and videos, thumbnails, encoded videos and the database dumps. It is shared by both workloads, so `enabled: false` requires `existingClaim` |
| persistence.media.existingClaim | string | `""` | Name of an existing PersistentVolumeClaim to use instead of creating one. Rendered with `tpl` |
| persistence.media.annotations | object | `{}` | Annotations to add to the PersistentVolumeClaim, e.g. `helm.sh/resource-policy: keep` to keep it when the release is uninstalled |
| persistence.media.labels | object | `{}` | Labels to add to the PersistentVolumeClaim |
| persistence.media.storageClass | string | `""` | Storage class of the PersistentVolumeClaim. Empty omits the field, `-` sets `storageClassName: ""` |
| persistence.media.accessModes | list | `["ReadWriteMany"]` | Access modes of the PersistentVolumeClaim. `ReadWriteMany` lets the server and microservices pods run on different nodes |
| persistence.media.size | string | `"100Gi"` | Size of the PersistentVolumeClaim |
| persistence.modelCache.enabled | bool | `true` | Create a PersistentVolumeClaim `<fullname>-machine-learning-cache` for the machine-learning model cache, mounted at `/cache` and shared by all machine-learning replicas. If `false` and `existingClaim` is not set, an `emptyDir` is used and every pod downloads the models again |
| persistence.modelCache.existingClaim | string | `""` | Name of an existing PersistentVolumeClaim to use instead of creating one. Rendered with `tpl`. Must support `ReadWriteMany` to run replicas on several nodes |
| persistence.modelCache.annotations | object | `{}` | Annotations to add to the PersistentVolumeClaim, e.g. `helm.sh/resource-policy: keep` to keep it when the release is uninstalled |
| persistence.modelCache.labels | object | `{}` | Labels to add to the PersistentVolumeClaim |
| persistence.modelCache.storageClass | string | `""` | Storage class of the PersistentVolumeClaim. Empty omits the field, `-` sets `storageClassName: ""` |
| persistence.modelCache.accessModes | list | `["ReadWriteMany"]` | Access modes of the PersistentVolumeClaim |
| persistence.modelCache.size | string | `"5Gi"` | Size of the PersistentVolumeClaim |
| persistence.modelCache.sizeLimit | string | `"10Gi"` | Size limit of the `emptyDir` used if `enabled` is `false` and `existingClaim` is not set. The default models take about 2Gi |

### Database

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| postgres.enabled | bool | `true` | Deploy a bundled CloudNativePG `Cluster`. If `false`, an external database configured with the keys below is used |
| postgres.annotations | object | `{}` | Annotations to add to the CNPG Cluster, e.g. `helm.sh/resource-policy: keep` to keep it when the release is uninstalled |
| postgres.inheritedMetadata | object | `{}` | Labels and annotations that CloudNativePG propagates to the resources it creates, in the CNPG `inheritedMetadata` format (`labels`, `annotations`) |
| postgres.host | string | `""` | Host of the external database. Ignored if `enabled` is `true`. Required if `enabled` is `false` |
| postgres.port | int | `5432` | Port of the external database |
| postgres.username | object | `immich` | Database user (`DB_USERNAME`). Owns the database in the CNPG cluster, so only `value` is supported with the bundled `Cluster`. See [Value shapes](#value-shapes) |
| postgres.database | string | `"immich"` | Name of the database |
| postgres.password | object | not set | Database password (`DB_PASSWORD`). Required for an external database; optional for the bundled `Cluster`, which generates one if not set (CloudNativePG stores it in the `<fullname>-postgresql-app` Secret). With the bundled `Cluster`, a `secretKeyRef` Secret also bootstraps the database: it must contain the keys `username` (equal to `postgres.username.value`) and `password`, so `key` must be `password`. See [Value shapes](#value-shapes) |
| postgres.sslMode | string | `""` | TLS mode of the database connection (`DB_SSL_MODE`), one of `disable`, `allow`, `prefer`, `require` and `verify-full`. Immich does not support `verify-ca`. Empty uses `verify-full` with the bundled cluster and `require` with an external database. Set `disable` for an external database without TLS |
| postgres.caSecretKeyRef | object | `{"key":"","name":""}` | Secret with the CA certificate (PEM) of the database server, as `name` and `key` (default `ca.crt`), passed to Immich with `NODE_EXTRA_CA_CERTS` for `verify-full`. Empty uses the CNPG CA Secret `<fullname>-postgresql-ca` with the bundled cluster; with an external database, `verify-full` without it needs a publicly trusted certificate |
| postgres.bootstrapSecretOverride | string | `""` | Name of an existing Secret with `username` and `password` keys, used to bootstrap the CNPG cluster and as `DB_PASSWORD`. Takes precedence over `password` |
| postgres.superuser | bool | `true` | Grant the database role superuser privileges (via CNPG declarative role management). Immich expects this: its built-in database backups use `pg_dumpall` and it updates the `vchord` extension and reindexes automatically after a `vchord` upgrade. Without it, run `ALTER EXTENSION vchord UPDATE` and the reindex manually after each upgrade |
| postgres.image.repository | string | `"ghcr.io/cloudnative-pg/postgresql"` | PostgreSQL image repository of the CNPG cluster instances |
| postgres.image.tag | string | `"18.7-standard-trixie"` | PostgreSQL image tag. Must start with the PostgreSQL major version (e.g. `18.7-standard-trixie`), which selects the matching `vchord` image and paths. Changing the major version triggers a CNPG major upgrade |
| postgres.vchord.enabled | bool | `true` | Inject the `vchord` extension via an ImageVolume extension. Disable only if `image` already ships `vchord` |
| postgres.vchord.repository | string | `"ghcr.io/tensorchord/vchord-scratch"` | `vchord` extension image repository. The tag is `pg<major>-v<version>` |
| postgres.vchord.version | string | `"1.1.1"` | `vchord` version. Immich accepts `>= 0.3, < 2.0` |
| postgres.extraExtensions | list | `[]` | Additional ImageVolume extensions in the CNPG `ExtensionConfiguration` format. See [CNPG docs](https://cloudnative-pg.io/docs/1.30/imagevolume_extensions) |
| postgres.extraSharedPreloadLibraries | list | `[]` | Additional shared preload libraries. `vchord.so` is always preloaded |
| postgres.postInitApplicationSQL | list | `["CREATE EXTENSION IF NOT EXISTS vector","CREATE EXTENSION IF NOT EXISTS vchord","CREATE EXTENSION IF NOT EXISTS cube","CREATE EXTENSION IF NOT EXISTS earthdistance"]` | SQL statements executed in the Immich database after the bootstrap (`bootstrap.initdb.postInitApplicationSQL`) |
| postgres.instances | int | `1` | Number of instances of the bundled `Cluster`. A PodDisruptionBudget is created if greater than 1 |
| postgres.parameters | object | `{}` | PostgreSQL parameters (`postgresql.parameters` of the Cluster), e.g. `max_connections: "200"` |
| postgres.initdb | object | `{}` | Additional fields of the CNPG `bootstrap.initdb` section, e.g. `localeCollate` or `localeCType`. `database`, `owner` and `secret` are set by the chart, `postInitApplicationSQL` by `postgres.postInitApplicationSQL` |
| postgres.resources | object | `{"limits":{"cpu":"1","memory":"2Gi"},"requests":{"cpu":"100m","memory":"2Gi"}}` | CPU and memory requests and limits of the PostgreSQL instances. Immich documents at least 2 GB of memory for PostgreSQL with limits; a small library used 0.5-0.8 GiB (measured with Docker). See [Value shapes](#value-shapes) |
| postgres.podSecurityContext | object | `{}` | Pod-level security context of the PostgreSQL instances. Empty applies the CloudNativePG defaults (UID/GID `26`). See [Value shapes](#value-shapes) |
| postgres.securityContext | object | `{}` | Container-level security context of the PostgreSQL instance container. Merged with the CloudNativePG defaults. See [Value shapes](#value-shapes) |
| postgres.nodeSelector | object | `{}` | Node selector for PostgreSQL instance scheduling. Merged into the CNPG `spec.affinity`; do not also set `affinity.nodeSelector` |
| postgres.tolerations | list | `[]` | Tolerations for PostgreSQL instance scheduling. Merged into the CNPG `spec.affinity`; do not also set `affinity.tolerations` |
| postgres.affinity | object | `{}` | Scheduling of the PostgreSQL instances in the CNPG `AffinityConfiguration` format (`enablePodAntiAffinity`, `topologyKey`, `nodeAffinity`, `additionalPodAntiAffinity`, ...). See the [CNPG docs](https://cloudnative-pg.io/docs/1.30/scheduling) |
| postgres.storage.storageClass | string | `""` | Storage class of the PostgreSQL PVCs. Empty uses the cluster's default StorageClass |
| postgres.storage.size | string | `"100Gi"` | Storage size of each instance of the bundled `Cluster` |
| postgres.backup.enabled | bool | `false` | Enable scheduled physical backups of the CNPG cluster (`ScheduledBackup`). Requires the [Barman Cloud Plugin](https://cloudnative-pg.io/plugin-barman-cloud/) for `method: plugin`, or CSI volume snapshots for `method: volumeSnapshot` |
| postgres.backup.method | string | `"plugin"` | Backup method: `plugin` (Barman Cloud Plugin, object storage) or `volumeSnapshot` (Kubernetes CSI volume snapshots) |
| postgres.backup.schedule | string | `"0 0 3 * * *"` | Backup schedule as a six-field cron expression including seconds (e.g. `0 0 3 * * *` = daily at 03:00) |
| postgres.backup.immediate | bool | `false` | Take a backup immediately when the `ScheduledBackup` is created |
| postgres.backup.target | string | `""` | Instance to back up from: `prefer-standby` or `primary`. Empty uses the CNPG default (`prefer-standby`) |
| postgres.backup.objectStore.create | bool | `true` | Create a Barman Cloud `ObjectStore` named `<fullname>-postgresql` from `configuration`. Set to `false` to reference an existing one via `name` |
| postgres.backup.objectStore.name | string | `""` | Name of an existing `ObjectStore`. Only used when `create` is `false` |
| postgres.backup.objectStore.configuration | object | `{}` | `ObjectStore` configuration (`destinationPath`, `endpointURL`, `s3Credentials`, `wal`, `data`, ...). See the [plugin docs](https://cloudnative-pg.io/plugin-barman-cloud/docs/object_stores/). When set, WAL archiving is enabled even with `method: volumeSnapshot` |
| postgres.backup.objectStore.retentionPolicy | string | `"30d"` | Recovery window of the backups in the `ObjectStore` (e.g. `30d`) |
| postgres.backup.objectStore.instanceSidecarConfiguration | object | `{"resources":{"limits":{"cpu":"1","memory":"512Mi"},"requests":{"cpu":"10m","memory":"128Mi"}}}` | Barman Cloud sidecar settings of the `ObjectStore`: `resources` and the other fields of the plugin's `instanceSidecarConfiguration`. The default resources are not measured: the plugin documents no numbers, so they are sized for reported backup peaks. An OOM-killed sidecar stops WAL archiving |
| postgres.backup.objectStore.serverName | string | `""` | Folder name of this cluster inside the object store. Defaults to the Cluster name. Must differ from `recovery.serverName` when restoring from the same object store |
| postgres.backup.volumeSnapshot | object | `{}` | CNPG `volumeSnapshot` backup configuration (e.g. `className`). Only used with `method: volumeSnapshot` |
| postgres.recovery.enabled | bool | `false` | Bootstrap the CNPG cluster from a backup instead of an empty database. Only applies when the Cluster is created |
| postgres.recovery.objectStoreName | string | `""` | Barman Cloud `ObjectStore` holding the backup. Defaults to the backup object store |
| postgres.recovery.serverName | string | `""` | Folder name of the source cluster inside the object store. Defaults to the Cluster name |
| postgres.recovery.volumeSnapshots | object | `{}` | Recover from CSI volume snapshots instead of an object store, in the CNPG `bootstrap.recovery.volumeSnapshots` format |
| postgres.recovery.recoveryTarget | object | `{}` | Point-in-time recovery target in the CNPG `recoveryTarget` format (e.g. `targetTime: "2026-01-01 00:00:00+00"`). Empty restores the latest state |
| postgres.podMonitor.enabled | bool | `false` | Create a Prometheus Operator PodMonitor for the PostgreSQL instances (replaces the deprecated CNPG `enablePodMonitor`) |
| postgres.podMonitor.labels | object | `{}` | Extra labels to add to the PodMonitor |

### Cache

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| redis.host | string | `""` | Host of the Redis-compatible server. Empty uses the bundled Valkey |
| redis.port | int | `6379` | Port of the Redis-compatible server |
| redis.dbindex | int | `0` | Database index of the Redis-compatible server |
| redis.username | object | not set | Redis user (`REDIS_USERNAME`). Not set uses the `default` user. The bundled Valkey only has the user `default` unless you add the user under `valkey.auth.aclUsers`. See [Value shapes](#value-shapes) |
| redis.password | object | generated | Redis password (`REDIS_PASSWORD`). The bundled Valkey reads the same Secret (`valkey.auth`) but is not restarted when it changes: after changing it, restart Valkey (`kubectl rollout restart deployment <release>-valkey`). Not generated for an external server (`host` set). A generated password is created once and kept; delete its Secret to rotate it, then restart Valkey. See [Value shapes](#value-shapes) |
| valkey.enabled | bool | `true` | Deploy the bundled Valkey subchart. If `false`, set `redis.host` |
| valkey.auth | object | on, `default` user with the key `password` of `<fullname>-valkey-password` | Valkey ACL authentication. The `default` user reads its password from the Secret of `redis.password`: `usersExistingSecret` (rendered with `tpl`) and `aclUsers.default.passwordKey` must name it. The default names the generated Secret `<fullname>-valkey-password` (key `password`); rendering fails with the values to set if they do not match `redis.password` |
| valkey.resources | object | `{"limits":{"cpu":"1","memory":"512Mi"},"requests":{"cpu":"50m","memory":"128Mi"}}` | CPU and memory requests and limits of the Valkey container. Idle Valkey used 16-17 MiB (measured with Docker); queues grow during a large first import, so raise the memory limit for big libraries. See [Value shapes](#value-shapes) |
| valkey.initResources | object | `{"limits":{"cpu":"1","memory":"32Mi"},"requests":{"cpu":"10m","memory":"16Mi"}}` | CPU and memory requests and limits of the Valkey init container. See [Value shapes](#value-shapes) |
| valkey.podSecurityContext | object | `{"fsGroup":1000,"runAsGroup":1000,"runAsNonRoot":true,"runAsUser":1000,"seccompProfile":{"type":"RuntimeDefault"}}` | Pod-level security context of Valkey. See [Value shapes](#value-shapes) |
| valkey.securityContext | object | `{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]},"readOnlyRootFilesystem":true,"runAsGroup":1000,"runAsNonRoot":true,"runAsUser":1000,"seccompProfile":{"type":"RuntimeDefault"}}` | Container-level security context of the Valkey container and its init container. See [Value shapes](#value-shapes) |

### Monitoring

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| serviceMonitor.enabled | bool | `false` | Specifies whether Prometheus Operator ServiceMonitors should be created for the server and microservices metrics. Requires `metrics.enabled` |
| serviceMonitor.annotations | object | `{}` | Annotations to add to the ServiceMonitors |
| serviceMonitor.labels | object | `{}` | Extra labels to add to the ServiceMonitors |
| serviceMonitor.interval | string | `"30s"` | Scrape interval |
| serviceMonitor.scrapeTimeout | string | `"10s"` | Scrape timeout |
| serviceMonitor.relabelings | list | `[]` | Relabeling rules applied to the targets before scraping, in the Prometheus Operator `relabelings` format |
| serviceMonitor.metricRelabelings | list | `[]` | Relabeling rules applied to the samples before ingestion, in the Prometheus Operator `metricRelabelings` format |

### Extras

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| extraManifests | list | `[]` | Extra Kubernetes manifests to deploy alongside the chart. Each entry is a string or a map and is rendered with `tpl` |

### Application

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| timezone | string | `"UTC"` | Time zone of all Immich workers (`TZ`), see the [tz database](https://en.wikipedia.org/wiki/List_of_tz_database_time_zones) |
| logLevel | string | `"log"` | Immich log level (`IMMICH_LOG_LEVEL`), one of `verbose`, `debug`, `log`, `warn` and `error` |
| metrics.enabled | bool | `false` | Expose Prometheus metrics: sets `IMMICH_TELEMETRY_INCLUDE=all`, opens the port `metrics-api` (8081) on the server Service and creates the Service `<fullname>-microservices` with the port `metrics-ms` (8082). See [Immich docs](https://docs.immich.app/features/monitoring/) |
| config.content | object | `{}` | Config file content as a YAML map (same structure as the Immich default config). When set, the file is mounted into the server and microservices workloads at `/config/immich.yaml` and `IMMICH_CONFIG_FILE` is set, which makes the admin settings UI read-only. Write sensitive values as `${UPPER_SNAKE_CASE}` placeholders (an entire YAML scalar, e.g. `clientSecret: ${OAUTH_CLIENT_SECRET}`) and provide them via `config.env` |
| config.env | object | `{}` | Values substituted for the `${TOKEN}` placeholders in `content` at pod start. Map of placeholder name to one value source: `secretKeyRef` or `configMapRef` (each with `name` and `key`, rendered with `tpl`), or `value` (plain text, rendered with `tpl` and stored in the chart-managed Secret `<fullname>-config-env`). Resolved values are written to an in-memory volume and never stored in a ConfigMap |
| config.initResources | object | `{"limits":{"cpu":"1","memory":"128Mi"},"requests":{"cpu":"10m","memory":"64Mi"}}` | CPU and memory requests and limits of the `config-init` container that renders the configuration file. Not measured: a Node script that writes one small file. See [Value shapes](#value-shapes) |

### Server

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| server.replicaCount | int | `1` | Number of server pod replicas. More than 1 needs `ReadWriteMany` media storage across nodes |
| server.strategy | object | `{}` | Deployment update strategy. Empty uses `RollingUpdate` |
| server.image.repository | string | `""` | Container image repository. Defaults to `image.repository` |
| server.image.tag | string | `""` | Image tag. Defaults to `image.tag` or the chart's `appVersion` |
| server.podAnnotations | object | `{}` | Annotations to add to the server pods |
| server.podLabels | object | `{}` | Labels to add to the server pods |
| server.podSecurityContext | object | `{"fsGroup":1000,"fsGroupChangePolicy":"OnRootMismatch"}` | Pod-level security context. See [Value shapes](#value-shapes) |
| server.securityContext | object | `{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]},"readOnlyRootFilesystem":true,"runAsGroup":1000,"runAsNonRoot":true,"runAsUser":1000,"seccompProfile":{"type":"RuntimeDefault"}}` | Container-level security context of the server and `config-init` containers. The root filesystem is read-only: the server writes to the media volume and to `/tmp`. See [Value shapes](#value-shapes) |
| server.service.type | string | `"ClusterIP"` | Kubernetes Service type |
| server.service.port | int | `2283` | Service port. The server also listens on it (`IMMICH_PORT`) |
| server.service.annotations | object | `{}` | Annotations to add to the Service |
| server.ingress.enabled | bool | `false` | Specifies whether an Ingress should be created |
| server.ingress.className | string | `""` | Ingress class name |
| server.ingress.annotations | object | `{}` | Annotations to add to the Ingress |
| server.ingress.hosts | list | `[{"host":"chart-example.local","paths":[{"path":"/","pathType":"ImplementationSpecific"}]}]` | Ingress hosts and their paths |
| server.ingress.tls | list | `[]` | Ingress TLS configuration |
| server.httpRoute.enabled | bool | `false` | Specifies whether a Gateway API HTTPRoute should be created |
| server.httpRoute.annotations | object | `{}` | Annotations to add to the HTTPRoute |
| server.httpRoute.parentRefs | list | `[{"name":"gateway","sectionName":"http"}]` | Gateways the HTTPRoute attaches to |
| server.httpRoute.hostnames | list | `["chart-example.local"]` | Hostnames the HTTPRoute matches. Each entry is rendered with `tpl` |
| server.httpRoute.rules | list | `[{"matches":[{"path":{"type":"PathPrefix","value":"/"}}]}]` | HTTPRoute rules, e.g. path matches and filters |
| server.trustedProxies | list | `[]` | IPs or CIDRs of trusted reverse proxies (`IMMICH_TRUSTED_PROXIES`), e.g. the pod CIDR of the ingress controller. Required for correct client IPs behind a proxy |
| server.resources | object | `{"limits":{"cpu":"2","memory":"2Gi"},"requests":{"cpu":"100m","memory":"512Mi"}}` | CPU and memory requests and limits of the container. Measured with Docker (2 CPUs): about 0.45 GiB idle, a peak of 0.55-0.6 GiB (cgroup `memory.peak`) while uploading 24 MP photos and a 4K video and serving a zip download, and up to 0.9 CPU while starting. Raise the memory limit for many parallel uploads or large downloads. See [Value shapes](#value-shapes) |
| server.startupProbe | object | `{"failureThreshold":30,"httpGet":{"path":"/api/server/ping","port":"http"},"periodSeconds":10,"timeoutSeconds":5}` | Startup probe configuration. `null` disables the probe. The first start and upgrades run database migrations. See [Value shapes](#value-shapes) |
| server.livenessProbe | object | `{"failureThreshold":3,"httpGet":{"path":"/api/server/ping","port":"http"},"periodSeconds":10,"timeoutSeconds":5}` | Liveness probe configuration. `null` disables the probe. See [Value shapes](#value-shapes) |
| server.readinessProbe | object | `{"failureThreshold":3,"httpGet":{"path":"/api/server/ping","port":"http"},"periodSeconds":10,"timeoutSeconds":5}` | Readiness probe configuration. `null` disables the probe. See [Value shapes](#value-shapes) |
| server.env | object | `{}` | Additional environment variables as a map of variable name to a value, or to a Kubernetes `valueFrom` object, e.g. `MY_SECRET: {secretKeyRef: {name: my-secret, key: my-key}}`. An entry replaces the chart's variable of the same name |
| server.envFrom | list | `[]` | Additional environment variables from ConfigMaps or Secrets, using the Kubernetes `envFrom` list syntax |
| server.volumes | list | `[]` | Additional volumes, using the Kubernetes `volumes` syntax, e.g. an external library |
| server.volumeMounts | list | `[]` | Additional volume mounts, using the Kubernetes `volumeMounts` syntax |
| server.nodeSelector | object | `{}` | Node labels for pod assignment |
| server.tolerations | list | `[]` | Tolerations for pod assignment |
| server.affinity | object | `{}` | Affinity rules for pod assignment |
| server.topologySpreadConstraints | list | `[]` | Topology spread constraints for pod assignment |
| server.priorityClassName | string | `""` | Priority class name of the pod |
| server.terminationGracePeriodSeconds | int | `30` | Seconds the pod gets to shut down before it is killed |
| server.initContainers | list | `[]` | Additional init containers, using the Kubernetes `initContainers` syntax. The list is rendered with `tpl`. They run after `config-init` |

### Microservices

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| microservices.replicaCount | int | `1` | Number of microservices pod replicas. Ignored when `autoscaling.enabled` is `true`. More than 1 needs `ReadWriteMany` media storage across nodes |
| microservices.strategy | object | `{}` | Deployment update strategy. Empty uses `RollingUpdate` |
| microservices.image.repository | string | `""` | Container image repository. Defaults to `image.repository` |
| microservices.image.tag | string | `""` | Image tag. Defaults to `image.tag` or the chart's `appVersion` |
| microservices.podAnnotations | object | `{}` | Annotations to add to the microservices pods |
| microservices.podLabels | object | `{}` | Labels to add to the microservices pods |
| microservices.podSecurityContext | object | `{"fsGroup":1000,"fsGroupChangePolicy":"OnRootMismatch"}` | Pod-level security context. See [Value shapes](#value-shapes) |
| microservices.securityContext | object | `{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]},"readOnlyRootFilesystem":true,"runAsGroup":1000,"runAsNonRoot":true,"runAsUser":1000,"seccompProfile":{"type":"RuntimeDefault"}}` | Container-level security context of the microservices and `config-init` containers. The root filesystem is read-only: the jobs (thumbnails, transcoding, database dumps) write to the media volume and to `/tmp`. See [Value shapes](#value-shapes) |
| microservices.service.annotations | object | `{}` | Annotations to add to the Service. The Service `<fullname>-microservices` exists only with `metrics.enabled` |
| microservices.resources | object | `{"limits":{"cpu":"2","memory":"3Gi"},"requests":{"cpu":"200m","memory":"768Mi"}}` | CPU and memory requests and limits of the container. Measured with Docker (2 CPUs): about 0.5-0.65 GiB idle and a peak of 1.4-1.6 GiB (cgroup `memory.peak`) while transcoding one 20 s 4K H.264 video, with the CPU at the limit. Transcoding uses every CPU it gets: raise the CPU limit for faster jobs and the memory limit for parallel transcodes or larger videos. See [Value shapes](#value-shapes) |
| microservices.startupProbe | object | `null` | Startup probe configuration. `null` disables the probe. The microservices worker has no endpoint to probe, so the default is `null`; a crashed worker exits and the pod restarts. See [Value shapes](#value-shapes) |
| microservices.livenessProbe | object | `null` | Liveness probe configuration. `null` disables the probe. The microservices worker has no endpoint to probe, so the default is `null`; a crashed worker exits and the pod restarts. See [Value shapes](#value-shapes) |
| microservices.readinessProbe | object | `null` | Readiness probe configuration. `null` disables the probe. The microservices worker has no endpoint to probe and receives no traffic, so the default is `null`. See [Value shapes](#value-shapes) |
| microservices.autoscaling.enabled | bool | `false` | Specifies whether a Horizontal Pod Autoscaler should be created. Every replica mounts the media volume, so replicas on several nodes need `ReadWriteMany` media storage. See [Immich docs](https://docs.immich.app/guides/scaling-immich) |
| microservices.autoscaling.minReplicas | int | `1` | Minimum number of replicas |
| microservices.autoscaling.maxReplicas | int | `5` | Maximum number of replicas |
| microservices.autoscaling.targetCPUUtilizationPercentage | int | `80` | Target average CPU utilization in percent |
| microservices.autoscaling.targetMemoryUtilizationPercentage | string | `""` | Target average memory utilization in percent. Empty disables it |
| microservices.autoscaling.behavior | object | `{}` | Scaling behavior of the Horizontal Pod Autoscaler. See [Kubernetes docs](https://kubernetes.io/docs/tasks/run-application/horizontal-pod-autoscale/#configurable-scaling-behavior) |
| microservices.env | object | `{}` | Additional environment variables as a map of variable name to a value, or to a Kubernetes `valueFrom` object, e.g. `MY_SECRET: {secretKeyRef: {name: my-secret, key: my-key}}`. An entry replaces the chart's variable of the same name |
| microservices.envFrom | list | `[]` | Additional environment variables from ConfigMaps or Secrets, using the Kubernetes `envFrom` list syntax |
| microservices.tmpSizeLimit | string | `"512Mi"` | Size limit of the `emptyDir` mounted at `/tmp`. Empty for no limit. Immich writes temporary files there while it saves JPEG previews and full-size images of HDR photos (up to about 35 MB for a noisy 24 MP photo at quality 80), and the pod is evicted if they grow beyond the limit. Raise it for a high thumbnail concurrency or very large photos |
| microservices.volumes | list | `[]` | Additional volumes, using the Kubernetes `volumes` syntax, e.g. an external library or host devices |
| microservices.volumeMounts | list | `[]` | Additional volume mounts, using the Kubernetes `volumeMounts` syntax |
| microservices.nodeSelector | object | `{}` | Node labels for pod assignment |
| microservices.tolerations | list | `[]` | Tolerations for pod assignment |
| microservices.affinity | object | `{}` | Affinity rules for pod assignment |
| microservices.topologySpreadConstraints | list | `[]` | Topology spread constraints for pod assignment |
| microservices.priorityClassName | string | `""` | Priority class name of the pod |
| microservices.terminationGracePeriodSeconds | int | `30` | Seconds the pod gets to shut down before it is killed |
| microservices.runtimeClassName | string | `""` | RuntimeClass of the pod, e.g. `nvidia` for hardware transcoding with the NVIDIA Container Toolkit. Empty uses the cluster default |
| microservices.initContainers | list | `[]` | Additional init containers, using the Kubernetes `initContainers` syntax. The list is rendered with `tpl`. They run after `config-init` |

### Machine learning

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| machineLearning.enabled | bool | `true` | Deploy the machine-learning workload. If `false`, Immich runs without smart search, face recognition and OCR |
| machineLearning.replicaCount | int | `1` | Number of machine-learning pod replicas. Ignored when `autoscaling.enabled` is `true` |
| machineLearning.strategy | object | `{}` | Deployment update strategy. Empty uses `RollingUpdate` |
| machineLearning.image.repository | string | `"ghcr.io/immich-app/immich-machine-learning"` | Container image repository |
| machineLearning.image.tag | string | `""` | Image tag. Defaults to the chart's `appVersion` if not set |
| machineLearning.image.tagSuffix | string | `""` | Hardware-acceleration tag suffix appended to the image tag, e.g. `-cuda`, `-rocm`, `-openvino`, `-armnn` or `-rknn` |
| machineLearning.podAnnotations | object | `{}` | Annotations to add to the machine-learning pods |
| machineLearning.podLabels | object | `{}` | Labels to add to the machine-learning pods |
| machineLearning.podSecurityContext | object | `{"fsGroup":1000,"fsGroupChangePolicy":"OnRootMismatch"}` | Pod-level security context. See [Value shapes](#value-shapes) |
| machineLearning.securityContext | object | `{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]},"readOnlyRootFilesystem":true,"runAsGroup":1000,"runAsNonRoot":true,"runAsUser":1000,"seccompProfile":{"type":"RuntimeDefault"}}` | Container-level security context. The root filesystem is read-only: machine learning writes to the model cache (`/cache`) and to `/tmp`. The CPU image was measured; the hardware-accelerated images may need more. See [Value shapes](#value-shapes) |
| machineLearning.service.port | int | `3003` | Service port. Machine learning also listens on it (`IMMICH_PORT`) |
| machineLearning.service.annotations | object | `{}` | Annotations to add to the Service |
| machineLearning.resources | object | `{"limits":{"cpu":"2","memory":"3Gi"},"requests":{"cpu":"250m","memory":"1Gi"}}` | CPU and memory requests and limits of the container. Measured with Docker (2 CPUs): about 0.2-0.3 GiB idle and 1.2-2 GiB while the three default models (CLIP ViT-B-32, buffalo_l, PP-OCRv5) are loaded at once, with the CPU at the limit; the first download adds about 2 GiB of reclaimable page cache. The CPU limit also sets `MACHINE_LEARNING_REQUEST_THREADS`. Raise the memory limit for larger models or `MACHINE_LEARNING_WORKERS` above 1. See [Value shapes](#value-shapes) |
| machineLearning.startupProbe | object | `{"failureThreshold":30,"httpGet":{"path":"/ping","port":"http"},"periodSeconds":10,"timeoutSeconds":5}` | Startup probe configuration. `null` disables the probe. Preloaded models (`MACHINE_LEARNING_PRELOAD__*`) are downloaded at start. See [Value shapes](#value-shapes) |
| machineLearning.livenessProbe | object | `{"failureThreshold":3,"httpGet":{"path":"/ping","port":"http"},"periodSeconds":10,"timeoutSeconds":5}` | Liveness probe configuration. `null` disables the probe. See [Value shapes](#value-shapes) |
| machineLearning.readinessProbe | object | `{"failureThreshold":3,"httpGet":{"path":"/ping","port":"http"},"periodSeconds":10,"timeoutSeconds":5}` | Readiness probe configuration. `null` disables the probe. See [Value shapes](#value-shapes) |
| machineLearning.autoscaling.enabled | bool | `false` | Specifies whether a Horizontal Pod Autoscaler should be created. Replicas on different nodes need `persistence.modelCache.enabled: false` or `ReadWriteMany` storage |
| machineLearning.autoscaling.minReplicas | int | `1` | Minimum number of replicas |
| machineLearning.autoscaling.maxReplicas | int | `5` | Maximum number of replicas |
| machineLearning.autoscaling.targetCPUUtilizationPercentage | int | `80` | Target average CPU utilization in percent |
| machineLearning.autoscaling.targetMemoryUtilizationPercentage | string | `""` | Target average memory utilization in percent. Empty disables it. Not recommended: loaded models stay in memory until their TTL expires |
| machineLearning.autoscaling.behavior | object | `{"scaleDown":{"stabilizationWindowSeconds":600}}` | Scaling behavior of the Horizontal Pod Autoscaler. The default delays scale-down by 10 minutes so replicas are not removed between job bursts. See [Kubernetes docs](https://kubernetes.io/docs/tasks/run-application/horizontal-pod-autoscale/#configurable-scaling-behavior) |
| machineLearning.podDisruptionBudget.enabled | bool | `false` | Specifies whether a PodDisruptionBudget should be created |
| machineLearning.podDisruptionBudget.maxUnavailable | int | `1` | Maximum number of unavailable pods during voluntary disruptions |
| machineLearning.env | object | `{}` | Additional environment variables as a map of variable name to a value, or to a Kubernetes `valueFrom` object, e.g. `MY_SECRET: {secretKeyRef: {name: my-secret, key: my-key}}`. An entry replaces the chart's variable of the same name. Device and tuning settings such as `MACHINE_LEARNING_WORKERS` belong here |
| machineLearning.envFrom | list | `[]` | Additional environment variables from ConfigMaps or Secrets, using the Kubernetes `envFrom` list syntax |
| machineLearning.volumes | list | `[]` | Additional volumes, using the Kubernetes `volumes` syntax, e.g. host devices |
| machineLearning.volumeMounts | list | `[]` | Additional volume mounts, using the Kubernetes `volumeMounts` syntax |
| machineLearning.nodeSelector | object | `{}` | Node labels for pod assignment |
| machineLearning.tolerations | list | `[]` | Tolerations for pod assignment |
| machineLearning.affinity | object | `{}` | Affinity rules for pod assignment |
| machineLearning.topologySpreadConstraints | list | `[]` | Topology spread constraints for pod assignment, e.g. to spread replicas across nodes |
| machineLearning.priorityClassName | string | `""` | Priority class name of the pod |
| machineLearning.terminationGracePeriodSeconds | int | `30` | Seconds the pod gets to shut down before it is killed |
| machineLearning.runtimeClassName | string | `""` | RuntimeClass of the pod, e.g. `nvidia` for the CUDA image with the NVIDIA Container Toolkit. Empty uses the cluster default |
| machineLearning.initContainers | list | `[]` | Additional init containers, using the Kubernetes `initContainers` syntax. The list is rendered with `tpl` |

### Optimizer

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| optimizer | object | see the rows below | Configuration of the bundled [immich-optimizer chart](https://github.com/walnuss0815/helm-charts/tree/main/charts/immich-optimizer), which converts photos and videos on their way to Immich. Every key of that chart is accepted here and validated by its schema, e.g. `optimizer.modes`, `optimizer.immich.apiKeys`, `optimizer.ingress` and `optimizer.httpRoute` (see the optimizer chart's Value shapes and [Upload optimizer](#upload-optimizer)) |
| optimizer.enabled | bool | `false` | Deploy the bundled optimizer subchart in front of the server |
| optimizer.immich.url | string | `"http://{{ if contains \"immich\" .Release.Name }}{{ .Release.Name }}{{ else }}{{ .Release.Name }}-immich{{ end }}:2283"` | URL of the Immich server, rendered with `tpl` and exposed as `IO_IMMICH_URL`. The default is the Service of the server. The expression is rendered by the subchart and cannot see `nameOverride`, `fullnameOverride` or `server.service.port`: if one of them is set, set this key to the URL of the Service (rendering fails otherwise) |

## Upgrading to v2.0.0

Before upgrading, keep the media volume and the database. `persistence.media.keep` and `postgres.keep` were `true` by default and set `helm.sh/resource-policy: keep` on the media PVC and on the CloudNativePG `Cluster`. Both keys are removed, so the next upgrade drops the annotations, and `helm uninstall` (or a GitOps prune) would delete the photos, the database and its PVCs. To keep the old behaviour, set both in your values before you upgrade (the model cache had no keep annotation; add it if you want to keep the downloaded models):

```yaml
persistence:
  media:
    annotations:
      helm.sh/resource-policy: keep
postgres:
  annotations:
    helm.sh/resource-policy: keep
```

The `Cluster` spec changes (resources, roles), so CloudNativePG restarts the database instance once: with `postgres.instances: 1` the database is unavailable for a short time. Take a backup first if the data matters.

| Old key | New key |
|---------|---------|
| `server.extraEnv`, `microservices.extraEnv`, `machineLearning.extraEnv` | `<component>.env` |
| `server.extraEnvFrom`, `microservices.extraEnvFrom`, `machineLearning.extraEnvFrom` (map of `valueFrom`) | `<component>.env` (a map value is a `valueFrom` object) |
| `server.extraVolumes`, `microservices.extraVolumes`, `machineLearning.extraVolumes` | `<component>.volumes` |
| `server.extraVolumeMounts`, `microservices.extraVolumeMounts`, `machineLearning.extraVolumeMounts` | `<component>.volumeMounts` |
| `postgres.user: immich` | `postgres.username.value: immich` (a secret setting; with the bundled `Cluster` only `value`) |
| `postgres.keep: true` | `postgres.annotations: {helm.sh/resource-policy: keep}` |
| `postgres.monitoring.enablePodMonitor` | `postgres.podMonitor.enabled` |
| `persistence.media.keep: true` | `persistence.media.annotations: {helm.sh/resource-policy: keep}` |
| `persistence.modelCache.type: pvc` / `emptyDir` | `persistence.modelCache.enabled: true` / `false` |
| `monitoring.enabled` | `metrics.enabled` |
| `monitoring.serviceMonitors.enabled`, `monitoring.interval`, `monitoring.scrapeTimeout`, `monitoring.annotations`, `monitoring.labels` | `serviceMonitor.enabled`, `.interval`, `.scrapeTimeout`, `.annotations`, `.labels` |
| `monitoring.namespaceSelector`, `monitoring.honorLabels`, `monitoring.apiMetricsPort`, `monitoring.microservicesMetricsPort` | removed: the ServiceMonitors select their own namespace, `honorLabels` is always `true`, the ports are 8081 and 8082 |
| `microservices.service.enabled` | removed: the microservices Service exists with `metrics.enabled` |
| `redis.username: <user>` | `redis.username.value: <user>` (a secret setting) |
| `upload-optimizer.*` | removed, see below |

The values are now validated by `values.schema.json`: rendering fails for removed keys such as `persistence.media.keep`, for the keys removed in v1 (`jwtSecret`, `server.transcodingDevice`, `postgres.extensions`, `postgres.sharedPreloadLibraries`, `postgres.backup.barmanObjectStore`), for unknown keys and for wrong types, for example `postgres.username: immich` (use `postgres.username.value`). Quote numbers in string fields, e.g. a secret `value: "12345"`. Values under `valkey` go to the subchart unchecked. The PVC names `<fullname>-media` and `<fullname>-machine-learning-cache` with their sizes and access modes, the Secret names `<fullname>-postgresql-credentials` (still of type `Opaque`) and `<fullname>-redis-password`, the Service names, the `Cluster` name `<fullname>-postgresql` and `postgres.storage.size` are unchanged. Names of resources new in this version: `<fullname>-valkey-password` (`Password`, `ExternalSecret` and the generated Secret) and `<fullname>-config-env` (Secret with the `config.env` values).

**The upload optimizer is removed.** The `immich-upload-optimizer` subchart (`upload-optimizer.enabled`) is no longer bundled; its upstream project is retired. If you used it, deploy the [immich-upload-optimizer chart](https://github.com/walnuss0815/helm-charts/tree/main/charts/immich-upload-optimizer) (or its successor immich-optimizer) as its own release in front of Immich, with the values your `upload-optimizer` block had (immich-upload-optimizer v2 renamed some of them, see its [Upgrading to v2.0.0](https://github.com/walnuss0815/helm-charts/tree/main/charts/immich-upload-optimizer#upgrading-to-v200)), and `upstream` set to the server Service, e.g. `http://<fullname>:2283`. Point your Ingress or HTTPRoute at it as before.

Behaviour changes:

- **Valkey uses a password.** `valkey.auth.enabled` is `true` and `redis.password.generate` is `true`: the External Secrets Operator generates the password (see [Prerequisites](#prerequisites) and [Redis](#redis)). Valkey and all Immich pods restart; queued jobs in the non-persistent Valkey are lost and are queued again by the nightly jobs. If you set `redis.password` before, also set `valkey.auth.usersExistingSecret` and `passwordKey` as rendering asks. To keep Valkey without a password, set `valkey.auth.enabled: false` and `redis.password.generate: false`.
- `redis.host` set together with `valkey.enabled: true` fails rendering: set `valkey.enabled: false` (the bundled Valkey is not used with an external Redis).
- **Database TLS.** `postgres.sslMode` empty means `verify-full` with the bundled `Cluster` (the CNPG CA is mounted and passed with `NODE_EXTRA_CA_CERTS`) and `require` with an external database. Before, empty meant no TLS settings. An external database without TLS needs `postgres.sslMode: disable`. `verify-ca` fails rendering (see [TLS](#tls)).
- `DB_USERNAME` comes from a Secret instead of the ConfigMap: with the bundled `Cluster` from the Secret the password comes from, with an external database from `postgres.username` (stored in `<fullname>-postgresql-credentials` for a `value`).
- The root filesystem of every container is read-only. `/tmp` is an `emptyDir`, limited to `64Mi` for the server and machine learning and to the new key `microservices.tmpSizeLimit` (default `512Mi`) for microservices.
- Resources: CPU limits on every container (server, microservices and machine learning `2`, `config-init`, the test pod and Valkey `1`, the PostgreSQL instances `1`). Memory: microservices request `768Mi`, limit `3Gi` (was `512Mi`/`2Gi`); the PostgreSQL instances request and limit `2Gi` (was `256Mi`/`2Gi`); Valkey request `128Mi` (was `64Mi`), and its init container has resources. The Barman Cloud sidecar has default resources (`postgres.backup.objectStore.instanceSidecarConfiguration.resources`). The default limits need nodes that can fit them.
- `MACHINE_LEARNING_REQUEST_THREADS` follows the CPU limit of machine learning (it used every CPU of the node).
- Machine learning listens on `machineLearning.service.port` (`IMMICH_PORT`). Before, it always listened on `3003`, so another port broke the probes and the Service.
- Probes: `null` (not `{}`) disables a probe; the microservices probes default to `null`; the `startupProbe` replaces `initialDelaySeconds`, which is gone from the liveness and readiness probes.
- Pods set `automountServiceAccountToken` from `serviceAccount.automount` (default `false`). With `serviceAccount.create: false` the pods no longer mount the token of the `default` service account.
- `config.env` values are stored in the Secret `<fullname>-config-env` instead of the pod spec; a `secretKeyRef` or `configMapRef` with `name` but no `key` fails rendering.
- `persistence.*.existingClaim` and `server.httpRoute.hostnames` are rendered with `tpl`.
- The PodMonitor of the database is named `<fullname>-postgresql` (was `<fullname>-postgresql-metrics`).
- The pod annotation `checksum/immich-secrets` is renamed `checksum/secret` (one restart). `managed.roles` of the `Cluster` renders `connectionLimit` and `inherit` (no change in the database).
- The test pod uses `busybox` `1.38.0` with resource limits and a read-only root filesystem.
- New keys: per component `env`, `envFrom`, `volumes`, `volumeMounts`, `initContainers`, `priorityClassName`, `terminationGracePeriodSeconds`; `microservices.runtimeClassName`, `machineLearning.runtimeClassName`, `machineLearning.service.annotations`, `persistence.*.labels`, `persistence.modelCache.accessModes` and `sizeLimit` (was `persistence.modelCache.sizeLimit` with `type: emptyDir`), `postgres.inheritedMetadata`, `postgres.caSecretKeyRef`, `postgres.parameters`, `postgres.initdb`, `postgres.podMonitor.labels`, `serviceMonitor.relabelings` and `metricRelabelings`, `valkey.initResources`, `valkey.podSecurityContext`, `valkey.securityContext`.

## Upgrading to v1.0.0

Removed or renamed values fail rendering instead of being ignored.

- `jwtSecret` and `server.transcodingDevice` were removed; Immich reads neither. Configure hardware transcoding via `ffmpeg.accel` (admin UI or `config.content`).
- `IMMICH_CONFIG_FILE` is only set when `config.content` is not empty, so the admin settings UI is editable again by default.
- `postgres.image.tag` now pins the CNPG image (PostgreSQL 18 by default). If your cluster runs another major version, set the tag to that version first; otherwise CloudNativePG performs a major upgrade.
- `postgres.extensions`/`postgres.sharedPreloadLibraries` were replaced by `postgres.vchord`, `postgres.extraExtensions` and `postgres.extraSharedPreloadLibraries`.
- The database role is a superuser by default (`postgres.superuser`).
- `postgres.backup.barmanObjectStore`/`retentionPolicy` were replaced by `postgres.backup.objectStore` (Barman Cloud Plugin).
- `persistence.modelCache.enabled`/`accessModes` were replaced by `persistence.modelCache.type` (`pvc` with `ReadWriteMany`, or `emptyDir`). The model cache PVC is recreated as `<fullname>-machine-learning-cache`; models are downloaded once again.

----------------------------------------------
Autogenerated from chart metadata using [helm-docs v1.16.1](https://github.com/norwoodj/helm-docs/releases/v1.16.1)
