import { after, test } from 'node:test'
import assert from 'node:assert/strict'
import { mkdtempSync, rmSync, writeFileSync, readFileSync, unlinkSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { demo } from '../scripts/demo.mjs'
import { serve, bindAddress } from '../scripts/server.mjs'
import { openStore } from '../scripts/store.mjs'
import { snapshot, readProject, render, writeFeedback } from '../scripts/project.mjs'
import { computeLayout } from '../assets/canvas.js'
import { execFileSync } from 'node:child_process'
import { fileURLToPath } from 'node:url'

const root = mkdtempSync(join(tmpdir(), 'review-check-'))
after(() => rmSync(root, { recursive: true, force: true }))
const add = (id, name = '阿乔') => ({
  type: 'add',
  version: 1,
  page: '拜访列表.html',
  who: 'spoof',
  name,
  id,
  text: '把两个操作直接显示',
  kind: 'area',
  x: 0.1,
  y: 0.38,
  w: 0.3,
  h: 0.21,
  anchor: { selector: '.item', label: '操作', scroll: [], left: 2, top: 1 },
})
const cli = (...args) =>
  execFileSync(
    process.execPath,
    [fileURLToPath(new URL('../scripts/review.mjs', import.meta.url)), ...args],
    { encoding: 'utf8' },
  )
test('列表与详情是一个方案。两个方案以入口连线，单文件也能直接评审', () => {
  const dir = join(root, '单方案')
  demo(dir, false)
  assert.equal(readProject(dir).schemes.length, 1)
  assert.equal(readProject(dir).frames.length, 2)
  assert.equal(readProject(join(dir, '拜访列表.html')).frames.length, 1)
  unlinkSync(join(dir, 'review.json'))
  assert.equal(readProject(dir, { pages: true }).schemes[0].pages.length, 2)
  const two = join(root, '多方案')
  demo(two, true)
  const b = readProject(two)
  const layout = computeLayout(b.schemes.map((s) => b.frames.find((f) => f.id === s.pages[0])))
  assert.equal(layout.items.length, 2)
  assert.ok(layout.wires.length >= 1)
  writeFileSync(
    join(two, 'review.json'),
    JSON.stringify({ schemes: [{ name: '不在目录', pages: ['../单方案/拜访列表.html'] }] }),
  )
  assert.throws(() => readProject(two), /目录内/)
})
test('内网需明确启用，只绑定指定的本机内网网卡', () => {
  const nics = { WLAN: [{ address: '192.168.0.12' }], vEthernet: [{ address: '172.22.1.6' }] }
  assert.equal(bindAddress({}, nics), '127.0.0.1')
  assert.equal(bindAddress({ lan: true }, nics), '192.168.0.12')
  nics.WLAN.push({ address: '10.0.1.8' })
  assert.throws(() => bindAddress({ lan: true }, nics), /唯一/)
  assert.throws(() => bindAddress({ lan: '0.0.0.0' }, nics))
  assert.equal(bindAddress({ lan: '10.0.1.8' }, nics), '10.0.1.8')
})
test('两个独立连接同时写同一页，保留原文，不允许改别人的意见或删除刚刚回复的讨论', async () => {
  const dir = join(root, '并发')
  demo(dir, false)
  const a = await serve(dir),
    b = await serve(dir)
  const userA = 'a'.repeat(32),
    userB = 'b'.repeat(32)
  const post = async (server, user, payload, expected = 200) => {
    const r = await fetch(server.url + 'change', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', 'X-Reviewer': user, Origin: new URL(server.url).origin },
      body: JSON.stringify(payload),
    })
    const data = await r.json()
    assert.equal(r.status, expected, JSON.stringify(data.error))
    return data
  }
  try {
    assert.equal((await fetch(new URL('/', a.url))).status, 404)
    assert.equal(
      (await fetch(a.url + 'state', { headers: { Origin: 'http://outside.invalid' } })).status,
      403,
    )
    await Promise.all(
      Array.from({ length: 12 }, (_, i) =>
        post(i % 2 ? a : b, i % 2 ? userA : userB, add('item' + i, i % 2 ? '甲' : '乙')),
      ),
    )
    const get = async () =>
      (await (await fetch(b.url + 'state?v=1', { headers: { 'x-reviewer': userB } })).json()).state
    const stored = await get()
    assert.equal(stored.notes.length, 12)
    assert.equal(new Set(stored.notes.map((n) => n.no)).size, 12)
    assert.equal(new Set(stored.notes.map((n) => n.who)).size, 2)
    await post(b, userB, { ...add('over'), x: 0.98 }, 400)
    await post(a, userA, { ...add('invalid'), shot: 'wrong' }, 400)
    await post(b, userB, { ...add('p'), page: '不存在.html' }, 400)
    await post(a, userA, add('item1'), 409)
    const edit = { ...add('item1'), type: 'edit', before: add('item1').text, text: '新意见' }
    await post(b, userB, edit, 403)
    await post(a, userA, edit)
    await post(a, userA, edit, 409)
    const del = { ...edit, type: 'delete', before: edit.text, replyCount: 0 }
    await post(b, userB, { ...add('item1', '乙'), type: 'reply', replyId: 'rx', text: '看到了' })
    await post(a, userA, del, 409)
    assert.equal((await get()).notes.find((n) => n.id === 'item1').replies[0].text, '看到了')
    await post(a, userA, { ...del, replyCount: 1 })
    assert.equal((await get()).notes.length, 11)
  } finally {
    await Promise.all([a.close(), b.close()])
  }
})
test('新版本独立，重复发布幂等，保存过的副本可以安全读回和导出', () => {
  const dir = join(root, '迭代')
  demo(dir, true)
  const store = openStore(dir)
  try {
    assert.equal(store.publish(), 1)
    store.change({ ...add('x'), text: '</script><script>throw 1</script>' }, 'a')
    store.change({ ...add('y'), type: 'choose', status: 'adopt', before: 'keep' }, 'a')
    assert.throws(
      () => store.change({ ...add('z'), type: 'choose', status: 'reject', before: 'keep' }, 'b'),
      /更改/,
    )
    assert.equal(store.publish(), 1)
    writeFileSync(join(dir, '拜访列表.html'), '<title>改进版</title><p>已更新</p>')
    assert.equal(store.publish(), 2)
    assert.equal(store.board().frames[0].notes.length, 0)
    assert.equal(store.board(1).frames[0].notes.length, 1)
    const b = store.board(1, true)
    const html = render(b)
    assert.ok(!html.includes('<script>throw 1</script>'))
    const copy = snapshot(html)
    assert.equal(copy.frames[0].status, 'adopt')
    assert.equal(copy.frames[0].notes[0].text, b.frames[0].notes[0].text)
    assert.match(writeFeedback(copy), /采纳/)
    assert.match(writeFeedback(copy), /10%，38%，30%，21%/)
    const out = join(root, '评审副本.html')
    writeFileSync(out, html)
    assert.match(cli('feedback', out), /第 1 版/)
    assert.match(cli('feedback', dir, '--version', '2'), /改进版/)
    assert.equal(readFileSync(join(dir, '拜访列表.html'), 'utf8'), '<title>改进版</title><p>已更新</p>')
  } finally {
    store.close()
  }
})
