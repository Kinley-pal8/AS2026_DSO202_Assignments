{{/*
_helpers.tpl - named templates shared by every file in templates/.

Namespaced objects keep the fixed names from Assignment 2 (db, backend,
frontend, task-tracker-config) rather than the usual "<release>-<chart>" form.
The DbBackup Operator's compiled code looks up those literal names, and the
app reaches its database at the host "db". One release per namespace is
therefore the rule; Helm's ownership check refuses a second one.
*/}}

{{/* task-tracker.environment: the environment name, or a render failure. */}}
{{- define "task-tracker.environment" -}}
{{- required "environment must be set (dev or prod): pass -f environments/<env>.yaml" .Values.environment }}
{{- end }}

{{/* task-tracker.chart: "<name>-<version>", for the helm.sh/chart label. */}}
{{- define "task-tracker.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
task-tracker.clusterName: the name of a cluster-scoped object. These have no
namespace to separate them, so the release namespace goes into the name, or
the dev and prod releases would fight over one object.
Usage: include "task-tracker.clusterName" (list . "node-reader")
*/}}
{{- define "task-tracker.clusterName" -}}
{{- $root := index . 0 -}}
{{- printf "%s-%s" $root.Release.Namespace (index . 1) | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/* task-tracker.commonLabels: the labels that are the same for every object. */}}
{{- define "task-tracker.commonLabels" -}}
helm.sh/chart: {{ include "task-tracker.chart" . }}
app.kubernetes.io/name: {{ .Chart.Name }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/environment: {{ include "task-tracker.environment" . | quote }}
app: task-tracker
{{- end }}

{{/*
task-tracker.selectorLabels: the labels Services and workloads select on.
Selectors are immutable on Deployments and StatefulSets, so nothing that
changes between versions may appear here.
Usage: include "task-tracker.selectorLabels" (list . "backend")
*/}}
{{- define "task-tracker.selectorLabels" -}}
{{- $root := index . 0 -}}
app.kubernetes.io/name: {{ $root.Chart.Name }}
app.kubernetes.io/instance: {{ $root.Release.Name }}
tier: {{ index . 1 }}
{{- end }}

{{/*
task-tracker.labels: the full label set for a tiered object.
Usage: include "task-tracker.labels" (list . "backend")
*/}}
{{- define "task-tracker.labels" -}}
{{- $root := index . 0 -}}
{{ include "task-tracker.commonLabels" $root }}
tier: {{ index . 1 }}
{{- end }}

{{/* task-tracker.configChecksum: changes when the ConfigMap's content changes. */}}
{{- define "task-tracker.configChecksum" -}}
{{- include (print .Template.BasePath "/configmap.yaml") . | sha256sum }}
{{- end }}
