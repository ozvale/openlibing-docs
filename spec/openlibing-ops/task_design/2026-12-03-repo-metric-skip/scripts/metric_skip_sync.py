#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""安全看板仓库指标屏蔽：单 DS Python 任务完成查配置、拉取 YAML、写 raw、解析、写结果。

参考 安全许可证扫描.py 的 DS 占位符、pymysql、argparse、decrypt-tool.jar 与日志写法。
"""

import argparse
import os
import re
import subprocess
import sys
import urllib.error
import urllib.parse
import urllib.request

for _stream in (sys.stdout, sys.stderr):
    if hasattr(_stream, "reconfigure"):
        _stream.reconfigure(encoding="utf-8", errors="replace")

import pymysql
import pymysql.cursors
import yaml

SALT = "${salt}"
DECRYPT_JAR = os.path.join(
    os.path.dirname(os.path.abspath(__file__)), "utils", "decrypt-tool.jar"
)

MAX_BYTES = 1024 * 1024
TIMEOUT_SECONDS = 5
RETRY_TIMES = 3
ALLOWED_HOSTS = {"gitcode.com", "raw.gitcode.com"}
METRIC_CODES = {
    "LICENSE",
    "COPYRIGHT",
    "DANGEROUS_WF",
    "TOKEN_PERM",
    "PINNED_DEP",
    "BINARY_ARTIFACTS",
    "CODE_REVIEW",
    "BRANCH_PROTECTION",
    "WEBHOOKS",
    "CI_TESTS",
    "SIGNED_RELEASES",
    "PACKAGING",
    "FUZZING",
    "SAST",
    "SECURITY_POLICY",
    "VULNS",
    "MAINTAINED",
    "CONTRIBUTORS",
}


class _AllowedRedirect(urllib.request.HTTPRedirectHandler):
    """只允许 GitCode 域名内的 HTTPS 重定向，拒绝跨 host 跳转（SSRF）。"""

    def redirect_request(self, req, fp, code, msg, headers, newurl):
        target = urllib.parse.urlsplit(newurl)
        if (
            target.scheme != "https"
            or target.hostname not in ALLOWED_HOSTS
            or target.username
            or target.password
        ):
            return None
        hops = getattr(req, "_redirect_hops", 0)
        if hops >= 3:
            return None
        req._redirect_hops = hops + 1
        return super().redirect_request(req, fp, code, msg, headers, newurl)


_OPENER = urllib.request.build_opener(_AllowedRedirect)


def decrypt_credential(cipher, name):
    """调用 decrypt-tool.jar 解密 DS 注入的凭证，失败让任务失败。

    兼容两种 jar CLI：新版本 `-s <cipher>`，旧版本 positional `<cipher>`。
    """
    if not os.path.isfile(DECRYPT_JAR):
        raise RuntimeError(f"{name} 解密失败：找不到 {DECRYPT_JAR}")
    attempts = (["-s", cipher], [cipher])
    last_output = ""
    for extra in attempts:
        result = subprocess.run(
            ["java", "-jar", DECRYPT_JAR, "--salt", SALT] + extra,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="ignore",
        )
        output = ((result.stdout or "") + (result.stderr or "")).strip()
        plain = output.split("\n")[-1].strip() if output else ""
        if result.returncode == 0 and plain:
            return plain
        last_output = output
    raise RuntimeError(f"{name} 解密失败: {last_output[-300:]}")


def parse_arguments():
    parser = argparse.ArgumentParser(
        description="Security metric skip sync -> raw/dim result tables"
    )
    parser.add_argument("--doris-url", default=None, help="Doris JDBC URL（本地调试用）")
    parser.add_argument("--doris-username", default=None, help="Doris 用户名（本地调试用）")
    parser.add_argument("--doris-password", default=None, help="Doris 密码（本地调试用）")
    return parser.parse_args()


def get_dolphinscheduler_params():
    """DS 运行时占位符注入；同时支持环境变量调试。"""
    return (
        os.environ.get("OPENLIBING_DORIS_URL") or "${openlibing_doris_url}",
        os.environ.get("OPENLIBING_DORIS_USERNAME_CRYPTO")
        or decrypt_credential("${openlibing_doris_username_crypto}", "openlibing_doris_username"),
        os.environ.get("OPENLIBING_DORIS_PASSWORD_CRYPTO")
        or decrypt_credential("${openlibing_doris_password_crypto}", "openlibing_doris_password"),
    )


def parse_doris_url(doris_url):
    """jdbc:mysql://host:port/db -> (host, port, db)。"""
    if not doris_url or not doris_url.startswith("jdbc:mysql://"):
        raise ValueError(f"Invalid Doris URL format: {doris_url}")
    url_part = doris_url[len("jdbc:mysql://") :]
    match = re.search(r"[^/]+/([^?]+)", url_part)
    if not match:
        raise ValueError(f"Invalid Doris URL format: {doris_url}")
    database = match.group(1)
    hosts_ports = url_part.split("/")[0]
    first = hosts_ports.split(",")[0].strip()
    host_match = re.match(r"([^:]+):(\d+)", first)
    if not host_match:
        raise ValueError(f"Invalid host:port format: {doris_url}")
    return host_match.group(1), int(host_match.group(2)), database


