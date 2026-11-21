#!/usr/bin/env python3
# ============================================================================
# tools/gmod-test/gt_report.py — 机器可读测试报告（给 AI / CI 消费）
# ============================================================================
# [为什么需要]
#   原来的测试结论只散落在 stdout 和 out/last-headless-report.txt 里，
#   AI 每次都要自己 grep 文本、判断哪一层挂了；截图那层更是只有「文件存在」，
#   没有「断言是否真的通过」。这个工具把每一层的结果写进同一个 JSON：
#
#     tools/gmod-test/out/last-run.json      test-all.sh 的聚合报告
#     tools/gmod-test/out/last-visual.json   L3 视觉层的报告
#
#   JSON 是权威结论，文本日志只用于人看/排错。字段固定，AI 可直接读：
#
#     ok        没有任何 fail/error（可以合流）
#     complete  没有 skip（所有该跑的层都跑了）
#     summary   {layers, pass, fail, skip, warn}
#     layers[]  {name, status, pass, fail, skip, warn, duration_s, log, detail, extra}
#
# [用法]
#   gt_report.py init   --file out/last-run.json --kind run --meta commit=abc
#   gt_report.py add    --file out/last-run.json --name pure --status pass \
#                       --pass 10 --fail 0 --duration 1.2 --log out/logs/pure.log
#   gt_report.py finish --file out/last-run.json
#   gt_report.py show   --file out/last-run.json
#
#   status 取值：pass | fail | skip | error
#   --meta / --extra 都是可重复的 key=value；--extra-json 接受一段 JSON 对象。
#
# [设计约束]
#   * 只用标准库（这台机器没有 pip 权限约束，但没必要引入依赖）；
#   * add 是「读-改-写」，用临时文件 + os.replace 原子落盘，跑一半被杀也不会
#     留下半个 JSON；
#   * 不在这里决定进程退出码 —— 各脚本自己掌握，工具只记录事实。
# ============================================================================

import argparse
import json
import os
import sys
import tempfile
from datetime import datetime

STATUSES = ("pass", "fail", "skip", "error")


def now_iso():
    return datetime.now().astimezone().isoformat(timespec="seconds")


def load(path):
    if not os.path.exists(path):
        return None
    with open(path, "r", encoding="utf-8") as fh:
        return json.load(fh)


def save(path, data):
    """原子写：同目录临时文件 → fsync → replace。"""
    directory = os.path.dirname(os.path.abspath(path))
    os.makedirs(directory, exist_ok=True)
    fd, tmp = tempfile.mkstemp(prefix=".gt-report-", suffix=".json", dir=directory)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            json.dump(data, fh, ensure_ascii=False, indent=2)
            fh.write("\n")
            fh.flush()
            os.fsync(fh.fileno())
        os.replace(tmp, path)
    finally:
        if os.path.exists(tmp):
            os.unlink(tmp)


def parse_pairs(pairs, option):
    out = {}
    for item in pairs or []:
        if "=" not in item:
            sys.exit(f"[gt_report] {option} 需要 key=value，收到：{item!r}")
        key, value = item.split("=", 1)
        key = key.strip()
        if not key:
            sys.exit(f"[gt_report] {option} 的 key 不能为空：{item!r}")
        out[key] = value
    return out


def cmd_init(args):
    data = {
        "schema": 1,
        "kind": args.kind,
        "started": args.started or now_iso(),
        "finished": None,
        "duration_s": None,
        "ok": False,
        "complete": False,
        "summary": {"layers": 0, "pass": 0, "fail": 0, "skip": 0, "error": 0},
        "meta": parse_pairs(args.meta, "--meta"),
        "layers": [],
    }
    save(args.file, data)
    print(args.file)


