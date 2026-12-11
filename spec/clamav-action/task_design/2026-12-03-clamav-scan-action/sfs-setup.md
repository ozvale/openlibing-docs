# ClamAV SFS 预装与每日更新（执行机 ops）

> 适用：openlibing 自建 runner（Ubuntu 24 job Pod，SFS `/sfs`，job 结束销毁）。
> 目标：ClamAV 与病毒库只部署一次；job 内只读复用；ECS cron 每日更新病毒库。
> 对应 action：`openlibing/clamav-action`（不安装、不更新，只调用 `clamscan`）。

---

## 一、路径约定

| 项             | ECS 路径                               | Pod 路径                             | 说明                               |
| -------------- | -------------------------------------- | ------------------------------------ | ---------------------------------- |
| ClamAV 二进制  | `/sfs/tools/clamav`                    | `/opt/openlibing-tools/clamav`       | 复用已有 `tools` 只读挂载          |
| 病毒库         | `/sfs/clamav_db`                       | `/opt/cached_resources/clamav_db`    | 新增只读 subPath 挂载              |
| freshclam 配置 | `/sfs/tools/clamav/etc/freshclam.conf` | 同左（只读）                         | `DatabaseDirectory=/sfs/clamav_db` |
| 更新日志       | `/sfs/clamav_db/freshclam.log`         | 只读可见                             | cron 写入                          |
| PATH 软链      | `/sfs/tools/bin/clamscan`              | `/opt/openlibing-tools/bin/clamscan` | `tools/bin` 已在 runner PATH       |

---

## 二、在 ECS 安装 ClamAV 到 SFS

> 以下命令在挂载了 `/sfs` 的 ECS 上执行（root）。`rpm2cpio` 随 `rpm` 提供；`cpio` 用于解包 RPM 转出的 cpio 流，HCE 最小镜像可能未预装。

### 2.1 下载并解包官方 RPM

```bash
# rpm2cpio 只负责把 RPM 转成 cpio 流，真正解包靠 cpio
command -v rpm2cpio >/dev/null 2>&1 || yum install -y rpm
command -v cpio >/dev/null 2>&1 || yum install -y cpio

cd /tmp
curl -fL -o clamav.rpm \
  https://www.clamav.net/downloads/production/clamav-1.5.5.linux.x86_64.rpm

rm -rf /tmp/clamav-rpm && mkdir -p /tmp/clamav-rpm
cd /tmp/clamav-rpm
rpm2cpio /tmp/clamav.rpm | cpio -idmv
```

> 为什么需要 cpio：`rpm2cpio` 只输出 cpio 归档流，不写文件；`cpio -idmv` 才把 `usr/bin`、`usr/lib64`、`etc/clamav` 解出来。
> 不想安装 cpio 时可用 `rpm2archive clamav.rpm`（rpm 4.12+，生成同名 `.tgz` 后 `tar -xzf`），或 `bsdtar -xf clamav.rpm`（需已安装 bsdtar/libarchive）。

解包后确认目录：

```bash
ls usr/bin | head
ls usr/lib64 | grep -E 'clam|fresh' | head
ls etc/clamav
```

### 2.2 复制到 SFS

```bash
rm -rf /sfs/tools/clamav
mkdir -p /sfs/tools/clamav/bin /sfs/tools/clamav/lib64 /sfs/tools/clamav/etc

# 二进制
cp -a usr/bin/clamscan usr/bin/freshclam usr/bin/sigtool \
      usr/bin/clamconf usr/bin/clamd usr/bin/clamdscan usr/bin/clamdtop \
      /sfs/tools/clamav/bin/

# ClamAV 相关库（按实际文件名复制）
find usr/lib64 -maxdepth 1 -type f \
  \( -name 'libclamav*' -o -name 'libfreshclam*' \
     -o -name 'libclammspack*' -o -name 'libclamunrar*' \) \
  -exec cp -a {} /sfs/tools/clamav/lib64/ \;

# 配置样例
cp -a etc/clamav/* /sfs/tools/clamav/etc/ || true
```

### 2.3 生成 wrapper（解决 SFS 库路径）

把真实二进制改名为 `*.bin`，wrapper 负责解析自身路径并设置 `LD_LIBRARY_PATH`；这样从
`/sfs/tools/bin/clamscan` 软链进来也能正确定位库。

