import { readFileSync, readdirSync, lstatSync, realpathSync, writeFileSync, mkdirSync } from 'node:fs'
import { basename, resolve, relative, dirname, extname, join, sep, isAbsolute } from 'node:path'
import { isPortable, parseFrame, marker } from './frame.mjs'
import { required, initial, assemble, feedback } from './review-data.mjs'
import { serializeStandalone } from '../assets/canvas.js'

const read = (file) => readFileSync(file, 'utf8').replace(/^\uFEFF/, '')
const type = /\.html?$/i
export const home = (input) => {
  const full = resolve(input)
  return lstatSync(full).isDirectory()
    ? join(full, '.team-review')
    : join(dirname(full), '.team-review', basename(full))
}
function list(dir, prefix = '') {
  const files = []
  for (const item of readdirSync(dir, { withFileTypes: true })) {
    if (item.name.startsWith('.') || item.isSymbolicLink()) continue
    if (
      item.isDirectory() &&
      !['node_modules', 'dist', 'build', 'vendor', 'coverage', 'out', 'target'].includes(item.name)
    ) {
      files.push(...list(join(dir, item.name), prefix + item.name + '/'))
    }
    if (item.isFile() && type.test(item.name)) files.push(prefix + item.name)
  }
  return files.sort((a, b) => a.localeCompare(b, 'zh-CN', { numeric: true }))
}
const single = (f) => ({ name: f.title, pages: [f.id] })
export function readProject(input, { pages = false } = {}) {
  const full = resolve(input)
  const isDir = lstatSync(full).isDirectory()
  const root = realpathSync(isDir ? full : dirname(full))
  let spec
  if (isDir && readdirSync(root).includes('review.json')) {
    spec = JSON.parse(read(join(root, 'review.json')))
    required(Array.isArray(spec?.schemes) && spec.schemes.length > 0, 'review.json 需要 schemes 数组')
    for (const s of spec.schemes)
      required(
        typeof s.name === 'string' &&
          s.name.trim() &&
          Array.isArray(s.pages) &&
          s.pages.length &&
          s.pages.every((p) => typeof p === 'string' && type.test(p)),
        '每个方案需要名称和 HTML 页面清单',
      )
  }
  const ids = spec ? spec.schemes.flatMap((s) => s.pages) : isDir ? list(root) : [basename(full)]
  const frames = []
  let total = 0
  for (const id of ids) {
    const file = realpathSync(resolve(root, id))
    const local = relative(root, file)
    required(
      !local.startsWith('..' + sep) &&
        !isAbsolute(local) &&
        id === local.split(sep).join('/') &&
        type.test(id),
      '请用评审目录内 HTML 的相对路径，子目录用 / 分隔',
    )
    required(!frames.some((f) => f.id === id), '页面重复，请给不同方案使用独立文件名 ' + id)
    const html = read(file)
    if (isPortable(html)) {
      if (!isDir && html.includes('id="canvas-data"')) return snapshot(html)
      required(!spec, '请把原型源文件列入清单，不能嵌套整张评审画布')
      continue
    }
    required(html.trim(), '空的 HTML 文件 ' + id)
    total += Buffer.byteLength(html)
    required(total <= 64 * 1024 * 1024, '原型合计超过 64 MiB，请分开评审')
    frames.push(parseFrame(id, html))
  }
  required(frames.length, '找不到 HTML 原型，请指定只含原型页面的目录或文件')
  const name = spec?.name || (isDir ? basename(root) : frames[0].title)
  const schemes =
    spec?.schemes.map((s) => ({ name: s.name, pages: s.pages })) ||
    (pages ? [{ name, pages: frames.map((f) => f.id) }] : frames.map(single))
  return { name, schemes, frames }
}
export function snapshot(html) {
  const tag = '<script id="canvas-data" type="application/json">'
  const start = html.indexOf(tag),
    end = html.indexOf('</script>', start)
  required(isPortable(html) && start >= 0 && end > start, '需要评审副本或含评审数据的目录')
  const data = JSON.parse(html.slice(start + tag.length, end))
  required(
    data.frames?.length &&
      data.frames.every((f) => f.id && typeof f.html === 'string' && Array.isArray(f.notes)),
    '评审文件不完整',
  )
  const ids = new Set(data.frames.map((f) => f.id))
  required(ids.size === data.frames.length, '评审文件有重复页面')
  data.schemes ||= data.frames.map(single)
  data.version ??= 1
  required(Number.isSafeInteger(data.version) && data.version > 0, '版本无效')
  for (const f of data.frames)
    for (const note of f.notes) {
      required(typeof note.text === 'string' && typeof note.id === 'string', '批注内容无效')
      if (note.shot) required(/^data:image\/jpeg;base64,[A-Za-z0-9+/]+=*$/.test(note.shot), '截图格式无效')
    }
  const result = assemble(data, initial(data))
  delete result.live
  return result
}

const asset = (name) => read(new URL('../' + name, import.meta.url))
let template
export function render(board) {
  if (!template) {
    const capture = asset('assets/vendor/html-to-image.js')
    const detector = asset('assets/bridge.js')
    const moduleURL = (file) => 'data:text/javascript;base64,' + Buffer.from(asset(file)).toString('base64')
    const moduleCode = asset('assets/editor.js')
      .replace('./canvas.js', moduleURL('assets/canvas.js'))
      .replace('../scripts/review-data.mjs', moduleURL('scripts/review-data.mjs'))
    const notice = [asset('LICENSE'), asset('assets/vendor/html-to-image.LICENSE')].join('\n')
    template =
      '<!doctype html>' +
      marker +
      asset('assets/shell.txt')
        .replace('<!--NOTICE-->', () => '<!--' + notice + '-->')
        .replace('/*THEME*/', () => asset('assets/style.css'))
        .replace('/*BRIDGE*/', () => JSON.stringify({ capture, detector }).replaceAll('<', '\\u003c'))
        .replace('/*APP*/', () => moduleCode)
  }
  return serializeStandalone(template, board)
}
export function writeFeedback(board, file) {
  if (!file) return feedback(board)
  const folder = basename(file, extname(file)) + '-截图'
  const shots = []
  const md = feedback(board, (n) => {
    const name = 'v' + board.version + '-' + Number(n.no) + '.jpg'
    shots.push({ name, bytes: Buffer.from(n.shot.split(',')[1], 'base64') })
    return encodeURIComponent(folder) + '/' + name
  })
  mkdirSync(dirname(resolve(file)), { recursive: true })
  if (shots.length) {
    const dest = join(dirname(file), folder)
    mkdirSync(dest)
    for (const m of shots) writeFileSync(join(dest, m.name), m.bytes, { flag: 'wx' })
  }
  writeFileSync(file, md, { flag: 'wx' })
  return file
}
