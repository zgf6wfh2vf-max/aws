{{/*
Shared template snippets used by every file in this folder.

The name for every object: release name plus chart name. Kubernetes names
are limited to 63 characters, so it is cut to fit.
*/}}
{{- define "hello.fullname" -}}
{{- printf "%s-%s" .Release.Name .Chart.Name | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/*
Labels on every object. The Service, PodDisruptionBudget and NetworkPolicy
also use them to select the pods. The instance label keeps two releases of
the chart apart.
*/}}
{{- define "hello.labels" -}}
app.kubernetes.io/name: {{ .Chart.Name }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end -}}
