// HTML Canvas · tt-a1i · MIT · d14f248589580dd6d87e6412ae0ddb936e10ee05

var PAD = 44 // outer margin of the laid out board, canvas units
var GUTTER = 135 // base column -> children column
var ITEM_GAP = 34 // gap between sibling cards
var ROW_GAP = 40 // gap between group rows
var SUB_GAP = 22 // gap before a wrapped sub row of the same group
var BLOCK_GAP = 64 // gap between base blocks
var TITLE_H = 42 // group title line box
var BUS_DY = 9 // branch bus below the group title
var STUB = 22 // branch bus -> card top
var ROW_MAX_W = 1564 // a group row wraps beyond this width
var DISPLAY_MAX_W = 360 // mobile and component preview width
var DISPLAY_MAX_H = 760
var BAR_H = 52 // card title bar
var DESC_H = 54 // card description block (two clamped lines)
var ZOOM_MIN = 0.12
var ZOOM_MAX = 4
function clamp(v, lo, hi) {
  return v < lo ? lo : v > hi ? hi : v
}
function num(v) {
  return Math.round(v * 100) / 100
}
function compareText(a, b) {
  return String(a).localeCompare(String(b), undefined, { numeric: true, sensitivity: 'base' })
}
function parseParents(src) {
  var raw = []
  if (src && Array.isArray(src.parents) && src.parents.length) {
    raw = src.parents
  } else if (src && src.parent != null && src.parent !== '') {
    raw = String(src.parent).split(/[,，]/)
  }
  var out = []
  var seen = new Set()
  for (var i = 0; i < raw.length; i++) {
    if (raw[i] == null) continue
    var id = String(raw[i]).trim()
    if (!id || seen.has(id)) continue
    seen.add(id)
    out.push(id)
  }
  return out
}

/* ================================= layout ================================= */

function displaySize(width, height) {
  var w = Number(width) > 0 ? Number(width) : 1280
  var h = Number(height) > 0 ? Number(height) : 800
  var wide = w >= 760 && w > h
  var s = Math.min(1, (wide ? 640 : DISPLAY_MAX_W) / w, DISPLAY_MAX_H / h)
  return {
    w: Math.max(286, Math.round(w * s)),
    h: Math.max(1, Math.round(h * s)),
    nw: w,
    nh: h,
    scale: s,
  }
}

/* "01-Search" -> { number: 1, title: "Search" } */
function splitGroup(name) {
  var raw = String(name == null ? '' : name)
  var m = raw.match(/^\s*(\d{1,3})\s*[-_.\u00b7\u3001:\uff1a/]+\s*(.*)$/)
  if (!m) m = raw.match(/^\s*(\d{1,3})\s+(.+)$/)
  if (m) return { number: Number(m[1]), title: (m[2] || '').trim() || raw.trim() }
  return { number: null, title: raw.trim() }
}

function flowRows(rows, x0, y0) {
  var bands = []
  var y = y0
  for (var r = 0; r < rows.length; r++) {
    var row = rows[r]
    var maxW = row.items.reduce(function (m, it) {
      return Math.max(m, it.w)
    }, 0)
    var per = Math.max(1, Math.floor((ROW_MAX_W + ITEM_GAP) / (maxW + ITEM_GAP)))
    var hasHead = row.title !== ''
    for (var i = 0, first = true; i < row.items.length; i += per, first = false) {
      var chunk = row.items.slice(i, i + per)
      var headH = first ? (hasHead ? TITLE_H + BUS_DY : 0) : SUB_GAP
      var busY = y + headH
      var top = busY + STUB
      var x = x0,
        x1 = x0,
        h = 0
      for (var k = 0; k < chunk.length; k++) {
        var it = chunk[k]
        it.x = x
        it.y = top
        it.band = bands.length
        x += it.w + ITEM_GAP
        x1 = Math.max(x1, it.x + it.w)
        h = Math.max(h, it.cardH)
      }
      bands.push({
        row: row,
        items: chunk,
        x0: x0,
        x1: x1,
        busY: busY,
        top: top,
        bottom: top + h,
        head: first && hasHead,
        headY: first && hasHead ? y : null,
      })
      y = top + h + ROW_GAP
    }
  }
  return { bands: bands, height: Math.max(0, y - ROW_GAP - y0) }
}