```bash
cd /sfs/tools/clamav/bin
mv clamscan clamscan.bin
mv freshclam freshclam.bin

cat > clamscan <<'EOF'
#!/bin/sh
SELF="$0"
while [ -L "$SELF" ]; do
  DIR=$(CDPATH= cd -- "$(dirname -- "$SELF")" && pwd)
  SELF=$(readlink "$SELF")
  case "$SELF" in
    /*) ;;
    *) SELF="$DIR/$SELF" ;;
  esac
done
BIN_DIR=$(CDPATH= cd -- "$(dirname -- "$SELF")" && pwd)
ROOT=$(dirname "$BIN_DIR")
export LD_LIBRARY_PATH="$ROOT/lib64:${LD_LIBRARY_PATH:-}"
exec "$BIN_DIR/clamscan.bin" "$@"
EOF

cat > freshclam <<'EOF'
#!/bin/sh
SELF="$0"
while [ -L "$SELF" ]; do
  DIR=$(CDPATH= cd -- "$(dirname -- "$SELF")" && pwd)
  SELF=$(readlink "$SELF")
  case "$SELF" in
    /*) ;;
    *) SELF="$DIR/$SELF" ;;
  esac
done
BIN_DIR=$(CDPATH= cd -- "$(dirname -- "$SELF")" && pwd)
ROOT=$(dirname "$BIN_DIR")
export LD_LIBRARY_PATH="$ROOT/lib64:${LD_LIBRARY_PATH:-}"
exec "$BIN_DIR/freshclam.bin" "$@"
EOF

chmod 0755 clamscan freshclam
```

### 2.4 生成 freshclam 配置

```bash
cat > /sfs/tools/clamav/etc/freshclam.conf <<'EOF'
DatabaseDirectory /sfs/clamav_db
UpdateLogFile /sfs/clamav_db/freshclam.log
DatabaseOwner root
DatabaseMirror database.clamav.net
Checks 1
EOF
chmod 0644 /sfs/tools/clamav/etc/freshclam.conf
```

> 如果 cron 以非 root 用户运行，把 `DatabaseOwner` 改成该用户，并确保 `/sfs/clamav_db` 可写。

### 2.5 初始化病毒库

```bash
mkdir -p /sfs/clamav_db
/sfs/tools/clamav/bin/freshclam \
  --config-file=/sfs/tools/clamav/etc/freshclam.conf \
  --datadir=/sfs/clamav_db
```

首次约 107 MB（main 85 MB + daily 23 MB + bytecode 0.3 MB）。

### 2.6 权限与 PATH 软链

```bash
chmod -R a+rX /sfs/tools/clamav /sfs/clamav_db

mkdir -p /sfs/tools/bin
ln -sfn ../clamav/bin/clamscan /sfs/tools/bin/clamscan
ln -sfn ../clamav/bin/freshclam /sfs/tools/bin/freshclam
```

使用**相对软链**，保证 Pod 内 `/opt/openlibing-tools/bin/clamscan` 也能解析。

### 2.7 验证

```bash
/sfs/tools/bin/clamscan --version
LD_LIBRARY_PATH=/sfs/tools/clamav/lib64 /sfs/tools/clamav/bin/sigtool --info /sfs/clamav_db/main.cvd | head -20
```

---

## 三、ECS cron 每日更新

```bash
cat > /etc/cron.d/clamav-freshclam <<'EOF'
30 2 * * * root /sfs/tools/clamav/bin/freshclam --config-file=/sfs/tools/clamav/etc/freshclam.conf --datadir=/sfs/clamav_db >> /sfs/clamav_db/freshclam.log 2>&1
EOF
chmod 0644 /etc/cron.d/clamav-freshclam
```

检查：

```bash
systemctl status crond --no-pager || service crond status
cat /etc/cron.d/clamav-freshclam
tail -20 /sfs/clamav_db/freshclam.log
```

首次可手动触发一次：

```bash
/sfs/tools/clamav/bin/freshclam \
  --config-file=/sfs/tools/clamav/etc/freshclam.conf \
  --datadir=/sfs/clamav_db
```

> 时间选择：nightly 在 03:17 左右触发，02:30 更新可保证当天库已就绪。更新失败的告警可接入现有监控（如日志关键字 `ERROR`）。

---

## 四、Runner manifest（新增 clamav_db 只读挂载）

在现有 job Pod manifest 的 `volumeMounts` 中新增（放在 `trivy_db` 之后即可）：

```yaml
- name: sfs
  mountPath: /opt/cached_resources/clamav_db
  subPath: clamav_db
  readOnly: true
```

ClamAV 二进制复用已有的 `/opt/openlibing-tools` 挂载（`subPath: tools`，只读），无需新增卷。
`tools/bin` 已在 PATH 中，软链 `clamscan` 可直接被 action 调用。

### 4.1 更新后的完整 manifest

