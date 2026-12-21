// 传入现有 Playwright 页面。选择器由当前页面的验收目标决定。
export async function checkProductPage(page, { first = [], cards, compareTo, notes } = {}) {
  if (!Array.isArray(first) || (!first.length && !cards && !notes)) {
    throw new Error('请指定首屏元素、待比较卡片或可选说明')
  }
  if (compareTo !== undefined && (!cards || !Array.isArray(compareTo) || !compareTo.length)) {
    throw new Error('跨页比较需要本页卡片选择器和上一页的卡片样本')
  }

  const snapshot = await page.evaluate(({ first, cards, notes }) => {
    const { document, innerWidth, innerHeight, scrollX, scrollY } = globalThis
    function visible(selector) {
      return [...document.querySelectorAll(selector)].filter(el =>
        el.checkVisibility({ opacityProperty: true, visibilityProperty: true }) &&
        el.getClientRects().length > 0
      )
    }
    function lines(selector) {
      return visible(selector).map(el => el.innerText.replace(/\s+/g, ' ').trim()).filter(Boolean)
    }
    if (first.length && (scrollY || scrollX)) throw new Error('请在页面顶部验收首屏，不要滚动后取样')
    for (const selector of first) {
      const nodes = visible(selector)
      if (nodes.length !== 1) throw new Error('首屏目标 ' + selector + ' 应只有一处可见，实际 ' + nodes.length)
      const node = nodes[0]
      const box = node.getBoundingClientRect()
      if (!box.width || !box.height || box.left < 0 || box.top < 0 || box.right > innerWidth || box.bottom > innerHeight) {
        throw new Error('首屏未完整显示 ' + selector + '，顶部 ' + Math.round(box.top) + 'px，视口 ' + innerWidth + '×' + innerHeight)
      }
      const hit = document.elementFromPoint(box.left + box.width / 2, box.top + box.height / 2)
      if (!node.contains(hit)) throw new Error('首屏目标中心有遮挡 ' + selector)
    }
    const labels = notes ? lines(notes) : []
    const seen = new Set()
    for (const label of labels) {
      if (seen.has(label)) throw new Error('可选说明重复，检查 ' + notes + ' 中的第 ' + (seen.size + 1) + ' 项')
      seen.add(label)
    }
    return { cards: cards ? lines(cards) : [], noteCount: labels.length }
  }, { first, cards, notes })

  if (cards && !snapshot.cards.length) throw new Error('未找到可见的卡片文字，请核对选择器和数据加载状态')
  if (compareTo && compareTo.length === snapshot.cards.length) {
    const previous = [...compareTo].sort()
    if ([...snapshot.cards].sort().every((text, i) => text === previous[i])) {
      throw new Error('两页卡片文字整组重复，共 ' + previous.length + ' 项。核对页面职责和展示字段')
    }
  }
  return snapshot
}

const SIZE_CUE_RE = /\b\d[\d,.]*\s*(?:KB|MB|GiB|MiB|KiB)\b|未压缩|代码体积|包体积|首屏代码|分包|产物体积/i
const LATENCY_CLAIM_RE = /(?:耗时|加载时间|首屏时间|打开时间|响应时间)\s*(?:减少|降低|缩短|下降|省了|少花)|(?:提速|速度提升|变快|快了)\s*(?:约\s*)?\d+(?:\.\d+)?%/
const TIME_EVIDENCE_RE = /\d+(?:\.\d+)?\s*(?:ms|毫秒|秒|s(?![a-z]))|(?:\d+(?:\.\d+)?\s*(?:→|->|至|到)\s*\d+(?:\.\d+)?\s*(?:ms|毫秒|秒))|\b(?:FCP|LCP|TTFB|INP)\b/i

// 按证据识别把代码/包体积降幅写成耗时或速度提升的误标，放行带实测时间单位的表述。
export function detectSizeAsLatencyMislabel(plainText) {
  const issues = []
  const clauses = String(plainText)
    .split(/[\r\n。！？!?;；]+/)
    .map((s) => s.replace(/\s+/g, ' ').trim())
    .filter(Boolean)
  for (const clause of clauses) {
    if (SIZE_CUE_RE.test(clause) && LATENCY_CLAIM_RE.test(clause) && !TIME_EVIDENCE_RE.test(clause)) {
      issues.push('疑似把代码/包体积降幅写成耗时或速度提升（缺少实测时间单位）：' + clause.slice(0, 60))
    }
  }
  return issues
}

