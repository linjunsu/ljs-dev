# Git 操作

只做本次授权范围内的操作。授权“推送并合到主干”覆盖这两步。合并、发版、打标签是不同动作。

## 操作前

1. 用 `git status --short --branch`、`git diff --cached` 核对仓库、分支和暂存内容。在个人仓库中，核对提交作者和提交者是否与当前仓库的 `git config user.name` 和 `git config user.email` 一致。公开仓库可使用 [GitHub 提供的隐私邮箱](https://docs.github.com/en/account-and-profile/reference/email-addresses-reference#your-noreply-email-address)。分支名不含 `codex`、`claude`。提交消息不加 AI 署名。
2. 个人的 `CLAUDE.md` 保持本地，不暂存、不提交、不取消跟踪。项目指定为个人文件的 `AGENTS.md` 同样处理。团队维护的规则文件照项目约定。
3. 有远端时，先 `git fetch origin --prune`，再用 `git log --oneline --left-right --graph --decorate --boundary HEAD...origin/main` 看实际差异。用仓库真实的远端和目标分支替换示例。区分线性前进、分叉和远端改写。
4. 在跟踪对应远端分支的本地分支上，只落后时用 `git pull --ff-only`。有分叉或远端改写，先说明会丢失的内容，未经确认不用硬重置或强推。

## 交付

按项目约定运行本次改动涉及的检查。默认先推主题分支，获准合入后再推主干。要求保留合并节点时用 `--no-ff`。需要多行合并说明时，写入系统临时文件，传给 `git merge -F <文件>`。原始提示词按仓库约定处理，不能带密钥。

推送、同步或合并前后，在回复里给出分支状态和必要的提交记录。用 `git status --short --branch` 和 `git log -5 --oneline --decorate` 核对实际结果。只有远端主干已包含本次提交并完成推送，才按约定清理已合并的本地和远端主题分支，不留额外标签。

## 同步和个人文件冲突时

未跟踪的个人文件若将被覆盖，先在仓库外保留原件。对原本已跟踪且设置过 `skip-worktree` 的个人文件，先备份，再解除标记、恢复索引版本并快进。无论同步成败都要恢复原件和原标记，核对内容。不要把个人内容合入远端版本。
