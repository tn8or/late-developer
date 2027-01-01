{{ $p := .Params -}}
# {{ $p.hero.heading }}

{{ $p.hero.lead }}

{{ $p.hero.soon }}

[{{ $p.hero.test }}]({{ site.Params.testflight }})

{{ $p.hero.test_note }}

## {{ $p.compare.heading }}

{{ $p.compare.text }}

{{ $p.compare.more }}

{{ $p.compare.mac }}

## {{ $p.series.heading }}

{{ $p.series.text }}

## {{ $p.privacy.heading }}

{{ $p.privacy.text }}
{{ range $p.privacy.points }}
- {{ . }}{{ end }}
{{ with site.GetPage "/privacy" }}
[{{ $p.privacy.link }}]({{ .Permalink }})
{{ end }}
