#!/usr/bin/env node
import { readFileSync, writeFileSync, existsSync, lstatSync } from 'node:fs'
import { resolve } from 'node:path'
import { parseArgs } from 'node:util'
import { openStore } from './store.mjs'
import { addresses, serve } from './server.mjs'
import { demo } from './demo.mjs'
import { snapshot, render, writeFeedback, home, readProject } from './project.mjs'
import { required, assemble, initial } from './review-data.mjs'
import { isPortable } from './frame.mjs'

const usage = `团队原型评审 · Node.js 22.13+
  node scripts/review.mjs demo <新目录> [--multi]
  node scripts/review.mjs serve <HTML 或目录> [--lan [本机内网IPv4]] [--port 4312] [--pages]
  node scripts/review.mjs addresses
  node scripts/review.mjs publish <HTML 或目录> [--pages]
  node scripts/review.mjs versions <HTML 或目录>
  node scripts/review.mjs feedback <HTML、目录或评审副本> [--version 1] [--out 意见.md]
  node scripts/review.mjs export <HTML 或目录> --out 评审.html [--version 1] [--pages]
serve 会保存原型快照。改完原型运行 publish，新版本会出现在同一链接。Ctrl+C 停止。
仅 --lan 会绑定内网地址。持链接者可查看原型、批注及历史版本，仅限可信团队。`
async function run(argv) {
  if (!argv.length || argv.includes('--help')) return console.log(usage)
  const [cmd, ...rest] = argv
  if (cmd === 'addresses')
    return console.log(
      addresses()
        .map((n) => n.name + '  ' + n.addr)
        .join('\n') || '没有内网 IPv4 地址',
    )
  const { positionals, values: opts } = parseArgs({
    args: rest,
    allowPositionals: true,
    options: {
      pages: { type: 'boolean' },
      multi: { type: 'boolean' },
      lan: { type: 'boolean' },
      port: { type: 'string' },
      version: { type: 'string' },
      out: { type: 'string' },
    },
  })
  if (opts.lan && positionals.length === 2) opts.lan = positionals.pop()
  required(
    positionals.length === 1 && ['serve', 'demo', 'export', 'feedback', 'publish', 'versions'].includes(cmd),
    usage,
  )
  const input = resolve(positionals[0])
  if (cmd === 'demo') {
    demo(input, opts.multi)
    return console.log(input)
  }
  if (cmd === 'serve') {
    if (opts.port !== undefined) {
      opts.port = Number(opts.port)
      required(Number.isInteger(opts.port) && opts.port >= 0 && opts.port <= 65535, '端口无效')
    }
    const live = await serve(input, opts)
    console.log(live.url)
    console.log(
      '第 ' +
        live.version +
        ' 版 · ' +
        (opts.lan ? '内网协作，持链接者可访问本项目及历史版本' : '仅限本机') +
        ' · Ctrl+C 停止',
    )
    console.log('数据目录 ' + home(input))
    const close = async () => {
      await live.close()
    }
    process.once('SIGINT', close)
    process.once('SIGTERM', close)
    return
  }
  const v = opts.version === undefined ? undefined : Number(opts.version)
  required(v === undefined || (Number.isSafeInteger(v) && v > 0), '版本号应为正整数')
  if (opts.out) required(!existsSync(opts.out), '输出已存在，请换一个文件名')
  if (cmd === 'export') required(opts.out && /\.html?$/i.test(opts.out), '请用 --out 指定新的 HTML 文件')
  if (cmd === 'feedback' && opts.out) required(/\.md$/i.test(opts.out), '意见清单请使用 .md 扩展名')
  let b
  if (
    cmd === 'feedback' &&
    lstatSync(input).isFile() &&
    isPortable(readFileSync(input, 'utf8')) &&
    !existsSync(home(input))
  ) {
    b = snapshot(readFileSync(input, 'utf8'))
    required(!v || v === b.version, '副本没有这个版本')
  } else if (cmd === 'export' && !v && !existsSync(home(input))) {
    const raw = readProject(input, opts)
    b = assemble({ ...raw, version: raw.version || 1 }, initial(raw))
  } else {
    required(cmd === 'publish' || existsSync(home(input)), '没有评审记录，请先 serve 或 publish')
    const store = openStore(input, { create: cmd === 'publish' })
    try {
      if (cmd === 'publish') return console.log('当前版本 V' + store.publish(opts))
      if (cmd === 'versions') return console.log(JSON.stringify(store.versions(), null, 2))
      b = store.board(v, true)
    } finally {
      store.close()
    }
  }
  if (cmd === 'feedback') return console.log(writeFeedback(b, opts.out))
  writeFileSync(opts.out, render(b), { flag: 'wx' })
  console.log(resolve(opts.out))
}
run(process.argv.slice(2)).catch((e) => {
  console.error('评审工具 · ' + e.message)
  process.exitCode = 1
})
