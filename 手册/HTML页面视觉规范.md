# HTML 页面视觉与版式规范（四家工具共用）

适用工具：Claude Code、Gemini（agy）、Codex、DSH（DeepSeek Harness）

适用范围：所有输出到 `~/开发页面/<中文分类子文件夹>/` 供用户阅读、拍板或转发的本地 `.html` 页面。

---

## 一、五条硬性底线（所有页面无条件遵守）

1. **全浅色、零大块深色**：页面底色一律用柔和浅灰白或暖纸白，内容卡片用纯白拉出层次。**严禁**任何大面积深色块：深色顶栏/深色 hero 横幅、深色标签块、深色表头、深色侧栏、深色底部汇总条一律禁止。
2. **整页一套色系**：每页只能选 **1 个低饱和主强调色** 加一组中性墨灰阶，严禁把多种装饰色堆在同一页。绿、琥珀、红仅作为语义色表示状态、进度或风险，且一律采用「浅底 + 深字 + 同色细边」，不铺重色块。
3. **大字号、宽版心**：正文固定 **`17px` ~ `18px`**、行高 `1.7` ~ `1.75`；表格、目录、图注、按钮、小标签等辅助文字**绝不低于 `14px`**（禁用 `11~13px` 灰色小字）。内容区最大宽度 **`1560px` ~ `1600px`**，左右边距约 **`24px`**，严禁用 `760px` 或 `1100px` 的窄版心造成大片空白。
4. **首屏即结论、克制无花哨**：页头与正文同底色（或白底加 `1px` 细边框），第一屏只放标题、一句话结论和核心指标卡，不画装饰性封面图、炫酷渐变光晕或花哨入场动画。
5. **单文件自包含 & 当次覆盖优先**：CSS/JS 全部内联，不依赖外部 CDN 或本地外链资源；所有截图用 base64 内嵌，方便整份直接转发。若用户当次明确发来临时参考配色或风格图，**只用在当次指定的那一页**，不改写本规范、不套到其他页面。

---

## 二、两套标准浅色 Token（默认用基调 B 暖白；同一页不得混用）

### 基调 A：灰白托盘 + 克制靛蓝（备用：仅在用户当次明确要冷色、灰白底时使用）

```css
:root {
  --bg: #f5f6f8;          /* 页面浅灰托盘底 */
  --surface: #ffffff;     /* 主内容白纸片卡片 */
  --surface-sub: #f0f2f5; /* 表头、次级浅槽、代码块底 */
  --ink: #171a21;         /* 主墨色正文 */
  --ink-2: #4b5262;       /* 次要说明文字 */
  --ink-3: #687080;       /* 弱提示，不得浅于此 */
  --line: #e2e5ec;        /* 常规结构细线 */
  --line-strong: #c8ceda; /* 表头底线、悬停边框 */
  --accent: #2b59c3;      /* 唯一主强调色 */
  --accent-bg: #edf2fc;   /* 浅蓝底块（强调、选中、结论条） */
  --accent-line: #c7d7f6; /* 浅蓝细边 */
  /* 语义色：仅用于状态胶囊、提示框、关键差异，始终三元组配对 */
  --ok: #1f7a4c;   --ok-bg: #eaf6ef;   --ok-line: #bfe3ce;
  --warn: #a66300; --warn-bg: #fef4e2; --warn-line: #f0d7a8;
  --bad: #b92b27;  --bad-bg: #fdeceb;  --bad-line: #f3c6c4;
  --radius: 12px;
  --sans: "PingFang SC", "Microsoft YaHei", "Noto Sans SC", system-ui, sans-serif;
  --mono: "Cascadia Mono", "JetBrains Mono", Consolas, monospace;
}
```

### 基调 B：暖纸托盘 + 克制砖红（默认：五类页面统一使用）

```css
:root {
  --bg: #f8f7f4;          /* 暖白纸托盘底 */
  --surface: #ffffff;     /* 主内容白纸片卡片 */
  --surface-sub: #f2f0ea; /* 表头、次级浅槽、代码块底 */
  --ink: #1c1b1a;         /* 暖墨正文 */
  --ink-2: #524f49;       /* 次要说明文字 */
  --ink-3: #706c64;       /* 弱提示，不得浅于此 */
  --line: #e6e3dc;        /* 暖灰细线 */
  --line-strong: #ccc7bc; /* 表头底线、悬停边框 */
  --accent: #c0562b;      /* 唯一主强调色 */
  --accent-bg: #fbf0eb;   /* 浅暖底块（强调、选中、结论条） */
  --accent-line: #f0cfc2; /* 浅暖细边 */
  --ok: #25734a;   --ok-bg: #ebf6ef;   --ok-line: #c2e2ce;
  --warn: #9f6008; --warn-bg: #fdf4e3; --warn-line: #edd6aa;
  --bad: #b53429;  --bad-bg: #fceceb;  --bad-line: #f1c6c3;
  --radius: 12px;
  --sans: "PingFang SC", "Microsoft YaHei", "Noto Sans SC", system-ui, sans-serif;
  --mono: "Cascadia Mono", "JetBrains Mono", Consolas, monospace;
}
```

