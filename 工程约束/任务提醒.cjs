// Claude Code 的 UserPromptSubmit 会把标准输出附在本条消息旁。
if (!process.env.LJS_COLLAB_WORKER) {
  process.stdout.write('本条消息可能是中途插话。先判断是否切换目标，新问题重新调用适用技能。要动手编程才加载 ljs-dev，追问反复故障重新用 ljs-retro。')
}
