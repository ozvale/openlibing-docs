# fix-multi-bind-accounts-query — 归档

## 交付信息

| 项         | 值                                                                                    |
| ---------- | ------------------------------------------------------------------------------------- |
| 业务仓     | openlibing-gateway                                                                    |
| 业务 Issue | https://gitcode.com/openlibing/openlibing-gateway/issues/183                          |
| 业务 PR    | https://gitcode.com/openlibing/openlibing-gateway/merge_requests/258 （归档时待合入） |
| 目标分支   | release_20261130_bugfix                                                               |
| commit     | `05e065f4`                                                                            |
| 流程模式   | Standard                                                                              |

## 变更摘要

- `ThreePartyUserInfoMapper.queryByUserIdAndAccountPlatform` 由单实体返回改为 `List`，SQL 不变
- `LoginServiceImpl`：已绑定账号查询按平台取全量列表；`isAccountBound` 按列表非空判断
- `UserServiceImpl`：`isAccountBound` 同步适配；`setCheckPlatform` 对所选平台全部账号设置门禁标识并清除另一平台标识
- 单测：存量 stub 适配，新增同平台多绑定用例 2 个

## 验证结果

- 单元测试：`LoginServiceImplTest`、`UserServiceImplTest`、`ThreePartyUserInfoMapperTest`、`LoginControllerTest`、`UserControllerTest` 共 301 个用例通过
- pre-commit：Spotless、CheckStyle、SpotBugs、PMD 通过
- 手动验证：由用户在业务 PR 合入前完成，网关内未验证门禁侧如何从多条账号中选取门禁账号

## 未决事项

- 业务 PR #258 合入后确认 Issue #183 是否自动关闭
- 门禁标识现在作用于所选平台全部账号，门禁侧的选取逻辑需关注

## 经验沉淀

- 按非唯一列查询的 Mapper 方法不要用单实体返回，否则多行时抛 `TooManyResultsException`；新增此类查询时按 `List` 返回
- 网关内 `checkPlatformFlag` 只有写入方，没有读取方，门禁标识的实际消费在网关之外
