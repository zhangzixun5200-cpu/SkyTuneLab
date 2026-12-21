#!/usr/bin/env python3
"""
gh_device_login.py — GitHub OAuth 设备码登录（自己轮询，每请求带超时+重试）
成功后把 access_token 写到 --out 指定文件（默认 .gh_token）。

用法:
  python scripts/gh_device_login.py [--out .gh_token] [--timeout 900]
运行后会打印 user_code；浏览器打开 https://github.com/login/device 输入并授权。
"""
import argparse
import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

# GitHub CLI 的公开 OAuth client id（与 gh auth login 用的是同一个 app）
CLIENT_ID = "178c6fc778ccc68e1d6a"
SCOPE = "repo workflow read:org"


def post(url, data, timeout=15):
    body = urllib.parse.urlencode(data).encode()
    req = urllib.request.Request(url, data=body, method="POST")
    req.add_header("Accept", "application/json")
    req.add_header("User-Agent", "skytunelab-login")
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return json.loads(r.read().decode())


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=".gh_token")
    ap.add_argument("--timeout", type=int, default=900)
    args = ap.parse_args()

    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    out = args.out if os.path.isabs(args.out) else os.path.join(root, args.out)

    # 1) 申请设备码（失败重试）
    dev = None
    for attempt in range(6):
        try:
            dev = post("https://github.com/login/device/code", {"client_id": CLIENT_ID, "scope": SCOPE})
            break
        except Exception as e:
            print(f"申请设备码失败(第{attempt + 1}次): {e}", flush=True)
            time.sleep(3)
    if not dev or "device_code" not in dev:
        print("无法获取设备码:", dev, flush=True)
        sys.exit(1)

    user_code = dev["user_code"]
    uri = dev.get("verification_uri", "https://github.com/login/device")
    interval = int(dev.get("interval", 5))
    expires = int(dev.get("expires_in", 900))
    print("USER_CODE=" + user_code, flush=True)
    print("OPEN=" + uri, flush=True)

    # 2) 轮询换 token
    deadline = time.time() + min(expires, args.timeout)
    last_err = None
    while time.time() < deadline:
        time.sleep(interval)
        try:
            res = post("https://github.com/login/oauth/access_token", {
                "client_id": CLIENT_ID,
                "device_code": dev["device_code"],
                "grant_type": "urn:ietf:params:oauth:grant-type:device_code",
            })
        except Exception as e:
            last_err = str(e)
            print("poll-network-retry:", last_err, flush=True)
            continue

        if "access_token" in res:
            token = res["access_token"]
            with open(out, "w", encoding="utf-8", newline="\n") as f:
                f.write(token)
            print("LOGIN_OK len=%d scopes=%s" % (len(token), res.get("scope", "")), flush=True)
            sys.exit(0)

        err = res.get("error")
        if err == "authorization_pending":
            continue
        if err == "slow_down":
            interval = int(res.get("interval", interval + 5))
            continue
        if err in ("expired_token", "access_denied"):
            print("LOGIN_FAIL:", err, flush=True)
            sys.exit(2)
        print("poll:", res, flush=True)

    print("LOGIN_TIMEOUT last_err=" + str(last_err), flush=True)
    sys.exit(3)


if __name__ == "__main__":
    main()
