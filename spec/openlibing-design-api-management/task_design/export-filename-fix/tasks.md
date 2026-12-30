# Tasks: 导出文件名编码修复 + UT 字体规避

## 任务拆分

- [x] T1 `exportInterfaces`：`URLEncoder.encode(filename.replace('/', '_'), UTF_8).replace("+", "%20")` + 双文件名 header 输出
- [x] T2 `ImportExportServiceImplTest#generateTemplate_shouldReturnValidExcel`：前置 `Assumptions.assumeTrue(systemFontsAvailable(), ...)`，新增 `systemFontsAvailable()`（`GraphicsEnvironment.getAvailableFontFamilyNames()` 探测，catch Throwable 兜底）
- [x] T3 新增 `testExportInterfaces_Rfc5987EncodedFilename`：断言双文件名格式、header 纯 ASCII、解码还原（含斜杠→下划线）
- [x] T4 新增 `testExportInterfaces_InvalidRequest`：空参数 400 且不触发 service

## 验证动作

- [x] `mvn test -Dtest='ImportExportServiceImplTest,InterfaceManagementControllerTest'`：31 用例全绿
- [x] pre-commit（gitleaks/Spotless/CheckStyle/PMD）全过；Spotless 格式化后复测仍绿
- [ ] 部署后人工验证：导出下载文件名恢复为 `接口导出_<owner>_<repo>_<时间戳>.xlsx`

## 完成标准

- 生产不再出现 `Content-Disposition ... removed` WARN；CI UT 通过且 JaCoCo 报告恢复产出。