function layoutLaterColumns(items, startX, blockTop, blockHeight, bands) {
  var byId = new Map()
  items.forEach(function (it) {
    byId.set(it.id, it)
  })
  var byDepth = new Map()
  items.forEach(function (it) {
    if (it.depth < 2) return
    if (!byDepth.has(it.depth)) byDepth.set(it.depth, [])
    byDepth.get(it.depth).push(it)
  })
  var depths = Array.from(byDepth.keys()).sort(function (a, b) {
    return a - b
  })
  var colRight = startX - GUTTER
  var height = blockHeight

  depths.forEach(function (depth) {
    var list = byDepth.get(depth)
    var colX = colRight + GUTTER
    list.forEach(function (it) {
      var sum = 0,
        count = 0
      it.parentIds.forEach(function (pid) {
        var p = byId.get(pid)
        if (!p) return
        sum += p.y + p.cardH / 2
        count++
      })
      it.targetY = count ? sum / count : blockTop + it.cardH / 2
    })

    var groupMap = new Map()
    var clusters = []
    list.forEach(function (it) {
      if (!it.group) {
        clusters.push({
          group: '',
          number: null,
          title: '',
          items: [it],
          hasHead: false,
          targetY: it.targetY,
        })
        return
      }
      if (!groupMap.has(it.group)) {
        var info = splitGroup(it.group)
        var cluster = {
          group: it.group,
          number: info.number,
          title: info.title,
          items: [],
          hasHead: info.title !== '',
          targetY: 0,
        }
        groupMap.set(it.group, cluster)
        clusters.push(cluster)
      }
      groupMap.get(it.group).items.push(it)
    })

    clusters.forEach(function (c) {
      c.items.sort(function (a, b) {
        return a.targetY - b.targetY || compareText(a.id, b.id)
      })
      var sum = c.items.reduce(function (s, it) {
        return s + it.targetY
      }, 0)
      c.targetY = sum / c.items.length
    })
    clusters.sort(function (a, b) {
      return a.targetY - b.targetY || compareText(a.group || a.items[0].id, b.group || b.items[0].id)
    })

    var cursorY = blockTop
    var nextRight = colX
    clusters.forEach(function (c) {
      var headH = c.hasHead ? TITLE_H + 14 : 0
      var itemsH =
        c.items.reduce(function (s, it) {
          return s + it.cardH
        }, 0) +
        Math.max(0, c.items.length - 1) * ITEM_GAP
      var clusterH = headH + itemsH
      var desiredTop = Math.max(blockTop, Math.round(c.targetY - clusterH / 2))
      var top = Math.max(cursorY, desiredTop)
      var curY = top + headH
      var maxW = 0
      var bandIndex = bands.length
      c.items.forEach(function (it) {
        it.x = colX
        it.y = curY
        it.band = bandIndex
        curY += it.cardH + ITEM_GAP
        maxW = Math.max(maxW, it.w)
      })
      var bottom = top + clusterH
      bands.push({
        row: { group: c.group, number: c.number, title: c.title, items: c.items, minDepth: depth },
        items: c.items,
        x0: colX,
        x1: colX + maxW,
        busY: top + headH - STUB,
        top: top + headH,
        bottom: bottom,
        head: c.hasHead,
        headY: c.hasHead ? top : null,
      })
      cursorY = bottom + ROW_GAP
      nextRight = Math.max(nextRight, colX + maxW)
      height = Math.max(height, bottom - blockTop)
    })

    colRight = nextRight
  })

  return height
}

/*
 * Deterministic auto layout. A root frame that is the parent of grouped
 * frames becomes the left origin; its depth-1 descendants form numbered group
 * rows to the right, and depth >= 2 iterations expand in columns further right.
 * Frames without children keep their own rows. Persisted x/y overrides the
 * slot, wires follow the real boxes.
 */
