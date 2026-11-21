#!/usr/bin/env bash
# ============================================================================
# tools/gmod-test/doctor.sh — 测试环境自检（AI 动手前的「先看路」）
# ============================================================================
# [为什么需要]
#   AI 跑测试最贵的不是跑，是「盲试」：以为是代码坏了，其实是 luajit 没装、
#   沙箱不让写 /mnt/d、RCON 密码读不到、客户端目录拼错、上一轮留下僵尸服。
#   这个脚本把「环境是否具备跑某层测试」变成几十条可判定检查，并给修法。
#
# [它检查什么]
#   * 工具链：luajit / python3 / timeout / flock / ss / tmux / Windows 互操作
#   * 服务器：srcds、地图、RCON 密码、生产实例与隔离实例、端口占用
#   * harness：addon 是否已安装、测试清单是否存在
#   * 客户端：gmod.exe、data/ 目录可写、console.log、Steam / gmod 进程
#   * 报告：上一次 test-all 的 JSON 是否可读、结论是什么
#
# [退出码]
#   0 = 没有 FAIL（WARN 只代表「这一层现在跑不了」，不影响其它层）
#   1 = 有 FAIL（缺必需工具/服务端安装）
#   2 = --strict 且有 WARN
#
# [用法]
#   tools/gmod-test/doctor.sh              # 人看
#   tools/gmod-test/doctor.sh --json       # 额外写 out/doctor.json
#   tools/gmod-test/doctor.sh --strict     # WARN 也算失败（合流门禁用）
#   tools/gmod-test/doctor.sh --no-write-probe   # 不探测客户端 data/ 可写性
# ============================================================================

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "$HERE/lib.sh"

WRITE_JSON=0
STRICT=0
WRITE_PROBE=1
JSON_OUT="$(gt_out_day)/doctor/doctor-$(gt_stamp).json"

while [ $# -gt 0 ]; do
    case "$1" in
        --json)
            WRITE_JSON=1
            if [ "${2:-}" ] && [ "${2#-}" = "$2" ]; then JSON_OUT="$2"; shift 2; else shift; fi
            ;;
        --strict)           STRICT=1; shift ;;
        --no-write-probe)   WRITE_PROBE=0; shift ;;
        -h|--help)          sed -n '2,30p' "$0"; exit 0 ;;
        *) gt_die "未知参数：$1（--help 看用法）" ;;
    esac
done

FAIL_COUNT=0
WARN_COUNT=0
CHECK_TSV="$(mktemp)"
trap 'rm -f "$CHECK_TSV"' EXIT

# check <OK|WARN|FAIL> <名称> <细节> [修法]
check() {
    local status="$1" name="$2" detail="${3:-}" hint="${4:-}"

    case "$status" in
        FAIL) FAIL_COUNT=$((FAIL_COUNT + 1)) ;;
        WARN) WARN_COUNT=$((WARN_COUNT + 1)) ;;
    esac

    printf '%-4s %-34s %s\n' "[$status]" "$name" "$detail"
    [ -n "$hint" ] && printf '     %-34s ↳ %s\n' "" "$hint"

    # TSV：细节里可能含 tab/换行，换成空格
    local clean_detail clean_hint
    clean_detail=$(printf '%s' "$detail" | tr '\t\n' '  ')
    clean_hint=$(printf '%s' "$hint" | tr '\t\n' '  ')
    printf '%s\t%s\t%s\t%s\n' "$status" "$name" "$clean_detail" "$clean_hint" >> "$CHECK_TSV"
}

section() { printf '\n\033[36m== %s ==\033[0m\n' "$*"; }

# 端口上有没有 RCON 在答（同时验证密码）。只用于「看」，不修改任何状态。
rcon_alive() {
    local port="$1"
    [ -n "${GT_RCON_PASSWORD:-}" ] || return 1
    python3 "$GT_RCON" --port "$port" --password "$GT_RCON_PASSWORD" --timeout 4 status \
        >/dev/null 2>&1
}

map_from_status() {
    local port="$1"
    python3 "$GT_RCON" --port "$port" --password "$GT_RCON_PASSWORD" --timeout 5 status 2>/dev/null \
        | sed -n 's/.*map *: *\([^ ]*\).*/\1/p' | head -1
}

# 目录到底能不能写。只能真写一次才知道：权限位和沙箱放行并不总是一回事
# （addons/ 是 755 却因为沙箱 workspace-write 写不进去，报错还静默）。
check_writable() {
    local name="$1" path="$2" hint="$3" probe

    if [ ! -d "$path" ]; then
        check WARN "$name" "目录不存在" "$hint"
        return
    fi
    [ "$WRITE_PROBE" -eq 1 ] || return

    probe="$path/.zz_doctor_probe.$$"
    if ( printf 'probe %s\n' "$$" > "$probe" ) 2>/dev/null && rm -f "$probe" 2>/dev/null; then
        check OK "$name" "可写"
    else
        rm -f "$probe" 2>/dev/null
        check WARN "$name" "写不进去" "$hint"
    fi
}

