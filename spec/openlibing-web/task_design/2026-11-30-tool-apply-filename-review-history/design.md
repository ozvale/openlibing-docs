# 技术方案

## 方案概述

在不改变上传链路的前提下，于 `toolItem.vue` 内补充软件包文件名的派生、校验、回滚与重置逻辑；评审历史侧仅调整 `config.ts` 列配置与 `reviewHistory.vue` 的字段映射。全程为前端字段级改动，不新增组件、不新增接口。

## 接口设计

| 用途         | 路径                               | 变更说明                                                                                          |
| ------------ | ---------------------------------- | ------------------------------------------------------------------------------------------------- |
| 工具申请保存 | `POST /tool-apply/save-tool-apply` | 请求体新增 `softwarePackageFileName`（软件包文件名，去路径、去后缀，≤255，不含路径分隔符）        |
| 工具评审历史 | `getToolreviewLogHistory`          | 无接口变更；前端改为消费 `operationStartTime`、`operationName`、`logResult`、`newData`、`oldData` |

## 软件包文件名设计

### 派生规则

```javascript
const getSoftwarePackageFileName = (name) => {
  const rawName = `${name ?? ""}`;
  const parts = rawName.split(/[\\/]/);
  const baseName = parts[parts.length - 1] || "";
  const dotIndex = baseName.lastIndexOf(".");
  return dotIndex > 0 ? baseName.slice(0, dotIndex) : baseName;
};
```

- 先按 `/` 与 `\` 切分，取最后一段，剥离可能携带的路径
- 再取最后一个 `.` 之前的内容作为文件名；无扩展名时原样返回
- `dotIndex > 0` 保证 `.gitignore` 这类以点开头的文件名不被截成空串

### 校验规则

```javascript
const validateSoftwarePackageFileName = (name) => {
  const fileName = `${name ?? ""}`;
  if (!fileName) {
    return "";
  }
  if (fileName.length > 255) {
    return "软件包文件名长度不能超过255个字符";
  }
  if (/[\\/]/.test(fileName)) {
    return "软件包文件名不能包含路径分隔符";
  }
  if (fileName.includes("..")) {
    return "软件包文件名不能包含路径穿越片段";
  }
  return "";
};
```

### 生命周期接入点

| 时机                               | 处理                                                                              |
| ---------------------------------- | --------------------------------------------------------------------------------- |
| 表单初始化 / 重置                  | `softwarePackageFileName` 初始为空串                                              |
| 选择文件（`handleSoftwareChange`） | 校验 `file.raw.name` → 失败清空 `fileList` 并提示；通过则写入派生值，同时记录旧值 |
| 上传异常                           | `catch` 中回滚为上传前旧值                                                        |
| 移除文件 / `softwareReset`         | 字段清空                                                                          |
| 保存前（`saveInfo`）               | 再次校验字段值，失败 `ElMessage.error` 并中断保存                                 |

## 评审历史设计

### 列表列配置（`config.ts`）

```javascript
const toolReviewHistoryColumns = ref([
  { label: "日期", prop: "operationStartTime" },
  { label: "操作", prop: "operationName" },
  {
    label: "结果",
    prop: "logResult",
    type: "txtColored",
    className: "resultColor",
  },
  { label: "触发人员", prop: "userName" },
  { label: "触发人员ID", prop: "userId", showToolTip: true },
  {
    label: "数据详情",
    prop: "detail",
    fnName: "getDetail",
    operationModule: "查看评审操作对比详情",
  },
]);
```

### 列表数据处理（`reviewHistory.vue`）

```javascript
list.forEach((item) => {
  item.detail = item.newData || item.oldData ? "展示详情" : "";
  item.resultColor = item.logResult === "成功" ? "lightGreen" : "red";
});
```

### 详情弹窗

"操作模块"取值由 `dialogInfo.operationModule` 调整为 `dialogInfo.operationName`，与接口返回字段一致。

## 改动文件

| 文件                                                                                   | 改动说明                                                     |
| -------------------------------------------------------------------------------------- | ------------------------------------------------------------ |
| `apps/web-openlibing/src/views/ToolManagement/MyTool/components/toolItem.vue`          | 新增字段、派生/校验函数、上传/移除/重置/保存接入点与失败回滚 |
| `apps/web-openlibing/src/views/ToolManagement/ToolManage/components/reviewHistory.vue` | 详情字段改 `operationName`，列表 detail 与结果色值映射调整   |
| `apps/web-openlibing/src/views/ToolManagement/config.ts`                               | 评审历史列精简与字段对齐                                     |

## 影响范围

- **影响页面**：工具管理 → 我的工具 → 添加/修改工具；工具管理 → 工具审核 → 评审历史
- **依赖后端字段**：`save-tool-apply` 需接收并持久化 `softwarePackageFileName`；评审历史接口需返回 `operationStartTime`、`operationName`、`logResult`
- **不影响**：软件包分片上传流程、格式与大小校验、工具申请其他字段、权限控制

## 风险分析

1. **后端字段未就绪**：若后端未接收 `softwarePackageFileName`，前端提交多余字段一般被忽略，不影响既有保存；若评审历史未返回新字段，对应列将显示空值，需后端同步。
2. **文件名大小写与特殊字符**：当前仅拦截路径分隔符与 `..`，不做字符集白名单，避免误伤中文/空格文件名；如需更严格限制应由后端统一约束。
3. **回滚边界**：仅在切换软件包上传失败时回滚；并发上传场景沿用既有 `btnLoading` 互斥，不额外引入并发控制。
