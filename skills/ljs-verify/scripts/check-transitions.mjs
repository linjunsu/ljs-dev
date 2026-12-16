import assert from 'node:assert/strict'

// 为小型状态表找最短到达路径，再逐项驱动实际对象。期望值只取自表，不传给驱动。
export async function checkTransitions({ initial, actions, table, reset, act, sequences = [] }) {
  const known = state => typeof state === 'string' && Object.hasOwn(table, state)
  assert.ok(known(initial), '初始状态没有对应行')
  assert.ok(Array.isArray(actions) && actions.length && actions.every(a => typeof a === 'string' && a.trim()), '缺少动作')
  assert.equal(new Set(actions).size, actions.length, '动作重复')

  const paths = new Map([[initial, []]])
  const cases = []
  const excluded = []
  for (const [from, prefix] of paths) {
    const row = table[from]
    for (const name of Object.keys(row)) assert.ok(actions.includes(name), '未知动作 ' + name)
    for (const action of actions) {
      const label = from + ' → ' + action
      assert.ok(Object.hasOwn(row, action), '缺少预期 ' + label)
      const next = row[action]
      if (typeof next?.unavailable === 'string' && next.unavailable.trim()) {
        excluded.push({ from, action, reason: next.unavailable })
        continue
      }
      assert.ok(known(next), '目标状态未定义 ' + label)
      const path = [...prefix, action]
      cases.push(path)
      if (!paths.has(next)) paths.set(next, path)
    }
  }
  for (const state of Object.keys(table)) assert.ok(paths.has(state), '无法从初始状态到达 ' + state)
  assert.ok(cases.length, '没有可执行的转换')
  for (const path of sequences) {
    assert.ok(Array.isArray(path) && path.length, '额外操作序列为空')
    let state = initial
    for (const action of path) {
      const next = table[state][action]
      assert.ok(actions.includes(action) && known(next), '无法执行 ' + state + ' → ' + action)
      state = next
    }
  }

  const failures = []
  const blocked = []
  const pathsToRun = [...cases, ...sequences]
  for (const path of pathsToRun) {
    let state = initial
    const trace = [initial]
    try {
      assert.equal(await reset(), initial, '重置后的状态不符')
      for (const action of path) {
        trace.push(action)
        state = table[state][action]
        const actual = await act(action)
        assert.equal(actual, state, '预期 ' + state + '，实际 ' + actual)
      }
    } catch (error) {
      const detail = trace.join(' → ') + '，' + error.message
      if (trace.length === path.length + 1) failures.push(new Error(detail, { cause: error }))
      else blocked.push(new Error('未到达目标动作 ' + path.join(' → ') + '。' + detail, { cause: error }))
    }
  }
  if (failures.length || blocked.length) {
    const errors = [...failures, ...blocked]
    const passed = pathsToRun.length - errors.length
    const summary = '通过 ' + passed + '，失败 ' + failures.length + '，前置受阻 ' + blocked.length
    throw new AggregateError(errors, summary + '。' + errors[0].message)
  }
  return { states: paths.size, transitions: cases.length, excluded, sequences: sequences.length }
}
