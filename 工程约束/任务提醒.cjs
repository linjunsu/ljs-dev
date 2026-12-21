// Claude Code 的 UserPromptSubmit 会把标准输出附在本条消息旁。
if (!process.env.LJS_COLLAB_WORKER) {
  process.stdout.write('本条消息可能是中途插话。先判断是否切换目标，新问题重新调用适用技能。要动手编程才加载 ljs-dev，追问反复故障用 ljs-retro，所有独立 HTML 用 ljs-design（标题下默认不写导语，必要前因标“背景”，1440×900 逐态看图），原型或 HTML 需要圈选批注、请同事看、多方案对比或汇总反馈迭代用 team-prototype-review（普通开发、说明页与纯讨论不开服务）。')
}