function computeLayout(frames) {
  var items = (frames || []).map(function (f, index) {
    var size = displaySize(f.width, f.height)
    var descH = f.description ? DESC_H : 0
    var px = Number.isFinite(Number(f.x)) && f.x !== null && f.x !== '' ? Number(f.x) : null
    var py = Number.isFinite(Number(f.y)) && f.y !== null && f.y !== '' ? Number(f.y) : null
    var rawParents = parseParents(f)
    return {
      id: String(f.id),
      index: index,
      group: String(f.group || ''),
      rawParents: rawParents,
      parent: rawParents[0] || null,
      parentIds: [],
      x: 0,
      y: 0,
      px: px,
      py: py,
      w: size.w,
      h: size.h,
      nw: size.nw,
      nh: size.nh,
      scale: size.scale,
      barH: BAR_H,
      descH: descH,
      cardH: BAR_H + size.h + descH,
      parentId: null,
      depth: 0,
      rootId: null,
      anchorId: null,
      band: -1,
    }
  })

  var byId = new Map()
  items.forEach(function (it) {
    byId.set(it.id, it)
  })

  items.forEach(function (it) {
    it.parentIds = it.rawParents.filter(function (pid) {
      return pid !== it.id && byId.has(pid)
    })
  })

  // Break any cycle across the full parent graph so layout always sees a DAG.
  var color = new Map()
  function visit(it) {
    color.set(it.id, 1)
    var kept = []
    for (var i = 0; i < it.parentIds.length; i++) {
      var pid = it.parentIds[i]
      var st = color.get(pid) || 0
      if (st === 1) continue
      if (st === 0) visit(byId.get(pid))
      kept.push(pid)
    }
    it.parentIds = kept
    color.set(it.id, 2)
  }
  items.forEach(function (it) {
    if (!color.get(it.id)) visit(it)
  })

  items.forEach(function (it) {
    it.parentId = it.parentIds[0] || null
  })

  var depthMemo = new Map()
  function depthOf(it) {
    if (depthMemo.has(it.id)) return depthMemo.get(it.id)
    var d = 0
    for (var i = 0; i < it.parentIds.length; i++) {
      var p = byId.get(it.parentIds[i])
      if (p) d = Math.max(d, depthOf(p) + 1)
    }
    depthMemo.set(it.id, d)
    return d
  }
  items.forEach(function (it) {
    it.depth = depthOf(it)
    var cur = it,
      guard = 0
    while (cur.parentId && guard++ < 256) cur = byId.get(cur.parentId)
    it.rootId = cur.id
  })

  var kids = new Map()
  items.forEach(function (it) {
    it.parentIds.forEach(function (pid) {
      if (!kids.has(pid)) kids.set(pid, [])
      kids.get(pid).push(it)
    })
  })

  var anchors = items.filter(function (it) {
    return !it.parentIds.length && kids.has(it.id)
  })
  var loose = items.filter(function (it) {
    return !it.parentIds.length && !kids.has(it.id)
  })

  function makeRows(list) {
    var groups = new Map()
    list.forEach(function (it) {
      if (!groups.has(it.group)) groups.set(it.group, [])
      groups.get(it.group).push(it)
    })
    var rows = []
    groups.forEach(function (arr, key) {
      arr.sort(function (a, b) {
        return a.depth - b.depth || compareText(a.id, b.id)
      })
      var info = splitGroup(key)
      rows.push({
        group: key,
        number: info.number,
        title: info.title,
        items: arr,
        minDepth: arr.reduce(function (m, it) {
          return Math.min(m, it.depth)
        }, 99),
      })
    })
    rows.sort(function (a, b) {
      return a.minDepth - b.minDepth || compareText(a.group, b.group)
    })
    return rows
  }

  var anchorW = anchors.reduce(function (m, it) {
    return Math.max(m, it.w)
  }, 0)
  var childX = PAD + (anchors.length ? anchorW + GUTTER : 0)
  var blocks = []
  var y = PAD

  anchors.forEach(function (anchor) {
    var descendants = items.filter(function (it) {
      return it.rootId === anchor.id && it.depth > 0
    })
    var round1 = descendants.filter(function (it) {
      return it.depth === 1
    })
    var later = descendants.filter(function (it) {
      return it.depth >= 2
    })
    var res = flowRows(makeRows(round1), childX, y)
    var blockHeight = Math.max(res.height, anchor.cardH)
    anchor.anchorId = anchor.id
    anchor.x = PAD
    anchor.y = y + Math.max(0, Math.round((res.height - anchor.cardH) * 0.28))
    if (later.length) {
      var r1Right = round1.reduce(function (m, it) {
        return Math.max(m, it.x + it.w)
      }, childX - GUTTER)
      var scope = items.filter(function (it) {
        return it.id === anchor.id || it.rootId === anchor.id
      })
      blockHeight = layoutLaterColumns(scope, r1Right + GUTTER, y, blockHeight, res.bands)
    }
    blocks.push({ anchor: anchor, bands: res.bands, top: y, bottom: y + blockHeight })
    y += blockHeight + BLOCK_GAP
  })

  if (loose.length) {
    var res2 = flowRows(makeRows(loose), anchors.length ? childX : PAD, y)
    blocks.push({ anchor: null, bands: res2.bands, top: y, bottom: y + res2.height })
    y += res2.height + BLOCK_GAP
  }

  var seq = 0
  var heads = []
  blocks.forEach(function (block) {
    block.bands.forEach(function (band) {
      if (band.head) {
        seq++
        if (band.row.number == null) band.row.number = seq
        heads.push({ x: band.x0, y: band.headY, number: band.row.number, title: band.row.title, band: band })
      }
    })
  })

  items.forEach(function (it) {
    // persisted positions win over the slot
    if (it.px !== null && it.py !== null) {
      it.x = Math.round(it.px)
      it.y = Math.round(it.py)
    }
  })

  var minX = 0,
    minY = 0,
    maxX = 0,
    maxY = 0
  items.forEach(function (it) {
    minX = Math.min(minX, it.x - PAD)
    minY = Math.min(minY, it.y - PAD)
    maxX = Math.max(maxX, it.x + it.w)
    maxY = Math.max(maxY, it.y + it.cardH)
  })

  var layout = {
    items: items,
    byId: byId,
    blocks: blocks,
    heads: heads,
    anchorW: anchorW,
    childX: childX,
    minX,
    minY,
    maxX,
    maxY,
    width: Math.ceil(maxX - minX + PAD),
    height: Math.ceil(maxY - minY + PAD),
    wires: [],
  }
  layout.wires = computeWires(layout)
  return layout
}

