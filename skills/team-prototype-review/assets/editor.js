import { computeLayout, fitCamera, zoomAt, serializeStandalone } from './canvas.js'
import { initial, applyChange, assemble, feedback, labels } from '../scripts/review-data.mjs'

const get = (id) => document.getElementById(id)
const board = JSON.parse(get('canvas-data').textContent)
const runtime = JSON.parse(get('runtime').textContent)
const live = !!board.live
const template = live
  ? ''
  : '<!doctype html><!-- html-canvas:standalone -->' + document.documentElement.outerHTML
const multi = board.schemes.length > 1
const palette = ['#2f60be', '#157463', '#9d4f18', '#8242a2', '#af3656', '#256a87', '#705432', '#334296']
const randomId = () =>
  Array.from(crypto.getRandomValues(new Uint8Array(16)), (b) => b.toString(16).padStart(2, '0')).join('')
function preference(key, defaultValue = '') {
  try {
    return localStorage.getItem('review.' + key) || defaultValue
  } catch {
    return defaultValue
  }
}
function remember(key, value) {
  try {
    localStorage.setItem('review.' + key, value)
  } catch {
    notice('浏览器未开启本地保存，身份仅在本次会话有效')
  }
}
let timer
function notice(text) {
  get('message').textContent = text
  get('message').hidden = false
  clearTimeout(timer)
  timer = setTimeout(() => {
    get('message').hidden = true
  }, 3600)
}
function el(tag, cls = '', text) {
  const node = document.createElement(tag)
  if (cls) node.className = cls
  if (text != null) node.textContent = text
  return node
}
function button(text, fn, cls = '') {
  const node = el('button', cls, text)
  node.type = 'button'
  node.onclick = fn
  return node
}
function optionList(node, pairs, value) {
  node.replaceChildren(...pairs.map(([v, t]) => new Option(t, v)))
  if (pairs.some(([v]) => v === value)) node.value = value
}
function pressed(node, value) {
  node.setAttribute('aria-pressed', String(value))
}
function showPanel(open) {
  get('panel').hidden = !open
  pressed(get('toggle'), open)
}
function color(entry) {
  const people = [...new Set(state.notes.flatMap((n) => [n, ...n.replies]).map((n) => n.who || n.by))]
  return palette[Math.max(0, people.indexOf(entry.who || entry.by)) % palette.length]
}
function position(node, area) {
  Object.assign(node.style, {
    left: area.x * 100 + '%',
    top: area.y * 100 + '%',
    width: (area.w || 0) * 100 + '%',
    height: (area.h || 0) * 100 + '%',
  })
}
let name = preference('name')
const token = preference('token', randomId())
remember('token', token)
let me = live ? '' : preference('offline', randomId())
if (!live) remember('offline', me)
let state = initial(board),
  dirty = false,
  editing = null,
  chosen = null,
  annotating = false,
  pins = true
let frame = null,
  scheme = null,
  child = null,
  ready = false,
  focusId = null,
  areas = new Map(),
  drag = null,
  pickTimer
