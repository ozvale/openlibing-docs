# 质量评估左侧目录树接口文档（前端联调）

> 适用范围：仅包含 `QaCatalogController` 的 2 个接口。
>
> 质量评估仅展示左侧目录树，没有右侧目录面板。本文以当前代码为最终依据，示例中的 ID、目录名称和数量仅用于说明数据结构。

## 1. 接口清单

统一基础路径：`/projects/quality-assessment/catalogs`

| 功能                           | 请求方式 | 相对路径 | 成功时 `data` 类型          |
| ------------------------------ | -------- | -------- | --------------------------- |
| 查询指定里程碑的左侧目录树     | GET      | `/tree`  | `QaCatalogResp[]`（树形）   |
| 初始化指定里程碑的质量评估目录 | POST     | `/init`  | `Integer`，实际新增目录数量 |

本地服务端口为 `8098`，`context-path` 为 `/`。其他环境的域名、端口及网关前缀以部署配置为准。

## 2. 通用约定

### 2.1 身份认证

两个接口均要求请求携带有效的 `token` Cookie，服务端从 JWT 中读取用户身份。

- 不接收通过 Query 参数传递的用户身份。
- token 缺失、无效或无法解析出用户 ID 时，返回业务状态码 `403`。
- 跨域请求由前端按现有工程认证方式携带 Cookie。

### 2.2 公共 Query 参数

两个接口均必须传入以下参数，均无请求体：

| 参数          | 位置  | 类型 | 必填 | 说明                                                                        |
| ------------- | ----- | ---- | ---- | --------------------------------------------------------------------------- |
| `milestoneId` | Query | Long | 是   | 里程碑 ID，对应 `pq_milestone.id`；前端应传整数并在发起请求前校验非空和格式 |

请求示例：

```http
GET /projects/quality-assessment/catalogs/tree?milestoneId=7
```

### 2.3 统一响应结构

所有业务响应使用产品质量模块专用 `Result<T>`：

| 字段        | 类型    | 说明                            |
| ----------- | ------- | ------------------------------- |
| `code`      | Integer | 业务状态码，成功固定为 `200`    |
| `messageCn` | String  | 中文消息，成功为 `成功`         |
| `messageEn` | String  | 英文消息，成功为 `success`      |
| `data`      | T/null  | 业务数据；异常响应通常为 `null` |

前端应根据响应体中的 `code` 判断业务是否成功，不要只依赖 HTTP 状态码。

### 2.4 目录对象 `QaCatalogResp`

| 字段            | 类型              | 是否可能为 null | 说明                                                               |
| --------------- | ----------------- | --------------- | ------------------------------------------------------------------ |
| `id`            | Long              | 否              | 里程碑目录记录主键，对应 `qa_milestone_catalog.id`                 |
| `milestoneId`   | Long              | 否              | 当前节点所属里程碑 ID                                              |
| `catalogId`     | Long              | 否              | 目录 ID；初始化时复制自基础目录 `qa_basic_catalog.id`              |
| `parentId`      | Long/null         | 是              | 父目录 ID，指向父节点的 `catalogId`，不是父节点的记录主键 `id`     |
| `catalogEnName` | String            | 否              | 目录英文名称                                                       |
| `catalogCnName` | String            | 否              | 目录中文名称                                                       |
| `catalogLevel`  | Integer           | 否              | 目录层级，最大三级：`0`、`1`、`2`，整棵树均为左侧目录             |
| `sortNo`        | Integer           | 否              | 同级排序号，由基础目录复制                                         |
| `optionalFlag`  | Integer           | 否              | 是否可选目录：`0` 否，`1` 是                                       |
| `createBy`      | String            | 是              | 创建人用户 ID                                                      |
| `createTime`    | String            | 是              | 创建时间，格式 `yyyy-MM-dd HH:mm:ss`                              |
| `updateBy`      | String            | 是              | 最后修改人用户 ID                                                  |
| `updateTime`    | String            | 是              | 最后修改时间，格式 `yyyy-MM-dd HH:mm:ss`                          |
| `children`      | `QaCatalogResp[]` | 否              | 子目录数组；无子目录时为 `[]`，不会返回 `null`                     |

