import { DatabaseSync } from 'node:sqlite'
import { randomUUID, randomBytes } from 'node:crypto'
import { join } from 'node:path'
import { mkdirSync } from 'node:fs'
import { required, initial, applyChange, assemble } from './review-data.mjs'
import { home, readProject } from './project.mjs'

export function openStore(input, { create = true } = {}) {
  const dir = home(input)
  if (create) mkdirSync(dir, { recursive: true })
  const db = new DatabaseSync(join(dir, 'reviews.sqlite'), { readOnly: !create })
  db.exec('PRAGMA busy_timeout=5000')
  if (create) {
    db.exec(`
      CREATE TABLE IF NOT EXISTS version(id INTEGER PRIMARY KEY, created TEXT NOT NULL, source TEXT NOT NULL, state TEXT NOT NULL);
      CREATE TABLE IF NOT EXISTS capture(v INTEGER NOT NULL, note TEXT NOT NULL, jpeg BLOB NOT NULL, PRIMARY KEY(v,note));
      CREATE TABLE IF NOT EXISTS member(token TEXT PRIMARY KEY, id TEXT NOT NULL);
      CREATE TABLE IF NOT EXISTS link(singleton INTEGER PRIMARY KEY, token TEXT);
    `)
    db.prepare('INSERT OR IGNORE INTO link VALUES(1,?)').run(randomBytes(20).toString('hex'))
  }
  function transaction(fn) {
    db.exec('BEGIN IMMEDIATE')
    try {
      const answer = fn()
      db.exec('COMMIT')
      return answer
    } catch (e) {
      db.exec('ROLLBACK')
      throw e
    }
  }
  function versions() {
    return db.prepare('SELECT id AS version,created FROM version ORDER BY id DESC').all()
  }
  function current() {
    return versions()[0]?.version
  }
  function photo(v, id) {
    const row = db.prepare('SELECT jpeg FROM capture WHERE v=? AND note=?').get(v, id)
    required(row, '截图不存在', 404)
    return Buffer.from(row.jpeg)
  }
  function savePhoto(v, id, image) {
    required(
      typeof image === 'string' &&
        image.length < 1200000 &&
        /^data:image\/jpeg;base64,[A-Za-z0-9+/]+=*$/.test(image),
      '截图过大或格式不正确',
    )
    const jpeg = Buffer.from(image.slice(image.indexOf(',') + 1), 'base64')
    required(jpeg[0] === 255 && jpeg[1] === 216, '不是 JPEG 截图')
    db.prepare('INSERT INTO capture(v,note,jpeg) VALUES (?,?,?)').run(v, id, jpeg)
  }
  function publish(opts) {
    const board = readProject(input, opts)
    const state = initial(board)
    const source = JSON.stringify({
      name: board.name,
      schemes: board.schemes,
      frames: board.frames.map((f) => ({ ...f, notes: [], status: 'keep' })),
    })
    return transaction(() => {
      const latest = db.prepare('SELECT id,source FROM version ORDER BY id DESC LIMIT 1').get()
      if (latest?.source === source) return latest.id
      const v = (latest?.id || 0) + 1
      for (const n of state.notes)
        if (n.shot) {
          savePhoto(v, n.id, n.shot)
          n.shot = true
        }
      db.prepare('INSERT INTO version VALUES(?,?,?,?)').run(
        v,
        new Date().toISOString(),
        source,
        JSON.stringify(state),
      )
      return v
    })
  }
  function getState(v) {
    const row = db.prepare('SELECT state FROM version WHERE id=?').get(v)
    required(row, '未找到该版本', 404)
    return JSON.parse(row.state)
  }
  function board(v = current(), images = false) {
    const record = db.prepare('SELECT source,created,state FROM version WHERE id=?').get(v)
    required(record, '未找到该版本', 404)
    const state = JSON.parse(record.state)
    if (images)
      for (const n of state.notes)
        if (n.shot) n.shot = 'data:image/jpeg;base64,' + photo(v, n.id).toString('base64')
    return assemble({ ...JSON.parse(record.source), version: v, created: record.created }, state)
  }
  function user(token) {
    required(typeof token === 'string' && /^[a-f0-9]{32}$/.test(token), '缺少浏览器身份')
    db.prepare('INSERT OR IGNORE INTO member VALUES(?,?)').run(token, randomUUID())
    return db.prepare('SELECT id FROM member WHERE token=?').get(token).id
  }
  const allowed = new Map()
  function change(op, who) {
    required(op && Number.isSafeInteger(op.version) && typeof op.page === 'string', '请选择版本和页面')
    const v = op.version
    if (!allowed.has(v)) {
      const b = board(v)
      allowed.set(v, {
        pages: new Set(b.frames.map((f) => f.id)),
        entries: new Set(b.schemes.map((s) => s.pages[0])),
      })
    }
    const scope = allowed.get(v)
    required((op.type === 'choose' ? scope.entries : scope.pages).has(op.page), '方案或页面不属于该版本')
    return transaction(() => {
      const state = getState(v)
      applyChange(state, { ...op, shot: !!op.shot }, who)
      if (op.type === 'add' && op.shot) savePhoto(v, op.id, op.shot)
      if (op.type === 'delete') db.prepare('DELETE FROM capture WHERE v=? AND note=?').run(v, op.id)
      db.prepare('UPDATE version SET state=? WHERE id=?').run(JSON.stringify(state), v)
      return state
    })
  }
  const dataVer = db.prepare('PRAGMA data_version')
  return {
    publish,
    versions,
    current,
    board,
    user,
    change,
    getState,
    photo,
    generation: () => dataVer.get().data_version,
    link: () => db.prepare('SELECT token FROM link WHERE singleton=1').get().token,
    close: () => db.close(),
  }
}