let loading = false
const file = (id) => board.frames.find((f) => f.id === id)
const family = (id) => board.schemes.find((s) => s.pages.includes(id))
function askName() {
  get('name').value = name
  get('login').showModal()
  get('name').select()
}
function named() {
  if (name) return true
  askName()
  return false
}
function allowNavigation() {
  if (loading) return false
  if (!editing) return true
  if (get('body').value.trim() && !confirm('放弃尚未提交的内容？')) return false
  cancel()
  return true
}
get('rename').onclick = askName
get('later').onclick = () => get('login').close()
get('naming').onsubmit = (e) => {
  e.preventDefault()
  const value = get('name').value.trim()
  if (!value) {
    get('name').focus()
    return
  }
  name = value
  remember('name', name)
  get('rename').textContent = name
  get('login').close()
}
get('rename').textContent = name || '填写姓名'
get('project').textContent = board.name
get('project').title = board.name
document.title = board.name + ' · 团队原型评审'
const endpoint = (path) => new URL(path, new URL('./', location.href))
const conn = get('connection')
function status(message, cls = '') {
  conn.className = cls
  conn.textContent = message
}
async function request(path, op) {
  const headers = { 'X-Reviewer': token }
  if (op) headers['Content-Type'] = 'application/json'
  const res = await fetch(endpoint(path), {
    method: op ? 'POST' : 'GET',
    headers,
    body: op ? JSON.stringify(op) : undefined,
  })
  if (!res.ok) throw Error((await res.json()).error)
  return res.json()
}
function accept(result) {
  const userChanged = me !== result.me
  me = result.me
  const options = result.versions.map(({ version }, i) => [
    String(version),
    'V' + version + (i === 0 && version !== board.version ? ' · 新版' : ''),
  ])
  optionList(get('version'), options, String(board.version))
  get('version').disabled = options.length < 2
  if (userChanged || result.state.rev > state.rev) {
    state = result.state
    refreshDisplay()
  }
}
async function sync() {
  try {
    accept(await request('state?v=' + board.version))
    status('已同步', 'online')
  } catch (e) {
    status('同步失败', 'lost')
    notice('同步失败，请检查评审服务 · ' + e.message)
  }
}
if (live) {
  const events = new EventSource(endpoint('events'))
  events.onmessage = sync
  events.onerror = () => status('正在重连', 'lost')
  status('连接中')
} else status('离线副本')
async function mutate(op) {
  if (!named()) return false
  const change = { ...op, name, version: board.version }
  try {
    if (live) accept(await request('change', change))
    else {
      applyChange(state, change, me)
      dirty = true
      status('待保存', 'lost')
      refreshDisplay()
    }
    return true
  } catch (e) {
    if (live) sync()
    notice('未提交 · ' + e.message)
    return false
  }
}
const canvasDoc = () => assemble(board, state)
function saveAs(value, type, filename) {
  const link = el('a')
  link.href = URL.createObjectURL(new Blob([value], { type }))
  link.download = filename
  document.body.append(link)
  link.click()
  link.remove()
  setTimeout(() => URL.revokeObjectURL(link.href), 10000)
}
function exportBoard() {
  if (editing) {
    notice('请先提交或取消正在编辑的内容')
    return
  }
  if (live) {
    location.href = endpoint('export?v=' + board.version).href
    return
  }
  saveAs(
    serializeStandalone(template, canvasDoc()),
    'text/html;charset=utf-8',
    '团队评审-第' + board.version + '版.html',
  )
  dirty = false
  status('已导出')
  notice('请保留新下载的评审副本')
}
async function copy(text) {
  try {
    await navigator.clipboard.writeText(text)
    notice('已复制')
  } catch {
    get('manualText').value = text
    get('manual').showModal()
    get('manualText').select()
  }
}
get('save').hidden = live
get('share').hidden = !live
get('download').hidden = !live
get('save').onclick = get('download').onclick = exportBoard
get('report').onclick = () =>
  saveAs(feedback(canvasDoc()), 'text/markdown;charset=utf-8', '评审反馈-V' + board.version + '.md')
