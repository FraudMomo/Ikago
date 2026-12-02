/// The reading half of the page script (`AgentPageScript`): the outline, what changed after an action, text on demand
/// and find.
///
/// - **Outline.** Landmarks, headings, controls with their state and visible text, one line each, in reading order,
///   nested by landmark. Near the viewport it is full detail; elsewhere it is a map: landmarks, headings and non-link
///   controls, with the links and text left out counted after the heading they sit under.
/// - **Prose.** A paragraph, list item or cell made only of inline elements is one line, with its links as inline refs.
/// - **Sections.** A heading's ref stands for its section (up to the next heading of the same or a higher level), for
///   `read` and `outline` alike.
extension AgentPageScript {
    static let reading = #"""
      let last = null, lastOptions = {}

      // Elements a line of prose is made of. A block of only these is one line, whatever links it holds.
      const skipTags = new Set(['SCRIPT', 'STYLE', 'NOSCRIPT', 'TEMPLATE', 'HEAD', 'META', 'LINK'])
      const inlineTags = new Set(['A', 'SPAN', 'B', 'I', 'EM', 'STRONG', 'CODE', 'ABBR', 'SUP', 'SUB', 'SMALL', 'MARK', 'TIME', 'BR', 'IMG',
        'BUTTON', 'U', 'S', 'Q', 'CITE', 'KBD', 'VAR', 'SAMP', 'DFN', 'BDI', 'BDO', 'WBR', 'DEL', 'INS', 'FONT'])
      // Not prose: anything else inside, or a control whose state would be lost in a sentence.
      const stateful = '[aria-pressed], [aria-expanded], [aria-selected], [aria-checked], [aria-current], [aria-sort]'
      const notInline = ':not(a, span, b, i, em, strong, code, abbr, sup, sub, small, mark, time, br, img, button, u, s, q, cite, kbd, var, samp, ' +
        'dfn, bdi, bdo, wbr, del, ins, font, link, meta, data, svg, svg *, style, script, noscript, template), [contenteditable], [role]:not([role=link], [role=button]), ' +
        stateful + ', button[disabled]'
      const inlineOnly = el => !el.querySelector(notInline)