### 通用基础样式（两套基调共用）

```css
* { box-sizing: border-box; }
html { scroll-behavior: smooth; }
body {
  margin: 0;
  background: var(--bg);
  color: var(--ink);
  font: 17px/1.72 var(--sans);
  -webkit-font-smoothing: antialiased;
}
.container { max-width: 1600px; margin: 0 auto; padding: 24px 24px 88px; }

/* 页头：白卡或浅底细线，绝不铺深色背景 */
.page-head {
  background: var(--surface);
  border: 1px solid var(--line);
  border-radius: var(--radius);
  padding: 24px 28px;
  margin-bottom: 20px;
}
.page-head .kicker { font-size: 14px; font-weight: 600; color: var(--accent); margin-bottom: 6px; }
.page-head h1 { margin: 0 0 10px; font-size: 32px; line-height: 1.25; color: var(--ink); }
.page-head .lead { margin: 0; font-size: 18px; color: var(--ink-2); }

/* 结论提示条：浅底 + 左侧 4px 主色边 */
.callout {
  background: var(--accent-bg);
  border: 1px solid var(--accent-line);
  border-left: 4px solid var(--accent);
  border-radius: 10px;
  padding: 14px 18px;
  margin-top: 16px;
  font-size: 17px;
}

/* 主卡片：浅底托盘上的白纸片 */
.card {
  background: var(--surface);
  border: 1px solid var(--line);
  border-radius: var(--radius);
  padding: 24px 28px;
  margin-bottom: 20px;
}
.card h2 { margin: 0 0 14px; font-size: 24px; line-height: 1.3; }
.card h3 { margin: 22px 0 10px; font-size: 19px; line-height: 1.35; }

/* 表格：浅槽表头、清晰细线、数字等宽对齐 */
.table-wrap { overflow-x: auto; }
table { width: 100%; border-collapse: collapse; font-size: 16px; }
th {
  text-align: left; font-size: 15px; font-weight: 600; color: var(--ink);
  background: var(--surface-sub); padding: 11px 14px;
  border-bottom: 2px solid var(--line-strong); white-space: nowrap;
}
td { padding: 12px 14px; border-bottom: 1px solid var(--line); vertical-align: top; }
tr:last-child td { border-bottom: 0; }
.num { text-align: right; font-variant-numeric: tabular-nums; white-space: nowrap; }

/* 状态胶囊：浅底 + 深字 + 细边 */
.chip {
  display: inline-flex; align-items: center; padding: 2px 10px; border-radius: 999px;
  font-size: 14px; font-weight: 600; white-space: nowrap;
  background: var(--accent-bg); color: var(--accent); border: 1px solid var(--accent-line);
}
.chip.ok { background: var(--ok-bg); color: var(--ok); border-color: var(--ok-line); }
.chip.warn { background: var(--warn-bg); color: var(--warn); border-color: var(--warn-line); }
.chip.bad { background: var(--bad-bg); color: var(--bad); border-color: var(--bad-line); }
.chip.muted { background: var(--surface-sub); color: var(--ink-2); border-color: var(--line); }

/* 截图容器 */
figure.shot {
  margin: 14px 0; background: var(--surface-sub); border: 1px solid var(--line);
  border-radius: 10px; padding: 10px;
}
figure.shot img { width: 100%; display: block; border-radius: 6px; border: 1px solid var(--line); }
figure.shot figcaption { font-size: 14px; color: var(--ink-2); margin-top: 8px; }
```

---

## 三、五类页面自动对号入座（按内容类型选版式）

写任何页面前，先判断属于哪一类，直接按对应骨架搭建：