get('copy').onclick = () => copy(feedback(canvasDoc()))
get('share').onclick = () => copy(location.href)
get('send').onclick = () => {
  get('menu').hidden = !get('menu').hidden
  get('send').setAttribute('aria-expanded', String(!get('menu').hidden))
}
document.addEventListener('click', (e) => {
  if (!e.target.closest('#send')) {
    get('menu').hidden = true
    get('send').setAttribute('aria-expanded', 'false')
  }
})
addEventListener('beforeunload', (e) => {
  if (dirty || (editing && get('body').value.trim())) {
    e.preventDefault()
    e.returnValue = true
  }
})
optionList(get('version'), [[String(board.version), 'V' + board.version]], String(board.version))
get('version').disabled = true
get('version').onchange = (e) => {
  if (allowNavigation()) location.href = endpoint('?v=' + e.target.value).href
  else get('version').value = String(board.version)
}
function shotSource(n) {
  return n.shot === true
    ? endpoint('photo?v=' + board.version + '&id=' + encodeURIComponent(n.id)).href
    : n.shot
}
function picture(n) {
  const img = el('img')
  img.alt = '查看选区局部截图'
  img.src = shotSource(n)
  const zoom = button(
    '',
    () => {
      get('image').src = img.src
      get('picture').showModal()
    },
    'shot',
  )
  zoom.append(img)
  return zoom
}
function filtered() {
  return state.notes.filter(
    (n) =>
      (!get('owner').value || get('owner').value === n.by) &&
      (get('status').value === 'any' || n.resolved === (get('status').value === 'done')),
  )
}
function clearFilters() {
  get('owner').value = ''
  get('status').value = 'any'
}
function noteLabel(n) {
  const f = file(n.page)
  const s = family(n.page)
  return [
    multi && s.name !== f.title ? s.name : '',
    f.title,
    n.kind === 'area' ? '区域' : n.kind === 'element' ? '元素' : '位置',
  ]
    .filter(Boolean)
    .join(' · ')
}
function threads() {
  const host = get('notes')
  const where = host.scrollTop
  const authors = [...new Set(state.notes.map((n) => n.by))]
  optionList(get('owner'), [['', '全部成员'], ...authors.map((a) => [a, a])], get('owner').value)
  const items = filtered()
  get('total').textContent = state.notes.length
  get('noteCount').textContent =
    String(items.length) + (items.length === state.notes.length ? '' : ' / ' + state.notes.length)
  host.replaceChildren()
  if (!items.length) {
    const blank = el('div', 'empty')
    const empty = state.notes.length === 0
    blank.innerHTML =
      '<svg viewBox="0 0 120 82" aria-hidden="true"><rect x="8" y="12" width="90" height="59" rx="8" fill="white" stroke="#b4c8e4"/><path d="M18 24h62m-62 9h40M18 60h36" stroke-width="4" stroke="#dae7fa" stroke-linecap="round"/><rect x="34" y="29" width="69" height="26" rx="5" fill="#e6efff" stroke="#305eb9" stroke-width="2" stroke-dasharray="5 3"/><path d="m81 44 24 10-11 3-4 11Z" fill="#315cb3" stroke="white" stroke-width="2"/></svg>'
    blank.append(
      el('h3', '', empty ? '还没有批注' : '没有符合条件的批注'),
      el('p', '', empty ? '点选一个控件，或按住鼠标框出你想讨论的区域。' : '试试查看所有成员和处理状态。'),
    )
    blank.append(
      button(
        empty ? '开始批注' : '清除筛选',
        () => {
          if (empty) {
            if (!frame) openPage(board.schemes[0].pages[0])
            setMode(true)
          } else {
            clearFilters()
            refreshDisplay()
          }
        },
        'primary',
      ),
    )
    if (!editing) host.append(blank)
  }
  for (const n of items.toReversed()) {
    const card = el('article', 'thread' + (n.id === chosen ? ' picked' : ''))
    card.dataset.id = n.id
    card.style.setProperty('--color', color(n))
    const top = button('', () => jump(n), 'jump')
    top.title = '定位批注' + (n.at ? ' · ' + new Date(n.at).toLocaleString('zh-CN') : '')
    const by = el('span', 'by')
    by.append(
      el('span', 'index', n.no),
      el('span', '', n.by),
      el('span', 'status' + (n.resolved ? ' done' : ''), n.resolved ? '已解决' : '待处理'),
    )
    top.append(by, el('span', 'where', noteLabel(n)), el('span', 'comment', n.text))
    card.append(top)
    if (n.shot) card.append(picture(n))
    for (const reply of n.replies) {
      const line = el('div', 'reply')
      line.style.setProperty('--color', color(reply))
      line.append(el('b', '', reply.by), reply.text)
      card.append(line)
    }
    const actions = el('div', 'threadActions')
    actions.append(
      button('回复', () => compose('reply', n)),
      button(n.resolved ? '重新打开' : '解决', () =>
        mutate({ type: 'resolve', page: n.page, id: n.id, done: !n.resolved }),
      ),
    )
    if (n.who === me)
      actions.append(
        button('编辑', () => compose('edit', n), 'muted'),
        button(
          '删除',
          () => {
            if (confirm('删除第 ' + n.no + ' 条批注及其回复？'))
              mutate({ type: 'delete', page: n.page, id: n.id, before: n.text, replyCount: n.replies.length })
          },
          'danger',
        ),
      )
    card.append(actions)
    host.append(card)
  }
  host.scrollTop = where
}
function reveal(id) {
  const list = get('notes')
  const card = [...list.children].find((n) => n.dataset.id === id)
  if (card) list.scrollTop += card.getBoundingClientRect().top - list.getBoundingClientRect().top - 10
}
function jump(note) {
  if (!allowNavigation()) return
  chosen = note.id
  focusId = chosen
  togglePins(true)
  showPanel(true)
  if (frame?.id !== note.page) openPage(note.page, note.id)
  else {
    setMode(false)
    threads()
    track(chosen)
  }
  reveal(note.id)
}
function togglePins(value) {
  pins = value
  pressed(get('pinsToggle'), value)
  get('pinsToggle').textContent = value ? '隐藏标记' : '显示标记'
  drawMarks()
}
get('pinsToggle').onclick = () => togglePins(!pins)
get('status').onchange = get('owner').onchange = () => {
  chosen = null
  refreshDisplay()
}
get('toggle').onclick = () => {
  if (get('panel').hidden || allowNavigation()) showPanel(get('panel').hidden)
}
get('collapse').onclick = () => {
  if (allowNavigation()) showPanel(false)
}
function compose(type, n) {
  if (!named() || !allowNavigation()) return
  if (type !== 'add') jump(n)
  chosen = n.id
  editing = { type, ...n, pending: type === 'add' }
  showPanel(true)
  get('composer').hidden = false
  get('draftTitle').textContent =
    type === 'reply'
      ? '回复 #' + n.no
      : type === 'edit'
        ? '编辑 #' + n.no
        : n.kind === 'area'
          ? '区域批注'
          : '元素批注'
  get('draftShot').textContent = type === 'add' ? '正在截取选区…' : ''
  get('submit').textContent = type === 'reply' ? '发送回复' : type === 'edit' ? '保存修改' : '提交批注'
  get('submit').disabled = editing.pending
  get('body').value = type === 'edit' ? n.text : ''
  get('body').focus()
  threads()
  drawMarks()
  if (editing.pending) pickTimer = setTimeout(() => finishShot(n.id, null), 6500)
}
function finishShot(id, shot) {
  if (editing?.id !== id || !editing.pending) return
  clearTimeout(pickTimer)
  editing.pending = false
  editing.shot = shot
  get('draftShot').replaceChildren(shot ? picture(editing) : '此处截图不可用，将保留位置和文字。')
  get('submit').disabled = false
}
function cancel() {
  clearTimeout(pickTimer)
  editing = null
  get('body').value = ''
  get('composer').hidden = true
  get('draftShot').replaceChildren()
  threads()
  drawMarks()
}
get('cancel').onclick = cancel
get('body').onkeydown = (e) => {
  if ((e.ctrlKey || e.metaKey) && e.key === 'Enter' && !get('submit').disabled) {
    e.preventDefault()
    get('composer').requestSubmit()
  }
}
get('composer').onsubmit = async (e) => {
  e.preventDefault()
  const draft = editing,
    text = get('body').value.trim()
  if (!draft || draft.pending || !text || loading) return
  const { id, type, page, x, y, w, h, kind, anchor, shot } = draft
  let op = { id, type, page, text }
  if (type === 'add') op = { ...op, x, y, w, h, kind, anchor, shot }
  if (type === 'reply') op.replyId = randomId()
  if (type === 'edit') op.before = draft.text
  loading = true
  get('submit').disabled = true
  const ok = await mutate(op)
  loading = false
  get('submit').disabled = false
  if (ok) {
    chosen = id
    cancel()
    if (type === 'add') clearFilters()
    refreshDisplay()
    reveal(id)
  }
}
function choices(id) {
  const line = el('div', 'decisions')
  line.dataset.scheme = id
  for (const [key, value] of Object.entries(labels)) {
    const node = button(
      value,
      () => {
        const before = state.choices[id]?.status || 'keep'
        if (before !== key) mutate({ type: 'choose', id: randomId(), page: id, status: key, before })
      },
      key,
    )
    line.append(node)
  }
  return line
}
function decisions() {
  document.querySelectorAll('.decisions').forEach((line) => {
    const id = line.dataset.scheme
    const c = state.choices[id] || { status: 'keep' }
    for (const b of line.children) pressed(b, b.className === c.status)
    line.title = c.by ? '选择人 · ' + c.by : ''
    const tile = line.closest('.tile')
    if (tile) tile.className = 'tile ' + c.status
  })
}
function marker(entry, box) {
  const mark = el(
    'div',
    'marker' + (entry.resolved ? ' settled' : '') + (chosen === entry.id ? ' chosen' : ''),
  )
  mark.style.setProperty('--color', color(entry))
  mark.dataset.id = entry.id
  position(mark, box)
  const pin = button(entry.no, () => jump(entry))
  pin.title = entry.by + ' · ' + entry.text
  pin.setAttribute('aria-label', '定位批注 ' + entry.no)
  if (box.x < 0.02) pin.style.left = '0'
  if (box.y < 0.025) pin.style.top = '0'
  mark.append(pin)
  return mark
}
function drawMarks() {
  const host = get('marks')
  host.replaceChildren()
  document.querySelectorAll('.tileMarks').forEach((box) => box.replaceChildren())
  if (pins)
    for (const n of filtered()) {
      if (frame) {
        if (n.page !== frame.id) continue
        const rect = areas.has(n.id) ? areas.get(n.id) : n
        if (rect) host.append(marker(n, rect))
      } else {
        const tile = tiles.get(n.page)
        if (tile) tile.querySelector('.tileMarks').append(marker(n, n))
      }
    }
  if (editing?.type === 'add') {
    const outline = el('div', 'marker temp')
    position(outline, editing)
    host.append(outline)
  }
}
function tell(action, data = {}) {
  child?.contentWindow.postMessage({ channel: 'review-host', action, ...data }, '*')
}
function track(focus) {
  if (!frame || !ready) return
  const notes = state.notes
    .filter((n) => n.page === frame.id)
    .map((n) => ({ id: n.id, kind: n.kind, anchor: n.anchor, x: n.x, y: n.y, w: n.w, h: n.h }))
  tell('track', { notes, focus })
}
function refreshDisplay() {
  threads()
  decisions()
  drawMarks()
  track()
}
function setMode(value) {
  if (value && (!named() || !allowNavigation())) return
  annotating = value
  if (value) {
    showPanel(true)
    togglePins(true)
  }
  pressed(get('browse'), !value)
  pressed(get('annotate'), value)
  get('glass').hidden = !value
  get('tip').textContent = value ? '单击选元素，拖动框选区域' : ''
  drag = null
  get('glass').replaceChildren()
}
function escape() {
  if (editing) {
    cancel()
    return
  }
  if (annotating) {
    setMode(false)
    return
  }
  if (frame && multi) overview()
}
get('browse').onclick = () => setMode(false)
get('annotate').onclick = () => setMode(!annotating)
addEventListener('keydown', (e) => {
  if (document.querySelector('dialog[open]')) return
  if (e.key === 'Escape' && !e.isComposing) escape()
})
function point(e) {
  const r = get('surface').getBoundingClientRect()
  return {
    x: Math.min(1, Math.max(0, (e.clientX - r.left) / r.width)),
    y: Math.min(1, Math.max(0, (e.clientY - r.top) / r.height)),
  }
}
function selection(e) {
  const p = point(e)
  return {
    x: Math.min(p.x, drag.x),
    y: Math.min(p.y, drag.y),
    w: Math.abs(p.x - drag.x),
    h: Math.abs(p.y - drag.y),
  }
}
const glass = get('glass')
glass.onpointerdown = (e) => {
  if (e.button !== 0 || !ready) return
  glass.setPointerCapture(e.pointerId)
  drag = { ...point(e), box: el('div', 'marker temp') }
  glass.replaceChildren(drag.box)
  position(drag.box, selection(e))
}
glass.onpointermove = (e) => {
  if (drag) position(drag.box, selection(e))
}
glass.onpointercancel = () => {
  drag = null
  glass.replaceChildren()
}
glass.onpointerup = (e) => {
  if (!drag) return
  const rect = selection(e)
  const element = rect.w * frame.width < 4 || rect.h * frame.height < 4
  if (element) Object.assign(rect, { x: drag.x, y: drag.y, w: 0, h: 0 })
  tell('pick', { rect, kind: element ? 'element' : 'area', request: randomId() })
  drag = null
}
function prototype(f, interactive) {
  const box = el('iframe')
  box.title = '原型 · ' + f.title
  box.sandbox = 'allow-scripts'
  box.referrerPolicy = 'no-referrer'
  box.width = f.width
  box.height = f.height
  if (interactive) {
    const tag = (code) => '<script>' + code + '<' + '/script>'
    box.srcdoc = f.html + tag(runtime.capture) + tag(runtime.detector)
  } else {
    box.tabIndex = -1
    box.srcdoc = f.html
  }
  return box
}
addEventListener('message', (e) => {
  const msg = e.data
  if (!child || e.source !== child.contentWindow || msg?.channel !== 'prototype-review') return
  if (msg.event === 'ready') {
    ready = true
    track(focusId)
  }
  if (msg.event === 'boxes') {
    areas = new Map(msg.boxes.map((p) => [p.id, p.box]))
    if (focusId && areas.has(focusId)) {
      if (!areas.get(focusId)) notice('原型状态已变化，请对照批注截图或恢复原来的筛选。')
      focusId = null
    }
    drawMarks()
  }
  if (msg.event === 'escape') escape()
  if (msg.event === 'navigate') {
    const target = new URL(msg.href, 'https://prototype.local/' + frame.id)
    const path = decodeURIComponent(target.pathname.slice(1))
    if (!scheme.pages.includes(path)) {
      notice('这个链接没有列入当前方案，请核对页面清单')
      return
    }
    if (allowNavigation()) openPage(path)
  }
  if (msg.event === 'picked' && annotating) {
    setMode(false)
    if (!msg.area) {
      notice('没有选中内容，请重新框选')
      return
    }
    compose('add', { ...msg.area, id: msg.request, page: frame.id })
  }
  if (msg.event === 'capture') finishShot(msg.request, msg.shot)
})
function resize() {
  if (!frame) {
    if (layout) fitBoard()
    return
  }
  const host = get('preview'),
    surface = get('surface')
  const k = Math.min((host.clientWidth - 26) / frame.width, (host.clientHeight - 26) / frame.height, 1.22)
  const width = Math.round(frame.width * k),
    height = Math.round(frame.height * k)
  Object.assign(surface.style, {
    left: Math.round((host.clientWidth - width) / 2) + 'px',
    top: Math.round((host.clientHeight - height) / 2) + 'px',
    width: width + 'px',
    height: height + 'px',
  })
  child.style.transform = 'scale(' + width / frame.width + ',' + height / frame.height + ')'
}
function openPage(id, focus) {
  const next = file(id)
  if (!next) return
  if (!frame) showPanel(true)
  frame = next
  scheme = family(id)
  chosen = focus || null
  focusId = chosen
  get('field').hidden = true
  get('preview').hidden = false
  get('world').replaceChildren()
  tiles.clear()
  get('overview').hidden = !multi
  get('decision').hidden = !multi
  get('compareTitle').hidden = true
  get('scheme').hidden = !multi
  get('page').hidden = scheme.pages.length < 2
  get('selectors').hidden = false
  get('modes').hidden = false
  optionList(
    get('scheme'),
    board.schemes.map((s) => [s.pages[0], s.name]),
    scheme.pages[0],
  )
  optionList(
    get('page'),
    scheme.pages.map((p) => [
      p,
      file(p).title === scheme.name
        ? p
            .split('/')
            .pop()
            .replace(/\.html?$/i, '')
        : file(p).title,
    ]),
    id,
  )
  get('decision').replaceChildren(...(multi ? [choices(scheme.pages[0])] : []))
  ready = false
  areas.clear()
  child?.remove()
  child = prototype(frame, true)
  get('surface').prepend(child)
  setMode(false)
  togglePins(true)
  resize()
  refreshDisplay()
  const active = child
  setTimeout(() => {
    if (active === child && !ready) notice('原型脚本未就绪，请检查页面脚本或内容安全策略。')
  }, 4500)
}
get('scheme').onchange = (e) => {
  if (allowNavigation()) openPage(e.target.value)
  else e.target.value = scheme.pages[0]
}
get('page').onchange = (e) => {
  if (allowNavigation()) openPage(e.target.value)
  else e.target.value = frame.id
}
const field = get('field'),
  world = get('world'),
  tiles = new Map(),
  offsets = new Map()
