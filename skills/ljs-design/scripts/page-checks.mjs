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

// 核对独立效果说明 / 版本对比 HTML：正文实拍截图、离线内嵌图、最小字号、无横向溢出、重复说明、禁词与前后图错配。
// 默认要求正文至少有 1 张可见的真实截图（允许单边实图，拒绝零图、仅 SVG 示意图或小图标顶替）；纯数据/无界面页显式传 requireScreenshots: false。
export async function checkExplainHtml(page, {
  minFontPx = 14,
  requireEmbeddedImages = true,
  requireScreenshots = true,
  minScreenshotWidth = 120,
  minScreenshotHeight = 80,
  pairs = [],
  captions,
  forbiddenText = [],
} = {}) {
  const report = await page.evaluate(({
    minFontPx,
    requireEmbeddedImages,
    requireScreenshots,
    minScreenshotWidth,
    minScreenshotHeight,
    pairs,
    captions,
    forbiddenText,
  }) => {
    const { document, innerWidth, getComputedStyle } = globalThis
    const visible = (el) => el && el.checkVisibility({ opacityProperty: true, visibilityProperty: true }) && el.getClientRects().length > 0
    const overflow = document.documentElement.scrollWidth - innerWidth
    if (overflow > 0) throw new Error('页面存在横向溢出 ' + overflow + 'px')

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
      if (px < minFontPx) throw new Error('可见文字字号小于 ' + minFontPx + 'px（实际 ' + px + 'px）：' + text.slice(0, 20))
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

    return { imgCount: imgs.length, screenshotCount, pairCount: pairs.length, captionCount: capTexts.length }
  }, { minFontPx, requireEmbeddedImages, requireScreenshots, minScreenshotWidth, minScreenshotHeight, pairs, captions, forbiddenText })

  return report
}
