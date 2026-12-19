// Runs inside the sandboxed prototype. Only the parent owns the review record.
;(() => {
  const send = (event, data = {}) => parent.postMessage({ channel: 'prototype-review', event, ...data }, '*')
  const viewport = () => ({ w: innerWidth, h: innerHeight })
  let entries = [],
    scheduled = false
  const query = (path) => {
    try {
      return document.querySelector(path)
    } catch {
      return null
    }
  }
  function selector(el) {
    const parts = []
    while (el) {
      if (el.id && document.getElementById(el.id) === el) {
        parts.unshift('#' + CSS.escape(el.id))
        break
      }
      if (el.dataset.reviewId) {
        const attr = '[data-review-id="' + CSS.escape(el.dataset.reviewId) + '"]'
        if (document.querySelectorAll(attr).length === 1) {
          parts.unshift(attr)
          break
        }
      }
      let i = 1
      for (let p = el.previousElementSibling; p; p = p.previousElementSibling)
        if (p.localName === el.localName) i++
      parts.unshift(el.localName + ':nth-of-type(' + i + ')')
      el = el.parentElement
    }
    return parts.join('>')
  }
  const label = (el) =>
    (
      el.getAttribute('aria-label') ||
      el.getAttribute('placeholder') ||
      el.innerText ||
      el.textContent ||
      el.localName
    )
      .trim()
      .replace(/\s+/g, ' ')
      .slice(0, 80)
  const visible = (box, el) => {
    const { w, h } = viewport()
    let x = Math.max(0, box.x),
      y = Math.max(0, box.y),
      right = Math.min(w, box.x + box.w),
      bottom = Math.min(h, box.y + box.h)
    for (let node = el?.parentElement; node && node !== document.documentElement; node = node.parentElement) {
      const style = getComputedStyle(node)
      const r = node.getBoundingClientRect()
      if (style.overflowX !== 'visible') {
        x = Math.max(x, r.left)
        right = Math.min(right, r.right)
      }
      if (style.overflowY !== 'visible') {
        y = Math.max(y, r.top)
        bottom = Math.min(bottom, r.bottom)
      }
    }
    if (x >= right || y >= bottom) return null
    return { x: x / w, y: y / h, w: (right - x) / w, h: (bottom - y) / h }
  }
  function pick(rect, kind) {
    const { w, h } = viewport()
    let el = document.elementFromPoint((rect.x + rect.w / 2) * w, (rect.y + rect.h / 2) * h)
    if (!el) return
    if (kind === 'element')
      el = el.closest('button,input,select,textarea,a,label,[role=button],[data-review-id]') || el
    const r = el.getBoundingClientRect()
    const scroll = [{ path: '', x: scrollX, y: scrollY }]
    for (let p = el.parentElement; p && p !== document.documentElement; p = p.parentElement) {
      if (p.scrollHeight > p.clientHeight + 1 || p.scrollWidth > p.clientWidth + 1)
        scroll.push({ path: selector(p), x: p.scrollLeft, y: p.scrollTop })
    }
    const area = kind === 'element' ? visible({ x: r.left, y: r.top, w: r.width, h: r.height }, el) : rect
    if (!area) return
    return {
      ...area,
      kind,
      anchor: { selector: selector(el), label: label(el), left: r.left, top: r.top, scroll },
    }
  }
  function locate(note) {
    const { anchor: a } = note
    if (!a) return note
    const el = query(a.selector)
    if (!el || !el.getClientRects().length || label(el) !== a.label) return null
    const r = el.getBoundingClientRect()
    return note.kind === 'element'
      ? visible({ x: r.left, y: r.top, w: r.width, h: r.height }, el)
      : visible(
          {
            x: note.x * innerWidth + r.left - a.left,
            y: note.y * innerHeight + r.top - a.top,
            w: note.w * innerWidth,
            h: note.h * innerHeight,
          },
          el,
        )
  }
  function schedule() {
    if (scheduled) return
    scheduled = true
    requestAnimationFrame(() => {
      scheduled = false
      send('boxes', { boxes: entries.map((n) => ({ id: n.id, box: locate(n) })) })
    })
  }
  // Reproduce nested scrolling in the cloned DOM before cropping the SVG.
  async function capture(area) {
    const { w, h } = viewport()
    const pad = 24
    const x = Math.max(0, Math.floor(area.x * w) - pad),
      y = Math.max(0, Math.floor(area.y * h) - pad)
    const width = Math.ceil(Math.min(w, (area.x + area.w) * w + pad) - x)
    const height = Math.ceil(Math.min(h, (area.y + area.h) * h + pad) - y)
    const url = await htmlToImage.toSvg(document.documentElement, {
      skipFonts: true,
      pixelRatio: 1,
      width: w,
      height: h,
      filter: (node) => !['SCRIPT', 'IFRAME', 'LINK', 'STYLE', 'NOSCRIPT'].includes(node.tagName),
    })
    const doc = new DOMParser().parseFromString(
      decodeURIComponent(url.slice(url.indexOf(',') + 1)),
      'image/svg+xml',
    )
    const root = doc.querySelector('foreignObject')?.firstElementChild
    if (!root) throw Error('无法复制原型')
    for (const s of area.anchor.scroll) {
      if (!s.x && !s.y) continue
      const target = s.path ? root.querySelector(s.path.replace(/^html:nth-of-type\(1\)>/, '')) : root
      if (!target) continue
      for (const c of target.children)
        if (c.style.position !== 'fixed' && c.style.position !== 'sticky')
          c.style.translate = -s.x + 'px ' + -s.y + 'px'
    }
    const image = new Image()
    image.src =
      'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(new XMLSerializer().serializeToString(doc))
    await image.decode()
    const scale = Math.min(1.5, 980 / width, 640 / height)
    const canvas = document.createElement('canvas')
    canvas.width = Math.max(1, Math.round(width * scale))
    canvas.height = Math.max(1, Math.round(height * scale))
    const ctx = canvas.getContext('2d')
    ctx.fillStyle = '#fff'
    ctx.fillRect(0, 0, canvas.width, canvas.height)
    ctx.drawImage(image, x, y, width, height, 0, 0, canvas.width, canvas.height)
    ctx.strokeStyle = '#315fc4'
    ctx.lineWidth = 2
    ctx.strokeRect((area.x * w - x) * scale, (area.y * h - y) * scale, area.w * w * scale, area.h * h * scale)
    return canvas.toDataURL('image/jpeg', 0.89)
  }
  addEventListener('message', async (e) => {
    if (e.source !== parent || e.data?.channel !== 'review-host') return
    const { action, notes, focus, rect, kind, request } = e.data
    if (action === 'track') {
      entries = notes
      const item = entries.find((n) => n.id === focus)
      if (item?.anchor) {
        for (const s of item.anchor.scroll) {
          const target = s.path ? query(s.path) : window
          target?.scrollTo({ left: s.x, top: s.y, behavior: 'instant' })
        }
        const el = query(item.anchor.selector)
        if (!locate(item) && el && label(el) === item.anchor.label)
          el.scrollIntoView({ block: 'center', behavior: 'instant' })
      }
      schedule()
    }
    if (action === 'pick') {
      const area = pick(rect, kind)
      send('picked', { area, request })
      if (!area) return
      try {
        send('capture', { request, shot: await capture(area) })
      } catch {
        send('capture', { request, shot: null })
      }
    }
  })
  document.addEventListener('click', (e) => {
    const a = e.target.closest('a[href]')
    if (!a || e.defaultPrevented) return
    const href = a.getAttribute('href')
    if (href && !href.startsWith('#') && !/^[a-z]+:/i.test(href)) {
      e.preventDefault()
      send('navigate', { href })
    }
  })
  addEventListener('keydown', (e) => {
    if (e.key === 'Escape' && !e.defaultPrevented && !e.isComposing) send('escape')
  })
  addEventListener('scroll', schedule, true)
  addEventListener('resize', schedule)
  new MutationObserver(() => {
    if (entries.length) schedule()
  }).observe(document.documentElement, {
    childList: true,
    subtree: true,
    attributes: true,
    characterData: true,
  })
  send('ready')
})()