let layout, cam, panning
function moveCamera(c) {
  cam = c
  world.style.transform = 'translate(' + c.x + 'px,' + c.y + 'px) scale(' + c.scale + ')'
  get('scale').textContent = Math.round(c.scale * 100) + '%'
}
function fitBoard() {
  const c = fitCamera(layout.width, layout.height, field.clientWidth, field.clientHeight, {
    top: 5,
    left: 16,
    bottom: 44,
    right: 16,
  })
  moveCamera({ ...c, x: c.x - layout.minX * c.scale, y: c.y - layout.minY * c.scale })
}
function positionTiles() {
  layout = computeLayout(board.schemes.map((s) => ({ ...file(s.pages[0]), ...offsets.get(s.pages[0]) })))
  for (const node of world.querySelectorAll('svg,.group')) node.remove()
  const svg = document.createElementNS('http://www.w3.org/2000/svg', 'svg')
  for (const w of layout.wires) {
    const p = document.createElementNS(svg.namespaceURI, 'path')
    p.setAttribute('fill', w.arrow ? '#6c84cb' : 'none')
    p.setAttribute('stroke', '#6c84cb')
    p.setAttribute('stroke-width', '2')
    if (w.arrow) {
      const [x, y] = w.arrow
      p.setAttribute('transform', 'rotate(' + w.angle + ' ' + x + ' ' + y + ')')
      p.setAttribute(
        'd',
        'M' + (x - 4.5) + ' ' + (y - 8) + 'L' + x + ' ' + y + 'L' + (x + 4.5) + ' ' + (y - 8) + 'Z',
      )
    } else p.setAttribute('d', w.d)
    svg.append(p)
  }
  world.prepend(svg)
  for (const head of layout.heads) {
    const group = el('div', 'group', head.number + '　' + head.title)
    Object.assign(group.style, { left: head.x + 'px', top: head.y + 'px' })
    world.append(group)
  }
  for (const item of layout.items) {
    const f = file(item.id),
      s = family(item.id)
    let tile = tiles.get(f.id)
    if (!tile) {
      tile = el('article', 'tile')
      tiles.set(f.id, tile)
      tile.dataset.id = f.id
      const header = el('div', 'tileHead')
      header.append(
        button(s.name, () => openPage(f.id), 'tileName'),
        choices(f.id),
      )
      const thumb = el('div', 'thumb')
      thumb.style.height = item.h + 'px'
      thumb.ondblclick = () => openPage(f.id)
      const display = prototype(f, false)
      display.style.transform = 'scale(' + item.scale + ')'
      thumb.append(display, el('div', 'tileMarks'))
      tile.append(header, thumb)
      if (f.description) tile.append(el('p', '', f.description))
      world.append(tile)
    }
    Object.assign(tile.style, { left: item.x + 'px', top: item.y + 'px', width: item.w + 'px' })
  }
}
function overview() {
  if (!allowNavigation()) return
  child?.remove()
  child = null
  frame = null
  scheme = null
  chosen = null
  focusId = null
  setMode(false)
  get('field').hidden = false
  get('preview').hidden = true
  for (const id of ['overview', 'decision', 'selectors', 'modes']) get(id).hidden = true
  get('compareTitle').hidden = false
  get('compareTitle').textContent = '全部方案 · ' + board.schemes.length
  get('tip').textContent = '双击方案开始评审，滚轮缩放，拖动空白处平移'
  showPanel(false)
  positionTiles()
  fitBoard()
  refreshDisplay()
}
get('overview').onclick = overview
get('fit').onclick = fitBoard
get('resetLayout').onclick = () => {
  offsets.clear()
  positionTiles()
  fitBoard()
}
function zoomCenter(n) {
  moveCamera(zoomAt(cam, field.clientWidth / 2, field.clientHeight / 2, n))
}
get('minus').onclick = () => zoomCenter(cam.scale * 0.8)
get('plus').onclick = () => zoomCenter(cam.scale * 1.25)
get('scale').onclick = () => zoomCenter(1)
field.addEventListener(
  'wheel',
  (e) => {
    e.preventDefault()
    const area = field.getBoundingClientRect()
    moveCamera(
      zoomAt(cam, e.clientX - area.left, e.clientY - area.top, cam.scale * Math.exp(-e.deltaY * 0.0014)),
    )
  },
  { passive: false },
)
field.onpointerdown = (e) => {
  if (e.button !== 0 || e.target.closest('button,.zoom,.thumb')) return
  const tile = e.target.closest('.tile')
  field.setPointerCapture(e.pointerId)
  panning = { origin: tile ? layout.byId.get(tile.dataset.id) : cam, tile, x: e.clientX, y: e.clientY }
}
field.onpointermove = (e) => {
  if (!panning) return
  const { origin, tile, x, y } = panning
  if (tile) {
    offsets.set(tile.dataset.id, {
      x: origin.x + (e.clientX - x) / cam.scale,
      y: origin.y + (e.clientY - y) / cam.scale,
    })
    positionTiles()
  } else moveCamera({ ...cam, x: origin.x + e.clientX - x, y: origin.y + e.clientY - y })
}
field.onpointerup = field.onpointercancel = () => {
  panning = null
}
new ResizeObserver(resize).observe(get('stage'))
if (multi) overview()
else {
  showPanel(true)
  openPage(board.schemes[0].pages[0])
}
if (!name) askName()
