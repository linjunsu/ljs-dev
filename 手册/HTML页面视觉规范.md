# 本地 HTML 页面视觉与版式规范

2026-12-24 · Claude Code、Codex、Gemini（agy）、DSH 共用

适用于给人阅读、决策、演示或操作的独立 HTML。开发已有产品界面时沿用产品自己的设计系统。用户当次指定的风格只覆盖当次页面。

独立 HTML 只面向电脑浏览器。按桌面窗口设计、制作和验收，不做手机或平板适配，也不做这些设备的预览和测试。

所有新画的场景、插图、示意图和数据图都用代码绘制。优先内联 SVG，也可以用 HTML、CSS 或 Canvas。禁止调用任何生图模型、工具、插件或图像生成 API。调研和操作说明需要实证时，保留真实截图或用户提供的原始素材。

## 所有独立 HTML 的标题与文案

标题下默认不写导语。先放主图、要点或操作。确需交代前因才标“背景”，只写一处，删后仍能理解的就删。方案、进度、适用条件和数字来源放到对应选项、操作或数据旁。

讲解、调研、方案、复盘、手册、清单和工具都遵守这条。主标题和分节标题都适用。借用旧页面只参考构图与交互，别照搬导语、读图提示和重复图注。

例如标题“提交为什么反复重跑？”后直接放对比图。读者不了解起因时，可补“背景　多人在同一时段更新同一分支。”把“拟采用”放在排队方案旁，把“预计”放在对应数值旁。

## 一、先决定要让人看懂什么

只要页面在解释原理、经过、方案、改动、数据或取舍，默认用 ELI5 的方式讲。即使没有点名技能，也让第一次接触的人看图就能理解。先想出一个具体例子，画出主角、动作和结果，再写图没讲到的话。

1. 用短标题直说主题，结论由标题和主图表达。大图可与要点左右并排，也可通栏展示。目录和实现细节往后放。
2. 每个核心问题都用图回答。一个主题有几个关键变化，就画几幅对应的场景、对照或局部放大。主图之后仍有新的图，不让正文退回连续长段。简单问题一张好图讲完就收。
3. 画出主题本身。物体有轮廓和细节，人在操作，东西沿路线移动，改动前后用同一个视角。合适时用熟悉的生活场景作类比，随后对照真实对象说清对应关系。图标、装饰、数字卡、段落套方框、文字框串箭头、把整句话塞进 SVG 都不能代替主图。
4. 图旁只留必要的标签、单位和图中看不出的条件。精确数字、依据和例外按需放在就近的表格或可展开明细里。
5. 只有切换前后、拖动参数或选择路径能让人看出差别时才加交互。初始状态就给出有意义的结果，操作时图、数字和必要的状态一起变。静态内容不用自动播放、轮播或入场动效。
6. 纯清单、查数表、表单和小工具以完成操作为先。用真实进度、局部示例、对比或预览帮助决策，不给每个条目硬配插画。
7. 涉及已有界面的效果说明、版本对比与图文复盘：按读者关心的变化排序，首屏直接放核心变化图或结论，内部脚本、规则改动与开发过程放末尾或另写。局部界面修复紧贴变化区域裁切（去掉重复侧栏、大片空白与非主题遮罩），让读者不点放大也能一眼看清改动，整屏留给点击放大；可见界面直接把真实截图放进正文，不靠示意图替代。前后对比须同位置、同状态且使用完全相同的测试数据，不做满屏“暂无/—”的凑数空态图；缺旧图时如实单边展示，确需交代来源或口径时用平实短字自然带过（如“仅改后实拍”“验收原图”“本地复现”“示意”“包体大小”），不把“无改前留档”“口径说明”“临时数据已清理”这类过审免责话印成彩色药丸或横幅。禁止拿不同角色、视角或仍带缺陷的过程图冒充前后对照，禁止把代码体积降幅写成耗时减少。用短要点列具体改动，不用比喻。纯数据或后端改动用可验证图表或记录；纯原理讲解或无界面任务按需用图，不强制所有页面套用同一版式。真实内部截图仅留本地离线页，严禁带入公开仓库。

看[并行计算图解](并行计算图解.html)时，试着把三台机器切成两台。场景中有一台停了，时间轴上第三筐后移，小票合计不变。图里要有这种能看出来的关系。借鉴讲法和层次，按当次主题重新构图。

| 读者想知道 | 画什么 | 例子 |
| --- | --- | --- |
| 怎么运作、东西去了哪里 | 具体场景和可追踪的路径 | 在地图上画出仓库、车和收货点，标出绕远的那一段 |
| 哪里变了、为什么出错 | 同一对象前后对照，放大决定性细节 | 两张同尺寸界面，圈出按钮位置与点击结果 |
| 谁跟谁协作、哪里等待 | 角色、边界、交接物和分支 | 画出一份订单经过的柜台，分开排队与处理时间 |
| 差多少、怎么选 | 同尺度条形、时间轴、分布或实物并排 | 三个任务同一条时间刻度，直接看重叠部分 |

## 二、用背景、内容和图面拉开层次

