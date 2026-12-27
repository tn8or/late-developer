import Foundation

/// One series on the page. `a` and `b` are what the two sets of rules chose, in a hidden order.
struct Judged: Codable {
    var title: String
    var all: [Int]
    var a: [Int]
    var b: [Int]
}

/// The page where the choices are judged. It loads nothing from the network, and answers hold numbers only.
func page(_ series: [Judged]) throws -> String {
    let data = String(decoding: try JSONEncoder().encode(series), as: UTF8.self)
    return """
    <!DOCTYPE html>
    <html lang="da"><meta charset="utf-8"><meta name="viewport" content="width=device-width">
    <title>Hvilke billeder skal blive?</title>
    <style>
    :root { color-scheme: light dark; --line: color-mix(in srgb, CanvasText 20%, transparent); --mark: #d2542b }
    body { font: 16px/1.5 system-ui; margin: 0 auto; max-width: 1200px; padding: 24px 20px 80px }
    h1 { font-size: 28px; margin: 0 } h2 { font-size: 21px; margin: 0 } h3 { font-size: 16px; margin: 20px 0 6px }
    section { border-top: 1px solid var(--line); margin-top: 40px; padding-top: 24px }
    .row { display: flex; flex-wrap: wrap; gap: 6px }
    .photo { border: 0; padding: 0; background: none; position: relative; cursor: pointer }
    .photo img { height: 150px; display: block; border-radius: 4px } details .photo img { height: 96px }
    .photo[aria-pressed=true] img { outline: 4px solid var(--mark); outline-offset: -4px }
    .photo[aria-pressed=true]::after { content: attr(data-mark); position: absolute; left: 0; bottom: 0; background: var(--mark); color: #fff; font-size: 13px; padding: 2px 8px }
    fieldset { border: 0; padding: 0; margin: 14px 0 0; display: flex; flex-wrap: wrap; gap: 4px 18px } legend { float: left; margin-right: 18px; font-weight: 600 }
    label { cursor: pointer } summary { cursor: pointer; margin-top: 18px } details .row { margin-top: 8px }
    textarea { width: 100%; box-sizing: border-box; font: 14px/1.5 ui-monospace, monospace } button.copy { font: inherit; padding: 6px 16px; margin-top: 8px }
    </style>
    <h1>Hvilke billeder skal blive?</h1>
    <p>For hver serie er der to udvalg. Det ene er lavet med de nyeste regler. Rækkefølgen skifter.<br>
    Klik på et billede i et udvalg, hvis det ikke skulle have været med. Åbn alle billederne, og klik på dem, der mangler.<br>
    Nogle serier har ingen udvalg. Dér skal du kun svare på, om billederne hører sammen.</p>
    <main></main>
    <section><h2>Dine svar</h2>
    <h3><label for="missed">Var der en tur eller en fest, som slet ikke er på siden?</label></h3><textarea id="missed" rows="2"></textarea>
    <h3><label for="answers">Kopiér det her til Claude. Det er kun numre og det, du selv har skrevet.</label></h3><textarea id="answers" rows="10" readonly></textarea>
    <button class="copy">Kopiér</button></section>
    <script>
    const series = \(data), key = "trips-" + JSON.stringify(series)
    const saved = JSON.parse(localStorage.getItem(key) || "{}"), main = document.querySelector("main")
    const make = (tag, props = {}, ...inside) => { const e = Object.assign(document.createElement(tag), props); e.append(...inside); return e }
    const save = () => {
      localStorage.setItem(key, JSON.stringify(saved))
      const lines = series.map((_, i) => {
        const of = name => Object.keys(saved).filter(k => k.startsWith(`${i}.${name}.`) && saved[k]).map(k => k.split(".")[2]).join(",") || "-"
        return `${i + 1}: rigtig=${saved[`${i}.real`] || "?"} bedst=${saved[`${i}.best`] || "?"} ud=${of("out")} mangler=${of("in")}`
      })
      if (saved.missed) lines.push("ikke fundet: " + saved.missed)
      document.querySelector("#answers").value = lines.join("\\n")
    }
    const photos = (i, numbers, name, mark) => make("div", { className: "row" }, ...numbers.map(n => {
      const k = `${i}.${name}.${n}`, img = make("img", { src: `small/${n}.jpg`, loading: "lazy", alt: `Billede ${n}` })
      const b = make("button", { className: "photo", type: "button", onclick() {
        saved[k] = !saved[k]
        document.querySelectorAll(`[data-key="${k}"]`).forEach(e => e.ariaPressed = String(saved[k])); save()
      } }, img)
      b.dataset.key = k; b.dataset.mark = mark; b.ariaPressed = String(!!saved[k]); return b
    }))
    const ask = (i, name, question, options) => make("fieldset", {}, make("legend", { textContent: question }), ...options.map(([value, text]) => {
      const k = `${i}.${name}`
      return make("label", {}, make("input", { type: "radio", name: k, checked: saved[k] === value, onchange() { saved[k] = value; save() } }), " " + text)
    }))
    series.forEach((s, i) => main.append(make("section", {},
      make("h2", { textContent: `${i + 1}. ${s.title}` }),
      ask(i, "real", "Hører de sammen?", [["ja", "Ja, en tur eller en begivenhed"], ["nej", "Nej, det er bare hverdag"], ["delvis", "Kun nogle af dem"]]),
      ...(!s.a.length && !s.b.length ? [] : [make("h3", { textContent: `Udvalg A, ${s.a.length} billeder` }), photos(i, s.a, "out", "Skal ud"),
      make("h3", { textContent: `Udvalg B, ${s.b.length} billeder` }), photos(i, s.b, "out", "Skal ud"),
      ask(i, "best", "Hvilket er bedst?", [["A", "A"], ["B", "B"], ["lige", "Lige gode"], ["ingen", "Ingen af dem"]])]),
      make("details", {}, make("summary", { textContent: `Alle ${s.all.length} billeder i serien` }), !s.a.length && !s.b.length ? photos(i, s.all, "other", "") : photos(i, s.all, "in", "Mangler")))))
    const missed = document.querySelector("#missed"); missed.value = saved.missed || ""; missed.oninput = () => { saved.missed = missed.value; save() }
    document.querySelector(".copy").onclick = () => { const a = document.querySelector("#answers"); a.select(); navigator.clipboard?.writeText(a.value).catch(() => document.execCommand("copy")) }
    save()
    </script></html>
    """
}
