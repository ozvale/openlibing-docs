# publish-squash-image — 实现任务

## 进度: 5/5 complete

- [x] 1. `_prepare_and_push_image`：pull 后 tag 为 local_image → `_ensure_docker_squash` + `_squash_image(local_image)`，失败整组判失败；成功后从 local_image tag harbor_tag 再 push
- [x] 2. 拆分 `async_docker_image_publish`：`_group_publish_operations` / `_push_groups_to_harbor` / `_distribute_group_from_harbor` / `_distribute_image_to_machines`，每函数 ≤50 行，逻辑不变
- [x] 3. `python -m py_compile service/docker_manager.py` 语法验证 + 拆分后函数行数自检
- [x] 4. 提交 commit（Refs #146，PR #217 已合入 master）
- [x] 5. 用户自测验证（alpha 部分验证：squash/推送/失败阻断均按预期；完整链路重测进行中）

## 后续修复（PR #223，检视 + 线上问题）

- [x] 检视加固：RootFS 层数 ==1 判已压缩、磁盘预检 2.2×、created 列表失败回收、tag/push exit code 判定、pip 兜底
- [x] 线上修复：docker-squash `--tmp-dir` 必须为不存在的唯一子目录且工具侧不清理，改为传 `<docker根目录>/docker-squash-tmp-<task_id>` 并由调用侧前后清理（suzhou-delta 报 Preparing temporary directory failed）

