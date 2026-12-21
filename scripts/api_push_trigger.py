#!/usr/bin/env python3
"""
api_push_trigger.py — 仅通过 api.github.com（沙箱可达）完成：
  1) 把本地 git 仓库 HEAD 的全部文件推送到 <owner>/<repo> 的 main 分支
     （Git Data API：tree(含 inline content) -> commit -> ref；二进制走 blobs）
  2) 触发 workflow_dispatch
  3) 轮询 run；失败则下载并打印日志；成功则下载 artifact 并解出 .ipa
每个请求带超时与重试（沙箱网络抖动）。
"""

import argparse
import base64
import json
import os
import socket
import subprocess
import sys
import time
import urllib.error
import urllib.request
import zipfile

API = "https://api.github.com"
UA = "skytunelab-pusher"


class NetFail(Exception):
    pass


def _request_once(method, url, token, body, raw, allow, timeout=40):
    data = json.dumps(body).encode("utf-8") if body is not None else None
    req = urllib.request.Request(url, data=data, method=method)
    req.add_header("Authorization", "Bearer " + token)
    req.add_header("Accept", "application/vnd.github+json")
    req.add_header("X-GitHub-Api-Version", "2022-11-28")
    req.add_header("User-Agent", UA)
    if data is not None:
        req.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            raw_bytes = r.read()
            code = r.status
    except urllib.error.HTTPError as e:
        raw_bytes = e.read()
        if e.code in allow:
            return e.code, raw_bytes
        raise RuntimeError(f"HTTP {e.code} {method} {url}: {raw_bytes[:500]!r}")
    if raw:
        return code, raw_bytes
    return code, json.loads(raw_bytes.decode("utf-8") or "null")


def gh(method, path, token, body=None, raw=False, allow=(), attempts=7):
    url = path if path.startswith("http") else API + path
    last = None
    for i in range(attempts):
        try:
            return _request_once(method, url, token, body, raw, allow)
        except RuntimeError:
            raise
        except (urllib.error.URLError, TimeoutError, socket.timeout,
                ConnectionResetError, ConnectionAbortedError, OSError) as e:
            last = e
            print(f"  net-retry {i + 1}/{attempts}: {e}", flush=True)
            time.sleep(3)
    raise NetFail(str(last))


def read_local_files(repo_root):
    out = subprocess.check_output(["git", "-C", repo_root, "ls-files", "-s", "-z"])
    entries = []
    for item in out.split(b"\0"):
        if not item:
            continue
        meta, path = item.split(b"\t", 1)
        mode, sha, _stage = meta.decode().split(" ")
        content = subprocess.check_output(["git", "-C", repo_root, "cat-file", "-p", sha])
        entries.append((path.decode("utf-8"), mode, content))
    return entries


