// 在独立的内存页面上验证界面验收工具，不连接项目或外部服务。
import assert from 'node:assert/strict'
import { createRequire } from 'node:module'
import { resolve } from 'node:path'
import { pathToFileURL } from 'node:url'
import process from 'node:process'
import console from 'node:console'

const [modulePath, playwrightRoot] = process.argv.slice(2)
const { checkProductPage, checkExplainHtml } = await import(pathToFileURL(modulePath).href)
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
  const { checkTransitions } = await import(pathToFileURL(process.argv[4]).href)
  await page.clock.install({ time: new Date('2026-01-01T00:00:00Z') })
  await page.clock.pauseAt(new Date('2026-01-01T00:00:02Z'))
  await show(`
    <style>body{margin:0}button{width:100px;height:60px}</style>
    <button>甲</button><button>乙</button><output>甲</output>
    <script>
      let timer
      const panel = document.querySelector('output')
      for (const btn of document.querySelectorAll('button')) {
        btn.onmouseenter = () => {
          timer = setTimeout(() => { panel.textContent = btn.textContent }, window.delay)
        }
        btn.onmouseleave = () => { if (window.cancelOnLeave) clearTimeout(timer) }
      }
      window.startCase = (delay, cancel) => {
        clearTimeout(timer)
        panel.textContent = '甲'
        window.delay = delay
        window.cancelOnLeave = cancel
      }
    </script>
  `)
  const current = () => page.locator('output').textContent()
  const away = () => page.mouse.move(400, 150)
  const runPanel = (delay, cancel) => checkTransitions({
    initial: '甲',
    actions: ['移到甲', '移到乙', '掠过另一项'],
    table: {
      甲: { 移到甲: '甲', 移到乙: '乙', 掠过另一项: '甲' },
      乙: { 移到甲: '甲', 移到乙: '乙', 掠过另一项: '乙' },
    },
    sequences: [['移到乙', '掠过另一项', '移到甲']],
    async reset() {
      await away()
      await page.evaluate(([ms, shouldCancel]) => globalThis.startCase(ms, shouldCancel), [delay, cancel])
      return current()
    },
    async act(action) {
      const before = await current()
      await away()
      const target = action === '掠过另一项' ? (before === '甲' ? '乙' : '甲') : action.at(-1)
      await page.mouse.move(target === '甲' ? 50 : 150, 30)
      await page.clock.runFor(149)
      assert.equal(await current(), before, '未到约定时间就切换')
      if (action === '掠过另一项') await away()
      await page.clock.runFor(1)
      const atLimit = await current()
      await page.clock.runFor(1)
      assert.equal(await current(), atLimit, '阈值过后又跳变')
      return atLimit
    },
  })
  assert.equal((await runPanel(150, true)).transitions, 6)
  await assert.rejects(runPanel(10000, true), /移到乙，预期 乙，实际 甲/)
  await assert.rejects(runPanel(149, true), /未到约定时间就切换/)
  await assert.rejects(runPanel(150, false), /掠过另一项，预期 甲，实际 乙/)
  console.log('通过  浏览器实际移入与折返，验证 149、150、151 毫秒并拦截提前、延后和未取消')

  const makePng = (fill) => page.evaluate((color) => {
    const c = globalThis.document.createElement('canvas')
    c.width = 240
    c.height = 140
    const ctx = c.getContext('2d')
    ctx.fillStyle = color
    ctx.fillRect(0, 0, 240, 140)
    return c.toDataURL('image/png')
  }, fill)
  const shotA = await makePng('#dbe8fb')
  const shotB = await makePng('#dff3e8')
  const tinyIcon = 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=='
  const svgImg = 'data:image/svg+xml;base64,' + globalThis.Buffer.from('<svg xmlns="http://www.w3.org/2000/svg" width="300" height="160"><rect width="300" height="160" fill="#eef"/></svg>').toString('base64')

  // 零图反例（仅 SVG 示意图）、仅小图标反例、仅 SVG img 反例必须被默认拦下
  await show('<style>body{font-size:17px}</style><h1>效果说明</h1><svg width="320" height="160"><rect width="320" height="160" fill="#eef"/></svg>')
  await assert.rejects(checkExplainHtml(page), /缺少可见实拍截图/)
  await show(`<style>body{font-size:17px}</style><img src="${tinyIcon}" width="24" height="24" alt="小图标">`)
  await assert.rejects(checkExplainHtml(page), /缺少可见实拍截图/)
  await show(`<style>body{font-size:17px}</style><img src="${svgImg}" width="300" height="160" alt="示意图">`)
  await assert.rejects(checkExplainHtml(page), /缺少可见实拍截图/)

  // 纯数据/无界面页显式例外放行
  await show('<style>body{font-size:17px}</style><h1>纯后端数据对比</h1><svg width="320" height="120"><rect width="200" height="24" fill="#315fb2"/></svg>')
  const pureData = await checkExplainHtml(page, { requireScreenshots: false })
  assert.equal(pureData.screenshotCount, 0)

  // 标题区随切换更新，首次正常不能掩盖另一个方案的导语。
  const noScreen = { requireScreenshots: false }
  await show('<h1>推送耗时</h1><p>所有改动统一排队。</p><p>目前尚未启用。</p><svg></svg>')
  await assert.rejects(checkExplainHtml(page, noScreen), /标题下/)
  await show('<h1>两种方案</h1><p><strong>背景</strong> 高峰时多个请求同时到达。</p><div hidden>切换查看两种方案</div><button style="font:inherit">方案二</button><figure>耗时分布</figure>')
  await checkExplainHtml(page, noScreen)
  await page.locator('button').evaluate(el => { el.onclick = () => { el.previousElementSibling.hidden = false } })
  await page.locator('button').click()
  await assert.rejects(checkExplainHtml(page, noScreen), /标题下/)
  await show('<header><h1>申请结果</h1><p role="alert">申请未提交，请选择日期。</p></header><section><h2>背景</h2><p>高峰期间名额有限。</p></section>')
  await checkExplainHtml(page, noScreen)
  await show('<h1>任务看板</h1><div><div>待办 2</div><div>已办 3</div></div>')
  await checkExplainHtml(page, noScreen)
  await show('<h1>处理进度</h1><p>背景：部分申请缺少日期。</p><ol><li>补全日期</li></ol>')
  await checkExplainHtml(page, noScreen)
  console.log('通过  标题下的无标识导语会被拦下，背景、表单反馈和隐藏内容保留')

  // 单边实图与正常双边实图放行
  await show(`<style>body{font-size:17px}</style><img src="${shotA}" alt="单边实拍">`)
  const singleShot = await checkExplainHtml(page)
  assert.equal(singleShot.screenshotCount, 1)

  await show(`<style>body{font-size:17px}</style><img class="old" src="${shotA}" alt="旧"><img class="new" src="${shotB}" alt="新"><p class="cap">旧版表头露边</p><p class="cap">新版表头对齐</p>`)
  const okExplain = await checkExplainHtml(page, { pairs: [{ before: '.old', after: '.new' }], captions: '.cap', forbiddenText: ['耗时减少'] })
  assert.equal(okExplain.screenshotCount, 2)

  // 外链图、同图误配、重复解说、过小小字、误标必须拦截；允许显式基准对照 allowSame
  await show(`<style>body{font-size:17px}</style><img class="old" src="https://example.invalid/a.png" alt="外链">`)
  await assert.rejects(checkExplainHtml(page), /未内嵌/)
  await show(`<style>body{font-size:17px}</style><img class="old" src="${shotA}" alt="旧"><img class="new" src="${shotA}" alt="新">`)
  await assert.rejects(checkExplainHtml(page, { pairs: [{ before: '.old', after: '.new' }] }), /同一张图/)
  await checkExplainHtml(page, { pairs: [{ before: '.old', after: '.new', allowSame: true }] })
  await show(`<style>body{font-size:17px}</style><img src="${shotA}" alt="实拍"><p class="cap">重复说明</p><p class="cap">重复说明</p>`)
  await assert.rejects(checkExplainHtml(page, { captions: '.cap' }), /重复/)
  await show(`<style>body{font-size:17px}.tiny{font-size:11px}</style><img src="${shotA}" alt="实拍"><p class="tiny">过小小字</p>`)
  await assert.rejects(checkExplainHtml(page), /字号小于 14px/)
  await show(`<style>body{font-size:17px}.meta{font-size:14px}.meta code{font-size:0.96em}</style><img src="${shotA}" alt="实拍"><p class="meta">版本 <code>2026.12.18</code></p>`)
  await checkExplainHtml(page)
  await show(`<style>body{font-size:17px}</style><img src="${shotA}" alt="实拍"><p>首屏耗时减少 78%</p>`)
  await assert.rejects(checkExplainHtml(page, { forbiddenText: ['耗时减少'] }), /误标/)

  // 按证据识别包体当耗时，放行带实测时间单位的正常表述
  await show(`<style>body{font-size:17px}</style><img src="${shotA}" alt="实拍"><p>首屏代码从 2382 KB 降到 19.5 KB，加载时间减少 99%。</p>`)
  await assert.rejects(checkExplainHtml(page), /包体积降幅写成耗时/)
  await show(`<style>body{font-size:17px}</style><img src="${shotA}" alt="实拍"><p>首屏代码从 2382 KB 降到 19.5 KB，FCP 从 1200ms 降到 420ms，加载时间减少 65%。</p>`)
  await checkExplainHtml(page)

  // 客观布局硬伤：p { max-width: 40em } 截断带底色/边框说明条须拦截；普通段落、居中卡片、max-width:none 放行
  await show(`<style>body{font-size:17px;margin:0}.card{width:1200px;background:#fff;padding:24px}p{max-width:40em}.callout{background:#edf2f8;border:1px solid #dce5f0;padding:12px 16px}.wide{width:100%;height:160px;background:#f8fafc}</style><section class="card"><p class="callout">背景说明被 40em 意外截断在半截</p><div class="wide"><img src="${shotA}" alt="实拍"></div></section>`)
  await assert.rejects(checkExplainHtml(page), /max-width 截断/)
  await show(`<style>body{font-size:17px;margin:0}.card{width:1200px;background:#fff;padding:24px}p{max-width:40em}.wide{width:100%;height:160px;background:#f8fafc}</style><section class="card"><p>普通无底色无边框段落允许 40em 限制行长</p><div class="wide"><img src="${shotA}" alt="实拍"></div></section>`)
  await checkExplainHtml(page)
  await show(`<style>body{font-size:17px;margin:0}.card{width:1200px;background:#fff;padding:24px}.centered{max-width:720px;margin:0 auto;background:#edf2f8;padding:12px}.wide{width:100%;height:160px;background:#f8fafc}</style><section class="card"><div class="centered">刻意居中的说明块不误杀</div><div class="wide"><img src="${shotA}" alt="实拍"></div></section>`)
  await checkExplainHtml(page)
  await show(`<style>body{font-size:17px;margin:0}.card{width:1200px;background:#fff;padding:24px}p{max-width:40em}.callout{max-width:none;background:#edf2f8;border:1px solid #dce5f0;padding:12px 16px}.wide{width:100%;height:160px;background:#f8fafc}</style><section class="card"><p class="callout">显式 max-width:none 后铺满容器</p><div class="wide"><img src="${shotA}" alt="实拍"></div></section>`)
  await checkExplainHtml(page)
  console.log('通过  独立效果说明 HTML 核对可拦截零实图、仅 SVG/小图标、外链图、同图误配、重复解说、过小小字、包体当耗时与说明条被 max-width 截断，放行单边/双边实图、纯数据例外与正常布局')
  const sample = process.argv[5]
  if (sample) {
    await page.goto(pathToFileURL(sample).href)
    for (const count of [3, 1, 2, 3]) {
      await page.locator('input[name="machines"][value="' + count + '"]').check()
      await checkExplainHtml(page, noScreen)
      assert.equal(await page.locator('#wait').innerText(), String(Math.ceil(3 / count) * 5))
    }
    console.log('通过  换机样板的三种机器数量和再次切换')
  }
} finally {
  await browser.close()
}
