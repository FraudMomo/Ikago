/// The acting half of the page script (`AgentPageScript`): where an element is, the ring that shows the person where the
/// agent acts, click, type, select, press and scroll in the page's own terms, filling several fields at once, and the
/// judging of consequential actions.
extension AgentPageScript {
    static let acting = #"""
      // Where an element is, scrolled into view, and whether something covers it.
      const point = ({ ref }) => {
        const el = byRef(ref)
        if (!el) return { error: 'No element ' + ref + ' on the page now; get a new outline.' }
        el.scrollIntoView({ block: 'center', inline: 'center', behavior: 'instant' })
        const r = el.getBoundingClientRect()
        const x = r.left + Math.min(r.width / 2, Math.max(1, r.width - 2)), y = r.top + r.height / 2
        const top = document.elementFromPoint(x, y)
        const covered = top && top !== el && !el.contains(top) && !top.contains(el) ? nameOf(top) || top.tagName.toLowerCase() : null
        return { x, y, width: r.width, height: r.height, role: roleOf(el) || 'clickable', name: nameOf(el), covered,
                 sensitive: sensitiveOf(el), disabled: !!el.disabled }
      }

      const pointAt = ({ x, y }) => {
        if (typeof x !== 'number' || typeof y !== 'number' || !Number.isFinite(x) || !Number.isFinite(y) ||
            x < 0 || y < 0 || x >= window.innerWidth || y >= window.innerHeight) {
          return { error: 'Coordinates (' + x + ', ' + y + ') are outside the visible page (' + window.innerWidth + 'x' + window.innerHeight + ').' }
        }
        const el = document.elementFromPoint(x, y)
        if (!el) return { error: 'No element at (' + x + ', ' + y + ').' }
        return { x, y, role: roleOf(el) || 'clickable', name: nameOf(el), disabled: !!el.disabled }
      }

      // The person sees where the agent acts: a ring and a label over the element, fading after a moment.
      let marker = null
      const highlight = ({ ref, x, y, label }) => {
        let r = null
        if (ref) {
          const el = byRef(ref)
          if (!el) return false
          r = el.getBoundingClientRect()
        } else if (typeof x === 'number' && typeof y === 'number' && Number.isFinite(x) && Number.isFinite(y)) {
          r = { left: x - 10, top: y - 10, width: 20, height: 20 }
        } else {
          return false
        }
        if (!marker) {
          marker = document.createElement('ikago-agent-mark')
          const root = marker.attachShadow({ mode: 'closed' })
          const style = document.createElement('style')
          style.textContent = `:host { all: initial; position: fixed; z-index: 2147483647; pointer-events: none; inset: 0 }
            .ring { position: fixed; border: 2px solid #8b5cf6; border-radius: 8px; box-shadow: 0 0 0 4px rgba(139,92,246,.25);
                    transition: all .25s cubic-bezier(.2,.8,.2,1) }
            .tag { position: fixed; font: 600 11px -apple-system, sans-serif; color: #fff; background: #8b5cf6; padding: 3px 7px;
                   border-radius: 6px; white-space: nowrap; transition: all .25s cubic-bezier(.2,.8,.2,1) }`
          const ring = document.createElement('div'); ring.className = 'ring'
          const tag = document.createElement('div'); tag.className = 'tag'
          root.append(style, ring, tag)
          marker.parts = { ring, tag }
        }
        if (!marker.isConnected) document.documentElement.append(marker)
        const { ring, tag } = marker.parts
        Object.assign(ring.style, { left: r.left - 4 + 'px', top: r.top - 4 + 'px', width: r.width + 8 + 'px', height: r.height + 8 + 'px', opacity: '1' })
        tag.textContent = label || 'Agent'
        Object.assign(tag.style, { left: Math.max(4, r.left - 4) + 'px', top: Math.max(4, r.top - 26) + 'px', opacity: '1' })
        clearTimeout(marker.fade)
        marker.fade = setTimeout(() => { ring.style.opacity = '0'; tag.style.opacity = '0' }, 1400)
        return true
      }