      // The words of an inline-only element, its links and buttons as `[e15 name]` inline refs. Letters counts only the
      // words outside the links: a line of links with a few separators between is not prose. Refs are made only when
      // `mint` is set (what is shown), never for what is only being counted.
      const prose = (el, max, mint) => {
        const r = { text: '', links: 0, skipped: 0, letters: 0, clipped: false }
        const add = raw => {
          const piece = raw.replace(/\s+/g, ' ')
          r.letters += (piece.match(/\p{L}/gu) || []).length
          if (r.clipped) return
          if (r.text.length + piece.length > max) { r.text += piece.slice(0, Math.max(0, max - r.text.length)); r.clipped = true } else r.text += piece
        }
        const visit = node => {
          if (node.nodeType === 3) return add(node.data)
          if (node.nodeType !== 1 || node instanceof SVGElement || skipTags.has(node.tagName)) return
          if (node.tagName === 'BR') return add(' ')
          if (node.tagName === 'IMG') return add(node.getAttribute('alt') || '')
          if (hiddenTree(node)) return
          // Reference markers such as [1] say nothing to an agent.
          if (node.tagName === 'SUP' && /^\[[^\]]{1,4}\]$/.test(node.textContent.trim())) return
          const role = roleOf(node)
          if (role === 'link' || role === 'button' || (role === '' && isControl(node, role))) {
            r.links++
            if (r.clipped) { r.skipped++; return }
            if (mint) r.text += '[' + refOf(node) + ' ' + clip(node.textContent || nameOf(node) || role, 80) + ']'
            if (r.text.length >= max) r.clipped = true
            return
          }
          for (const child of node.childNodes) visit(child)
        }
        for (const child of el.childNodes) visit(child)
        r.text = r.text.replace(/\s+/g, ' ').trim()
        return r
      }
      // A table row whose cells are all prose is one line: `row "TX-4100 | Kestrel GmbH | 207,764"`.
      const rowLine = (tr, o, mint) => {
        const cells = [...tr.children]
        if (!cells.length || !cells.every(c => (c.tagName === 'TD' || c.tagName === 'TH') && !c.matches(stateful) && inlineOnly(c))) return null
        const max = o.all ? 600 : 300
        let text = '', skipped = 0
        for (const cell of cells) {
          if (text.length >= max) { skipped++; continue }
          const p = prose(cell, 120, mint)
          text += (text ? ' | ' : '') + p.text + (p.clipped ? '…' : '')
        }
        if (!text.replace(/[\s|]/g, '')) return null
        return 'row ' + quote(text) + (skipped ? ' +' + skipped + ' cells' : '')
      }
      const isProse = p => p.links ? p.letters >= 8 : p.text !== ''
      const proseLine = p => 'text ' + quote(p.text + (p.clipped ? '…' : '')) + (p.skipped ? ' +' + p.skipped + ' links' : '')
      const headingLine = el => {
        const p = inlineOnly(el) ? prose(el, 100, true) : null
        return '[' + refOf(el) + '] heading' + headingLevel(el) + ' ' + quote(p && p.links ? p.text + (p.clipped ? '…' : '') : clip(el.innerText, 100))
      }

      // Headings and their sections: the elements after a heading up to the next heading of the same or a higher level.
      const headingsIn = root => [...root.querySelectorAll('h1, h2, h3, h4, h5, h6, [role=heading]')]
      const sectionEnd = heading => {
        const all = headingsIn(heading.getRootNode()), level = headingLevel(heading)
        return all.slice(all.indexOf(heading) + 1).find(h => headingLevel(h) <= level) || null
      }
      const sectionAfter = heading => {
        const end = sectionEnd(heading), found = []
        const within = parent => {  // the children of parent before the one holding end
          for (const child of parent.children) {
            if (child === end) return true
            if (child.contains(end)) { if (within(child)) return true } else found.push(child)
          }
          return false
        }
        for (let node = heading; node && node !== document.body; node = node.parentElement) {
          for (let s = node.nextElementSibling; s; s = s.nextElementSibling) {
            if (s === end) return found
            if (end && s.contains(end)) { within(s); return found }
            found.push(s)
          }
        }
        return found
      }

      // The map outside the viewport: what a section holds but the outline leaves out, counted after its heading.
      const countWords = { links: 'link', clickables: 'clickable', rows: 'row', items: 'item', cells: 'cell', paragraphs: 'paragraph' }
      const tallyText = t => {
        const parts = Object.keys(countWords).filter(k => t[k]).map(k => t[k] + ' ' + (t.shown ? 'more ' : '') + (t[k] === 1 ? countWords[k] : k))
        return parts.length ? '(' + parts.join(', ') + ')' : ''
      }
      const beginSection = (out, stats) => { const t = { index: out.length - 1, shown: false }; stats.tallies.push(t); stats.section = t; return t }
      const omit = (stats, kind) => { if (stats.section) stats.section[kind] = (stats.section[kind] || 0) + 1 }
      const emit = (out, stats, line) => { out.push(line); if (stats.section) stats.section.shown = true }
      const kindOf = el => ({ LI: 'items', TD: 'cells', TH: 'cells' })[el.tagName] || 'paragraphs'

      const near = (r, o) => o.all || (r.bottom > -o.margin && r.top < innerHeight + o.margin)
      const listLike = new Set(['UL', 'OL', 'TBODY', 'TABLE', 'DIV'])
      const childNodesOf = el => el.shadowRoot ? [...el.shadowRoot.childNodes, ...el.childNodes] : [...el.childNodes]
      // owner: the line of the control being walked, so text that only repeats its name isn't listed again.
      const walk = (root, depth, out, o, stats, owner = '') => walkNodes(childNodesOf(root), root, depth, out, o, stats, owner)
      const walkNodes = (nodes, parent, depth, out, o, stats, owner = '') => {
        const indent = '  '.repeat(depth)
        const elements = nodes.filter(n => n.nodeType === 1)
        // Long lists and tables: their first items, then a ref to see the rest.
        const cap = parent && parent.tagName === 'TBODY' ? o.listCap * 2.5 : o.listCap  // a row is one line, a list item may be several
        const capped = parent && !o.all && elements.length > cap + 3 && listLike.has(parent.tagName)
        let shown = 0, run = [], seen = 0

        // Text that sits directly in an element beside its child elements: `<span>Hello <p>x</p></span>`.
        const flush = () => {
          const texts = run; run = []
          if (!texts.length || !o.text || (parent && parent.tagName === 'LABEL')) return
          const raw = texts.map(n => n.data).join('').replace(/\s+/g, ' ').trim()
          if (!/[\p{L}\p{N}]/u.test(raw)) return
          const range = document.createRange()
          range.setStartBefore(texts[0]); range.setEndAfter(texts[texts.length - 1])
          const r = range.getBoundingClientRect()
          if (r.width < 1 || r.height < 1) return
          if (!near(r, o)) return omit(stats, 'paragraphs')
          if (!owner.includes(raw.slice(0, 40))) { emit(out, stats, indent + 'text ' + quote(clip(raw, o.all ? 600 : 300))); shown++ }
        }

        const show = el => {
          const role = roleOf(el), box = boxOf(el)
          if (role === 'heading') {
            if (!box) return
            out.push(indent + headingLine(el))
            beginSection(out, stats)
            return
          }
          if (role !== '' && isControl(el, role) || (role === '' && box && isControl(el, role) && !el.querySelector('a, button, input, select, textarea'))) {
            if (!box) return
            if (!near(box, o)) {
              // The map: fields and buttons stay, links are only counted.
              if (role === 'link' || role === '') omit(stats, role === '' ? 'clickables' : 'links'); else out.push(indent + describe(el, role))
              return
            }
            const line = describe(el, role)
            emit(out, stats, indent + line)
            if (role !== 'select' && role !== 'textbox') walk(el, depth + 1, out, o, stats, line)
            return
          }
          if (sections.has(role) || (role === 'list' && el.children.length > 0) || role === 'table') {
            const landmark = role !== 'list' && role !== 'table'
            const name = sectionName(el), before = out.length, outer = stats.section
            out.push(indent + '[' + refOf(el) + '] ' + role + (name ? ' ' + quote(name) : ''))
            const mine = beginSection(out, stats)
            walk(el, depth + 1, out, o, stats)
            stats.section = outer
            // Nothing inside: drop the line, and a list's counts move up to the heading it sits under.
            if (out.length === before + 1 && (!landmark || !tallyText(mine))) {
              out.pop(); stats.tallies.pop()
              if (outer) for (const k of Object.keys(countWords)) if (mine[k]) outer[k] = (outer[k] || 0) + mine[k]
            }
            return
          }
          if (role === 'img' && box && near(box, o) && el.getAttribute('alt')) { emit(out, stats, indent + 'img ' + quote(clip(el.getAttribute('alt'), 60))); return }
          if (el.tagName === 'IFRAME' && box && near(box, o)) { emit(out, stats, indent + '[' + refOf(el) + '] frame ' + quote(clip(el.title || el.src, 60))); return }
          if (el.tagName === 'CANVAS' && box && near(box, o) && box.width > 100) { emit(out, stats, indent + '[' + refOf(el) + '] canvas (ask for a screenshot to see it)'); return }
          // A label's words are its field's name, already on the field's line; what's inside it besides is only a control.
          if (el.tagName === 'LABEL' && el.control && o.text) return walk(el, depth, out, { ...o, text: false }, stats, owner)
          // Visually hidden text (a screen-reader label, a pixel wide) is for the accessibility tree, not for the outline.
          if (box && (box.width < 3 || box.height < 3) && inlineOnly(el)) return
          if (el.tagName === 'TR' && o.text && box) {
            const here = near(box, o), row = rowLine(el, o, here)
            if (row) { if (here) emit(out, stats, indent + row); else omit(stats, 'rows'); return }
          }
          if (o.text && box && inlineOnly(el)) {
            const here = near(box, o), p = prose(el, o.all ? 600 : 300, here)
            if (isProse(p)) {
              const sort = el.getAttribute('aria-sort')
              if (!here) return omit(stats, kindOf(el))
              if (!owner.includes(p.text.slice(0, 40))) emit(out, stats, indent + proseLine(p) + (sort === 'ascending' || sort === 'descending' ? ' (sorted ' + sort + ')' : ''))
              return
            }
          }
          walk(el, depth, out, o, stats, owner)
        }

        for (const node of nodes) {
          if (node.nodeType === 3) { run.push(node); continue }
          if (node.nodeType !== 1) continue
          const before = out.length
          flush()
          if (out.length > before) shown++
          seen++
          if (out.length >= o.limit) { stats.cut = true; run = []; break }
          if (skipTags.has(node.tagName) || node instanceof SVGElement || hiddenTree(node)) continue
          if (capped && shown >= cap) {
            emit(out, stats, indent + '… ' + (elements.length - seen + 1) + ' more items [' + refOf(parent) + ']')
            run = []
            break
          }
          const start = out.length
          show(node)
          if (out.length > start) shown++
        }
        flush()
      }

      const outline = (options = {}) => {
        const o = { all: !!options.all, text: options.text !== false, limit: options.limit || 400, listCap: 12, margin: innerHeight * 0.5 }
        if (!options.ref) lastOptions = options
        const root = options.ref ? byRef(options.ref) : document.body
        if (!root) return { error: 'No element ' + options.ref + ' on the page now; get a new outline.' }
        // One part asked for by ref: all of it, its long lists too.
        if (options.ref) o.all = true
        const out = [], stats = { cut: false, section: null, tallies: [] }
        if (options.ref && roleOf(root) === 'heading') walkNodes([root, ...sectionAfter(root)], null, 0, out, o, stats)
        else walk(root, 0, out, o, stats)
        // What changed is judged on these lines, without the counts, which move with the scroll position.
        const lines = new Map(), texts = new Set()
        for (const line of out) {
          if (structural.test(line.trim())) continue
          const m = line.match(/^\s*\[(e\d+)\]/)
          if (m) lines.set(m[1], line.trim()); else if (!line.trim().startsWith('…')) texts.add(line.trim())
        }
        if (!options.ref) last = { lines, texts, url: location.href, title: document.title, focus: document.activeElement }
        const shown = [...out]
        for (const t of stats.tallies) { const counts = tallyText(t); if (counts) shown[t.index] += ' ' + counts }
        const head = [document.title + ' — ' + location.href,
          'viewport ' + Math.round(scrollY) + '–' + Math.round(scrollY + innerHeight) + ' of ' + document.documentElement.scrollHeight + 'px']
        if (stats.cut) shown.push('… stopped at ' + o.limit + ' lines: outline a ref (landmarks and headings have them) for one part, or use find.')
        return { text: head.join('\n') + '\n\n' + shown.join('\n') }
      }
      // Landmark and list lines come and go with the page's own layout: they are never reported as changes.
      const structural = /^(\[e\d+\] )?(banner|navigation|main|form|list|table|contentinfo|complementary|region)\b/

      // What changed since the last outline: added, removed and changed controls, and the page itself.
      const changes = () => {
        if (!last) return outline(lastOptions).text
        const before = last, notes = []
        outline(lastOptions)
        if (location.href !== before.url) notes.push('url: ' + location.href)
        if (document.title !== before.title) notes.push('title: ' + document.title)
        const added = [], removed = [], changed = []
        for (const [ref, line] of last.lines) {
          const old = before.lines.get(ref)
          if (old === undefined) added.push('+ ' + line); else if (old !== line) changed.push('~ ' + line)
        }
        for (const [ref, line] of before.lines) if (!last.lines.has(ref)) removed.push('- ' + line)
        // Text that appeared or went away: a message, a price, an error under a field.
        for (const line of last.texts) if (!before.texts.has(line)) added.push('+ ' + line)
        for (const line of before.texts) if (!last.texts.has(line)) removed.push('- ' + line)
        if (document.activeElement && document.activeElement !== before.focus && document.activeElement !== document.body) {
          notes.push('focus: [' + refOf(document.activeElement) + '] ' + nameOf(document.activeElement))
        }
        const diff = [...changed, ...added.slice(0, 40), ...(added.length > 40 ? ['+ … ' + (added.length - 40) + ' more'] : []),
                      ...removed.slice(0, 8), ...(removed.length > 8 ? ['- … ' + (removed.length - 8) + ' more'] : [])]
        if (!notes.length && !diff.length) return 'No visible change.'
        return [...notes, ...diff].join('\n')
      }

      // The text of the page's main content, of one element by ref, or of a heading's section.
      const text = ({ ref, max = 4000 } = {}) => {
        max = Math.max(200, Math.min(max, 20000))
        const el = ref ? byRef(ref) : (document.querySelector('main, article, [role=main]') || document.body)
        if (!el) return 'No element ' + ref + ' on the page now.'
        const parts = ref && roleOf(el) === 'heading' ? [el, ...sectionAfter(el)] : [el]
        const all = parts.map(part => part.innerText || '').join('\n').replace(/\n{3,}/g, '\n\n').trim()
        return all.length > max ? all.slice(0, max) + '\n… ' + (all.length - max) +
          ' more characters. To find something specific use find; to read one part, pass its ref (outline lists headings with refs).' : all
      }

      // Everything on the page, in open shadow roots too.
      const deepAll = (selector, root = document, found = []) => {
        found.push(...root.querySelectorAll(selector))
        for (const host of root.querySelectorAll('*')) if (host.shadowRoot) deepAll(selector, host.shadowRoot, found)
        return found
      }
      // Visible text by block: each block's own words, however many inline elements they run through.
      const textBlocks = () => {
        const blocks = new Map()
        const scan = root => {
          const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT)
          for (let node; (node = walker.nextNode());) {
            const parent = node.parentElement
            if (!parent || !/\S/.test(node.data) || skipTags.has(parent.tagName) || parent instanceof SVGElement) continue
            let block = parent
            while (block.parentElement && inlineTags.has(block.tagName)) block = block.parentElement
            if (!blocks.has(block)) blocks.set(block, [])
            blocks.get(block).push(node.data)
          }
          for (const host of root.querySelectorAll('*')) if (host.shadowRoot) scan(host.shadowRoot)
        }
        scan(document)
        return blocks
      }
      // About 120 characters around where the words are.
      const around = (text, at) => {
        let start = Math.max(0, at - 40), end = Math.min(text.length, start + 120)
        if (start > 0) { const s = text.indexOf(' ', start); if (s > -1 && s < at) start = s + 1 }
        if (end < text.length) { const e = text.lastIndexOf(' ', end); if (e > at) end = e }
        return (start > 0 ? '…' : '') + text.slice(start, end) + (end < text.length ? '…' : '')
      }
      const candidates = 'a, button, input, select, textarea, summary, [role], h1, h2, h3, h4, h5, h6, [tabindex], [onclick], [contenteditable]'
      const find = ({ query }) => {
        const phrase = String(query || '').toLowerCase().replace(/\s+/g, ' ').trim()
        const words = phrase.split(' ').filter(Boolean)
        if (!words.length) return 'Say what to look for.'
        const matches = []  // { rank, off, order, el, name?, role? }
        const offscreen = box => box.bottom < 0 || box.top > innerHeight
        // Controls and headings: by name, exact first, then by name and address.
        const found = new Set()
        for (const el of deepAll(candidates)) {
          const role = roleOf(el)
          if (role !== 'heading' && !isControl(el, role)) continue
          const box = boxOf(el)
          if (!box || hiddenTree(el)) continue
          const name = nameOf(el).toLowerCase()
          const hay = name + ' ' + (el.getAttribute('href') || '').toLowerCase()
          const rank = name === phrase ? 0 : words.every(w => name.includes(w)) ? 1 : words.every(w => hay.includes(w)) ? 2 : -1
          if (rank < 0) continue
          found.add(el)
          matches.push({ rank, off: offscreen(box), el, role })
        }
        // Text in prose, lists and cells: the phrase as written first, then all the words.
        for (const [el, pieces] of textBlocks()) {
          const text = pieces.join('').replace(/\s+/g, ' ').trim(), hay = text.toLowerCase()
          if (!words.every(w => hay.includes(w)) || (el.tagName === 'LABEL' && el.control)) continue
          const owner = el.closest(candidates)
          if (found.has(el) || (owner && found.has(owner))) continue
          const box = boxOf(el)
          if (!box || box.width < 3 || box.height < 3 || hiddenTree(el)) continue
          const exact = hay.indexOf(phrase)
          const at = exact >= 0 ? exact : Math.min(...words.map(w => hay.indexOf(w)))
          matches.push({ rank: exact >= 0 ? 3 : 4, off: offscreen(box), el, text, at: hay.length === text.length ? at : 0 })
        }
        if (!matches.length) return 'Nothing on the page matches ' + quote(String(query))
        matches.forEach((m, i) => { m.order = i })
        matches.sort((a, b) => a.rank - b.rank || a.off - b.off || a.order - b.order)
        const headings = headingsIn(document)
        const lines = matches.slice(0, 15).map(m => {
          if (m.text === undefined) {
            const line = m.role === 'heading' ? '[' + refOf(m.el) + '] heading' + headingLevel(m.el) + ' ' + quote(nameOf(m.el)) : describe(m.el, m.role || 'clickable')
            return line + (m.off ? ' (off screen)' : '')
          }
          let section = null
          for (const h of headings) if (!h.contains(m.el) && (h.compareDocumentPosition(m.el) & Node.DOCUMENT_POSITION_FOLLOWING)) section = h
          const where = section ? ' (in [' + refOf(section) + '] heading' + headingLevel(section) + ' ' + quote(clip(section.innerText, 50)) + ')' : ''
          return '[' + refOf(m.el) + '] text ' + quote(around(m.text, m.at)) + where + (m.off ? ' (off screen)' : '')
        })
        if (matches.length > 15) lines.push('… ' + (matches.length - 15) + ' more matches (add words to narrow)')
        return lines.join('\n')
      }
    """#
}
