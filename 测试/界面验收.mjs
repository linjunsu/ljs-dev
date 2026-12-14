// 在独立的内存页面上验证界面验收工具，不连接项目或外部服务。
import assert from 'node:assert/strict'
import { createRequire } from 'node:module'
import { resolve } from 'node:path'
import { pathToFileURL } from 'node:url'
import process from 'node:process'
import console from 'node:console'

const [modulePath, playwrightRoot] = process.argv.slice(2)
const { checkProductPage } = await import(pathToFileURL(modulePath).href)
const { chromium } = createRequire(resolve(playwrightRoot, 'package.json'))('playwright')
const browser = await chromium.launch({ channel: process.env.BROWSER_CHANNEL || 'chrome', headless: true })
try {
  const page = await browser.newPage({ viewport: { width: 1440, height: 900 }, offline: true })
  const show = html => page.setContent('<!doctype html><html lang="zh"><meta charset="utf-8"><title>展览</title><body>' + html + '</body></html>')
  const picks = { first: ['h1', '#book'] }
  await show('<h1>春季特展</h1><div style="height:950px"></div><button id="book">选择场次</button>')
  await assert.rejects(checkProductPage(page, picks), /首屏.*#book/)
  await page.evaluate(() => globalThis.scrollTo(0, globalThis.document.documentElement.scrollHeight))
  await assert.rejects(checkProductPage(page, picks), /顶部/)
  await show('<h1>春季特展</h1><button id="book" hidden>选择场次</button>')
  await assert.rejects(checkProductPage(page, picks), /#book/)
  await show('<h1>春季特展</h1><button id="book">选择场次</button><div style="position:fixed;inset:0;background:white"></div>')
  await assert.rejects(checkProductPage(page, picks), /遮挡/)
  await show('<h1>春季特展</h1><button id="book">选择场次</button><p>学生票入场时需出示学生证</p>')
  await checkProductPage(page, picks)
  console.log('通过  主推内容和主操作须在初始首屏可见，能发现隐藏和遮挡')

  await show('<section><article>陶艺展  票价 60 元</article><article>漆器展</article><article hidden>草稿</article></section>')
  const home = await checkProductPage(page, { cards: 'article' })
  assert.equal(home.cards.length, 2)
  await show('<article>漆器展</article><article>陶艺展 票价 60 元</article>')
  const compare = { cards: 'article', compareTo: home.cards }
  await assert.rejects(checkProductPage(page, compare), /整组重复/)
  await show('<article>陶艺展 票价 60 元</article><article>漆器展</article><article>水彩展</article>')
  await checkProductPage(page, compare)
  await assert.rejects(checkProductPage(page, { cards: '.missing' }), /卡片/)
  console.log('通过  跨页照搬整组即使换序也能发现，精选子集和完整列表可共存')

  await show('<section><p class="guide">点击下方按钮查看</p><button>查看详情</button></section>'.repeat(2))
  await assert.rejects(checkProductPage(page, { notes: '.guide' }), /说明重复/)
  await show('<h1>选择场次</h1><label for="day">参观日期</label><input id="day"><p id="rule">开场后不可退款</p><button id="book" disabled>确认预订</button><p class="guide">选好日期后再预订</p>')
  await checkProductPage(page, { ...picks, notes: '.guide' })
  const image = await page.screenshot({ style: '.guide { visibility: hidden !important }' })
  assert.ok(image.length > 0)
  assert.ok(await page.locator('#rule').isVisible())
  assert.ok(await page.getByLabel('参观日期').isVisible())
  assert.ok(await page.locator('.guide').isVisible())
  await show('<button>查看详情</button><button>查看详情</button>')
  await checkProductPage(page, { notes: '.guide' })
  console.log('通过  只核对选定的可选说明，保留控件标签、风险提示和重复操作')
} finally {
  await browser.close()
}