默认中性偏冷。最底层是雾白，边缘有大范围、低饱和的淡蓝和微青过渡。主要内容用白色纸面和一层柔和阴影，图面、表头或局部注释再用浅灰蓝区分。章标题和短句可以直接落在背景上，留出看得见的底色。图和短文可以共用一张纸面，控制表面层次（纸面内最多一层浅底图面或说明条，不给每段套卡片，不叠三四层浅灰套娃或多重边框）。真实截图不套浅色衬底，直接落在白色纸面上，用看得清的描边和投影分出边界。

文字用深灰蓝，整页一个蓝色强调色，用于关键对象、数值、路径和选中态。插图可以用它的明暗色阶表现体积、距离和前后关系。绿、琥珀、红只标真实状态、进度和风险，配浅底、深字和细边；胶囊标签（`.chip`）只标真正状态，不堆成满屏药丸。禁止大块深色顶栏、横幅、标签、表头、侧栏、图框或底栏。保持文字区域干净，不加高饱和光斑、满屏纹理或大面积模糊。

基础样式可直接内联，按内容取用。宽版心留给图和表，普通段落限制行长，带底色或边框的说明条铺满容器以免截断错位。辅助字含图内标签，按浏览器实际显示至少 14px。缩放 SVG 时可把文字放在图外，保持标签清晰。大落差数据条（如超过 20 倍）须给极小值留出可见最小宽度并紧邻标明数值，避免优化后的短条几乎消失。

```css
:root {
  --bg: #f3f6fa;
  --surface: #fff;
  --surface-sub: #edf2f8;
  --ink: #192a43;
  --ink-2: #42546c;
  --ink-3: #596b82;
  --line: #dce5f0;
  --line-strong: #bfcedf;
  --shot-line: #9fb1ca;
  --accent: #315fb2;
  --accent-bg: #eaf1ff;
  --accent-line: #c1d5f6;
  --ok: #226947;   --ok-bg: #ebf6ef;   --ok-line: #bfdfcc;
  --warn: #8b5308; --warn-bg: #fdf4e3; --warn-line: #edd6aa;
  --bad: #aa3432;  --bad-bg: #fceceb;  --bad-line: #f1c6c3;
  --radius: 22px;
  --shadow: 0 2px 4px rgb(33 56 92 / 3%), 0 14px 38px rgb(33 56 92 / 7%);
  --sans: "PingFang SC", "Microsoft YaHei", "Noto Sans SC", system-ui, sans-serif;
  --mono: "Cascadia Mono", Consolas, monospace;
}
* { box-sizing: border-box; }
body {
  margin: 0;
  color: var(--ink);
  font: 17px/1.72 var(--sans);
  background: var(--bg);
}
body::before {
  content: "";
  position: fixed;
  inset: 0;
  z-index: -1;
  pointer-events: none;
  background:
    radial-gradient(ellipse 68% 82% at 0% 0%, rgb(167 196 249 / 45%), transparent 76%),
    radial-gradient(ellipse 55% 74% at 100% 12%, rgb(180 226 235 / 40%), transparent 74%),
    radial-gradient(ellipse 60% 54% at 63% 108%, rgb(193 206 243 / 32%), transparent 80%);
}
.container { max-width: 1600px; margin: auto; padding: 24px 24px 72px; }
.page-head, .card {
  background: var(--surface);
  box-shadow: var(--shadow);
  border-radius: var(--radius);
  padding: clamp(20px, 2.3vw, 36px);
  margin-bottom: 24px;
}
h1, h2, h3 { line-height: 1.3; margin: 0 0 12px; text-wrap: balance; }
h1 { font-size: clamp(30px, 3.3vw, 52px); }
h2 { font-size: clamp(23px, 2vw, 30px); }
h3 { font-size: 19px; }
p { max-width: 40em; margin: 0 0 12px; color: var(--ink-2); }
/* 带底色或边框的说明条铺满容器，防止继承 p 的 max-width 造成半截错位 */
.callout, .note-bar { max-width: none; }
.context strong { margin-inline-end: .65em; color: var(--accent); }
figure { min-width: 0; margin: 0; }
figure > svg, figure > img { display: block; width: 100%; height: auto; }
figcaption { margin-top: 10px; color: var(--ink-2); font-size: 15px; }
.scene { background: var(--surface-sub); border-radius: 16px; }
/* 真实截图不套衬底；.lightbox 是点开后的大图层，.zoomable 加在可点开的 .shot 上 */
.shot img, .lightbox img {
  border: 2px solid var(--shot-line);
  border-radius: 12px;
  box-shadow: 0 1px 2px rgb(33 56 92 / 10%), 0 10px 24px rgb(33 56 92 / 12%);
}
.shot.zoomable { cursor: zoom-in; }
.shot.zoomable:hover img { border-color: var(--accent); }
.callout, .chip {
  color: var(--accent);
  background: var(--accent-bg);
  border: 1px solid var(--accent-line);
}
.callout { max-width: none; border-radius: 12px; padding: 12px 16px; }
/* 胶囊仅标真实状态，忌满屏堆叠 */
.chip { display: inline-flex; border-radius: 999px; padding: 2px 10px; font-size: 14px; }
.chip.ok { color: var(--ok); background: var(--ok-bg); border-color: var(--ok-line); }
.chip.warn { color: var(--warn); background: var(--warn-bg); border-color: var(--warn-line); }
.chip.bad { color: var(--bad); background: var(--bad-bg); border-color: var(--bad-line); }
.chip.muted { color: var(--ink-2); background: var(--surface-sub); border-color: var(--line); }
/* 大落差数据条保留可见最小宽度并紧邻标数 */
.bar-fill { min-width: 6px; border-radius: 999px; }
button, input, select { font: inherit; }
:focus-visible { outline: 3px solid var(--accent); outline-offset: 4px; }
.table-wrap { overflow-x: auto; }
table { width: 100%; border-collapse: collapse; font-size: 16px; }
th, td { text-align: left; padding: 12px 14px; border-bottom: 1px solid var(--line); }
th { background: var(--surface-sub); font-size: 15px; border-color: var(--line-strong); }
.num { font-variant-numeric: tabular-nums; text-align: right; }
```

