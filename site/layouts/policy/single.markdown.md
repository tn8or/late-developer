# {{ .Title }}

{{ .Params.lead }}

{{ T "updated" }} {{ .Date | time.Format ":date_long" }}
{{ range .Params.short }}
- {{ . }}{{ end }}

{{ .RawContent }}