def cmd_add(args):
    data = load(args.file)
    if data is None:
        sys.exit(f"[gt_report] 报告不存在，请先 init：{args.file}")
    if args.status not in STATUSES:
        sys.exit(f"[gt_report] --status 只能是 {STATUSES}，收到 {args.status!r}")

    extra = {}
    extra.update(parse_pairs(args.extra, "--extra"))
    if args.extra_json:
        try:
            parsed = json.loads(args.extra_json)
        except json.JSONDecodeError as exc:
            sys.exit(f"[gt_report] --extra-json 不是合法 JSON：{exc}")
        if not isinstance(parsed, dict):
            sys.exit("[gt_report] --extra-json 必须是 JSON 对象")
        extra.update(parsed)

    layer = {
        "name": args.name,
        "status": args.status,
        "pass": args.pass_count,
        "fail": args.fail_count,
        "skip": args.skip_count,
        "warn": args.warn_count,
        "duration_s": round(args.duration, 3) if args.duration is not None else None,
        "log": args.log,
        "detail": args.detail,
        "extra": extra,
    }
    data.setdefault("layers", []).append(layer)
    data["finished"] = now_iso()
    save(args.file, data)


def summarize(data):
    layers = data.get("layers", [])
    summary = {"layers": len(layers), "pass": 0, "fail": 0, "skip": 0, "error": 0}
    for layer in layers:
        status = layer.get("status", "error")
        summary[status] = summary.get(status, 0) + 1

    started = data.get("started")
    duration = None
    if started:
        try:
            duration = round(
                (datetime.fromisoformat(data["finished"]) - datetime.fromisoformat(started)).total_seconds(),
                3,
            )
        except (TypeError, ValueError):
            duration = None

    return summary, duration


def cmd_finish(args):
    data = load(args.file)
    if data is None:
        sys.exit(f"[gt_report] 报告不存在：{args.file}")

    summary, duration = summarize(data)
    data["summary"] = summary
    data["duration_s"] = duration
    data["ok"] = summary["fail"] == 0 and summary["error"] == 0
    data["complete"] = data["ok"] and summary["skip"] == 0
    data["finished"] = now_iso()
    save(args.file, data)

    verdict = "PASS" if data["ok"] else "FAIL"
    suffix = "" if data["complete"] else "（有跳过层，不完整）"
    print(f"{verdict} layers={summary['layers']} pass={summary['pass']} "
          f"fail={summary['fail']} skip={summary['skip']} error={summary['error']}{suffix}")
    return 0 if data["ok"] else 1


def cmd_show(args):
    data = load(args.file)
    if data is None:
        sys.exit(f"[gt_report] 报告不存在：{args.file}")
    json.dump(data, sys.stdout, ensure_ascii=False, indent=2)
    sys.stdout.write("\n")
    return 0 if data.get("ok") else 1


def main():
    parser = argparse.ArgumentParser(description="GMod 测试结果 JSON 记录工具")
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_init = sub.add_parser("init", help="创建空报告")
    p_init.add_argument("--file", required=True)
    p_init.add_argument("--kind", default="run")
    p_init.add_argument("--meta", action="append", metavar="K=V")
    p_init.add_argument("--started", help="ISO 时间；用于退出时才落盘的报告")
    p_init.set_defaults(func=cmd_init)

    p_add = sub.add_parser("add", help="追加一层结果")
    p_add.add_argument("--file", required=True)
    p_add.add_argument("--name", required=True)
    p_add.add_argument("--status", required=True, help="pass|fail|skip|error")
    p_add.add_argument("--pass", dest="pass_count", type=int, default=0)
    p_add.add_argument("--fail", dest="fail_count", type=int, default=0)
    p_add.add_argument("--skip", dest="skip_count", type=int, default=0)
    p_add.add_argument("--warn", dest="warn_count", type=int, default=0)
    p_add.add_argument("--duration", type=float)
    p_add.add_argument("--log")
    p_add.add_argument("--detail", default="")
    p_add.add_argument("--extra", action="append", metavar="K=V")
    p_add.add_argument("--extra-json")
    p_add.set_defaults(func=cmd_add)

    p_fin = sub.add_parser("finish", help="计算 ok/complete 与汇总")
    p_fin.add_argument("--file", required=True)
    p_fin.set_defaults(func=cmd_finish)

    p_show = sub.add_parser("show", help="打印报告")
    p_show.add_argument("--file", required=True)
    p_show.set_defaults(func=cmd_show)

    args = parser.parse_args()
    return args.func(args)


if __name__ == "__main__":
    sys.exit(main() or 0)