      // Actions in the page's own terms (WebKit; Chromium sends real input instead where it can).
      const fire = (el, type, init = {}) => {
        const Ctor = type.startsWith('pointer') ? PointerEvent : MouseEvent
        return el.dispatchEvent(new Ctor(type, Object.assign({ bubbles: true, cancelable: true, composed: true, view: window }, init)))
      }
      const click = ({ ref, x, y }) => {
        let target = null, focusTarget = null, cx = 0, cy = 0
        if (ref) {
          const p = point({ ref })
          if (p.error) return p
          const el = byRef(ref)
          if (!el) return { error: 'No element ' + ref + ' on the page now; get a new outline.' }
          cx = p.x; cy = p.y
          const top = document.elementFromPoint(cx, cy)
          target = (top && el.contains(top)) ? top : el
          focusTarget = el
        } else {
          const p = pointAt({ x, y })
          if (p.error) return p
          cx = p.x; cy = p.y
          target = document.elementFromPoint(cx, cy)
          if (!target) return { error: 'No element at (' + cx + ', ' + cy + ').' }
          focusTarget = target.closest('button, a[href], input, select, textarea, [tabindex]') || target
        }
        const base = { clientX: cx, clientY: cy, button: 0, pointerType: 'mouse', isPrimary: true }
        for (const type of ['pointerover', 'pointerenter', 'mouseover', 'pointermove', 'mousemove']) fire(target, type, base)
        for (const type of ['pointerdown', 'mousedown']) fire(target, type, Object.assign({}, base, { buttons: 1, detail: 1 }))
        if (focusTarget && focusTarget.focus) focusTarget.focus({ preventScroll: true })
        for (const type of ['pointerup', 'mouseup']) fire(target, type, Object.assign({}, base, { buttons: 0, detail: 1 }))
        const native = target.closest && target === target.closest('a[href], button, input, select, textarea, label, summary')
        if (native && typeof target.click === 'function') target.click()
        else fire(target, 'click', Object.assign({}, base, { buttons: 0, detail: 1 }))
        return { ok: true }
      }
      const setText = (el, value) => {
        if (el.isContentEditable) { el.focus(); document.execCommand('selectAll'); document.execCommand('insertText', false, value); return }
        const proto = el instanceof HTMLTextAreaElement ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype
        Object.getOwnPropertyDescriptor(proto, 'value').set.call(el, value)
        el.dispatchEvent(new InputEvent('input', { bubbles: true, composed: true, inputType: 'insertText', data: value }))
        el.dispatchEvent(new Event('change', { bubbles: true }))
      }
      const key = (el, name) => {
        for (const type of ['keydown', 'keypress', 'keyup']) {
          el.dispatchEvent(new KeyboardEvent(type, { key: name, code: name === 'Enter' ? 'Enter' : name, bubbles: true, cancelable: true, composed: true }))
        }
      }
      const type = ({ ref, text, append, submit }) => {
        const el = byRef(ref)
        if (!el) return { error: 'No element ' + ref + ' on the page now; get a new outline.' }
        const sensitive = sensitiveOf(el)
        if (sensitive === 'password' || sensitive === 'card') return { error: refusal(sensitive) }
        el.scrollIntoView({ block: 'center', behavior: 'instant' })
        el.focus()
        setText(el, append ? (el.value || '') + text : text)
        if (submit) { key(el, 'Enter'); if (el.form) el.form.requestSubmit() }
        return { ok: true }
      }
      const findOption = (el, value) => {
        const wanted = String(value).toLowerCase()
        return [...el.options].find(o => o.value.toLowerCase() === wanted || o.text.trim().toLowerCase() === wanted) ||
               [...el.options].find(o => o.text.toLowerCase().includes(wanted))
      }
      const noOption = (el, value) => 'No option ' + quote(String(value)) + '; options: ' + [...el.options].slice(0, 30).map(o => quote(o.text.trim())).join(', ')
      const select = ({ ref, value }) => {
        const el = byRef(ref)
        if (!el) return { error: 'No element ' + ref + ' on the page now; get a new outline.' }
        if (!(el instanceof HTMLSelectElement)) return click({ ref })
        const option = findOption(el, value)
        if (!option) return { error: noOption(el, value) }
        el.value = option.value
        el.dispatchEvent(new Event('input', { bubbles: true }))
        el.dispatchEvent(new Event('change', { bubbles: true }))
        return { ok: true }
      }
      const press = ({ ref, key: name }) => {
        const el = (ref && byRef(ref)) || deepActive() || document.body
        const blocked = keyBlocked({ ref, key: name })
        if (blocked) return { error: blocked }
        key(el, name)
        if (name === 'Enter' && el.form) el.form.requestSubmit()
        return { ok: true }
      }
      const scroll = ({ ref, direction = 'down', amount = 0.8 }) => {
        if (ref) { const el = byRef(ref); if (!el) return { error: 'No element ' + ref }; el.scrollIntoView({ block: 'center', behavior: 'instant' }); return { ok: true } }
        const dy = (direction === 'up' ? -1 : direction === 'down' ? 1 : 0) * innerHeight * amount
        const dx = (direction === 'left' ? -1 : direction === 'right' ? 1 : 0) * innerWidth * amount
        scrollBy({ left: dx, top: dy, behavior: 'instant' })
        return { ok: true }
      }