### 1. 图解与深度调研页（原理拆解、大白话 eli5、竞品调研、问题复盘、机制对比）
- **基调**：基调 B
- **参考结构**：`doc-ui` 报告布局（`https://k-kinzal.github.io/document-design/components/report/index.html`）
- **版式骨架**：
  - 顶部 `.page-head` + `.callout` 一句话结论 + 2~4 列核心结论/数字对比卡。
  - 章节不超过 4 节时用单栏宽卡片流；超过 4 节时用「左 sticky 目录（`220px`）+ 右宽正文」。
  - 每节坚持「先图后字、少字大图」：SVG 流程图/结构图放卡片上方，文字作简短说明；对比用清晰表格，关键差异用语义胶囊标出。
  - **SVG 配色要求**：图内方框只用 `#ffffff`、`var(--accent-bg)`、`var(--ok-bg)`、`var(--warn-bg)`、`var(--bad-bg)` 配深墨字和 `1.5px` 细边，**严禁大块深黑/深蓝实心框**。

### 2. 产品与系统架构方案页（PRD、产品架构、系统架构、流水线设计、工作流蓝图）
- **基调**：基调 B
- **参考结构**：产品规格页（`https://hermes.aigc.green/html-anything/pm-spec/demo.html`）
- **版式骨架**：
  - 顶部 `.page-head`：一行面包屑 + 状态胶囊 + 标题 + 一句话定位 + 3~4 格浅底元信息栏。
  - 主体「左 sticky 目录（`220px`）+ 右宽主栏」；常用模块包括：分层架构图（左侧浅色主色标牌 `var(--accent-bg)` + 右侧多列白卡模块）、横向步骤流程图、业务规则表、分期规划三列卡（每列顶部 `3px` 细顶边区分，不用深底）。

### 3. 勾选与拍板验收页（功能勾选清单、改动验收、方案拍板、测试清单、优化清单）
- **基调**：基调 B
- **参考结构**：团队目标追踪页卡片行骨架（`https://hermes.aigc.green/html-anything/team-okrs/demo.html`，**去掉原模板的深色顶部横幅，改用浅色 `.page-head`**）
- **版式骨架**：
  - 主体「左 sticky 分组进度栏（`240px`，每组显示已选数量与细进度条）+ 右分组白卡片」。
  - 组内每一行保持严格一致的左右对齐骨架：左侧放「标题 + 一句说明 + 浅底标签」，右侧放「三态切换按钮（如本期做/以后做/不做）或单选卡片」。选中态用 `var(--accent-bg)` 配 `var(--accent)` 边和字（语义按钮用对应浅底深字）。
  - **底部悬浮操作条**：固定 `position: sticky` 或 `fixed` 贴底，**必须是纯白底 `var(--surface)` + 顶部 `1px solid var(--line-strong)` + 轻阴影**，汇总已选数量并提供一键复制结果按钮（主色圆角按钮，绝不用黑底条）。

### 4. 看图上手指南与使用手册（使用说明、操作指南、效果总览、版本改动图解）
- **基调**：基调 B（暖白 + 砖红）
- **参考结构**：三栏技术文档页（`https://hermes.aigc.green/html-anything/docs-page/demo.html`，放宽主内容区以清晰展示大图）
- **版式骨架**：
  - 顶部白底细线标题栏 + 左侧章节导航（`240px`）+ 中间宽主区（按步骤编号卡排布，每步配大尺寸清晰 base64 截图，支持点击图片放大查看）。
  - 仅在屏幕足够宽且小节多时保留右侧小节锚点（`200px`），窄屏自动隐藏，绝不挤压截图宽度。

### 5. 交互模型与数据看板页（财务数字模型、多维度数据对比看板、测算面板）
- **基调**：基调 B
- **参考结构**：浅色仪表板（`https://hermes.aigc.green/html-anything/dashboard/demo.html`）
- **版式骨架**：
  - 左侧白底细边参数/筛选栏（`260~300px`，放滑块、开关、场景切换）+ 右侧宽展示区：顶部 4 列 KPI 白卡 → 中部图表与可视化对比 → 下部明细数据表。图表配色沿用主强调色与语义浅色阶，不铺暗底。

### 例外：一次性专用小工具或预览器（简历、音乐试听、光标/配色试色卡等）
- 按功能自由设计布局，但仍必须遵守第一部分的五条硬性底线（浅底、零深色大块、大字号、宽版心、单文件自包含）。

---

## 四、交付前自查（5 项全过才收尾）

1. 页头、表头、分组标牌、SVG 框、底部悬浮栏里，**没有任何大块黑底、深紫底或深蓝底**。
2. 全页只有 **1 个主强调色**，红黄绿只用于真实的状态或警告且为浅底深字。
3. 正文 `17~18px`，表格与所有辅助文字均 `>= 14px`。
4. 内容区最大宽度约 `1600px`、左右留白约 `24px`，宽屏下不挤在中间一条窄柱子里。
5. 单文件可离线打开（样式内联、图片 base64 内嵌），文件放在 `~/开发页面/<中文分类子文件夹>/` 下且文件名使用中文。
