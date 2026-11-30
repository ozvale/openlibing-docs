# JSON 与校验文件内容预览 — 实现任务

## 进度: 8/8 complete

## 已交付（业务 PR !272，合入提交 `74600daede35e58a295a5110e110b12dd1d7b039`）

- [x] 新增 `POST /obsInfo/queryFileContent` 接口与 Service 实现，支持 `.json` 与 `.sha256sum`
      后缀、2MB 上限、桶权限校验（commit `2c9c888f`）
- [x] 超限提前返回前关闭对象流（commit `11be0844`）
- [x] 调整 `queryFileContent` 权限与测试桩（commit `2e959fa9`）
- [x] 支持 `.sha256` 与 `.sum` 后缀（commit `5ea2cab3`）
- [x] `objectKey` / `bucketName` 迁移到 JSON body，新增 `ObsFileContentQueryDTO`
      （commit `0bf5f1fc`）
- [x] `getObject` 改用数据库查出的桶名（commit `74600dae`）
- [x] 补充单元测试（`ObsInfoControllerTest`、`ObsInfoServiceImplTest`）
- [x] 提交钩子通过，PR !272 检视意见已闭环

## 验证记录

- [x] 相关 5 个测试类共 110 个单元测试通过（commit `74600dae`）
- [x] 提交钩子通过（CheckStyle / SpotBugs / PMD / spotless / gitleaks）

## 后续（不在本任务范围）

- [ ] 前端改为 JSON body 调用
- [ ] Apifox 接口文档同步
