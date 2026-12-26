# clean-process-comments — 实现任务

## 进度: 0/9 complete

- [ ] Task 1: 在 cicd worktree（upstream/master 基线）重新全量扫描溯源标记，生成命中清单（文件 + 行号 + 内容，排除字符串字面量误命中）
- [ ] Task 2: 按 R1/R2/R3 三类规则逐条分类，输出 R3（整行删除）清单并向用户确认
- [ ] Task 3: 串行逐文件修改注释（只动注释行：删溯源标记 / 删过程性前缀 / 删整行）
- [ ] Task 4: `git diff` 逐行审查，确认删除行全为注释、修改行只删溯源片段，任何代码行变化即回退
- [ ] Task 5: 溯源标记模式复扫，确认零残留
- [ ] Task 6: `mvn compile` 编译验证（worktree 内执行）
- [ ] Task 7: 从 `config\keys-backup\` 拷回 `keys\*.ks` 后跑全量单测 `mvn test`，跑后确认密钥已清空
- [ ] Task 8: `pre-commit run --files <变更文件>`，spotless 自动修复的格式改动随 commit 落库
- [ ] Task 9: 本地预检视多轮收敛（16 维度 + coding-standards），末轮零新增意见后提交 commit
