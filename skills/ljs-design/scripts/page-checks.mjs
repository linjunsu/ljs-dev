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