def get_db_connection(doris_url, doris_username, doris_password):
    host, port, database = parse_doris_url(doris_url)
    connection = pymysql.connect(
        host=host,
        port=port,
        user=doris_username,
        password=doris_password,
        database=database,
        cursorclass=pymysql.cursors.DictCursor,
    )
    print(f"Connected to database: {host}:{port}/{database}", flush=True)
    return connection


def normalize_gitcode_url(fileurl):
    """校验并归一化 GitCode 链接，返回 (source_url, fetch_url)。"""
    if not fileurl or len(fileurl) > 512:
        raise ValueError("URL empty or longer than 512")
    parsed = urllib.parse.urlsplit(fileurl)
    if parsed.scheme != "https" or parsed.hostname not in ALLOWED_HOSTS:
        raise ValueError(f"host not allowed: {fileurl}")
    if parsed.username or parsed.password:
        raise ValueError(f"userinfo not allowed: {fileurl}")
    if parsed.hostname == "raw.gitcode.com":
        return fileurl, fileurl
    path = parsed.path
    if "/blob/" in path:
        path = path.replace("/blob/", "/raw/", 1)
    elif "/raw/" not in path:
        raise ValueError(f"not a GitCode blob/raw URL: {fileurl}")
    fetch_url = urllib.parse.urlunsplit(
        ("https", "raw.gitcode.com", path, parsed.query, "")
    )
    return fileurl, fetch_url


def http_get(url):
    """拉取 URL，失败返回 None；不跨 host 重定向，限制 1 MB。"""
    request = urllib.request.Request(
        url,
        headers={
            "User-Agent": "security-metric-skip/1.0",
            "Accept-Encoding": "identity",
        },
        method="GET",
    )
    for attempt in range(RETRY_TIMES):
        try:
            with _OPENER.open(request, timeout=TIMEOUT_SECONDS) as response:
                if response.status < 200 or response.status >= 300:
                    print(f"WARN HTTP {response.status}: {url}", flush=True)
                    return None
                content = response.read(MAX_BYTES + 1)
            if len(content) > MAX_BYTES:
                print(f"WARN content > 1MB: {url}", flush=True)
                return None
            text = content.decode("utf-8", errors="replace")
            if not text.strip():
                print(f"WARN empty content: {url}", flush=True)
                return ""
            return text
        except urllib.error.HTTPError as exc:
            print(f"WARN HTTP {exc.code}: {url}", flush=True)
            if 300 <= exc.code < 500:
                return None
        except (urllib.error.URLError, TimeoutError, OSError) as exc:
            print(f"WARN attempt {attempt + 1}/{RETRY_TIMES} {url}: {exc}", flush=True)
        if attempt < RETRY_TIMES - 1:
            import time

            time.sleep(attempt + 1)
    return None


def load_conf(conn):
    with conn.cursor() as cursor:
        cursor.execute(
            "SELECT fileurl, project_name "
            "FROM dim_rd_efc_security_metric_skip_conf "
            "WHERE status = 1 ORDER BY create_time, fileurl"
        )
        return cursor.fetchall()


def load_repo_map(conn):
    """加载所有 gitcode 仓，key=owner/repo（小写），value=sdi_repo_info.repo_url。

    白名单过滤由看板读路径负责；这里只校验仓库存在于 sdi_repo_info。
    """
    with conn.cursor() as cursor:
        cursor.execute(
            "SELECT i.repo_id, i.repo_url "
            "FROM sdi_repo_info i "
            "WHERE i.platform = 'gitcode'"
        )
        rows = cursor.fetchall()
    repo_map = {}
    for row in rows:
        repo_url = row.get("repo_url") or ""
        path = re.sub(r"^https?://[^/]+/", "", repo_url).strip("/")
        if path.endswith(".git"):
            path = path[: -len(".git")]
        if path:
            repo_map[path.lower()] = repo_url
    return repo_map


def normalize_repo_name(value):
    if value is None:
        return ""
    text = value.strip() if isinstance(value, str) else str(value).strip()
    text = re.sub(r"^https?://[^/]+/", "", text).strip("/")
    if text.endswith(".git"):
        text = text[: -len(".git")]
    return text