      // Filling several fields at once. Every field is checked before any is changed: a password or card field, a stale
      // ref, an option that doesn't exist, a value a checkbox can't take. The error names the field and nothing was filled.
      const toggles = ['checkbox', 'radio', 'switch', 'menuitemcheckbox', 'menuitemradio']
      const fieldKind = el => {
        if (el instanceof HTMLSelectElement) return 'select'
        if (toggles.includes(roleOf(el))) return 'toggle'
        if (el instanceof HTMLTextAreaElement || el.isContentEditable) return 'text'
        if (el instanceof HTMLInputElement && !['submit', 'button', 'reset', 'image', 'file', 'hidden'].includes(el.type)) return 'text'
        return null
      }
      const wantedState = value => {
        const v = String(value).trim().toLowerCase()
        return ['true', 'on', 'yes', '1', 'checked'].includes(v) ? true : ['false', 'off', 'no', '0', 'unchecked'].includes(v) ? false : null
      }
      const isChecked = el => el.checked === true || el.getAttribute('aria-checked') === 'true'
      // What kind of field this is and, for a checkbox, whether it needs a click to reach the wanted state.
      const fieldInfo = ({ ref, value }) => {
        const el = byRef(ref)
        if (!el) return { error: 'No element ' + ref + ' on the page now; get a new outline.' }
        const kind = fieldKind(el)
        return { kind, click: kind === 'toggle' && wantedState(value) !== isChecked(el) }
      }
      const fillCheck = ({ fields, submit }) => {
        const fail = (ref, why) => ({ error: 'Field ' + ref + ' ' + why + ' Nothing was filled.' })
        for (const { ref, value } of fields) {
          const el = byRef(ref)
          if (!el) return fail(ref, 'is not on the page now; get a new outline.')
          const sensitive = sensitiveOf(el)
          if (sensitive === 'password' || sensitive === 'card') return fail(ref, 'is not for agents. ' + refusal(sensitive))
          const kind = fieldKind(el)
          if (!kind) return fail(ref, 'is a ' + (roleOf(el) || 'clickable') + ', not a field: use click for it, or leave it out.')
          if (el.disabled || el.getAttribute('aria-disabled') === 'true') return fail(ref, 'is disabled.')
          if (kind === 'select' && !findOption(el, value)) return fail(ref, 'has no such option. ' + noOption(el, value) + '.')
          if (kind === 'toggle') {
            const want = wantedState(value)
            if (want === null) return fail(ref, 'is a ' + roleOf(el) + ': its value must be "true" or "false".')
            if (!want && roleOf(el) === 'radio') return fail(ref, 'is a radio, which can only be turned on: choose another option of its group instead.')
          }
        }
        if (submit && !byRef(submit)) return { error: 'Submit ' + submit + ' is not on the page now; get a new outline. Nothing was filled.' }
        return { ok: true }
      }