gt_log "GMod 测试环境自检（$(date '+%Y-%m-%d %H:%M:%S %Z')）"
gt_log "工作区：$GT_ADDON_DIR"

# ---------------------------------------------------------------------------
section "主机 / 工具链"
# ---------------------------------------------------------------------------
if [ -f /proc/version ] && grep -qi microsoft /proc/version 2>/dev/null; then
    check OK "主机/WSL" "$(uname -r | cut -c1-40)"
else
    check WARN "主机/WSL" "未识别为 WSL（L3 依赖 Windows 互操作）" "仅 L1/L2 可跑"
fi

if command -v luajit >/dev/null 2>&1; then
    check OK "工具/luajit" "$(luajit -v 2>&1 | head -1)"
else
    check FAIL "工具/luajit" "缺失" "纯逻辑测试与语法预检都需要它；装 luajit 后重试"
fi

if command -v python3 >/dev/null 2>&1; then
    check OK "工具/python3" "$(python3 -V 2>&1)"
else
    check FAIL "工具/python3" "缺失" "RCON 与 JSON 报告依赖 python3"
fi

for tool in timeout flock ss; do
    if command -v "$tool" >/dev/null 2>&1; then
        check OK "工具/$tool" "$(command -v "$tool")"
    else
        check FAIL "工具/$tool" "缺失" "test-all.sh 的并发锁与超时依赖它"
    fi
done

if command -v jq >/dev/null 2>&1; then
    check OK "工具/jq" "$(command -v jq)"
else
    check WARN "工具/jq" "缺失" "可选，只影响手工查看 JSON"
fi

if command -v tmux >/dev/null 2>&1; then
    if gt_tmux_works >/dev/null 2>&1; then
        check OK "工具/tmux" "可用（测试服会用 tmux 后端）"
    else
        check WARN "工具/tmux" "存在但 fork 被沙箱拒绝" "自动回落 setsid 后端，不影响测试"
    fi
else
    check WARN "工具/tmux" "缺失" "使用 setsid 后端"
fi

if command -v powershell.exe >/dev/null 2>&1 && command -v cmd.exe >/dev/null 2>&1; then
    check OK "工具/Windows 互操作" "powershell.exe + cmd.exe 可用"
else
    check WARN "工具/Windows 互操作" "不可用" "L3 视觉验证无法运行；L1/L2 不受影响"
fi

# ---------------------------------------------------------------------------
section "服务端安装"
# ---------------------------------------------------------------------------
if [ -x "$GT_SRCDS_ROOT/srcds_run_x64" ]; then
    check OK "服务端/srcds" "$GT_SRCDS_ROOT/srcds_run_x64"
else
    check FAIL "服务端/srcds" "找不到可执行文件" "检查 GT_SRCDS_ROOT=$GT_SRCDS_ROOT"
fi

if [ -f "$GT_SRCDS_ROOT/garrysmod/maps/${GT_MAP}.bsp" ]; then
    check OK "服务端/测试地图" "$GT_MAP.bsp"
else
    check FAIL "服务端/测试地图" "缺少 $GT_MAP.bsp" \
        "可用：$(ls "$GT_SRCDS_ROOT/garrysmod/maps"/*.bsp 2>/dev/null | xargs -n1 basename 2>/dev/null | tr '\n' ' ')"
fi

if [ -n "${GT_RCON_PASSWORD:-}" ]; then
    check OK "服务端/RCON 密码" "已从 cfg 或环境变量取得（长度 ${#GT_RCON_PASSWORD}）"
else
    check FAIL "服务端/RCON 密码" "读不到" "在 gmodserver.cfg 设 rcon_password，或 export GT_RCON_PASSWORD=..."
fi

if [ -d "$GT_HARNESS_DIR" ]; then
    check OK "harness/addon" "$GT_HARNESS_DIR"
else
    check WARN "harness/addon" "未安装" "test-all.sh 首次跑 L2 时会自动 install-testharness.sh（需可写 addons/）"
fi

MANIFEST="$GT_HARNESS_DIR/lua/zz_ai_test_manifest.lua"
if [ -f "$MANIFEST" ]; then
    n=$(grep -c '\.luatest' "$MANIFEST" 2>/dev/null || echo 0)
    check OK "harness/测试清单" "$MANIFEST（$n 个测试文件）"
else
    check WARN "harness/测试清单" "缺失" "跑 install-testharness.sh 生成；缺失时 L2 会判 total=0 失败"
fi

