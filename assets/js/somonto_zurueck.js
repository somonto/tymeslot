/**
 * Somonto fork (Niklas 03.12.2026): "Back" on the confirmation goes back where
 * the booking came from.
 *
 * - A booking link may name its origin in the fragment, `#…&zurueck=<url>`
 *   (the customer preview sets it) or `#zurueck=schliessen` (the CRM's own
 *   window). It is read once on page load, kept in this tab's sessionStorage
 *   and taken out of the address bar, like the attendee prefill.
 * - Only https addresses on somonto.com and its subdomains count, without
 *   credentials or a port: never an open redirect.
 * - The confirmation's Back link (`[data-somonto-zurueck]`) then goes to the
 *   stored address. With "schliessen", or on an internal page (the server
 *   renders `data-somonto-zurueck="schliessen"`), it closes the window; a
 *   window the browser will not close shows a hint instead.
 * - Embedded (on somonto.com/beratung) without a stored address it leaves to
 *   the embedding site's start page, in the whole window. Otherwise it keeps
 *   its own href, https://somonto.com/.
 */

const KEY = "somonto-zurueck"
const SCHLIESSEN = "schliessen"
const START = "https://somonto.com/"

/** The address when it is an https URL on somonto.com or a subdomain, else null. */
export function erlaubtesZiel(raw) {
  if (typeof raw !== "string" || raw.length > 2000) return null
  let url
  try {
    url = new URL(raw)
  } catch {
    return null
  }
  const host = url.hostname.toLowerCase()
  const eigen = host === "somonto.com" || host.endsWith(".somonto.com")
  if (url.protocol !== "https:" || !eigen || url.username || url.password || url.port) return null
  return url.href
}

const decode = (raw) => {
  try {
    return decodeURIComponent(raw)
  } catch {
    return null
  }
}

const store = (storage) => {
  try {
    return storage || window.sessionStorage
  } catch {
    return null
  }
}

/**
 * Reads `zurueck` from the fragment, keeps a valid value in sessionStorage and
 * strips the key from the URL, leaving the rest of the fragment as it was.
 * Returns the kept value or null.
 */
export function takeZurueck(loc = window.location, hist = window.history, storage) {
  if (!loc.hash || loc.hash.length < 2) return null
  const segments = loc.hash.slice(1).split("&")
  const isKey = (segment) => decode(segment.split("=", 1)[0]) === "zurueck"
  if (!segments.some(isKey)) return null

  let wert = null
  const rest = []
  for (const segment of segments) {
    if (!isKey(segment)) {
      if (segment) rest.push(segment)
      continue
    }
    if (wert !== null) continue
    const raw = decode(segment.slice(segment.indexOf("=") + 1))
    wert = raw === SCHLIESSEN ? SCHLIESSEN : erlaubtesZiel(raw)
  }

  const remaining = rest.join("&")
  hist.replaceState(hist.state, "", loc.pathname + loc.search + (remaining ? `#${remaining}` : ""))

  const s = store(storage)
  if (wert && s) {
    try {
      s.setItem(KEY, wert)
    } catch {
      // Private mode without storage: Back keeps its fallback.
    }
  }
  return wert
}

/** The embedding page's origin, from `parent-origin` or the referrer, when it is our own. */
export function einbettendeHerkunft(loc = window.location, referrer = document.referrer) {
  let kandidat = null
  try {
    kandidat = new URLSearchParams(loc.search).get("parent-origin")
  } catch {
    kandidat = null
  }
  if (!kandidat && referrer) {
    try {
      kandidat = new URL(referrer).origin
    } catch {
      kandidat = null
    }
  }
  const ziel = kandidat && erlaubtesZiel(kandidat)
  return ziel ? new URL(ziel).origin : null
}

/**
 * What Back does: `{ schliessen: true }` or `{ ziel, oben }` (oben: leave the
 * frame, open in the whole window).
 */
export function zurueckZiel({ modus, gespeichert, eingebettet, herkunft }) {
  if (modus === SCHLIESSEN || gespeichert === SCHLIESSEN) return { schliessen: true }
  const ziel = erlaubtesZiel(gespeichert)
  if (ziel) return { ziel, oben: eingebettet }
  if (eingebettet) return { ziel: herkunft ? `${herkunft}/` : START, oben: true }
  return null
}

const gelesen = (storage) => {
  const s = store(storage)
  try {
    return s ? s.getItem(KEY) : null
  } catch {
    return null
  }
}

/** Reads the fragment now and handles clicks on Back from then on. */
export function installZurueck(win = window, doc = document) {
  takeZurueck(win.location, win.history)

  doc.addEventListener("click", (event) => {
    const link = event.target instanceof Element && event.target.closest("[data-somonto-zurueck]")
    if (!link) return

    let eingebettet = false
    try {
      eingebettet = win.self !== win.top
    } catch {
      eingebettet = true
    }

    const was = zurueckZiel({
      modus: link.getAttribute("data-somonto-zurueck"),
      gespeichert: gelesen(),
      eingebettet,
      herkunft: einbettendeHerkunft(win.location, doc.referrer)
    })
    if (!was) return

    event.preventDefault()
    if (was.schliessen) {
      win.close()
      win.setTimeout(() => {
        if (win.closed) return
        const hinweis = doc.querySelector("[data-somonto-schliessen-hinweis]")
        if (hinweis) hinweis.hidden = false
      }, 300)
      return
    }
    if (was.oben) {
      try {
        win.top.location.href = was.ziel
        return
      } catch {
        win.open(was.ziel, "_blank", "noopener")
        return
      }
    }
    win.location.assign(was.ziel)
  })
}
