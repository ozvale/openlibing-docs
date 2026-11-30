# Qemu 任务超时回收与启动参数白名单 — 归档

## 关联

- 业务 Issue：https://gitcode.com/openlibing/openlibing-simulation/issues/64
- 业务 PR：https://gitcode.com/openlibing/openlibing-simulation/merge_requests/214（已合入，超时回收 / 就绪任务查询 / 命令白名单）
- 业务 PR：https://gitcode.com/openlibing/openlibing-simulation/merge_requests/215（已合入，巡检频率 5 分钟 → 2 分钟）
- 业务 PR：https://gitcode.com/openlibing/openlibing-simulation/merge_requests/216（已合入，安装脚本路径恢复 prod）
- 发布报告 PR：https://gitcode.com/openlibing/openlibing-docs/merge_requests/1437（已合入）
- 归档 docs PR：本 PR

## 需求实现

1. 超时回收
   - `t_qemu_task_config` 新增 `timeout_minutes`，`t_simulation_verification_task_base` 新增 `deploy_success_time`。
   - `resultOperation` 在 READY 时写入 `deploy_success_time`；`closeTaskByTimeout` 复用 close 流程回收。
   - `QemuTaskTimeoutCleanTask` 定时巡检，巡检锁 + 任务级执行锁；cron 默认 `0 */2 * * * ?`（可配置）。
2. 已就绪任务查询
   - `GET /simulation/qemu/auto/task/list`，支持 `status`、`serverIp` 过滤，`pageNo/pageSize`（≤100），`create_time` 降序，返回 id/status/createTime/deploySuccessTime/createBy/serverIp。
3. 启动参数白名单
   - 新增 `t_qemu_extra_command`，提供 `/simulation/qemu/extra/command/add`、`/delete`，删除校验创建人。
   - 新增与任务创建均做防注入字符校验（`^[A-Za-z0-9._=,:/@+-]+$`）。
   - `QemuTaskConfigCreateDTO.extraCommandList` 校验白名单后按空格拼接写入 `extra_command`，`createConfigFile` 输出 `extra_command='...'`。
4. 其他
   - `closeAutoQemuTask` 仅允许 READY / FAILED / CLOSED / ENDED / ENV_CLEAN_FAILED 状态调用。
   - public 任务环境调度完成后回填 `t_qemu_task_config.server_ip`。

## 交付历程

- `fa92763` 定时回收功能
- `65ad075` 迭代二需求
- `3afc0fa` 额外命令白名单
- `e77eedb` chore(constans): use gamma install script path（后续恢复 prod）
- `929103b` 定时任务2分钟
- `5e02418` chore(constans): revert install script path to prod

## 用户自测反馈

- 关闭接口状态限制从「仅 READY」放宽为 READY / FAILED / CLOSED / ENDED / ENV_CLEAN_FAILED。
- 任务创建时 `serverIp` 非空即判定 private；public 任务环境调度后回填机器 IP。
- 移除不被现有链路支持的 `serverId` 传参。
- `extra_command` 在 `env.ini` 中改为单引号包裹并转义单引号，避免 source 时被拆分。
- 新增启动参数注入校验：白名单字符集 + DTO/Service 双层拦截。
- 巡检 cron 由 5 分钟调整为 2 分钟。
- 安装脚本路径由 gamma 恢复为 prod。

## 最终验证

- `mvn -B package`：BUILD SUCCESS，645 tests，0 errors / 0 failures。
- 定向测试：`QemuTaskTimeoutCleanTaskTest`、`QemuTaskServiceImplTest`、`QemuTaskServiceImplDeployTest`、`QemuExtraCommandServiceImplTest`、`QemuExtraCommandControllerTest`、`QemuTaskControllerTest` 全部通过。
- 业务仓 push 时 pre-commit：PASSED；docs 仓 markdown 已按 prettier 3.9.5 格式化。

## 设计偏差与取舍

- 白名单未提供 `GET /list`，未引入 `enabled=1` 字段（经确认接受）。
- 分页参数为 `pageNo`（Issue 描述为 `pageNum`），并额外支持 `serverIp`。
- 超时字段位于 `t_qemu_task_config`（Issue 描述为 task_base），巡检频率最终为 2 分钟。
- 启动参数命名为 `extra_command` / `extraCommandList`（Issue 描述为 `startupParams`）。
- 内部认证始终校验 `X-Openlibing-Internal-Token`，不提供 beta 环境全放行开关。

## 可复用经验

- 用户可控的启动参数必须先进白名单表，再做字符白名单校验，最后才允许拼接进配置文件。
- 写入 shell source 的配置值需单引号包裹并转义单引号。
- docs 仓提交 markdown 前先执行 `npx prettier@3.9.5 --write <files>`，否则 pre-commit 会因格式化改动而失败。

## 归档日期

2026-11-30