// 核对独立 HTML 的标题区及客观硬伤：正文实拍截图、离线内嵌图、损坏图、最小字号、横向溢出、
// 带底色/边框说明块被 max-width 意外截断、包体当耗时误标、重复图注、显式禁词与前后图错配。
// 默认要求正文至少有 1 张可见的真实截图（允许单边实图，拒绝零图、仅 SVG 示意图或小图标顶替）；纯数据/无界面页显式传 requireScreenshots: false。
export async function checkExplainHtml(page, {
  minFontPx = 14,
  requireEmbeddedImages = true,
  requireScreenshots = true,
  minScreenshotWidth = 120,
  minScreenshotHeight = 80,
  checkTruncatedCallouts = true,
  checkSizeAsLatency = true,
  pairs = [],
  captions = 'figcaption',
  forbiddenText = [],
} = {}) {
  const report = await page.evaluate(({
    minFontPx,
    requireEmbeddedImages,
    requireScreenshots,
    minScreenshotWidth,
    minScreenshotHeight,
    checkTruncatedCallouts,
    pairs,
    captions,
    forbiddenText,
  }) => {
    const { document, innerWidth, getComputedStyle } = globalThis
    const visible = (el) => el && el.checkVisibility({ opacityProperty: true, visibilityProperty: true }) && el.getClientRects().length > 0
    const overflow = document.documentElement.scrollWidth - innerWidth
    if (overflow > 0) throw new Error('页面存在横向溢出 ' + overflow + 'px')

    // 只查标题紧接的可见导语。正文、图注、数据和交互反馈不按字数或文案猜测。
    const headingIssues = []
    for (const title of document.querySelectorAll('h1, header h2, hgroup h2, section > h2')) {
      if (!visible(title) || title.innerText.trim() === '背景') continue
      if (title.matches('section > h2') && !title.parentElement.querySelector('figure, svg, canvas, img, table')) continue
      let hasContext = false
      for (let el = title.nextElementSibling; el; el = el.nextElementSibling) {
        if (!visible(el)) continue
        if (!el.matches('p, small, div') || el.matches('[role], [aria-live]')) break
        if (el.querySelector('h1,h2,h3,div,figure,img,svg,canvas,ul,ol,dl,table,form,button,input,select,label,output,time,nav,section,[role]')) break
        const text = el.innerText.trim()
        if (!text) continue
        const label = el.firstElementChild
        const background = /^背景[：:\s]/.test(text) || (visible(label) && label.innerText.trim() === '背景')
        if (!hasContext && background && text.replace(/^背景[：:\s]*/, '')) {
          hasContext = true
          continue
        }
        headingIssues.push('「' + title.innerText.replace(/\s+/g, ' ').trim().slice(0, 24) + '」标题下有未标明或重复的说明，请删去复述，必要前因单列为“背景”。首句为“' + text.slice(0, 24) + '”')
        break
      }
    }
    if (headingIssues.length) throw new Error(headingIssues.join('\n'))

    const imgs = [...document.querySelectorAll('img')].filter(visible)
    let screenshotCount = 0
    for (const img of imgs) {
      const src = img.getAttribute('src') || ''
      if (requireEmbeddedImages && !src.startsWith('data:image/')) {
        throw new Error('图片未内嵌为 data:image/，离线将失效：' + src.slice(0, 60))
      }
      if (!img.complete || img.naturalWidth === 0) {
        throw new Error('可见图片加载失败或尺寸为 0：' + (img.alt || src.slice(0, 40)))
      }
      const isSvgImg = /^data:image\/svg\+xml/i.test(src) || /\.svg(?:$|\?)/i.test(src)
      const rect = img.getBoundingClientRect()
      if (!isSvgImg && img.naturalWidth >= minScreenshotWidth && img.naturalHeight >= minScreenshotHeight && rect.width >= minScreenshotWidth && rect.height >= minScreenshotHeight) {
        screenshotCount += 1
      }
    }

    if (requireScreenshots && screenshotCount === 0) {
      const svgCount = [...document.querySelectorAll('svg')].filter(visible).length
      throw new Error(
        '正文缺少可见实拍截图（检测到可见 img ' + imgs.length + ' 张、SVG ' + svgCount + ' 幅；不能仅用 SVG 示意图或小图标顶替；纯数据/无界面页请显式传 requireScreenshots: false）'
      )
    }

    for (const el of document.querySelectorAll('body *')) {
      if (!visible(el)) continue
      const text = [...el.childNodes].filter(n => n.nodeType === 3 && n.textContent.trim()).map(n => n.textContent.trim()).join('')
      if (!text) continue
      const px = parseFloat(getComputedStyle(el).fontSize)
      const minAllowed = el.tagName === 'CODE' ? minFontPx - 0.6 : minFontPx
      if (px < minAllowed) throw new Error('可见文字字号小于 ' + minFontPx + 'px（实际 ' + px + 'px）：' + text.slice(0, 20))
    }

    if (checkTruncatedCallouts) {
      const isTransparent = (c) => !c || c === 'transparent' || c === 'rgba(0, 0, 0, 0)'
      const skipTags = new Set(['BUTTON', 'A', 'INPUT', 'SELECT', 'TEXTAREA', 'TABLE', 'IMG', 'SVG', 'CANVAS', 'DIALOG'])
      const blockDisplays = new Set(['block', 'flex', 'grid', 'list-item'])
      for (const el of document.querySelectorAll('body *')) {
        if (!visible(el) || skipTags.has(el.tagName)) continue
        const cs = getComputedStyle(el)
        if (!blockDisplays.has(cs.display) || cs.maxWidth === 'none') continue
        const parent = el.parentElement
        if (!parent || parent === document.body || parent === document.documentElement) continue
        const pcs = getComputedStyle(parent)
        if (pcs.display.includes('flex') && !pcs.flexDirection.startsWith('column')) continue
        if (pcs.display.includes('grid')) {
          const cols = pcs.gridTemplateColumns.trim().split(/\s+/).filter(Boolean)
          if (cols.length > 1) continue
        }
        const pRect = parent.getBoundingClientRect()
        const pLeft = pRect.left + (parseFloat(pcs.paddingLeft) || 0)
        const pRight = pRect.right - (parseFloat(pcs.paddingRight) || 0)
        const pContentW = pRight - pLeft
        if (pContentW < 500) continue
        const hasBg = !isTransparent(cs.backgroundColor) && cs.backgroundColor !== pcs.backgroundColor
        const hasBorder = ['Top', 'Right', 'Bottom', 'Left'].some((side) => {
          const w = parseFloat(cs['border' + side + 'Width']) || 0
          const s = cs['border' + side + 'Style']
          const c = cs['border' + side + 'Color']
          return w > 0 && s !== 'none' && s !== 'hidden' && !isTransparent(c)
        })
        if (!hasBg && !hasBorder) continue
        const rect = el.getBoundingClientRect()
        const ratio = rect.width / pContentW
        if (ratio < 0.35 || ratio > 0.85) continue
        const leftGap = rect.left - pLeft
        const rightGap = pRight - rect.right
        if (Math.abs(leftGap - rightGap) <= 40) continue
        const hasWideSibling = [...parent.children].some((sib) => {
          if (sib === el || !visible(sib)) return false
          return sib.getBoundingClientRect().width / pContentW >= 0.90
        })
        if (hasWideSibling) {
          const snippet = (el.innerText || '').replace(/\s+/g, ' ').trim().slice(0, 30)
          throw new Error(
            '带底色或边框的说明块被 max-width 截断（占容器宽 ' + Math.round(ratio * 100) + '%，同容器存在满宽内容；请设置 max-width: none）：' + snippet
          )
        }
      }
    }

    for (const pair of pairs) {
      const b = document.querySelector(pair.before)
      const a = document.querySelector(pair.after)
      if (!visible(b) || !visible(a)) throw new Error('前后对照漏图：' + pair.before + ' / ' + pair.after)
      const bSrc = b.getAttribute('src') || ''
      const aSrc = a.getAttribute('src') || ''
      if (!pair.allowSame && bSrc === aSrc) {
        throw new Error('前后对照误配为同一张图（非基准对照请勿复用同图）：' + pair.before)
      }
    }

    const capTexts = captions
      ? [...document.querySelectorAll(captions)].filter(visible).map(el => el.innerText.replace(/\s+/g, ' ').trim()).filter(Boolean)
      : []
    const seen = new Set()
    for (const t of capTexts) {
      if (seen.has(t)) throw new Error('图注或说明重复：' + t.slice(0, 30))
      seen.add(t)
    }

    const bodyText = document.body.innerText
    for (const word of forbiddenText) {
      if (word && bodyText.includes(word)) throw new Error('正文包含误标或禁用表述：' + word)
    }

    return { imgCount: imgs.length, screenshotCount, pairCount: pairs.length, captionCount: capTexts.length, bodyText }
  }, { minFontPx, requireEmbeddedImages, requireScreenshots, minScreenshotWidth, minScreenshotHeight, checkTruncatedCallouts, pairs, captions, forbiddenText })

  if (checkSizeAsLatency) {
    const mislabels = detectSizeAsLatencyMislabel(report.bodyText)
    if (mislabels.length) throw new Error(mislabels[0])
  }

  return {
    imgCount: report.imgCount,
    screenshotCount: report.screenshotCount,
    pairCount: report.pairCount,
    captionCount: report.captionCount,
  }
}
