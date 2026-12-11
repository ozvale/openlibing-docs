# hardcoded-url-scan-action — AI Memory

## 架构与职责边界

- 插件职责：扫描工作区指定目录，逐条打印硬编码 `scheme://` URL，按 `severity-threshold` 决定是否阻断。零运行时依赖，`using: node16`，源码 `src/index.js` 单文件自包含，`dist/index.js` 由 ncc 构建。
- 扫描范围只限工作区文件：不扫 Git 历史、不封装外部扫描器、不自动修复、不上传 SARIF；豁免统一走 `allowlist` 前缀，不做行内注释豁免。
- 退出码语义固定为四态：`pass`=0 / `blocked`=1 / `skipped`=2（未完成有效扫描，不可当作通过）/ `error`=3（输入非法）。
- URL 完整打印不脱敏（URL 非凭证），与 secret-scan 类插件的脱敏策略有意区分。

## 实现要点

- 输入读取优先级：命令行 `--key` > `INPUT_*`（连字符与下划线兼容）> 默认值；非法阈值直接 `status=error`、exit 3。
- 同行去重键为 `ruleId|url`；`trimUrl()` 反复剥离尾部 `, ; . : ! ? ) ] } > " '`，避免代码符号混入 URL。
- `exclude-patterns` 归一化顺序为「转 `/` → 剥 `./` → 剥首尾 `/` → 再判断是否含 `/`」，否则 `test/**` 会被误当成裸名称。
- 失败隔离：单文件读失败计入 `failed-files` 继续；目录缺失计入 `missing`，全部缺失才 `skipped`；报告写入失败降级为 `skipped`。
- 双平台运维差异：工作区用 `ATOMGIT_WORKSPACE || GITHUB_WORKSPACE || cwd`，输出文件用 `ATOMGIT_OUTPUT || GITHUB_OUTPUT`；ATOMGIT 优先。

## 平台踩坑（GitCode Actions 自测）

- 公共执行机 `["codearts-hosted","ubuntu-latest","x64","slim"]` 的 shell 没有 node；action 本身由平台 node 运行。因此公共执行机上只做 uses 正向断言，退出码断言放自定义执行机。
- 平台把带 `continue-on-error` 的失败步骤仍计为 job FAILED，负向用例不能用它“吞掉”非零退出码；改为 clone dist + 精确断言退出码。
- `gitcode actions run list` 输出的 `run_number`（#5）不是接口 id，`run view/watch` 需用 `workflow_run_id`；job 查询同样用该 id。
- 手动 dispatch 只支持默认分支；`workflow run` 传 workflow 文件名而非 name；`rerun` 可能不真正触发，可靠做法是空提交 push。
- 私仓的自定义执行机可能不接单（job 一直无 started），表现为环境限制而非插件问题；个人同名仓未必是真 fork 且 Actions 可能未启用。
- `git clone --depth 1 -b <tag>` 可直接拉取附注 tag，用于核对 tag 引用的 dist 与分支一致。
- 枚举校验用 `!OBJ[key]` 会被 Object.prototype 属性（`constructor` 等）绕过，须用 `Object.prototype.hasOwnProperty.call(OBJ, key)`（src 现存同款问题，随 v0.1.1 修复）。
- outputs 跨平台差异：GitCode 读 `ATOMGIT_OUTPUT` 无需 action.yml 声明；GitHub 必须逐键声明 outputs 才能经 `steps.<id>.outputs` 消费，契约文档必须双平台口径（v0.1.1 补声明）。
- docs 归档材料中内嵌的演示代码（workflow-supplement）必须与插件仓 src 逐行对齐，否则「1:1」承诺会被检视打回（本次 GITHUB_WORKSPACE/GITHUB_OUTPUT 回退缺失即此类漂移）。
- supplement 内嵌版领先插件仓 src 一个功能点时，归档不得保留「1:1 / 逐行一致」的绝对表述，必须显式标注版本差与对齐版本（本次：`report-file` 隐式排除与 `hasOwnProperty` 守卫为 supplement 先行、src 随 v0.1.1 对齐），并写明评审对照以哪一版为准，避免下轮评审仍按逐行比对得出错误结论。
- 个人账号在 openlibing 组织内为 `customized` 角色时无法在组织命名空间建仓（`gitcode api orgs/openlibing/repos` 与 `gitcode repo create` 均返回 422 Forbidden）；迁仓类任务先确认建仓权限（组织 Owner 或代建），再做本地迁入准备，避免迁入 commit 滞留本地无法推送。
- 组织 gitleaks 规则（explicit-password）会把 `"$PWD" VAR=...` 形态的 shell 双赋值行误判为口令（`PWD` 命中 `pwd` 词边界，后续 `VAR=` 被捕获为高熵值）；workflow 脚本里环境变量赋值一行一个、或赋值与命令分行，即可规避。

## 发布约定

- 版本 0.1.0，tag `v0.1.0`（附注）+ 浮标 `v0`；版本 tag 不移动，回滚靠浮标前移或发补丁版。
- 发布后核对（C67）要求用 tag 引用而非分支在测试仓跑正向用例，并记录 run id。