def parse_config(text, repo_map):
    """解析 YAML 并校验；文件级错误抛 ValueError，条目级错误跳过并打印。"""
    if not text or not text.strip():
        return []
    try:
        doc = yaml.safe_load(text)
    except yaml.YAMLError as exc:
        raise ValueError(f"YAML parse failed: {exc}") from exc
    if not isinstance(doc, dict):
        raise ValueError("top-level must be a mapping")
    version = doc.get("version")
    if isinstance(version, bool) or not isinstance(version, int) or version != 1:
        raise ValueError("version must be integer 1")
    repos = doc.get("repos")
    if not isinstance(repos, list):
        raise ValueError("repos must be a list")

    rows = []
    seen = set()
    for index, item in enumerate(repos):
        if not isinstance(item, dict):
            print(f"WARN repos[{index}] not a mapping, skip", flush=True)
            continue
        repo_name = normalize_repo_name(item.get("repo"))
        if "/" not in repo_name:
            print(f"WARN repos[{index}] invalid repo: {item.get('repo')}", flush=True)
            continue
        repo_key = repo_name.lower()
        if repo_key not in repo_map:
            print(f"WARN repo not found in sdi_repo_info: {repo_name}", flush=True)
            continue
        repo_url = repo_map[repo_key]
        metrics = item.get("skip_metrics")
        if not isinstance(metrics, list):
            print(f"WARN repos[{index}] skip_metrics not a list, skip", flush=True)
            continue
        for metric in metrics:
            if not isinstance(metric, dict):
                print(f"WARN repos[{index}] metric not a mapping, skip", flush=True)
                continue
            code = str(metric.get("code") or "").strip().upper()
            raw_reason = metric.get("reason")
            if not isinstance(raw_reason, str):
                print(f"WARN reason must be string for {repo_name}/{code}, skip", flush=True)
                continue
            reason = raw_reason.strip()
            if code not in METRIC_CODES:
                print(f"WARN unknown metric {code!r} in {repo_name}, skip", flush=True)
                continue
            if not reason or len(reason) > 200:
                print(f"WARN invalid reason for {repo_name}/{code}, skip", flush=True)
                continue
            key = (repo_key, code)
            if key in seen:
                print(f"WARN duplicate {repo_name}/{code}, keep first", flush=True)
                continue
            seen.add(key)
            rows.append(
                {
                    "repo_url": repo_url,
                    "metric_code": code,
                    "reason": reason,
                }
            )
    return rows


def upsert_raw(conn, source_url, content):
    with conn.cursor() as cursor:
        cursor.execute(
            "INSERT INTO raw_security_metric_skip_file "
            "(source_url, raw_content, etl_time) VALUES (%s, %s, NOW())",
            (source_url, content),
        )
    conn.commit()


def replace_result(conn, source_url, rows):
    with conn.cursor() as cursor:
        cursor.execute("SELECT NOW() AS now")
        ts = cursor.fetchone()["now"]
        if rows:
            placeholders = ",".join(["(%s,%s,%s,%s,%s)"] * len(rows))
            params = []
            for row in rows:
                params.extend(
                    [
                        row["repo_url"],
                        row["metric_code"],
                        source_url,
                        row["reason"],
                        ts,
                    ]
                )
            cursor.execute(
                "INSERT INTO dim_rd_efc_security_metric_skip "
                "(repo_url, metric_code, source_url, reason, etl_time) "
                f"VALUES {placeholders}",
                params,
            )
        cursor.execute(
            "DELETE FROM dim_rd_efc_security_metric_skip "
            "WHERE source_url = %s AND etl_time < %s",
            (source_url, ts),
        )
    conn.commit()


def cleanup_disabled(conn, confs):
    if not confs:
        print("WARN no enabled conf source, skip cleanup", flush=True)
        return
    with conn.cursor() as cursor:
        cursor.execute(
            "DELETE FROM dim_rd_efc_security_metric_skip "
            "WHERE source_url NOT IN ("
            "  SELECT fileurl FROM dim_rd_efc_security_metric_skip_conf WHERE status = 1"
            ")"
        )
    conn.commit()


def main():
    args = parse_arguments()
    if args.doris_url and args.doris_username and args.doris_password:
        doris_url, doris_username, doris_password = (
            args.doris_url,
            args.doris_username,
            args.doris_password,
        )
    else:
        doris_url, doris_username, doris_password = get_dolphinscheduler_params()

    for name, value in (
        ("openlibing_doris_url", doris_url),
        ("openlibing_doris_username", doris_username),
        ("openlibing_doris_password", doris_password),
    ):
        if "${" in str(value):
            raise RuntimeError(
                f"DS 占位符未替换: {name}，请检查 DS 参数/环境变量或使用 --doris-* 本地调试"
            )

    connection = get_db_connection(doris_url, doris_username, doris_password)
    success = 0
    failed = 0
    try:
        confs = load_conf(connection)
        repo_map = load_repo_map(connection)
        print(f"Config sources: {len(confs)}, repos: {len(repo_map)}", flush=True)
        for index, conf in enumerate(confs):
            source_url = conf.get("fileurl")
            print(f"[{index + 1}/{len(confs)}] {source_url}", flush=True)
            try:
                normalized_source, fetch_url = normalize_gitcode_url(source_url)
                content = http_get(fetch_url)
                if content is None:
                    failed += 1
                    continue
                upsert_raw(connection, normalized_source, content)
                rows = parse_config(content, repo_map)
                replace_result(connection, normalized_source, rows)
                success += 1
                print(f"  OK rows={len(rows)}", flush=True)
            except Exception as exc:  # 单源失败不阻断其他源
                failed += 1
                print(f"  ERROR {source_url}: {exc}", flush=True)
        cleanup_disabled(connection, confs)
        print(f"Summary: success={success}, failed={failed}", flush=True)
        return 0 if failed == 0 else 1
    finally:
        connection.close()


if __name__ == "__main__":
    sys.exit(main())
