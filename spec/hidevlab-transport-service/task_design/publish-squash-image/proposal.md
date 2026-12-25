# publish-squash-image

## 需求背景

镜像管理推送镜像（`async_docker_image_publish` 链路）时，每组第一台机器目前的准备流程是：pull source_image → `docker tag` 为 local_image → `docker tag` 为 harbor_tag → push。local_image 仅是 tag 重命名，层数与源镜像一致；多代层累积的镜像分发到所有机器后体积偏大。

Issue: openlibing/hidevlab-transport-service#146

## 功能描述

### 做什么

- 第一台机器准备流程改为：pull source_image → **压缩（复用仓内 `_squash_image` docker-squash 合并多层）为 local_image** → tag 为 harbor_tag → push，保证经 harbor 分发后**所有机器上的 local_image 都是压缩后的镜像**
- 压缩失败（含 docker-squash 不可用）时整组判失败，不推送未压缩镜像
- 拆分 `async_docker_image_publish`（约 150 行）为多个 ≤50 行的函数，不改变其余逻辑

### 不做什么

- 不修改分组规则、harbor 分发逻辑、回调格式
- 不修改 `_squash_image` / `_ensure_docker_squash` 本身
- 不改动 `async_docker_image_unpublish` 等其他链路

## 验收标准

- [ ] 第一台机器产出压缩后的 local_image 并推送 harbor，其余机器拉到的 local_image 为压缩版
- [ ] squash 失败（含 docker-squash 不可用）时该组 push 判失败，回调 result=failed
- [ ] `async_docker_image_publish` 拆分后每个函数 ≤50 行，分组/推送/分发/回调行为不变
- [ ] `python -m py_compile` 通过

## 影响范围

- `service/docker_manager.py`：`_prepare_and_push_image` 流程改造 + `async_docker_image_publish` 拆分