```yaml
apiVersion: v1
kind: Pod
metadata:
  generateName: runner-
  namespace: default
spec:
  volumes:
    - name: sfs
      persistentVolumeClaim:
        claimName: sfs-build-pvc
  containers:
    - name: runner
      image: swr.cn-north-4.myhuaweicloud.com/codeci_gray/build-ubuntu24:1.0.7
      env:
        - name: PATH
          value: "/opt/openlibing-tools/bin:/opt/openlibing-tools/apache-maven-3.9.16/bin:/opt/openlibing-tools/jdk-21.0.2/bin:/usr/local/sbin:/usr/local/bin:/home/slave1/.local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
        - name: JAVA_HOME
          value: "/opt/openlibing-tools/jdk-21.0.2"
        - name: MAVEN_ARGS
          value: "-Dmaven.repo.local=/sfs/m2/repository"
      envFrom:
        - secretRef:
            name: openlibing-mvn-repo-cred
      resources:
        limits:
          cpu: "2"
          memory: 8Gi
        requests:
          cpu: "1"
          memory: 4Gi
      volumeMounts:
        - name: sfs
          mountPath: /opt/openlibing-tools
          subPath: tools
          readOnly: true
        - name: sfs
          mountPath: /opt/cached_resources/trivy_db
          subPath: trivy_db
          readOnly: true
        - name: sfs
          mountPath: /opt/cached_resources/clamav_db
          subPath: clamav_db
          readOnly: true
        - name: sfs
          mountPath: /sfs/m2
          subPath: m2
          readOnly: false
        - name: sfs
          mountPath: /home/slave1/.m2
          subPath: m2
          readOnly: false
        - name: sfs
          mountPath: /root/.m2
          subPath: m2
          readOnly: false
        - name: sfs
          mountPath: /usr/local/bin/python
          subPath: tools/fallback/bin/python
          readOnly: true
        - name: sfs
          mountPath: /usr/local/bin/gitleaks
          subPath: tools/bin/gitleaks
          readOnly: true
        - name: sfs
          mountPath: /usr/local/bin/java
          subPath: tools/fallback/bin/java
          readOnly: true
        - name: sfs
          mountPath: /usr/local/bin/javac
          subPath: tools/fallback/bin/javac
          readOnly: true
        - name: sfs
          mountPath: /usr/local/bin/mvn
          subPath: tools/fallback/bin/mvn
          readOnly: true
        - name: sfs
          mountPath: /usr/local/bin/go
          subPath: tools/fallback/bin/go
          readOnly: true
        - name: sfs
          mountPath: /usr/local/bin/gofmt
          subPath: tools/fallback/bin/gofmt
          readOnly: true
        - name: sfs
          mountPath: /usr/local/bin/node
          subPath: tools/fallback/bin/node
          readOnly: true
        - name: sfs
          mountPath: /usr/local/bin/npm
          subPath: tools/fallback/bin/npm
          readOnly: true
        - name: sfs
          mountPath: /usr/local/bin/npx
          subPath: tools/fallback/bin/npx
          readOnly: true
        - name: sfs
          mountPath: /usr/local/bin/corepack
          subPath: tools/fallback/bin/corepack
          readOnly: true
```

> 只需把整段粘贴到 GitCode Runner 的「Manifest 配置」并重建 Runner；修改本地文件不会自动生效。

### 4.2 Pod 内验证

在任意使用该 Runner 的流水线中执行：

```bash
which clamscan
clamscan --version
clamscan --database=/opt/cached_resources/clamav_db --version
ls -lh /opt/cached_resources/clamav_db/*.cvd
```

预期：

```text
/opt/openlibing-tools/bin/clamscan
ClamAV 1.5.5/28199/...
main.cvd / daily.cvd / bytecode.cvd 存在
```

---

## 五、回滚

1. 从 Runner manifest 删除 `clamav_db` 挂载，重建 Runner；
2. 删除 `/sfs/tools/bin/clamscan`、`/sfs/tools/bin/freshclam` 软链；
3. 删除 `/etc/cron.d/clamav-freshclam`；
4. 保留 `/sfs/tools/clamav` 与 `/sfs/clamav_db` 以便恢复；
5. workflow 中移除病毒扫描 step（或回退到旧版本）。

---

## 六、常见问题

| 现象                                        | 原因                             | 处理                                                                     |
| ------------------------------------------- | -------------------------------- | ------------------------------------------------------------------------ |
| `clamscan: command not found`               | 软链未建/`tools/bin` 不在 PATH   | 检查 `/sfs/tools/bin/clamscan` 与 manifest PATH                          |
| `error while loading shared libraries`      | wrapper 未设置 `LD_LIBRARY_PATH` | 检查 wrapper 与 `/sfs/tools/clamav/lib64`                                |
| `Can't open file or directory ... database` | 库目录不对/未挂载                | 检查 `--database` 与 `/opt/cached_resources/clamav_db`                   |
| `freshclam` 权限错误                        | 日志/库目录不可写                | 配置 `UpdateLogFile` 到 `/sfs/clamav_db`，`DatabaseOwner` 与运行用户一致 |
| 库过期                                      | cron 未执行/网络失败             | 查看 `/sfs/clamav_db/freshclam.log`，手动触发一次                        |
| `Data scanned` 远小于 `Data read`           | 单文件超过 `max-filesize`        | 调大 `--max-filesize` 或拆分产物                                         |
