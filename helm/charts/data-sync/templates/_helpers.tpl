{{/*
Return the name of the chart.
*/}}
{{- define "data-sync.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 }}
{{- end }}

{{/*
Create a fully qualified app name using release name + chart name.
Example: helm install myapp ./chart → "data-sync"
*/}}
{{- define "data-sync.fullname" -}}
{{- if .Values.nameOverride }}
{{- .Values.nameOverride | trunc 63 }}
{{- else }}
{{- .Chart.Name | trunc 63 }}
{{- end }}
{{- end }}

{{/*
Common labels — added to every resource for consistent tracking and filtering.
*/}}
{{- define "data-sync.labels" -}}
helm.sh/chart: {{ .Chart.Name }}-{{ .Chart.Version }}
{{ include "data-sync.selectorLabels" . }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Selector labels — used by Service and HPA to target the correct pods.
Kept separate because selector is immutable after Deployment is created.
*/}}
{{- define "data-sync.selectorLabels" -}}
app.kubernetes.io/name: {{ include "data-sync.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}