def download_follow(token, url, dest, with_auth=True, timeout=180):
    req = urllib.request.Request(url)
    if with_auth:
        req.add_header("Authorization", "Bearer " + token)
    req.add_header("User-Agent", UA)

    class NoRedirect(urllib.request.HTTPRedirectHandler):
        def redirect_request(self, req, fp, code, msg, headers, newurl):
            return None

    opener = urllib.request.build_opener(NoRedirect)
    loc = None
    for i in range(5):
        try:
            try:
                with opener.open(req, timeout=timeout) as r:
                    open(dest, "wb").write(r.read())
                    return
            except urllib.error.HTTPError as e:
                if e.code in (301, 302, 303, 307, 308):
                    loc = e.headers["Location"]
                else:
                    raise
            break
        except (urllib.error.URLError, TimeoutError, socket.timeout, OSError) as e:
            print("  download-retry:", e, flush=True)
            time.sleep(3)
    if loc:
        for i in range(5):
            try:
                with urllib.request.urlopen(
                        urllib.request.Request(loc, headers={"User-Agent": UA}), timeout=timeout) as r:
                    with open(dest, "wb") as f:
                        while True:
                            chunk = r.read(1 << 16)
                            if not chunk:
                                break
                            f.write(chunk)
                    return
            except (urllib.error.URLError, TimeoutError, socket.timeout, OSError) as e:
                print("  download-retry:", e, flush=True)
                time.sleep(3)
    raise NetFail("download failed")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--owner", default="")
    ap.add_argument("--repo", required=True)
    ap.add_argument("--token-file", default=".gh_token")
    ap.add_argument("--workflow", default="skytunelab-build.yml")
    ap.add_argument("--branch", default="main")
    ap.add_argument("--commit-msg", default="SkyTuneLab: via api")
    ap.add_argument("--consume-token", action="store_true")
    ap.add_argument("--skip-push", action="store_true")
    args = ap.parse_args()

    repo_root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    token_path = args.token_file if os.path.isabs(args.token_file) else os.path.join(repo_root, args.token_file)
    if not os.path.exists(token_path):
        print(f"token 文件不存在: {token_path}")
        sys.exit(2)
    token = open(token_path, encoding="utf-8").read().strip()

    o, r, br = args.owner, args.repo, args.branch

    _, me = gh("GET", "/user", token)
    print("登录身份:", me.get("login"), flush=True)
    if not o:
        o = me.get("login") or ""
    code, repo = gh("GET", f"/repos/{o}/{r}", token, allow=(404,))
    print("仓库:", repo.get("full_name") if isinstance(repo, dict) else repo, flush=True)

    if not args.skip_push:
        code, ref = gh("GET", f"/repos/{o}/{r}/git/ref/heads/{br}", token, allow=(404, 409))
        head_sha, base_tree = None, None
        if code == 200 and isinstance(ref, dict):
            head_sha = ref["object"]["sha"]
            _, commit = gh("GET", f"/repos/{o}/{r}/git/commits/{head_sha}", token)
            base_tree = commit["tree"]["sha"]
            print("现有 head:", head_sha[:10], flush=True)

        if head_sha is None:
            init_b64 = base64.b64encode(b"# SkyTuneLab\n").decode("ascii")
            gh("PUT", f"/repos/{o}/{r}/contents/README.md", token,
               {"message": "init repository", "content": init_b64})
            code, ref = gh("GET", f"/repos/{o}/{r}/git/ref/heads/{br}", token)
            head_sha = ref["object"]["sha"]
            _, commit = gh("GET", f"/repos/{o}/{r}/git/commits/{head_sha}", token)
            base_tree = commit["tree"]["sha"]
            print("空仓库已初始化 head:", head_sha[:10], flush=True)

        files = read_local_files(repo_root)
        tree_items = []
        binary = 0
        for path, mode, content in files:
            try:
                text = content.decode("utf-8")
                tree_items.append({"path": path, "mode": mode, "type": "blob", "content": text})
            except UnicodeDecodeError:
                b64 = base64.b64encode(content).decode("ascii")
                _, blob = gh("POST", f"/repos/{o}/{r}/git/blobs", token,
                             {"content": b64, "encoding": "base64"})
                tree_items.append({"path": path, "mode": mode, "type": "blob", "sha": blob["sha"]})
                binary += 1
        print(f"tree items: {len(tree_items)} (binary blobs: {binary})", flush=True)

        tree_body = {"tree": tree_items}
        if base_tree:
            tree_body["base_tree"] = base_tree
        _, tree = gh("POST", f"/repos/{o}/{r}/git/trees", token, tree_body, attempts=5)
        commit_body = {"message": args.commit_msg, "tree": tree["sha"]}
        if head_sha:
            commit_body["parents"] = [head_sha]
        _, new_commit = gh("POST", f"/repos/{o}/{r}/git/commits", token, commit_body)
        csha = new_commit["sha"]
        gh("PATCH", f"/repos/{o}/{r}/git/refs/heads/{br}", token, {"sha": csha, "force": True})
        print("已推送 commit:", csha[:10], flush=True)

    # 触发 workflow
    time.sleep(2)
    gh("POST", f"/repos/{o}/{r}/actions/workflows/{args.workflow}/dispatches", token, {"ref": br}, allow=(204,))
    print("已触发 workflow:", args.workflow, flush=True)

    run_id, deadline = None, time.time() + 1800
    while time.time() < deadline:
        _, runs = gh("GET", f"/repos/{o}/{r}/actions/runs?event=workflow_dispatch&per_page=8", token)
        cand = [x for x in runs.get("workflow_runs", []) if x["path"].endswith(args.workflow)]
        if cand:
            cand.sort(key=lambda x: x["created_at"], reverse=True)
            run_id = cand[0]["id"]
            break
        time.sleep(5)
    if not run_id:
        print("没等到 run 出现")
        sys.exit(4)
    print("run id:", run_id, flush=True)

    concl = None
    while time.time() < deadline:
        _, run = gh("GET", f"/repos/{o}/{r}/actions/runs/{run_id}", token)
        st, concl = run["status"], run.get("conclusion")
        print(f"  status={st} conclusion={concl}", flush=True)
        if st == "completed":
            break
        time.sleep(12)
    else:
        print("超时等待 run")
        sys.exit(5)

    if concl != "success":
        print("工作流失败，下载日志：", flush=True)
        try:
            lp = os.path.join(repo_root, "run_logs.zip")
            download_follow(token, f"{API}/repos/{o}/{r}/actions/runs/{run_id}/logs", lp, with_auth=True)
            with zipfile.ZipFile(lp) as z:
                for name in z.namelist():
                    txt = z.read(name).decode("utf-8", "replace")
                    lines = txt.splitlines()
                    print("----", name, f"({len(lines)} lines)")
                    for line in lines[-60:]:
                        print(line)
        except Exception as e:
            print("下载日志失败:", e)
        sys.exit(6)

    _, arts = gh("GET", f"/repos/{o}/{r}/actions/artifacts?per_page=20", token)
    target = None
    for a in arts.get("artifacts", []):
        if a["name"] == "SkyTuneLab-ipa" and not a.get("expired"):
            target = a
            break
    if not target:
        print("没找到 SkyTuneLab-ipa artifact")
        sys.exit(7)
    zpath = os.path.join(repo_root, "artifact.zip")
    download_follow(token, f"{API}/repos/{o}/{r}/actions/artifacts/{target['id']}/zip", zpath, with_auth=True)
    outdir = os.path.join(repo_root, "ipa-output")
    os.makedirs(outdir, exist_ok=True)
    with zipfile.ZipFile(zpath) as z:
        z.extractall(outdir)
    ipa = None
    for root, _dirs, fs in os.walk(outdir):
        for f in fs:
            if f.endswith(".ipa"):
                ipa = os.path.join(root, f)
    if not ipa:
        print("artifact 里没有 .ipa")
        sys.exit(8)
    dst = os.path.join(repo_root, "SkyTuneLab-unsigned.ipa")
    open(dst, "wb").write(open(ipa, "rb").read())
    print("IPA 已保存:", dst, os.path.getsize(dst), "bytes", flush=True)

    if args.consume_token:
        os.remove(token_path)
        print("已删除 token 文件", flush=True)


if __name__ == "__main__":
    main()