# 沙箱与权限位是两回事，只能真写一次。这两条不过，L2 会「跑完但等不到报告」→ 超时。
check_writable "服务端/addons 可写" "$GT_SRCDS_ROOT/garrysmod/addons" \
    "L2 要把 harness 装进这里；沙箱请用 danger-full-access"
check_writable "服务端/data 可写" "$GT_SRCDS_ROOT/garrysmod/data" \
    "测试报告走 file.Write(...,\"DATA\")，写不进去会一直等到超时；用 danger-full-access 提权"

# ---------------------------------------------------------------------------
section "运行中的实例"
# ---------------------------------------------------------------------------
if rcon_alive "$GT_PROD_PORT"; then
    check OK "生产实例/$GT_PROD_PORT" "在跑，地图 $(map_from_status "$GT_PROD_PORT")（测试不会重启它）"
else
    check OK "生产实例/$GT_PROD_PORT" "未运行"
fi

TEST_PORT=""
[ -f "$GT_META" ] && TEST_PORT=$(sed -n 's/^port=//p' "$GT_META" | head -1)
if [ -n "$TEST_PORT" ] && rcon_alive "$TEST_PORT"; then
    check OK "隔离测试服/$TEST_PORT" "在跑，地图 $(map_from_status "$TEST_PORT")"
elif [ -n "$TEST_PORT" ]; then
    check WARN "隔离测试服/$TEST_PORT" "meta 存在但 RCON 不答（可能是上一轮的残留）" \
        "tools/gmod-test/start-test-server.sh --stop 清理后再起"
else
    check OK "隔离测试服" "未启动（test-all.sh 会按需起一个）"
fi

if gt_port_free "$GT_PORT_BASE"; then
    check OK "端口/$GT_PORT_BASE" "空闲"
else
    check WARN "端口/$GT_PORT_BASE" "被占用" "会自动往后找 27109 / 27119 …；僵尸进程需手动清理"
fi

# ---------------------------------------------------------------------------
section "Windows 客户端（L3）"
# ---------------------------------------------------------------------------
HAVE_WIN=0
command -v powershell.exe >/dev/null 2>&1 && HAVE_WIN=1

if [ -x "$GT_GMOD_DIR/gmod.exe" ] || [ -f "$GT_GMOD_DIR/gmod.exe" ]; then
    check OK "客户端/gmod.exe" "$GT_GMOD_DIR/gmod.exe"
else
    check WARN "客户端/gmod.exe" "找不到" "L3 不可用；检查 GT_GMOD_DIR"
fi

if [ -d "$GT_CLIENT_DATA_DIR" ]; then
    check OK "客户端/data 目录" "$GT_CLIENT_DATA_DIR"

    if [ "$WRITE_PROBE" -eq 1 ]; then
        probe="$GT_CLIENT_DATA_DIR/zz_doctor_probe.txt"
        if ( printf 'probe %s\n' "$(date +%s)" > "$probe" ) 2>/dev/null \
                && [ -f "$probe" ] && rm -f "$probe" 2>/dev/null; then
            check OK "客户端/data 可写" "探测文件已清理"
        else
            check WARN "客户端/data 可写" "写不进去" \
                "L3 需要 danger-full-access（沙箱 workspace-write 会拒绝写 /mnt/d）"
        fi
    fi
else
    check WARN "客户端/data 目录" "不存在" "L3 不可用"
fi

if [ -f "$GT_GMOD_DIR/garrysmod/console.log" ]; then
    age=$(( $(date +%s) - $(stat -c %Y "$GT_GMOD_DIR/garrysmod/console.log" 2>/dev/null || echo 0) ))
    check OK "客户端/console.log" "存在，最后写入 ${age}s 前"
else
    check WARN "客户端/console.log" "不存在" "客户端没带 -condebug 启动过；L3 的 include 报错检查会跳过"
fi

if [ "$HAVE_WIN" -eq 1 ]; then
    procs=$(timeout 15 powershell.exe -NoProfile -Command \
        "Get-Process gmod,steam -ErrorAction SilentlyContinue | Select-Object -ExpandProperty ProcessName" \
        2>/dev/null | tr -d '\r' | sort -u | tr '\n' ' ')
    procs=$(printf '%s' "$procs" | xargs 2>/dev/null || true)
    case " $procs " in
        *" steam "*) check OK "客户端/Steam 进程" "在跑" ;;
        *)           check WARN "客户端/Steam 进程" "没在跑" "L3 需要 Steam 在线（gmod.exe 由 Steam 拉起）" ;;
    esac
    case " $procs " in
        *" gmod "*) check OK "客户端/gmod 进程" "已在运行（L3 会先关掉再拉一个干净的）" ;;
        *)          check OK "客户端/gmod 进程" "未运行" ;;
    esac
else
    check WARN "客户端/进程检查" "无法调用 powershell.exe" "L3 不可用"
