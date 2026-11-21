#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
tools/gmod-test/rcon.py — RCON CLI（薄外壳，内核复用已有 QQ RCON 机器人的实现）

[为什么复用而不是重写]
  gmod-rcon-bot 的 `gmodrcon/rcon.py`（本目录 `rcon_client.py`）是已经在真实
  GMod 服务器上跑过生产流量的实现，处理了两个**文档里没写**的坑：
    * srcds 认证时先回一个 type0 回声包，再发 type2 判定包 —— 不排空会污染
      下一次 exec_command 的读取；
    * GMod 的 exec 响应**没有终止包**，多包大响应也是连续突发 —— 只能靠
      "安静间隔" 判定响应结束。
  手写一份只会重复踩这些坑，所以这里只做一层 asyncio → 进程退出码的薄外壳。

[为什么需要 RCON]
  GMod 专用服务器**没有可用的 stdout 控制台回显**：实测即使带 -console 并把
  stdout 重定向到文件，`echo` 之类的控制台命令输出也不会出现在日志里。
  要"读取"服务器响应，RCON 是唯一可靠通道。

用法：
  rcon.py --port 27099 --password xxx "status"
  GT_RCON_PORT=27099 GT_RCON_PASSWORD=xxx rcon.py cvarlist zs_debug

退出码：
  0 成功   2 连接失败   3 认证失败   4 参数错误
"""

import argparse
import asyncio
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from rcon_client import RCONClient, RCONError  # noqa: E402


async def run(args):
    client = RCONClient(args.host, args.port, args.password, timeout=args.timeout)

    try:
        await client.connect()
    except RCONError as exc:
        print("连接失败: %s" % exc, file=sys.stderr)
        return 2

    try:
        authed = await client.authenticate()
    except RCONError as exc:
        print("认证异常: %s" % exc, file=sys.stderr)
        return 3

    if not authed:
        print("RCON 认证失败（密码错误？）", file=sys.stderr)
        return 3

    try:
        if not args.commands:
            print("RCON 就绪: %s:%d" % (args.host, args.port))
            return 0

        for cmd in args.commands:
            try:
                out = await client.exec_command(cmd)
            except RCONError as exc:
                print("命令 %r 执行失败: %s" % (cmd, exc), file=sys.stderr)
                return 2
            if out:
                sys.stdout.write(out if out.endswith("\n") else out + "\n")
                sys.stdout.flush()
        return 0
    finally:
        await client.close()


def main(argv=None):
    parser = argparse.ArgumentParser(description="GMod RCON CLI（复用 gmod-rcon-bot 内核）")
    parser.add_argument("--host", default=os.environ.get("GT_RCON_HOST", "127.0.0.1"))
    parser.add_argument("--port", type=int,
                        default=int(os.environ.get("GT_RCON_PORT", "0")) or None)
    parser.add_argument("--password", default=os.environ.get("GT_RCON_PASSWORD", ""))
    parser.add_argument("--timeout", type=float, default=10.0)
    parser.add_argument("commands", nargs="*", help="要执行的命令（可多条）")
    args = parser.parse_args(argv)

    if not args.port:
        print("错误：必须给出 --port 或 GT_RCON_PORT", file=sys.stderr)
        return 4
    if not args.password:
        print("错误：必须给出 --password 或 GT_RCON_PASSWORD", file=sys.stderr)
        return 4

    try:
        return asyncio.run(run(args))
    except KeyboardInterrupt:
        return 130


if __name__ == "__main__":
    sys.exit(main())
