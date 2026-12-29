# referer-special-char — 实现任务

## 进度: 0/4 complete

- [ ] Task 1: 基于 upstream/master 新建分支 `fix-referer-special-char`
- [ ] Task 2: `AuthFilterTest` 补充失败用例（query 含 `|` / `[]` / `^` 的同站 Referer 判为可信；伪装 host、反斜杠、控制字符判为不可信）
- [ ] Task 3: 修改 `AuthFilter.isRefererHostTrusted`，按 authority 截取 host 后全等比较
- [ ] Task 4: 运行 `AuthFilterTest` 与编译，提交 commit（`Refs #180`）
