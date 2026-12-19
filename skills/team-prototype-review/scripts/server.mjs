import { createServer } from 'node:http'
import { networkInterfaces } from 'node:os'
import { once } from 'node:events'
import { isIPv4 } from 'node:net'
import { render } from './project.mjs'
import { openStore } from './store.mjs'
import { required } from './review-data.mjs'

export function addresses(nics = networkInterfaces()) {
  const candidates = []
  for (const [name, rows] of Object.entries(nics))
    for (const info of rows || []) {
      const addr = info.address
      if (info.internal || !isIPv4(addr) || !/^(10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.)/.test(addr))
        continue
      candidates.push({
        name,
        addr,
        virtual: /virtual|vEthernet|WSL|docker|vpn|tun\d*|VMware|Hyper-V|bridge|^br-/i.test(name),
      })
    }
  return candidates
}
export function bindAddress(opts, nics) {
  if (!opts.lan) return '127.0.0.1'
  const list = addresses(nics)
  if (typeof opts.lan === 'string') {
    required(
      list.some((n) => n.addr === opts.lan),
      '请选择本机的一张内网网卡，运行 addresses 查看候选',
    )
    return opts.lan
  }
  const real = list.filter((n) => !n.virtual)
  required(real.length === 1, '无法唯一确定内网地址。请运行 addresses，然后用 --lan 内网IPv4 指定')
  return real[0].addr
}

async function json(req) {
  required(req.headers['content-type']?.split(';')[0] === 'application/json', '请使用 JSON')
  const parts = []
  let length = 0
  for await (const part of req) {
    length += part.length
    required(length <= 1280 * 1024, '批注过大', 413)
    parts.push(part)
  }
  try {
    return JSON.parse(Buffer.concat(parts).toString())
  } catch {
    required(false, '请求不是有效 JSON')
  }
}
export async function serve(input, opts = {}) {
  const host = bindAddress(opts)
  const store = openStore(input)
  const clients = new Set()
  let origin
  const base = '/r/' + store.link() + '/'
  let latest,
    cache = store.generation()
  const publishEvent = () => {
    for (const res of clients) res.write('data: update\n\n')
  }
  async function handle(req, res) {
    const send = (data, content = 'application/json; charset=utf-8', code = 200) => {
      res.writeHead(code, { 'Content-Type': content })
      res.end(Buffer.isBuffer(data) || typeof data === 'string' ? data : JSON.stringify(data))
    }
    res.setHeader('Referrer-Policy', 'no-referrer')
    res.setHeader('Cache-Control', 'no-store')
    res.setHeader('X-Content-Type-Options', 'nosniff')
    res.setHeader('Content-Security-Policy', "frame-ancestors 'none'")
    try {
      const url = new URL(req.url, origin)
      const method = req.method
      required(
        'http://' + req.headers.host === origin && url.origin === origin && url.pathname.startsWith(base),
        '链接无效',
        404,
      )
      if (req.headers.origin) required(req.headers.origin === origin, '只能在本评审页操作', 403)
      if (method === 'POST') required(req.headers.origin === origin, '提交来源不匹配', 403)
      const path = url.pathname.slice(base.length)
      const v = url.searchParams.has('v') ? Number(url.searchParams.get('v')) : store.current()
      required(Number.isSafeInteger(v) && v > 0, '版本无效')
      if (method === 'GET') {
        if (!path) {
          const b = store.board(v)
          return send(render({ ...b, live: true }), 'text/html; charset=utf-8')
        }
        if (path === 'events') {
          res.writeHead(200, { 'Content-Type': 'text/event-stream', Connection: 'keep-alive' })
          clients.add(res)
          res.on('close', () => clients.delete(res))
          return res.write('data: ready\n\n')
        }
        if (path === 'state') {
          const me = store.user(req.headers['x-reviewer'])
          return send({ state: store.getState(v), versions: store.versions(), me })
        }
        if (path === 'photo') return send(store.photo(v, url.searchParams.get('id')), 'image/jpeg')
        if (path === 'export') {
          res.setHeader('Content-Disposition', 'attachment; filename="review-v' + v + '.html"')
          return send(render(store.board(v, true)), 'text/html; charset=utf-8')
        }
      }
      if (method === 'POST' && path === 'change') {
        const payload = await json(req)
        const id = store.user(req.headers['x-reviewer'])
        const state = store.change(payload, id)
        publishEvent()
        return send({ state, me: id, versions: store.versions() })
      }
      required(false, '未找到请求内容', 404)
    } catch (e) {
      if (!e.status) console.error(e)
      send(
        { error: e.status ? e.message : '保存或读取失败，请查看主机日志' },
        'application/json; charset=utf-8',
        e.status || 500,
      )
    }
  }
  const server = createServer(handle)
  try {
    latest = store.publish(opts)
    server.listen(opts.port ?? 0, host)
    await once(server, 'listening')
    origin = 'http://' + host + ':' + server.address().port
  } catch (e) {
    store.close()
    throw e
  }
  let tick = 0
  const timer = setInterval(() => {
    try {
      const generation = store.generation()
      if (generation !== cache) {
        cache = generation
        publishEvent()
      }
      if (++tick % 12 === 0) for (const res of clients) res.write(': online\n\n')
    } catch (e) {
      console.error(e.message)
    }
  }, 1200)
  return {
    url: origin + base,
    host,
    version: latest,
    async close() {
      clearInterval(timer)
      for (const res of clients) res.end()
      const closed = once(server, 'close')
      server.close()
      server.closeIdleConnections()
      await closed
      store.close()
    },
  }
}
