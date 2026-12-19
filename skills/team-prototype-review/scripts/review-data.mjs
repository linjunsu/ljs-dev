// This module runs unchanged in the standalone viewer and inside the write transaction.
export const labels = { adopt: '采纳', reject: '弃用', keep: '保留' }
export function required(ok, message, status = 400) {
  if (!ok) throw Object.assign(new Error(message), { status })
}
function text(value, max = 2000) {
  required(typeof value === 'string' && value.trim() && value.length <= max, '请填写 1 至 ' + max + ' 字')
  return value.trim()
}
const eachRect = ['x', 'y', 'w', 'h']
function areaOf(note) {
  const { x, y, w, h, anchor, kind } = note
  required(
    eachRect.every((k) => Number.isFinite(note[k]) && note[k] >= 0 && note[k] <= 1) &&
      x + w <= 1.00001 &&
      y + h <= 1.00001 &&
      w > 0 &&
      h > 0,
    '选区超出原型',
  )
  required(kind === 'element' || kind === 'area', '请选择元素或框选区域')
  required(
    anchor &&
      typeof anchor.selector === 'string' &&
      typeof anchor.label === 'string' &&
      Array.isArray(anchor.scroll) &&
      anchor.scroll.every(
        (s) => typeof s.path === 'string' && Number.isFinite(s.x) && Number.isFinite(s.y),
      ) &&
      Number.isFinite(anchor.left) &&
      Number.isFinite(anchor.top) &&
      JSON.stringify(anchor).length < 16384,
    '定位信息不完整',
  )
  return { x, y, w, h, kind, anchor }
}
export function initial(board) {
  const notes = [],
    choices = {}
  let number = board.number || 0
  for (const f of board.frames) {
    if (f.status && f.status !== 'keep') choices[f.id] = { status: f.status, by: f.decidedBy || '' }
    for (const n of f.notes || []) {
      const no = n.no || ++number
      number = Math.max(number, no)
      notes.push({ replies: [], by: '原评审人', resolved: false, ...n, no, page: f.id })
    }
  }
  return { notes, choices, number, rev: board.rev || 0 }
}
export function assemble(board, state) {
  return {
    ...board,
    rev: state.rev,
    number: state.number,
    frames: board.frames.map((f) => ({
      ...f,
      status: state.choices[f.id]?.status || 'keep',
      decidedBy: state.choices[f.id]?.by || '',
      notes: state.notes.filter((n) => n.page === f.id),
    })),
  }
}
export function applyChange(state, op, who, now = new Date().toISOString()) {
  const by = text(op.name, 24)
  const id = text(op.id, 96)
  required(/^[a-z\d_-]+$/i.test(id), '记录编号无效')
  const entry = state.notes.find((n) => n.id === id)
  const stamp = { id, by, who, at: now }
  if (op.type === 'choose') {
    required(Object.hasOwn(labels, op.status), '选择无效')
    const seen = state.choices[op.page]?.status || 'keep'
    required(seen === op.before || seen === op.status, '同事刚刚更改了方案选择，请确认后重试', 409)
    state.choices[op.page] = { status: op.status, by }
  } else if (op.type === 'add') {
    required(!entry, '这条批注已提交', 409)
    const region = areaOf(op)
    const body = text(op.text)
    state.notes.push({
      ...stamp,
      ...region,
      page: op.page,
      no: ++state.number,
      text: body,
      replies: [],
      resolved: false,
      shot: op.shot || null,
    })
  } else {
    required(entry && entry.page === op.page, '批注已被删除，或不属于该页', 409)
    if (op.type === 'resolve') {
      required(typeof op.done === 'boolean', '状态不正确')
      entry.resolved = op.done
      entry.handledBy = by
    } else if (op.type === 'reply') {
      const rid = text(op.replyId, 96)
      required(!entry.replies.some((r) => r.id === rid), '回复已提交', 409)
      entry.replies.push({ ...stamp, id: rid, text: text(op.text) })
    } else {
      required(op.type === 'edit' || op.type === 'delete', '不支持的操作')
      required(entry.who === who, '只能修改或删除自己发布的批注', 403)
      required(entry.text === op.before, '批注已更新，请先查看最新内容', 409)
      if (op.type === 'edit') {
        entry.text = text(op.text)
        entry.edited = now
      } else {
        required(entry.replies.length === op.replyCount, '回复数量有变化，请重新确认删除', 409)
        state.notes.splice(state.notes.indexOf(entry), 1)
      }
    }
  }
  state.rev++
}
function clean(str) {
  return String(str)
    .replace(/\p{Cc}/gu, ' ')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
}
export function feedback(board, imagePath) {
  const lines = [
    '# ' + clean(board.name) + ' · 第 ' + board.version + ' 版',
    '',
    '坐标以页面预览左上角为原点，依次为左、上、宽、高。',
    '',
  ]
  for (const scheme of board.schemes) {
    const items = scheme.pages.map((id) => board.frames.find((f) => f.id === id))
    const status = items[0].status
    const suffix =
      board.schemes.length > 1
        ? ' · ' + labels[status] + (items[0].decidedBy ? '（' + clean(items[0].decidedBy) + '）' : '')
        : ''
    lines.push('## ' + clean(scheme.name) + suffix, '')
    for (const f of items) {
      lines.push('### ' + clean(f.title) + ' · ' + clean(f.id) + ' · ' + f.width + ' × ' + f.height)
      if (f.parents?.length) lines.push('来源 ' + f.parents.map(clean).join('、'))
      if (!f.notes.length) lines.push('暂无批注')
      for (const n of f.notes) {
        const rect = eachRect
          .filter((k) => n[k] != null)
          .map((k) => Math.round(n[k] * 1000) / 10 + '%')
          .join('，')
        lines.push(
          '',
          '#### #' +
            n.no +
            ' · ' +
            (n.resolved ? '已解决' : '待处理') +
            ' · ' +
            clean(n.by) +
            (n.at ? ' · ' + n.at : ''),
          clean(n.text),
          '',
          (n.kind === 'area' ? '框选' : n.kind === 'element' ? '元素' : '位置') + '（' + rect + '）',
        )
        if (n.anchor) {
          lines.push('目标 ' + clean(n.anchor.label) + ' · ' + clean(n.anchor.selector))
          if (n.anchor.scroll.length) lines.push('滚动位置 ' + clean(JSON.stringify(n.anchor.scroll)))
        }
        if (n.shot && imagePath) lines.push('![批注 ' + n.no + '](' + imagePath(n) + ')')
        if (n.handledBy) lines.push('状态更新人 ' + clean(n.handledBy))
        for (const reply of n.replies)
          lines.push('> ' + clean(reply.by) + ' · ' + reply.at + ' ' + clean(reply.text))
      }
      lines.push('')
    }
  }
  return lines.join('\n')
}
