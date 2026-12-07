# EDEVOPS 设计文档 — sbom-product-detail-page

## 需求名称

SBOM制品详情页提为单独页面

## 需求背景

SBOM 页把制品概览与制品详情放在同一页面内切换，详情无独立 URL，交互与平台其他模块不一致。本次将详情拆为独立页面，并统一后端对外链接到新详情页地址，历史链接保持可用。

## 领域模型

| 实体/概念                          | 说明                                             | 本次变化                                        |
| ---------------------------------- | ------------------------------------------------ | ----------------------------------------------- |
| sbom Product                       | SBOM 产品（名称唯一），productType == 平台项目名 | 无 schema 变化                                  |
| 平台项目（framework project_info） | 项目主数据，projectId 为权威 id                  | 零改动，前端壳层 guard 消费 projectId           |
| PublishSbomResponse                | `addAndPublishProduct` 响应                      | `detailLink` 值改为新详情页 URL                 |
| PublishResultResponse              | `querySbomPublishResult` 响应                    | `sbomRef` 值改为新详情页 URL（软降级规则不变）  |
| SBOM 概览页                        | `/apps/sbomManage`                               | 仅保留制品信息板块；旧 name 参数改为过滤 + 高亮 |
| SBOM 详情页                        | `/apps/sbomManage/sbomProductDetail`             | 新增路由级页面，承载软件成分数据                |

## 数据流与契约变化

```
addAndPublishProduct 响应（APIG 外部接口）：
  detailLink: {domain}/apps/sbomManage?projectId=&name=
           →  {domain}/apps/sbomManage/sbomProductDetail?projectId=&name=
  字段结构不变，仅值格式变化。

querySbomPublishResult 响应（APIG 外部接口，遗留）：
  sbomRef: 同上新 pattern；projectId 反查失败/domain 缺失的软降级行为不变。

前端路由：
  新增 /apps/sbomManage/sbomProductDetail（隐藏菜单、noKeepAlive、auth sbom_manage）
  保留 /apps/sbomManage（旧链接承接，行为降级为概览过滤高亮）
```

无新增外部依赖调用，无新增数据库访问路径。

## 安全设计

| 维度   | 评估                                                                      |
| ------ | ------------------------------------------------------------------------- |
| 鉴权   | 详情页 `auth: 'sbom_manage'`，与 SBOM 菜单一致；无权限走平台无权限页      |
| 输入   | `name` 由后端 URLEncode 生成；前端仅作为查询参数透传给后端                |
| 注入   | URL 拼接沿用 `URLEncoder.encode`；页面渲染依赖 Vue 模板转义               |
| 越权   | 项目上下文由壳层 guard 按登录用户恢复，不以 URL 中 projectId 作为鉴权依据 |
| 重定向 | 旧路由保留且站内跳转，不引入外部重定向面                                  |

## 可观测性

- 后端：`sbom.service.website.domain` 缺失时 WARN 并置空链接（现有行为不变）。
- 后端：projectId 反查失败时 WARN，`detailLink` 为 null（publish 路径）或 `sbomRef` 软降级（查询路径）。
- 前端：详情页缺少 `name` 时展示空态提示，不发起查询。

## 部署与发布影响

| 项       | 说明                                                           |
| -------- | -------------------------------------------------------------- |
| 配置     | 无新增配置；沿用 `sbom.service.website.domain`                 |
| 数据库   | 无                                                             |
| 服务依赖 | 无新增                                                         |
| 发布顺序 | **前端先发或与后端同批发布**；后端先发会出现链接指向未上线路由 |
| 插件     | sbom-action 无需发版，输出链接随服务端变化                     |
| 前端     | 独立发布；旧链接继续可用                                       |

## 回滚方案

- 回滚顺序与发布顺序相反：**先回滚后端，再回滚前端**。后端先把 `SBOM_DETAIL_PAGE_URL_PATTERN` 回指旧概览链接，旧链接语义由前端概览页兼容（过滤 + 高亮），此时新前端仍可用。
- 前端：在后端回滚完成后回滚 web 部署，恢复单页交互；若前端先回滚而后端仍输出新链接，新 detail URL 会 404，属不可接受的回滚顺序。
- 无数据迁移；两仓存在链接契约依赖，不可各自独立回滚。

## 兼容性矩阵

| 后端旧 \ 前端旧 | 后端旧 \ 前端新                                | 后端新 \ 前端新 | 后端新 \ 前端旧                                       |
| --------------- | ---------------------------------------------- | --------------- | ----------------------------------------------------- |
| 现状（单页）    | 单页拆分生效；后端仍输出旧链接，落概览过滤高亮 | 完整功能        | detailLink 指向未上线路由，链接不可用（需避免该组合） |