## 三、按任务选版式

### 1. 图解与深度调研

原理、大白话讲解、竞品调研、问题复盘、机制对比都从具体问题切入。用场景图、对照图或证据图呈现结论。后续按问题展开，每节先图后字。调研保留关键截图、口径、来源链接与证据，明细表放在读者看到差异之后。4~7 节的常规页用紧凑顶部锚点栏或干净单栏（通栏或图文交错），避免矮目录在左侧留出大片死白；仅章节很多、条目能撑满侧栏高度的长文档才用 220px 左侧吸顶目录。避免固定的四格指标开场。

### 2. 产品与系统架构

标题点明目标，首屏沿一条真实操作或一份数据画清起点、经过、终点。产品页优先画用户看见的界面、标注动作与结果。架构页画出角色、设备、服务边界和传递的对象，箭头标动作，突出主路径。重要分支、异常路径、前后变化单独放大。章节很多的长文档才用 220px 左侧目录加宽正文，4~7 节以内改用顶部锚点栏或单栏；业务规则和分期再用表格。

### 3. 勾选与拍板验收

分组进度栏约 240px，宽区放对齐的决策行。左边直接列待定事项，右边用可见选项或三态按钮。改界面给局部前后图，改流程给一个真实例子，互斥方案并排看差异。纯清单用进度条即可。选中用浅蓝底、蓝边和文字。白底悬浮汇总条带细顶边和轻阴影，显示已选数量和复制结果按钮，底部留足空间。

### 4. 看图上手与手册

短标题后直接展示完成效果。每个关键步骤配可放大的真实截图，用编号或圈线标出操作点和成功状态。没有实拍时用代码绘制并标明示意。左侧 240px 导航，中间宽图，右侧 200px 小节锚点仅在足够宽且内容多时出现。

### 5. 交互模型与数据看板

用最能说明决策的一张图和关键结果开场。把单位、时间范围、基准写在图旁。参数或筛选项放在 260~300px 侧栏或图上方，改变参数时结果、图表与明细同步。精确数字可在表中查。避免只摆一排数字、以装饰图标代替趋势和差异。

专用预览器、试听器、简历等按其用途排版。五类都保留宽版心、可读字号、单主色和单文件交付。

## 四、交付前打开成品看

逐一切换方案、筛选和标签，再返回初始状态。检查每个可见标题区，去掉重复图面、按钮含义和教人切换的小字。状态、单位、风险、错误与无障碍信息保留在相关位置。实测、估算与待实施的目标要分清，别让预估看成已上线的结果。

1. 遮住长文，只看图和短标签，能否说出关键对象、关系、变化或差距？去掉图若毫无信息损失，改画真正有用的内容。检查后半页是否又变成长文。
2. 脚本通过不等于好看。交付前必须在桌面 1440×900 渲染并打开成品截图亲自目检：首屏是否直奔核心变化、说明条与下方内容是否对齐无误截断、留白是否均衡（无矮目录死白）、局部截图不点放大能否一眼看清改动、胶囊标签是否克制不杂乱；底色、白色纸面、图面分得开，截图描边和白底分得开，没有大片深色与多层浅色套娃，正文 17~18px、行高 1.7~1.75，图注、表格、控件和缩放后的图中文字至少 14px，版心最大约 1600px、桌面边距约 24px、整页不横向滚动。发现难看或看不清的版面，修顺后再交付。
3. 图中数字、单位、方向与结论一致。为有意义的图提供简短替代文字。实际点击关键控件，核对图和结果同步变化。
4. 样式、脚本和 SVG 内联，照片和截图用 base64 内嵌并支持看清放大，无外部运行依赖。交付前在电脑浏览器核对漏图、错配、误标、重复解说、字号与溢出。只写本地中文文件名的单个 `.html`，放在 `~/开发页面/<中文分类子文件夹>/`，不放根目录。交付时给完整路径。