// Round-1 single-parent siblings share a line above their row. Multi-parent
// merges, moved frames, and later iterations connect directly to each parent.
function computeWires(layout) {
  const wires = []
  const busEdges = new Set()
  const path = (d) => wires.push({ d })
  const arrow = (x, y, angle = 0) => wires.push({ arrow: [x, y], angle })
  for (const block of layout.blocks) {
    const base = block.anchor
    if (!base || base.px !== null) continue
    const rows = block.bands
      .map((band) => ({
        y: band.busY,
        items: band.items.filter(
          (it) => it.depth === 1 && it.parentIds.length === 1 && it.parentId === base.id && it.px === null,
        ),
      }))
      .filter((row) => row.items.length)
    rows.forEach((row, index) => {
      const x = base.x + base.w
      const y = base.y + base.cardH * ((index + 0.55) / (rows.length + 0.1))
      const turn = row.items[0].x
      const end = row.items.at(-1)
      const right = end.x + end.w / 2
      const bus = row.y
      path(`M${x} ${num(y)} C${x + 68} ${num(y)} ${turn - 68} ${bus} ${turn} ${bus} H${right - 16}`)
      for (const it of row.items) {
        const cx = it.x + it.w / 2
        path(`M${cx - 16} ${bus} Q${cx} ${bus} ${cx} ${bus + 16} V${it.y - 5}`)
        arrow(cx, it.y)
        busEdges.add(base.id + '->' + it.id)
      }
    })
  }

  const incoming = new Map()
  const pushSide = (childId, side, edge) => {
    const key = childId + ':' + side
    if (!incoming.has(key)) incoming.set(key, [])
    incoming.get(key).push(edge)
  }

  for (const it of layout.items) {
    const pids = Array.isArray(it.parentIds) ? it.parentIds : it.parentId ? [it.parentId] : []
    for (const pid of pids) {
      if (busEdges.has(pid + '->' + it.id)) continue
      const parent = layout.byId.get(pid)
      if (!parent) continue
      const clearLeft = parent.x + parent.w <= it.x
      const clearRight = it.x + it.w <= parent.x
      if (clearLeft) {
        pushSide(it.id, 'left', { parent, it })
      } else if (clearRight) {
        pushSide(it.id, 'right', { parent, it })
      } else if (parent.y > it.y + it.cardH) {
        const x1 = parent.x + parent.w / 2,
          x2 = it.x + it.w / 2
        const y1 = parent.y,
          y2 = it.y + it.cardH
        const mid = num((y1 + y2) / 2)
        path(`M${x1} ${y1} C${x1} ${mid} ${x2} ${mid} ${x2} ${y2 + 4}`)
        arrow(x2, y2, 180)
      } else if (it.y > parent.y + parent.cardH) {
        const x1 = parent.x + parent.w / 2,
          x2 = it.x + it.w / 2
        const y1 = parent.y + parent.cardH,
          y2 = it.y
        const mid = num((y1 + y2) / 2)
        path(`M${x1} ${y1} C${x1} ${mid} ${x2} ${mid} ${x2} ${y2 - 4}`)
        arrow(x2, y2, 0)
      } else {
        const right = parent.x < it.x
        pushSide(it.id, right ? 'left' : 'right', { parent, it })
      }
    }
  }

  const usedLanes = []
  for (const [key, edges] of incoming.entries()) {
    const fromLeft = key.endsWith(':left')
    edges.sort(
      (a, b) =>
        a.parent.y + a.parent.cardH / 2 - (b.parent.y + b.parent.cardH / 2) ||
        a.parent.x - b.parent.x ||
        compareText(a.parent.id, b.parent.id),
    )
    const count = edges.length
    edges.forEach(({ parent, it }, idx) => {
      const ratio = count === 1 ? 0.5 : 0.22 + (0.78 - 0.22) * (idx / (count - 1))
      const x1 = fromLeft ? parent.x + parent.w : parent.x
      const x2 = fromLeft ? it.x : it.x + it.w
      const y1 = num(parent.y + parent.cardH / 2)
      const y2 = num(it.y + it.cardH * ratio)
      const spanMin = Math.min(x1, x2)
      const spanMax = Math.max(x1, x2)
      const blockers = layout.items.filter(
        (other) =>
          other.id !== parent.id &&
          other.id !== it.id &&
          other.x < spanMax &&
          other.x + other.w > spanMin &&
          other.y < y1 + 12 &&
          other.y + other.cardH > y1 - 12,
      )
      if (!blockers.length) {
        const mid = num((x1 + x2) / 2)
        path(`M${x1} ${y1} C${mid} ${y1} ${mid} ${y2} ${x2 + (fromLeft ? -4 : 4)} ${y2}`)
        arrow(x2, y2, fromLeft ? -90 : 90)
        return
      }
      const sx = num(parent.x + parent.w / 2)
      const sy = num(parent.y + parent.cardH)
      const maxBottom = blockers.reduce((m, b) => Math.max(m, b.y + b.cardH), sy)
      const edgeX = fromLeft
        ? blockers.reduce((m, b) => Math.max(m, b.x + b.w), x1)
        : blockers.reduce((m, b) => Math.min(m, b.x), x1)
      const exitX = num(fromLeft ? Math.min(x2 - 12, edgeX + 24) : Math.max(x2 + 12, edgeX - 24))
      const laneMin = Math.min(sx, exitX)
      const laneMax = Math.max(sx, exitX)
      let laneY = maxBottom + 18
      let tries = 0
      while (
        tries < 20 &&
        usedLanes.some((u) => Math.abs(u.y - laneY) < 6 && u.minX < laneMax && u.maxX > laneMin)
      ) {
        laneY += 7
        tries++
      }
      usedLanes.push({ y: laneY, minX: laneMin, maxX: laneMax })
      const dir = exitX >= sx ? 1 : -1
      const r = Math.min(12, Math.max(0, (laneY - sy) * 0.5), Math.abs(exitX - sx) * 0.5)
      const mid = num((exitX + x2) / 2)
      const ly = num(laneY)
      path(
        `M${sx} ${sy} V${num(laneY - r)} Q${sx} ${ly} ${num(sx + dir * r)} ${ly} H${exitX} C${mid} ${ly} ${mid} ${y2} ${x2 + (fromLeft ? -4 : 4)} ${y2}`,
      )
      arrow(x2, y2, fromLeft ? -90 : 90)
    })
  }
  return wires
}