      // Consequential actions wait for the person (unless they let the agent act without asking): spending money, sending
      // or posting something, deleting, booking, and anything that submits a payment form. Judged on what the action
      // would really do: the control clicked (or the one around what was clicked), the form an Enter or submit sends and
      // that form's own submit button, whichever way the agent gets there (a click, Enter, Space, or type with submit).
      const consequential = /\b(buy|pay|purchase|order|checkout|check out|subscribe|unsubscribe|donate|transfer|send|delete|remove|erase|post|publish|tweet|share|reply|book|reserve|rent|confirm|complete|place|sign (contract|agreement)|cancel (subscription|membership|order|account|plan)|close account|deactivate|withdraw|trade|sell|bid|kaufen|bezahlen|bestellen|senden|löschen|acheter|payer|commander|envoyer|supprimer|comprar|pagar|enviar|eliminar|borrar)\b/i
      // Links only for the clearest words: "Order history" or "Share" as a link just goes to a page.
      const consequentialLink = /\b(buy|pay|purchase|checkout|check out|donate|subscribe|delete)\b/i
      const deepActive = () => {
        let el = document.activeElement
        while (el && el.shadowRoot && el.shadowRoot.activeElement) el = el.shadowRoot.activeElement
        return el
      }
      const refusal = kind => kind === 'card'
        ? 'Ikago never lets an agent type card numbers or security codes. Ask the person to take over and fill it.'
        : 'Ikago never lets an agent type into a password field. Ask the person to take over and sign in.'
      // Keys that would type into a password or card field.
      const keyBlocked = ({ ref, key: name }) => {
        const el = (ref && byRef(ref)) || deepActive()
        const sensitive = el && sensitiveOf(el)
        if (sensitive !== 'password' && sensitive !== 'card') return null
        return ['Enter', 'Tab', 'Escape', 'ArrowUp', 'ArrowDown', 'ArrowLeft', 'ArrowRight', 'Home', 'End', 'PageUp', 'PageDown'].includes(name)
          ? null : refusal(sensitive)
      }
      const controlOf = el => (el.closest && el.closest('button, input[type=submit i], input[type=image i], input[type=button i], a[href], [role=button], [role=link], [role=menuitem]')) || el
      const submitsForm = control => {
        if (control instanceof HTMLButtonElement) return control.type === 'submit' && control.form
        if (control instanceof HTMLInputElement && ['submit', 'image'].includes(control.type)) return control.form
        return null
      }
      const paymentForm = form => [...form.querySelectorAll('input, select')].some(f =>
        /(^|\s)cc-/.test((f.getAttribute('autocomplete') || '').toLowerCase()) || sensitiveOf(f) === 'card')
      // Ticking a box or choosing an option only changes a choice: "Send me news" as a checkbox sends nothing. What
      // the form then does is judged when it is submitted.
      const choice = el => (el instanceof HTMLInputElement && ['checkbox', 'radio'].includes(el.type)) || el instanceof HTMLSelectElement ||
        el instanceof HTMLOptionElement || (el instanceof HTMLLabelElement && !!el.control && choice(el.control)) || ['checkbox', 'radio', 'switch', 'option', 'menuitemcheckbox', 'menuitemradio', 'tab'].includes(el.getAttribute('role') || '')
      const judge = (control, form) => {
        if (control && !choice(control)) {
          const name = nameOf(control)
          const isLink = control.tagName === 'A' || control.getAttribute('role') === 'link'
          if (name && (isLink ? consequentialLink : consequential).test(name)) return name
        }
        if (form) {
          const submitter = form.querySelector('button[type=submit i], input[type=submit i], input[type=image i], button:not([type])')
          if (submitter && consequential.test(nameOf(submitter))) return nameOf(submitter)
          if (paymentForm(form)) return 'a payment form'
        }
        return null
      }
      // `action`: click, key (with `key`), or submit (type with submit). Returns what it would do, if consequential.
      const assess = ({ ref, x, y, action, key: name }) => {
        const at = !ref && typeof x === 'number' && typeof y === 'number' && Number.isFinite(x) && Number.isFinite(y)
          ? document.elementFromPoint(x, y) : null
        const el = (ref && byRef(ref)) || at || deepActive()
        if (!el || el === document.body || el === document.documentElement) return { risky: false }
        const field = el instanceof HTMLTextAreaElement || el.isContentEditable ||
          (el instanceof HTMLInputElement && !['submit', 'image', 'button', 'reset', 'checkbox', 'radio'].includes(el.type))
        let what = null
        if (action === 'submit' || (action === 'key' && name === 'Enter' && field && !(el instanceof HTMLTextAreaElement))) {
          // Enter in a field sends its form (implicit submission).
          if (el.form) what = judge(null, el.form)
        } else if (action === 'click' || (action === 'key' && (name === 'Enter' || name === ' ') && !field)) {
          const control = controlOf(el)
          what = judge(control, submitsForm(control))
        }
        return { risky: !!what, what: what || '', site: location.hostname }
      }
    """#
}
