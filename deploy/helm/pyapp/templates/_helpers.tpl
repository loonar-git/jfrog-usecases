{{- define "pyapp.labels" -}}
app.kubernetes.io/name: pyapp
app.kubernetes.io/instance: {{ .Release.Name }}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{- define "pyapp.selector" -}}
app.kubernetes.io/name: pyapp
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{- define "pyapp.image" -}}
{{- $repo := required "image.repository is required" .Values.image.repository -}}
{{- $digest := required "image.digest is required (deploy by digest, never by tag)" .Values.image.digest -}}
{{- if not (regexMatch "^sha256:[a-f0-9]{64}$" $digest) -}}
{{- fail "image.digest must be sha256:<64 hex>" -}}
{{- end -}}
{{- printf "%s@%s" $repo $digest -}}
{{- end }}