/* ================================= camera ================================= */

function fitCamera(contentW, contentH, viewW, viewH, pads) {
  var p = Object.assign({ top: 24, right: 24, bottom: 24, left: 24 }, pads || {})
  var availW = Math.max(80, viewW - p.left - p.right)
  var availH = Math.max(80, viewH - p.top - p.bottom)
  var scale = Math.min(availW / Math.max(1, contentW), availH / Math.max(1, contentH), 1)
  return {
    scale: scale,
    x: Math.round(p.left + (availW - contentW * scale) / 2),
    y: Math.round(p.top + (availH - contentH * scale) / 2),
  }
}
function zoomAt(cam, cx, cy, next) {
  var s = clamp(next, ZOOM_MIN, ZOOM_MAX)
  var wx = (cx - cam.x) / cam.scale,
    wy = (cy - cam.y) / cam.scale
  return { scale: s, x: cx - wx * s, y: cy - wy * s }
}

function escapeForScript(json) {
  return String(json)
    .replace(/</g, '\\u003c')
    .replace(/\u2028/g, '\\u2028')
    .replace(/\u2029/g, '\\u2029')
}

/* Copy the pristine snapshot, swap the board JSON, escape every "<". */
function serializeStandalone(template, board) {
  if (typeof template !== 'string') return null
  var open = '<script id="canvas-data" type="application/json">'
  var close = '<' + '/script>'
  var i = template.indexOf(open)
  if (i < 0) return null
  var j = template.indexOf(close, i + open.length)
  if (j < 0) return null
  return template.slice(0, i + open.length) + escapeForScript(JSON.stringify(board)) + template.slice(j)
}
export { computeLayout, fitCamera, zoomAt, serializeStandalone }
