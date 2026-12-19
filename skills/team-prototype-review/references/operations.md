# 运行与交接

从技能目录运行命令或使用脚本的绝对路径。除 Node.js 22.13+ 外无运行时依赖。用 `node scripts/review.mjs --help` 查看参数。

## 发链接

```sh
node scripts/review.mjs addresses
node scripts/review.mjs serve "原型目录" --lan --port 4312
node scripts/review.mjs serve "原型目录" --lan 192.168.1.20 --port 4312
```

两条 serve 任选一条。示例 IP 需要替换为发布机实际内网 IPv4。单网卡优先自动选择，多地址时明确指定同事可访问的办公网地址。只在一个地址监听。端口占用就换一个，省略端口时系统随机分配。固定地址、端口、原型目录和评审数据后，重启仍可使用同一个链接。关机或 Ctrl+C 后无法访问。

这是可信内网的链接共享。HTTP 明文传输，完整链接持有人可读该项目所有版本、下载原型和截图、提交评审。姓名用于区分反馈，不验证实际身份。编辑和删除限发表批注的浏览器身份，清除站点数据或更换地址、浏览器后会丢失该身份。所有成员可答复和标记解决。多人对同一方案共用一个采纳状态，冲突时刷新后再确认。禁止上传生产密钥、真实客户敏感数据或公开转发链接。

## 版本和数据

目录输入的数据在 `原型目录/.team-review/reviews.sqlite`，单文件输入在其同级 `.team-review/文件全名/reviews.sqlite`。用同一路径和输入类型继续评审。此目录包含所有历史页面、截图和访问凭据，别提交、别作为技能资源分发。停服后连同原型一起备份，原型目录要可写。

```sh
node scripts/review.mjs versions "原型目录"
node scripts/review.mjs publish "原型目录"
node scripts/review.mjs feedback "原型目录" --version 1 --out "第一版意见.md"
node scripts/review.mjs export "原型目录" --version 1 --out "第一版评审.html"
node scripts/review.mjs feedback "同事返回的评审副本.html"
```

首次 serve 或 publish 会创建第一版。以后以新的源稿启动或执行 publish 时，内容变化才保存新版，未改变则复用现有版。保存文件不会自动改动已发布版本。版本之间独立保留方案决定和批注，旧版仍能继续讨论，查看时注意版本号。

不指定版本时读取最新已发布版。未发布的项目也可以直接 export 离线评审。所有输出请用新文件名。feedback 不带 --out 只打印文字，带上则把截图另存到同名的「-截图」子目录，Markdown 可直接查看。离线副本之间不会互相同步，收到多份时分别导出意见，按同版、同页、同目标归并。

## 维护和验证

保留脚本、界面资源和许可证的相对位置。运行 `node --test tests/collection.test.mjs` 验证并发、版本和输入约束。需要完整开发验收时在临时拷贝内安装 npm 开发依赖、Python Playwright 和 Chromium，然后执行 `npm run check`。默认测试只绑定本机回环地址。环境变量 REVIEW_TEST_LAN 可设成本机内网地址，测试时短暂开放独立的模拟数据服务。

