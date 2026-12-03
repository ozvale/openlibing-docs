# fix-multi-bind-accounts-query — 实现任务

## 进度: 5/5 complete

- [x] Task 1: `ThreePartyUserInfoMapper.queryByUserIdAndAccountPlatform` 返回类型改为 `List`
- [x] Task 2: `LoginServiceImpl` 已绑定账号查询与 `isAccountBound` 适配列表
- [x] Task 3: `UserServiceImpl` 的 `isAccountBound` 与 `setCheckPlatform` 适配列表
- [x] Task 4: 存量单测 stub 适配，新增同平台多绑定用例
- [x] Task 5: 运行相关单测（301 个通过）
