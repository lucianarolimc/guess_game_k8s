{{/* Labels usadas pelos seletores: identificam os pods de cada componente */}}
{{- define "guess-game.selector" -}}
app.kubernetes.io/name: {{ .root.Chart.Name }}
app.kubernetes.io/instance: {{ .root.Release.Name }}
app.kubernetes.io/component: {{ .component }}
{{- end }}

{{/* Labels comuns a todos os objetos */}}
{{- define "guess-game.labels" -}}
{{ include "guess-game.selector" . }}
app.kubernetes.io/version: {{ .root.Chart.AppVersion | quote }}
app.kubernetes.io/managed-by: {{ .root.Release.Service }}
{{- end }}
