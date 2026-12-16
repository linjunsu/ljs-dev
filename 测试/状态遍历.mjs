import assert from 'node:assert/strict'
import console from 'node:console'
import process from 'node:process'
import { pathToFileURL } from 'node:url'

const { checkTransitions } = await import(pathToFileURL(process.argv[2]).href)
const table = {
  草稿: { 提交: '已提交', 撤回: { unavailable: '草稿没有回执，无法选中回执撤回' } },
  已提交: { 提交: '已提交', 撤回: '已撤回' },
  已撤回: { 提交: '已提交', 撤回: '已撤回' },
}
const actions = ['提交', '撤回']
const sequences = [['提交', '撤回', '提交', '提交', '撤回']]
function example(bug = false) {
  let submitted
  let withdrawn
  return {
    initial: '草稿', actions, table, sequences,
    reset() { submitted = 0; withdrawn = 0; return '草稿' },
    act(action) {
      const active = submitted > withdrawn
      if (action === '提交' && (!active || (bug && withdrawn))) submitted++
      if (action === '撤回' && active) withdrawn++
      if (submitted - withdrawn > 1) return '重复提交'
      return submitted > withdrawn ? '已提交' : '已撤回'
    },
  }
}

const result = await checkTransitions(example())
assert.deepEqual(result, {
  states: 3, transitions: 5, sequences: 1,
  excluded: [{ from: '草稿', action: '撤回', reason: table.草稿.撤回.unavailable }],
})
console.log('通过  状态表逐项执行，受限操作、不可触发项与额外序列分别计数')

const missing = { ...table, 已撤回: { 提交: '已提交' } }
await assert.rejects(checkTransitions({ ...example(), table: missing }), /缺少预期 已撤回 → 撤回/)
const isolated = { ...table, 已提交: { 提交: '已提交', 撤回: '草稿' } }
await assert.rejects(checkTransitions({ ...example(), table: isolated }), /无法从初始状态到达 已撤回/)
await assert.rejects(checkTransitions({ ...example(), sequences: [['撤回']] }), /无法执行 草稿 → 撤回/)
await assert.rejects(checkTransitions({ ...example(), actions: [...actions, '提交'] }), /动作重复/)
console.log('通过  漏测、不可达状态、无效路径和重复动作不能报告为全覆盖')

await checkTransitions({ ...example(true), sequences: [] })
await assert.rejects(checkTransitions(example(true)), /草稿 → 提交 → 撤回 → 提交 → 提交，预期 已提交，实际 重复提交/)
console.log('通过  单步组合全过后，连续撤回再提交仍能暴露重复记录，并返回失败路径')

const attempts = []
await assert.rejects(checkTransitions({
  initial: '关闭',
  actions: ['开', '关'],
  table: { 关闭: { 开: '展开', 关: '关闭' }, 展开: { 开: '展开', 关: '关闭' } },
  reset: () => '关闭',
  act(action) { attempts.push(action); return '关闭' },
}), error => {
  assert.ok(error instanceof AggregateError)
  assert.match(error.message, /通过 1，失败 1，前置受阻 2/)
  assert.equal(error.errors.length, 3)
  assert.match(error.errors[0].message, /关闭 → 开，预期 展开，实际 关闭/)
  return true
})
assert.ok(attempts.includes('关'))
console.log('通过  单项失败后继续执行独立用例，前置受阻单列，整体验收仍失败')
