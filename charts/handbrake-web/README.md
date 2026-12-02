# handbrake-web

![Version: 2.0.0](https://img.shields.io/badge/Version-2.0.0-informational?style=flat-square) ![Type: application](https://img.shields.io/badge/Type-application-informational?style=flat-square) ![AppVersion: 0.8.1](https://img.shields.io/badge/AppVersion-0.8.1-informational?style=flat-square)

A Helm chart for HandBrake Web

## Maintainers

| Name | Email | Url |
| ---- | ------ | --- |
| walnuss0815 | <walnuss0815@gmail.com> | <https://github.com/walnuss0815> |

## Requirements

| Repository | Name | Version |
|------------|------|---------|
| https://walnuss0815.github.io/helm-charts | webdav | 2.0.0 |

## Upgrading to v2.0.0

The bundled webdav subchart moves to 2.x.

| Old key | New key |
|---------|---------|
| `webdav.persistence.data.claimName` | `webdav.persistence.data.existingClaim` |

Rendering fails if the old key is set. Only values that override the key (e.g. together with `fullnameOverride`) need to be renamed; the default still mounts the `video` PVC of this chart. Behaviour changes in the webdav subchart:

- `webdav.user.username.value` and `webdav.user.password.value` are stored in the Secret `<release>-webdav` and referenced through `secretKeyRef`, no longer written into the pod spec. A `secretKeyRef.name` without `key` fails rendering.
- `webdav.serviceAccount.automount` is now `false`, and `webdav.resources` has default requests and a memory limit.

See the webdav chart's own upgrade note for details.

## Values

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| imagePullSecrets | list | `[]` | Image pull secrets for private registries |
| nameOverride | string | `""` | Override the name of the chart |
| fullnameOverride | string | `""` | Override the fullname of the chart |
| serviceAccount | object | `{"annotations":{},"automount":true,"create":true,"name":""}` | Service account configuration |
| serviceAccount.create | bool | `true` | Specifies whether a service account should be created |
| serviceAccount.automount | bool | `true` | Automatically mount a ServiceAccount's API credentials |
| serviceAccount.annotations | object | `{}` | Annotations to add to the service account |
| serviceAccount.name | string | `""` | The name of the service account to use (if not set and create is true, a name is generated using the fullname template) |
| ingress | object | `{"annotations":{},"className":"","enabled":false,"hosts":[{"host":"chart-example.local","paths":[{"path":"/","pathType":"ImplementationSpecific"}]}],"tls":[]}` | Ingress configuration for the server component |
| ingress.enabled | bool | `false` | Enable ingress |
| ingress.className | string | `""` | Ingress class name |
| ingress.annotations | object | `{}` | Ingress annotations |
| ingress.hosts | list | `[{"host":"chart-example.local","paths":[{"path":"/","pathType":"ImplementationSpecific"}]}]` | Ingress hosts configuration |
| ingress.tls | list | `[]` | TLS configuration |
| httpRoute | object | `{"annotations":{},"enabled":false,"hostnames":["chart-example.local"],"parentRefs":[{"name":"gateway","sectionName":"http"}],"rules":[{"matches":[{"path":{"type":"PathPrefix","value":"/"}}]}]}` | Expose the server component via gateway-api HTTPRoute Requires Gateway API resources and suitable controller installed within the cluster (see: https://gateway-api.sigs.k8s.io/guides/) |
| httpRoute.enabled | bool | `false` | HTTPRoute enabled |
| httpRoute.annotations | object | `{}` | HTTPRoute annotations |
| httpRoute.parentRefs | list | `[{"name":"gateway","sectionName":"http"}]` | Which Gateways this Route is attached to |
| httpRoute.hostnames | list | `["chart-example.local"]` | Hostnames matching HTTP header |
| httpRoute.rules | list | `[{"matches":[{"path":{"type":"PathPrefix","value":"/"}}]}]` | List of rules and filters applied |
| extraManifests | list | `[]` | Extra Kubernetes manifests to deploy alongside the chart. Each entry is a string or a map and is rendered with `tpl` |
| persistence | object | `{"data":{"accessModes":["ReadWriteOnce"],"annotations":{},"keep":true,"mountPath":"/data","size":"1Gi","storageClass":""},"video":{"accessModes":["ReadWriteMany"],"annotations":{},"keep":true,"mountPath":"/video","size":"16Gi","storageClass":""}}` | Persistence configuration. The server mounts every volume; the worker and the optional webdav subchart mount only `video` |
| persistence.data | object | `{"accessModes":["ReadWriteOnce"],"annotations":{},"keep":true,"mountPath":"/data","size":"1Gi","storageClass":""}` | Config/data directory persistence configuration |
| persistence.data.keep | bool | `true` | Keep the data PVC when the release is uninstalled or the Argo CD Application is deleted (`helm.sh/resource-policy: keep`). It holds the application configuration and state. Delete it manually with `kubectl delete pvc <fullname>-data` |
| persistence.data.annotations | object | `{}` | Annotations for the data PVC |
| persistence.data.storageClass | string | `""` | Storage class for the data PVC. Empty uses the cluster's default StorageClass; `-` sets `storageClassName: ""`, which disables dynamic provisioning |
| persistence.data.size | string | `"1Gi"` | Size of the data PVC |
| persistence.data.mountPath | string | `"/data"` | Mount path for this volume within the server container |
| persistence.data.accessModes | list | `["ReadWriteOnce"]` | Access modes for the data PVC |
| persistence.video | object | `{"accessModes":["ReadWriteMany"],"annotations":{},"keep":true,"mountPath":"/video","size":"16Gi","storageClass":""}` | Video library persistence configuration |
| persistence.video.keep | bool | `true` | Keep the video PVC when the release is uninstalled or the Argo CD Application is deleted (`helm.sh/resource-policy: keep`). It holds the video library; the optional webdav subchart mounts the same PVC. Delete it manually with `kubectl delete pvc <fullname>-video` |
| persistence.video.annotations | object | `{}` | Annotations for the video PVC |
| persistence.video.storageClass | string | `""` | Storage class for the video PVC. Empty uses the cluster's default StorageClass; `-` sets `storageClassName: ""`, which disables dynamic provisioning |
| persistence.video.size | string | `"16Gi"` | Size of the video PVC |
| persistence.video.mountPath | string | `"/video"` | Mount path for this volume within the server/worker containers |
| persistence.video.accessModes | list | `["ReadWriteMany"]` | Access modes for the video PVC. Defaults to `ReadWriteMany` because the server, worker, and the optional webdav subchart all mount this PVC concurrently. Most default/local-path StorageClasses (including `kind`'s) only support `ReadWriteOnce` - make sure your StorageClass actually supports RWX before relying on this default, or override it if server/worker/webdav never run on different nodes at once. |
| server | object | `{"affinity":{},"image":{"pullPolicy":"IfNotPresent","repository":"ghcr.io/thenickoftime/handbrake-web-server","tag":""},"livenessProbe":{"httpGet":{"path":"/","port":"http"},"initialDelaySeconds":10},"nodeSelector":{},"podAnnotations":{},"podLabels":{},"podSecurityContext":{"fsGroup":1000,"fsGroupChangePolicy":"OnRootMismatch"},"readinessProbe":{"httpGet":{"path":"/","port":"http"},"initialDelaySeconds":10},"replicaCount":1,"resources":{},"securityContext":{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]},"readOnlyRootFilesystem":true,"runAsGroup":1000,"runAsNonRoot":true,"runAsUser":1000,"seccompProfile":{"type":"RuntimeDefault"}},"service":{"port":9999,"type":"ClusterIP"},"tolerations":[]}` | Server workload configuration |
| server.replicaCount | int | `1` | Number of replicas for the server deployment |
| server.image | object | `{"pullPolicy":"IfNotPresent","repository":"ghcr.io/thenickoftime/handbrake-web-server","tag":""}` | Container image configuration |
| server.image.repository | string | `"ghcr.io/thenickoftime/handbrake-web-server"` | Container image repository |
| server.image.pullPolicy | string | `"IfNotPresent"` | Image pull policy |
| server.image.tag | string | `""` | Image tag. Defaults to the chart's `appVersion` if not set |
| server.podAnnotations | object | `{}` | Annotations to add to the server pod |
| server.podLabels | object | `{}` | Labels to add to the server pod |
| server.podSecurityContext | object | `{"fsGroup":1000,"fsGroupChangePolicy":"OnRootMismatch"}` | Pod security context configuration |
| server.securityContext | object | `{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]},"readOnlyRootFilesystem":true,"runAsGroup":1000,"runAsNonRoot":true,"runAsUser":1000,"seccompProfile":{"type":"RuntimeDefault"}}` | Container security context configuration |
| server.service | object | `{"port":9999,"type":"ClusterIP"}` | Service configuration |
| server.service.type | string | `"ClusterIP"` | Service type (ClusterIP, NodePort, LoadBalancer) |
| server.service.port | int | `9999` | Service port |
| server.resources | object | `{}` | Resource limits and requests for the server container |
| server.livenessProbe | object | `{"httpGet":{"path":"/","port":"http"},"initialDelaySeconds":10}` | Liveness probe configuration |
| server.readinessProbe | object | `{"httpGet":{"path":"/","port":"http"},"initialDelaySeconds":10}` | Readiness probe configuration |
| server.nodeSelector | object | `{}` | Node selector for server pod assignment |
| server.tolerations | list | `[]` | Tolerations for server pod assignment |
| server.affinity | object | `{}` | Affinity rules for server pod assignment |
| worker | object | `{"affinity":{},"image":{"pullPolicy":"IfNotPresent","repository":"ghcr.io/thenickoftime/handbrake-web-worker","tag":""},"livenessProbe":{},"nodeSelector":{},"podAnnotations":{},"podLabels":{},"podSecurityContext":{"fsGroup":1000,"fsGroupChangePolicy":"OnRootMismatch"},"readinessProbe":{},"replicaCount":1,"resources":{},"securityContext":{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]},"readOnlyRootFilesystem":true,"runAsGroup":1000,"runAsNonRoot":true,"runAsUser":1000,"seccompProfile":{"type":"RuntimeDefault"}},"terminationGracePeriodSeconds":300,"tolerations":[]}` | Worker workload configuration |
| worker.replicaCount | int | `1` | Number of replicas for the worker deployment |
| worker.terminationGracePeriodSeconds | int | `300` | Grace period (in seconds) given to the worker to finish an in-progress transcode before it is forcibly killed on termination (rolling updates, node drains, etc.). The Kubernetes default of 30s is very likely too short for a video transcode to finish or checkpoint. |
| worker.image | object | `{"pullPolicy":"IfNotPresent","repository":"ghcr.io/thenickoftime/handbrake-web-worker","tag":""}` | Container image configuration |
| worker.image.repository | string | `"ghcr.io/thenickoftime/handbrake-web-worker"` | Container image repository |
| worker.image.pullPolicy | string | `"IfNotPresent"` | Image pull policy |
| worker.image.tag | string | `""` | Image tag. Defaults to the chart's `appVersion` if not set |
| worker.podAnnotations | object | `{}` | Annotations to add to the worker pod |
| worker.podLabels | object | `{}` | Labels to add to the worker pod |
| worker.podSecurityContext | object | `{"fsGroup":1000,"fsGroupChangePolicy":"OnRootMismatch"}` | Pod security context configuration |
| worker.securityContext | object | `{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]},"readOnlyRootFilesystem":true,"runAsGroup":1000,"runAsNonRoot":true,"runAsUser":1000,"seccompProfile":{"type":"RuntimeDefault"}}` | Container security context configuration |
| worker.resources | object | `{}` | Resource limits and requests for the worker container |
| worker.livenessProbe | object | `{}` | Liveness probe configuration (disabled by default) |
| worker.readinessProbe | object | `{}` | Readiness probe configuration (disabled by default) |
| worker.nodeSelector | object | `{}` | Node selector for worker pod assignment |
| worker.tolerations | list | `[]` | Tolerations for worker pod assignment |
| worker.affinity | object | `{}` | Affinity rules for worker pod assignment |
| webdav | object | `{"enabled":true,"persistence":{"data":{"existingClaim":"{{ if contains \"handbrake-web\" .Release.Name }}{{ .Release.Name }}{{ else }}{{ .Release.Name }}-handbrake-web{{ end }}-video"}}}` | webdav subchart configuration, exposing the shared video library over WebDAV. See [webdav chart](../webdav) for all available options |
| webdav.enabled | bool | `true` | Enable the bundled webdav subchart |
| webdav.persistence | object | `{"data":{"existingClaim":"{{ if contains \"handbrake-web\" .Release.Name }}{{ .Release.Name }}{{ else }}{{ .Release.Name }}-handbrake-web{{ end }}-video"}}` | Persistence configuration passed to the webdav subchart |
| webdav.persistence.data.existingClaim | string | `"{{ if contains \"handbrake-web\" .Release.Name }}{{ .Release.Name }}{{ else }}{{ .Release.Name }}-handbrake-web{{ end }}-video"` | Name of the existing `video` PVC (created by this chart) to mount into webdav |
