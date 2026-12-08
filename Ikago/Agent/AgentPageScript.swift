/// The page side of agent access: a compact, ref-addressed outline of a page for a language model, and the actions it
/// can take there. It runs in Ikago's isolated world (the page can't see or change it) and installs itself on first use
/// in each document (`AgentPage`). Three parts share one scope: this file's names, roles and one-line descriptions,
/// reading the page (`AgentPageReading`) and acting on it (`AgentPageActing`).
///
/// The design is the fewest turns and the least context for a whole task, not the smallest single answer:
/// - **Stable refs.** Every element the outline mentions gets an id (`e12`) kept in a WeakMap for the document's life,
///   so a ref stays valid across outlines until its element goes away; a stale ref is reported, never guessed.
/// - **A map of the page.** Near the viewport the outline is full detail; elsewhere only landmarks, headings and
///   controls, with counts of the links and text left out, so one outline shows where everything is.
/// - **Changes after actions.** Each action returns what changed since the last outline (lines added, removed or
///   changed, the URL and title, the focused field), not a new outline.
/// - **Find and read** by words and by ref, so an agent gets one fact without the whole page.
enum AgentPageScript {
    static let install = #"""
    if (!window.__ikagoAgent) (() => {
    \#(core)
    \#(reading)
    \#(acting)
      window.__ikagoAgent = { outline, changes, text, find, point, pointAt, highlight, click, type, select, press, scroll, assess, keyBlocked,
                              fillCheck, fieldInfo, focus: ({ ref }) => { const el = byRef(ref); if (!el) return { error: 'No element ' + ref }; el.focus(); return { ok: true } } }
    })()
    """#

    /// Refs, roles, names and the one-line description of a control.
    static let core = #"""
      const refs = new Map(), ids = new WeakMap()
      let next = 1
      const refOf = el => { let id = ids.get(el); if (!id) { id = 'e' + next++; ids.set(el, id); refs.set(id, new WeakRef(el)) } return id }
      const byRef = id => { const r = refs.get(id), el = r && r.deref(); return el && el.isConnected ? el : null }
      const clip = (text, n) => { text = (text || '').replace(/\s+/g, ' ').trim(); return text.length > n ? text.slice(0, n - 1) + '…' : text }
      const quote = text => '"' + text.replace(/"/g, '\\"') + '"'

      const boxOf = el => {
        const r = el.getBoundingClientRect()
        if (r.width < 1 || r.height < 1) return null
        const s = getComputedStyle(el)
        if (s.visibility === 'hidden' || s.visibility === 'collapse' || Number(s.opacity) === 0) return null
        return r
      }
      const hiddenTree = el => {
        if (el.hidden || el.getAttribute('aria-hidden') === 'true' || el.inert) return true
        const s = getComputedStyle(el)
        return s.display === 'none' || s.contentVisibility === 'hidden'
      }

      const inputRoles = { checkbox: 'checkbox', radio: 'radio', range: 'slider', submit: 'button', button: 'button', reset: 'button',
                           image: 'button', search: 'searchbox', email: 'textbox', tel: 'textbox', url: 'textbox', number: 'spinbutton',
                           password: 'password', file: 'file', date: 'date', time: 'time', 'datetime-local': 'date', month: 'date', color: 'color' }
      const roleOf = el => {
        const explicit = (el.getAttribute('role') || '').split(' ')[0]
        if (explicit) return explicit
        const tag = el.tagName
        if (tag === 'A' && el.hasAttribute('href')) return 'link'
        if (tag === 'BUTTON' || tag === 'SUMMARY') return 'button'
        if (tag === 'INPUT') return inputRoles[(el.type || '').toLowerCase()] || 'textbox'
        if (tag === 'TEXTAREA') return 'textbox'
        if (tag === 'SELECT') return 'select'
        if (/^H[1-6]$/.test(tag)) return 'heading'
        if (el.isContentEditable && el === el.closest('[contenteditable]')) return 'textbox'
        const landmark = { HEADER: 'banner', NAV: 'navigation', MAIN: 'main', ASIDE: 'complementary', FOOTER: 'contentinfo',
                           FORM: 'form', DIALOG: 'dialog', TABLE: 'table', UL: 'list', OL: 'list', IMG: 'img' }[tag]
        return landmark || ''
      }
      const controls = new Set(['link', 'button', 'checkbox', 'radio', 'slider', 'searchbox', 'textbox', 'spinbutton', 'password',
        'file', 'date', 'time', 'color', 'select', 'combobox', 'listbox', 'option', 'menuitem', 'menuitemcheckbox', 'menuitemradio',
        'tab', 'switch', 'treeitem'])
      const sections = new Set(['banner', 'navigation', 'main', 'complementary', 'contentinfo', 'form', 'dialog', 'alertdialog',
        'region', 'search', 'tabpanel', 'menu', 'toolbar', 'tablist'])
      const structuralTags = new Set(['BODY', 'HTML', 'HEAD', 'IFRAME', 'SCRIPT', 'STYLE', 'LINK', 'META', 'NOSCRIPT',
        'MAIN', 'SECTION', 'ARTICLE', 'HEADER', 'FOOTER', 'NAV', 'ASIDE', 'FORM', 'TABLE', 'THEAD', 'TBODY', 'TFOOT', 'TR', 'UL', 'OL', 'DL'])
      const clickableAncestorSelector = 'a[href], button, input, select, textarea, summary, [role=button], [role=link], [role=menuitem], [role=tab], [onclick]'
      const innerControlSelector = 'a[href], button, input, select, textarea, [role=button], [role=link], [tabindex]'
      const isControl = (el, role) => {
        if (controls.has(role)) return true
        if (structuralTags.has(el.tagName)) return false
        if (el.hasAttribute('onclick')) return true
        if (getComputedStyle(el).cursor !== 'pointer') return false
        if (el.parentElement && getComputedStyle(el.parentElement).cursor === 'pointer') return false
        const ancestor = el.closest(clickableAncestorSelector)
        if (ancestor && ancestor !== el) return false
        if (el.querySelector(innerControlSelector)) return false
        const label = (el.getAttribute('aria-label') || el.getAttribute('alt') || el.getAttribute('title') || el.innerText || el.textContent || '').trim()
        return label.length > 0 && label.length <= 120
      }
      const headingLevel = el => Number(el.getAttribute('aria-level')) || (/^H[1-6]$/.test(el.tagName) ? Number(el.tagName[1]) : 2)

      const labelled = el => {
        const by = el.getAttribute('aria-labelledby')
        // In the element's own tree, so a label inside a shadow root is found too.
        const scope = el.getRootNode && el.getRootNode().getElementById ? el.getRootNode() : document
        if (by) return by.split(/\s+/).map(id => { const t = scope.getElementById(id); return t ? t.textContent : '' }).join(' ')
        return ''
      }
      // A label's own words, without the text of the controls inside it (a select's options).
      const labelText = el => {
        const label = el.labels && el.labels[0]
        if (!label) return ''
        const copy = label.cloneNode(true)
        for (const control of copy.querySelectorAll('input, select, textarea, button')) control.remove()
        return copy.textContent
      }
      // A section is named only by what names it on purpose, never by all the text inside it.
      const sectionName = el => clip(el.getAttribute('aria-label') || labelled(el) || el.getAttribute('title') || '', 50)
      const imageAlt = el => { const img = el.querySelector('img[alt]:not([alt=""])'); return img ? img.getAttribute('alt') : '' }
      // The accessible name, closer to the accname spec: what names it on purpose, then its own content or image text,
      // and only then the tooltip (a link's `title` is often a long sentence its words don't say).
      const nameOf = el => {
        const named = el.getAttribute('aria-label') || labelled(el) || labelText(el) || el.getAttribute('alt') ||
          (el.tagName === 'INPUT' && ['submit', 'button', 'reset'].includes(el.type) ? el.value : '')
        if (named) return clip(named, 80)
        const field = ['INPUT', 'TEXTAREA', 'SELECT'].includes(el.tagName) || el.isContentEditable
        const content = field ? '' : el.innerText || imageAlt(el) || el.textContent
        return clip(content || el.getAttribute('title') || el.getAttribute('placeholder') || '', 80)
      }

      // Fields an agent never types into or reads: passwords and card numbers or codes (the person fills those), and
      // one-time codes, whose value stays hidden. By type, autocomplete token, then name, id, label or placeholder.
      const sensitiveOf = el => {
        if (!(el instanceof HTMLInputElement || el instanceof HTMLTextAreaElement)) return null
        const tokens = (el.getAttribute('autocomplete') || '').toLowerCase().split(/\s+/)
        if ((el.type || '').toLowerCase() === 'password' || tokens.includes('current-password') || tokens.includes('new-password')) return 'password'
        if (tokens.includes('cc-number') || tokens.includes('cc-csc')) return 'card'
        if (tokens.includes('one-time-code')) return 'code'
        const text = [el.name, el.id, el.getAttribute('placeholder'), el.getAttribute('aria-label'), labelText(el)].join(' ')
        if (/cvc|cvv|csc|security.?code|card.?(number|no\b|num)|cc.?num|credit.?card|cardnumber/i.test(text)) return 'card'
        return null
      }

      // Where a link goes, only as much as helps: the path on this site, host and path elsewhere, never query or fragment.
      const hrefOf = el => {
        const raw = el.getAttribute('href') || ''
        if (!raw || /^javascript:/i.test(raw) || raw === '#') return ''
        if (raw.startsWith('#')) return clip(raw.split('?')[0], 40)
        try {
          const url = new URL(raw, location.href)
          if (url.protocol !== 'http:' && url.protocol !== 'https:') return clip(url.protocol + url.pathname, 40)
          const path = url.pathname === '/' ? '' : url.pathname
          return clip(url.origin === location.origin ? path || '/' : url.host + path, 40)
        } catch { return clip(raw.split(/[?#]/)[0], 40) }
      }

      // One line per control, with what an agent needs to act on it.
      const describe = (el, role) => {
        const parts = ['[' + refOf(el) + ']', role === '' ? 'clickable' : role]
        const name = nameOf(el)
        if (name) parts.push(quote(name))
        if (role === 'link') { const href = hrefOf(el); if (href) parts.push('→ ' + href) }
        if (role === 'checkbox' || role === 'radio' || role === 'switch') parts.push(el.checked || el.getAttribute('aria-checked') === 'true' ? '✓' : '☐')
        if (role === 'select') {
          const chosen = el.selectedOptions && el.selectedOptions[0]
          parts.push('= ' + quote(chosen ? clip(chosen.text, 40) : ''), '(' + el.options.length + ' options)')
        } else if (['textbox', 'searchbox', 'spinbutton', 'date', 'time', 'combobox'].includes(role)) {
          const value = el.isContentEditable ? el.innerText : el.value
          const sensitive = sensitiveOf(el)
          if (sensitive) parts.push(value ? '(filled; hidden from agents)' : sensitive === 'card' ? '(the person fills this)' : '(hidden from agents)')
          else if (value) parts.push('= ' + quote(clip(value, 60)))
        } else if (role === 'password') parts.push('(Ikago never types passwords)')
        if (el.required || el.getAttribute('aria-required') === 'true') parts.push('(required)')
        if (el.disabled || el.getAttribute('aria-disabled') === 'true') parts.push('(disabled)')
        if (el.getAttribute('aria-expanded')) parts.push(el.getAttribute('aria-expanded') === 'true' ? '(expanded)' : '(collapsed)')
        if (el.getAttribute('aria-pressed') === 'true') parts.push('(pressed)')
        if (el.getAttribute('aria-selected') === 'true' || el.getAttribute('aria-current')) parts.push('(current)')
        // A sortable column header's state sits on the header cell, around the button that sorts.
        const sort = (el.closest('th, [role=columnheader]') || el).getAttribute('aria-sort')
        if (sort === 'ascending' || sort === 'descending') parts.push('(sorted ' + sort + ')')
        return parts.join(' ')
      }
    """#
}