fi

# ---------------------------------------------------------------------------
section "报告 / 磁盘"
# ---------------------------------------------------------------------------
LAST_RUN="$GT_OUT_DIR/last-run.json"
if [ -f "$LAST_RUN" ] && command -v python3 >/dev/null 2>&1; then
    parsed=$(python3 - "$LAST_RUN" <<'PY' 2>/dev/null
import json, sys
d = json.load(open(sys.argv[1]))
s = d.get("summary", {})
print(f"ok={d.get('ok')} complete={d.get('complete')} layers={s.get('layers')} fail={s.get('fail')} skip={s.get('skip')}")
PY
)
    if [ -n "$parsed" ]; then
        check OK "报告/last-run.json" "$parsed"
    else
        check WARN "报告/last-run.json" "存在但解析失败" "删掉它，重跑 test-all.sh"
    fi
else
    check OK "报告/last-run.json" "还没有历史（首次运行 test-all.sh 后会生成）"
fi

newest_day=$(find "$GT_OUT_DIR" -mindepth 1 -maxdepth 1 -type d -name '[0-9][0-9][0-9][0-9]-*' 2>/dev/null \
    | sort | tail -1)
if [ -n "$newest_day" ]; then
    runs=$(find "$newest_day" -mindepth 2 -maxdepth 2 -type d 2>/dev/null | wc -l)
    check OK "输出/最近日期目录" "$(basename "$newest_day")（$runs 个运行目录）"
else
    check OK "输出/最近日期目录" "还没归档（跑一次 test-all.sh 会出现 out/<日期>/<项目>/）"
fi

check_writable "输出目录/out 可写" "$GT_OUT_DIR" \
    "报告、日志、截图都落在这里；沙箱请用 danger-full-access"

avail_kb=$(df -Pk "$GT_OUT_DIR" 2>/dev/null | awk 'NR==2 {print $4}')
if [ -n "$avail_kb" ] && [ "$avail_kb" -gt 2097152 ]; then
    check OK "磁盘/输出目录" "$(( avail_kb / 1024 / 1024 ))G 可用"
else
    check WARN "磁盘/输出目录" "可用 ${avail_kb:-?}KB" "截图与日志可能写满；清理 out/runs/ 旧目录"
fi

# ---------------------------------------------------------------------------
# 汇总
# ---------------------------------------------------------------------------
printf '\n\033[36m== 汇总 ==\033[0m\n'
printf '  FAIL=%d  WARN=%d\n' "$FAIL_COUNT" "$WARN_COUNT"

if [ "$FAIL_COUNT" -gt 0 ]; then
    printf '  ❌ 必需环境缺失 —— 先按上面的 ↳ 修法处理\n'

    if [ "$WARN_COUNT" -gt 0 ]; then
        printf '  另有 %d 条 WARN（只影响对应层）\n' "$WARN_COUNT"
    fi
    RC=1
elif [ "$WARN_COUNT" -gt 0 ] && [ "$STRICT" -eq 1 ]; then
    printf '  ⚠ --strict：%d 条 WARN 视为失败\n' "$WARN_COUNT"
    RC=2
else
    printf '  ✅ 加粗必需项齐全；WARN 只代表对应层暂不可用\n'
    RC=0
fi

# ---------------------------------------------------------------------------
# JSON
# ---------------------------------------------------------------------------
if [ "$WRITE_JSON" -eq 1 ] && command -v python3 >/dev/null 2>&1; then
    python3 - "$CHECK_TSV" "$JSON_OUT" "$FAIL_COUNT" "$WARN_COUNT" <<'PY'
import json, os, sys, tempfile
from datetime import datetime

tsv, out, fail_count, warn_count = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4])
checks = []
with open(tsv, encoding="utf-8") as fh:
    for line in fh:
        parts = line.rstrip("\n").split("\t")
        if len(parts) != 4:
            continue
        status, name, detail, hint = parts
        checks.append({"status": status, "name": name, "detail": detail, "hint": hint})

data = {
    "schema": 1,
    "kind": "doctor",
    "time": datetime.now().astimezone().isoformat(timespec="seconds"),
    "ok": fail_count == 0,
    "fail": fail_count,
    "warn": warn_count,
    "checks": checks,
}
os.makedirs(os.path.dirname(os.path.abspath(out)), exist_ok=True)
fd, tmp = tempfile.mkstemp(prefix=".doctor-", suffix=".json", dir=os.path.dirname(os.path.abspath(out)))
with os.fdopen(fd, "w", encoding="utf-8") as fh:
    json.dump(data, fh, ensure_ascii=False, indent=2)
    fh.write("\n")
os.replace(tmp, out)
print(f"\n[doctor] JSON：{out}")
PY
fi

exit "$RC"
