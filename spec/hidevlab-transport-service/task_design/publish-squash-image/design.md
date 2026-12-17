# publish-squash-image — 技术设计

## 方案概述

`_prepare_and_push_image` 在 pull 后先 `docker tag source → local_image`，再对该 local_image 执行 `_ensure_docker_squash` + `_squash_image`（docker-squash 合并多层、原 tag 覆盖），成功后从 **local_image**（而非 source）tag 出 harbor_tag 并 push；squash 任一环节失败整组判失败。`async_docker_image_publish` 按阶段拆为分组 / 并行推送 / 单组分发 / 单机分发 / 主编排五个 ≤50 行函数。

## 关键决策

- **压缩 = docker-squash 合并层**：复用仓内既有 `_squash_image`（commit 链路已验证），产物仍是 docker 镜像，与"重命名为 harbor 镜像"语义兼容
- **squash 失败整组判失败**：与 commit 链路"失败仅告警跳过"不同，发布场景要求"所有机器的镜像都是压缩好的"，失败必须阻断推送（用户确认）
- **harbor_tag 从 local_image 打出**：确保 push 的就是压缩后的镜像内容
- **第一台机器保留 local_image**：与现状一致（仅 rmi source_image 与 harbor_tag）

## 检视意见加固（PR #217 合入 + PR #223 修复）

- **「已压缩」判定**：`docker image inspect '{{len .RootFS.Layers}}'` 取真实层数，`== 1` 即 squash 产物、跳过压缩（history 条目数含 CMD/ENV 等零字节指令，会误判）；查询失败（0）不跳过、照常压缩兜底。stop 流程的 102 阈值维持 history 口径不动
- **磁盘预检**：squash 峰值额外占用约 2× 镜像体积，对 docker 根目录按 2.2× 预检，余量不足整组判失败；大小/根目录/df 任一查询失败则跳过预检只告警
- **--tmp-dir 语义**（PR #223）：docker-squash 要求 `--tmp-dir` 必须不存在（自建，存在即报 `Preparing temporary directory failed`），且传了即 development 模式、结束后不清理。故传 `<docker根目录>/docker-squash-tmp-<task_id>` 唯一子目录，执行前清同 task 残留、结束后无论成败 `rm -rf` 回收
- **失败路径镜像回收**：`created` 列表只跟踪本次实际创建的 tag（pull 成功记 source、tag 成功记 local/-bak/harbor_tag），finally 仅回收列表内 tag——避免 login/pull 失败时误删机器上已有同名镜像；`-bak`/`harbor_tag` 一并回收，防止 squash 产物被残留 tag 引用导致磁盘不释放
- **tag/push 真实结果**：`exec_command` 恒返 True，改用 `exec_command_check_status` 按 exit code 判定，push 失败不再被吞成成功
- **pip 安装兜底**：`_ensure_docker_squash` 按 exit code 判安装结果，`pip` 失败自动降级 `python3 -m pip`（openEuler 无 pip 软链场景）

## 涉及文件

| 文件                        | 操作 | 说明                                                                                                                                                                                                                                                                                                                            |
| --------------------------- | ---- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `service/docker_manager.py` | 修改 | `_prepare_and_push_image` 加入 squash 步骤与失败回收；`async_docker_image_publish` 拆分为 `_group_publish_operations` / `_push_groups_to_harbor` / `_distribute_image_to_machines` / `_distribute_group_from_harbor` + 主编排；新增 `_check_disk_for_squash` / `_get_image_rootfs_layer_count`；`_squash_image` 加 tmp_dir 参数 |

## 拆分后的函数结构

```text
async_docker_image_publish          # 主编排：参数解析 → 分组 → 推送 → 分发 → 回调（≤35 行）
├─ _group_publish_operations        # 按 (source_image, arch) 分组（≈30 行）
├─ _push_groups_to_harbor           # step1 各组第一台机器压缩+推送，并行（≈45 行）
├─ _distribute_group_from_harbor    # step2 单组：push 结果检查 + 分发结果组装（≈30 行）
└─ _distribute_image_to_machines    # step2 单组内多机并行 pull+tag（≈35 行）
```

## 风险 & 缓解

- docker-squash 未安装/安装失败：`_ensure_docker_squash` 返回 False → 整组判失败，错误信息明确
- squash 耗时增加发布总时长：仅在每组第一台机器执行一次，其余机器从 harbor 拉取，无额外开销
- 大镜像 squash 中途失败：`_squash_image` 内部备份 tag 逻辑兜底，失败信息透传到 push_results
- squash 长时间阻塞 SSH 被服务重启杀掉且无回调（alpha 实测教训）：重测期间避免重启服务

## 跨仓影响

无。