前端组树或处理节点关系时，应使用 `catalogId` 与 `parentId`，不要使用 `id` 与 `parentId` 配对。

服务端按 `sort_no ASC, id ASC` 查询，并按 `parentId` 组装为多级树；根节点在返回数组顶层。

### 2.5 通用错误响应

业务失败统一返回 `40001`（参数异常）或 `403`（身份无效），`messageCn` 为具体场景提示，前端可直接展示 `messageCn`：

| `code`  | `messageCn`                              | 触发场景                                         |
| ------- | ---------------------------------------- | ------------------------------------------------ |
| `40001` | `里程碑不存在或已被删除，无法初始化目录` | 初始化目录时里程碑不存在                         |
| `40001` | 具体校验提示                             | 请求参数未通过校验，`messageCn` 与 `data` 均为原因 |
| `403`   | `用户身份无效，无权限访问质量评估目录`   | 查询目录树时 token 缺失、无效                    |
| `403`   | `用户身份无效，无权限维护质量评估目录`   | 初始化目录时 token 缺失、无效                    |
| `500`   | `系统异常`                               | 未被其他处理器捕获的系统异常                     |

错误响应示例：

```json
{
  "code": 403,
  "messageCn": "用户身份无效，无权限访问质量评估目录",
  "messageEn": "no permission",
  "data": null
}
```

## 3. 查询左侧目录树

### 3.1 请求

```http
GET /projects/quality-assessment/catalogs/tree?milestoneId=7
```

- 请求参数：仅公共 Query 参数 `milestoneId`。
- 无请求体。
- 查询 `qa_milestone_catalog` 中指定里程碑的全部记录，并组装为完整的多级左侧目录树。
- 里程碑目录尚未初始化时，成功返回空数组 `data: []`；前端可先调用初始化接口。
- 初始化接口为幂等操作，可在进入页面前直接调用。

### 3.2 成功响应

```json
{
  "code": 200,
  "messageCn": "成功",
  "messageEn": "success",
  "data": [
    {
      "id": 101,
      "milestoneId": 7,
      "catalogId": 1,
      "parentId": null,
      "catalogEnName": "test_execution",
      "catalogCnName": "测试执行完成",
      "catalogLevel": 0,
      "sortNo": 10,
      "optionalFlag": 0,
      "createBy": "user-1",
      "createTime": "2026-11-19 10:00:00",
      "updateBy": "user-1",
      "updateTime": "2026-11-19 10:00:00",
      "children": [
        {
          "id": 102,
          "milestoneId": 7,
          "catalogId": 2,
          "parentId": 1,
          "catalogEnName": "test_pass_rate",
          "catalogCnName": "测试通过率",
          "catalogLevel": 1,
          "sortNo": 10,
          "optionalFlag": 0,
          "createBy": "user-1",
          "createTime": "2026-11-19 10:00:00",
          "updateBy": "user-1",
          "updateTime": "2026-11-19 10:00:00",
          "children": []
        }
      ]
    }
  ]
}
```

## 4. 初始化里程碑目录

### 4.1 请求

```http
POST /projects/quality-assessment/catalogs/init?milestoneId=7
```

- 请求参数：仅公共 Query 参数 `milestoneId`。
- 无请求体。
- 将 `qa_basic_catalog` 的全部记录复制到 `qa_milestone_catalog`，`catalogId` 记录基础目录 ID，`parentId` 指向父节点的 `catalogId`。
- 幂等：该里程碑已有目录时不会重复写入，直接返回 `0`。
- 创建质量评估报告时，服务端会自动调用本初始化逻辑，因此正常流程下前端无需单独调用；仅在进入目录页面或需要提前准备目录时调用。

### 4.2 成功响应

```json
{
  "code": 200,
  "messageCn": "成功",
  "messageEn": "success",
  "data": 12
}
```

`data` 为本次实际新增的目录数量；已有目录时为 `0`。
