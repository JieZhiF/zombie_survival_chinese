#!/usr/bin/env bash
# ============================================================================
# tools/gmod-test/test-all.sh — AI 自动测试的唯一入口（一条命令 → 一个结论）
# ============================================================================
# [为什么需要]
#   以前 AI 要自己记住「先纯逻辑、再静态扫描、再 run-headless、再 visual-check」，
#   还要自己从几十行 stdout 里判断哪层挂了；L3 更是只有「截图文件存在」。
#   这个脚本把四层按固定顺序跑完，产出一份 JSON 结论 + 退出码：
#
#     L0 纯逻辑    pure-logic/run.sh       秒级，module 本体直跑
#     L0 纯逻辑    pure/*.lua              秒级，工单单测
#     L1 静态扫描  scan-lua-registrations  约 30s，注册一致性 / 坑 1 漂移
#     L2 无头断言  run-headless.sh         起隔离服（或附着）跑 GLua 断言
#     L3 视觉验证  visual-check.sh         仅 --visual：拉客户端 → 断言 → 截图
#
#   退出码：0 = 全过；1 = 有断言失败；2 = 环境/跳过导致「没有验证完」。
#   AI 只读：out/last-run.json（字段见 gt_report.py 头部），截图在 reports。
#
# [常用]
#   tools/gmod-test/test-all.sh                  # 全套（无 L3）
#   tools/gmod-test/test-all.sh --fast           # 只跑 L0+L1（30~40s）
#   tools/gmod-test/test-all.sh --visual         # 加 L3（会拉 Windows 客户端）
#   tools/gmod-test/test-all.sh --attach --port 27099 --password xxx
#   tools/gmod-test/test-all.sh --no-headless    # 只跑 L0+L1，跳过 L2
#   tools/gmod-test/test-all.sh --json /tmp/r.json   # 另存一份 JSON
#
# [服务器策略]
#   默认自动：有隔离测试服在跑就附着；没有就自己起一个（start-test-server.sh），
#   跑完自动停。**不会**动生产实例 27088，除非你显式 --port 27088。
#   需要写 addons/ 与 /mnt/d 时要有 danger-full-access。
# ============================================================================

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "$HERE/lib.sh"

FAST=0
DO_HEADLESS=1
DO_VISUAL=0
ATTACH=0
PORT=""
PASSWORD=""
START_SERVER="auto"      # auto | 1 | 0
KEEP_SERVER=0
FILTER=""
VERBOSE=0
JSON_OUT=""
TIMEOUT_LAYER="${GT_TIMEOUT_LAYER:-420}"

while [ $# -gt 0 ]; do
    case "$1" in
        --fast)          FAST=1; DO_HEADLESS=0; shift ;;
        --no-headless)   DO_HEADLESS=0; shift ;;
        --visual)        DO_VISUAL=1; shift ;;
        --attach)        ATTACH=1; shift ;;
        --port)          PORT="${2:-}"; ATTACH=1; shift 2 ;;
        --password)      PASSWORD="${2:-}"; shift 2 ;;
        --start-server)  START_SERVER=1; shift ;;
        --no-start-server) START_SERVER=0; shift ;;
        --keep-server)   KEEP_SERVER=1; shift ;;
        --filter)        FILTER="${2:-}"; shift 2 ;;
        --timeout)       TIMEOUT_LAYER="${2:-900}"; shift 2 ;;
        --json)          JSON_OUT="${2:-}"; shift 2 ;;
        --verbose|-v)    VERBOSE=1; shift ;;
        -h|--help)       sed -n '2,40p' "$0"; exit 0 ;;
        *) gt_die "未知参数：$1（--help 看用法）" ;;
    esac
done

[ -n "$PASSWORD" ] && GT_RCON_PASSWORD="$PASSWORD"
[ -n "$PORT" ] && GT_PORT="$PORT"

# 检测前先看路：out/、garrysmod/data/、addons/ 任一不可写就直接报环境问题（退出码 2），
# 否则报告写不出去，后面会伪装成「测试超时」。
gt_check_env_writable || exit 2

# ---------------------------------------------------------------------------
# 互斥：两套测试同时起服会抢端口 / 抢客户端 data/ 里的驱动脚本
# ---------------------------------------------------------------------------
if command -v flock >/dev/null 2>&1; then
    exec 9>"$GT_RUN_DIR/test-all.lock"
    if ! flock -n 9; then
        gt_die "另一个 test-all.sh 正在跑（锁：$GT_RUN_DIR/test-all.lock）；等它结束或手动删除锁文件"
    fi
fi

RUN_STAMP="$(date +%Y%m%d-%H%M%S)"
PROJECT="test-all"
# 结果按「日期 / 项目 / 时间戳」分桶：out/2026-11-07/test-all/20261107-122203/
RUN_DIR="$(gt_out_day)/$PROJECT/$RUN_STAMP"
LOG_DIR="$RUN_DIR/logs"
RUN_JSON="$RUN_DIR/report.json"
mkdir -p "$LOG_DIR"

# 同一项目只保留最近 10 次运行目录，并顺手清掉空的日期目录
find "$GT_OUT_DIR" -mindepth 3 -maxdepth 3 -type d -path "*/$PROJECT/*" 2>/dev/null \
    | sort | head -n -10 | while IFS= read -r old; do
        case "$old" in
            "$GT_OUT_DIR"/*/"$PROJECT"/*) [ "$old" = "$RUN_DIR" ] || rm -rf -- "$old" ;;
        esac
    done
find "$GT_OUT_DIR" -mindepth 1 -maxdepth 1 -type d -empty -delete 2>/dev/null || true

GIT_REV=$(git -C "$GT_ADDON_DIR" rev-parse --short HEAD 2>/dev/null || echo "unknown")
GIT_DIRTY=$(git -C "$GT_ADDON_DIR" status --porcelain 2>/dev/null | head -1 | wc -l | tr -d ' ')

python3 "$HERE/gt_report.py" init --file "$RUN_JSON" --kind run \
    --meta run_dir="$RUN_DIR" \
    --meta git="$GIT_REV" \
    --meta git_dirty="$([ "$GIT_DIRTY" -gt 0 ] && echo yes || echo no)" \
    --meta host="$(hostname)" \
    --meta map="$GT_MAP" >/dev/null || gt_die "无法写 JSON 报告（$RUN_JSON）"

# ---------------------------------------------------------------------------
# 结果累积（同一份数据既打表也写 JSON）
# ---------------------------------------------------------------------------
L_NAMES=(); L_STATUS=(); L_PASS=(); L_FAIL=(); L_SKIP=(); L_DUR=(); L_LOG=(); L_DETAIL=()
INFRA_FAIL=0

record() {
    local name="$1" status="$2" pass="$3" fail="$4" skip="$5" dur="$6" log="$7" detail="$8"
    L_NAMES+=("$name"); L_STATUS+=("$status"); L_PASS+=("$pass"); L_FAIL+=("$fail")
    L_SKIP+=("$skip"); L_DUR+=("$dur"); L_LOG+=("$log"); L_DETAIL+=("$detail")

    python3 "$HERE/gt_report.py" add --file "$RUN_JSON" \
        --name "$name" --status "$status" \
        --pass "$pass" --fail "$fail" --skip "$skip" \
        --duration "$dur" --log "$log" --detail "$detail" >/dev/null || true

    local icon="✅"
    case "$status" in
        fail|error) icon="❌" ;;
        skip)       icon="⏭️ " ;;
    esac
    gt_log "$icon $name：pass=$pass fail=$fail skip=$skip（${dur}s）${detail:+ — $detail}"
}

ms_now() { date +%s%N; }
elapsed() { awk -v a="$1" -v b="$2" 'BEGIN { printf "%.3f", (b-a)/1000000000 }'; }

SERVER_STARTED=0
ACTIVE_PORT=""

cleanup() {
    local rc=$?
    if [ "$SERVER_STARTED" -eq 1 ] && [ "$KEEP_SERVER" -eq 0 ]; then
        gt_log "收尾：停掉本次启动的隔离测试服"
        "$HERE/start-test-server.sh" --stop >/dev/null 2>&1 || true
    fi
    return $rc
}
trap cleanup EXIT

# ---------------------------------------------------------------------------
# 服务器发现 / 启动（L2、L3 共用）
# ---------------------------------------------------------------------------
server_rcon_ok() {
    local port="$1"
    [ -n "${GT_RCON_PASSWORD:-}" ] || return 1
    python3 "$GT_RCON" --port "$port" --password "$GT_RCON_PASSWORD" --timeout 5 status >/dev/null 2>&1
}

resolve_server() {
    if [ -n "$ACTIVE_PORT" ]; then return 0; fi

    if [ -n "$PORT" ]; then
        ACTIVE_PORT="$PORT"
        server_rcon_ok "$ACTIVE_PORT" || { INFRA_FAIL=1; gt_err "端口 $ACTIVE_PORT 上的 RCON 不可用"; return 1; }
        return 0
    fi

    # 已有隔离测试服？
    local meta_port=""
    [ -f "$GT_META" ] && meta_port=$(sed -n 's/^port=//p' "$GT_META" | head -1)
    if [ -n "$meta_port" ] && server_rcon_ok "$meta_port"; then
        ACTIVE_PORT="$meta_port"
        gt_log "发现已在运行的隔离测试服：端口 $ACTIVE_PORT"
        return 0
    fi

    if [ "$START_SERVER" = "0" ] || [ "$ATTACH" -eq 1 ]; then
        gt_err "没有可用的测试服（--attach/--no-start-server 不自动起服）"
        gt_err "先跑 tools/gmod-test/start-test-server.sh，或去掉 --attach 让 test-all 自动起"
        INFRA_FAIL=1
        return 1
    fi

    gt_log "没有现成测试服，启动一个隔离实例（端口 27099+，最多等 ${TIMEOUT_LAYER}s）…"
    local boot_log="$LOG_DIR/server-boot.log"
    timeout --kill-after=15 "$TIMEOUT_LAYER" "$HERE/start-test-server.sh" >"$boot_log" 2>&1
    local rc=$?
    SERVER_STARTED=1

    local p=""
    [ -f "$GT_META" ] && p=$(sed -n 's/^port=//p' "$GT_META" | head -1)
    if [ "$rc" -ne 0 ] || [ -z "$p" ] || ! server_rcon_ok "$p"; then
        gt_err "测试服没起来（rc=$rc）；看 $boot_log"
        tail -20 "$boot_log" 2>/dev/null | sed 's/^/    /' >&2 || true
        INFRA_FAIL=1
        return 1
    fi

    ACTIVE_PORT="$p"
    gt_log "测试服就绪：端口 $ACTIVE_PORT ✅"
    return 0
}

# ---------------------------------------------------------------------------
# L0：纯逻辑（pure-logic 聚合）
# ---------------------------------------------------------------------------
run_pure_logic() {
    local log="$LOG_DIR/pure-logic.log" start end out rc
    start=$(ms_now)
    out=$(timeout --kill-after=10 300 "$HERE/pure-logic/run.sh" 2>&1); rc=$?
    end=$(ms_now)
    printf '%s\n' "$out" > "$log"

    local pass fail
    pass=$(printf '%s\n' "$out" | grep -c '^\[pure-logic\] PASS' || true)
    fail=$(printf '%s\n' "$out" | grep -c '^\[pure-logic\] FAIL' || true)
    local status="pass"
    [ "$rc" -ne 0 ] && status="fail"

    record "pure-logic" "$status" "$pass" "$fail" 0 "$(elapsed "$start" "$end")" "$log" \
        "$( [ "$fail" -gt 0 ] && printf '失败：%s' "$(printf '%s\n' "$out" | sed -n 's/^\[pure-logic\] FAIL //p' | tr '\n' ' ')" || true )"
}

# ---------------------------------------------------------------------------
# L0：纯逻辑（逐文件，一个失败不影响其余）
# ---------------------------------------------------------------------------
run_pure() {
    local log="$LOG_DIR/pure.log" start end
    start=$(ms_now)
    : > "$log"

    local pass=0 fail=0 failed="" f out rc
    for f in "$HERE"/pure/*.lua; do
        [ -f "$f" ] || continue
        out=$(timeout --kill-after=5 120 luajit "$f" 2>&1); rc=$?
        if [ "$rc" -eq 0 ]; then
            pass=$((pass + 1))
            printf '[PASS] %s\n' "$(basename "$f")" >> "$log"
        else
            fail=$((fail + 1))
            failed="$failed $(basename "$f")"
            printf '[FAIL] %s (rc=%s)\n%s\n' "$(basename "$f")" "$rc" "$out" >> "$log"
        fi
    done
    end=$(ms_now)

    local status="pass"
    [ "$fail" -gt 0 ] && status="fail"
    [ $((pass + fail)) -eq 0 ] && status="error"
    record "pure" "$status" "$pass" "$fail" 0 "$(elapsed "$start" "$end")" "$log" \
        "$( [ "$status" = "error" ] && printf 'pure/ 下一个 .lua 都没跑到' || { [ "$fail" -gt 0 ] && printf '失败：%s' "$failed"; } || true )"
}

# ---------------------------------------------------------------------------
# L1：静态扫描
# ---------------------------------------------------------------------------
run_static() {
    local log="$LOG_DIR/static.log" start end out rc
    start=$(ms_now)
    out=$(timeout --kill-after=10 300 "$HERE/scan-lua-registrations.sh" 2>&1); rc=$?
    end=$(ms_now)
    printf '%s\n' "$out" > "$log"

    local pass fail
    pass=$(printf '%s\n' "$out" | grep -c 'PASS' || true)
    fail=$(printf '%s\n' "$out" | grep -c 'FAIL ' || true)
    local status="pass"
    [ "$rc" -ne 0 ] && status="fail"

    record "static" "$status" "$pass" "$fail" 0 "$(elapsed "$start" "$end")" "$log" \
        "$( [ "$rc" -ne 0 ] && printf '扫描失败（rc=%s），见日志' "$rc" || true )"
}

# ---------------------------------------------------------------------------
# L2：无头断言
# ---------------------------------------------------------------------------
run_headless() {
    local log="$LOG_DIR/headless.log" start end rc
    local args=(--attach --port "$ACTIVE_PORT")
    [ -n "$GT_RCON_PASSWORD" ] && args+=(--password "$GT_RCON_PASSWORD")
    [ -n "$FILTER" ] && args+=(--filter "$FILTER")

    start=$(ms_now)
    timeout --kill-after=15 "$TIMEOUT_LAYER" "$HERE/run-headless.sh" "${args[@]}" > "$log" 2>&1
    rc=$?
    end=$(ms_now)

    local pass fail skip total
    pass=$(grep -ac '\[ZS-TEST\] PASS ' "$log" || true)
    fail=$(grep -ac '\[ZS-TEST\] FAIL ' "$log" || true)
    skip=$(grep -ac '\[ZS-TEST\] SKIP ' "$log" || true)
    total=$(grep -aoE '\[ZS-TEST\] SUMMARY total=[0-9]+' "$log" | grep -oE '[0-9]+$' | tail -1)
    total="${total:-0}"

    local status="pass" detail=""
    if [ "$rc" -eq 124 ] || [ "$rc" -eq 137 ]; then
        status="error"; detail="超时（${TIMEOUT_LAYER}s）"; INFRA_FAIL=1
    elif [ "$rc" -ne 0 ]; then
        status="fail"
        detail="$( [ "$fail" -gt 0 ] && printf '%s 条断言失败' "$fail" || printf '退出码 %s（查看日志）' "$rc" )"
    elif [ "$total" -eq 0 ]; then
        status="error"; detail="total=0（假通过已拦截）"; INFRA_FAIL=1
    fi

    record "headless" "$status" "$pass" "$fail" "$skip" "$(elapsed "$start" "$end")" "$log" \
        "${detail:-total=$total map=$GT_MAP}"
}

# ---------------------------------------------------------------------------
# L3：视觉验证（可选）
# ---------------------------------------------------------------------------
run_visual() {
    local log="$LOG_DIR/visual.log" start end rc
    local json="$GT_OUT_DIR/last-visual.json"
    rm -f "$json"

    local vargs=(--attach --port "$ACTIVE_PORT" --close-after)
    [ -n "${GT_RCON_PASSWORD:-}" ] && vargs+=(--password "$GT_RCON_PASSWORD")

    start=$(ms_now)
    timeout --kill-after=20 "$TIMEOUT_LAYER" "$HERE/visual-check.sh" "${vargs[@]}" > "$log" 2>&1
    rc=$?
    end=$(ms_now)

    local pass=0 fail=0 skip=0 shot="" vis_detail="" detail=""
    if [ -f "$json" ] && command -v python3 >/dev/null 2>&1; then
        read -r pass fail skip shot vis_detail < <(python3 - "$json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
layer = (d.get("layers") or [{}])[0]
extra = layer.get("extra") or {}
print(layer.get("pass", 0), layer.get("fail", 0), layer.get("skip", 0),
      extra.get("screenshot", ""), (layer.get("detail") or "").replace("\n", " "))
PY
)
        detail="$vis_detail ${shot:+｜$shot}"
    fi

    local status="pass"
    if [ "$rc" -eq 124 ] || [ "$rc" -eq 137 ]; then
        status="error"; detail="超时（${TIMEOUT_LAYER}s）"; INFRA_FAIL=1
    elif [ "$rc" -ne 0 ]; then
        status="fail"
        [ -z "$detail" ] && detail="客户端流程或断言失败，见日志"
    fi

    record "visual" "$status" "$pass" "$fail" "$skip" "$(elapsed "$start" "$end")" "$log" "$detail"
}

# ---------------------------------------------------------------------------
# 主流程
# ---------------------------------------------------------------------------
gt_log "==================== test-all ===================="
gt_log "运行目录：$RUN_DIR"
gt_log "JSON：$RUN_JSON"

gt_log "→ L0 纯逻辑（pure-logic）"
run_pure_logic
gt_log "→ L0 纯逻辑（pure 逐文件）"
run_pure
gt_log "→ L1 静态扫描"
run_static

if [ "$DO_HEADLESS" -eq 1 ]; then
    gt_log "→ L2 无头断言"
    if resolve_server; then
        run_headless
    else
        record "headless" "error" 0 0 0 "0" "$LOG_DIR/server-boot.log" "没有可用的测试服"
    fi
else
    record "headless" "skip" 0 0 0 "0" "" "$( [ "$FAST" -eq 1 ] && echo '--fast 跳过' || echo '--no-headless 跳过' )"
fi

if [ "$DO_VISUAL" -eq 1 ]; then
    gt_log "→ L3 视觉验证"
    if resolve_server; then
        run_visual
    else
        record "visual" "error" 0 0 0 "0" "$LOG_DIR/server-boot.log" "没有可用的测试服"
    fi
else
    record "visual" "skip" 0 0 0 "0" "" "未指定 --visual"
fi

# ---------------------------------------------------------------------------
# 汇总
# ---------------------------------------------------------------------------
python3 "$HERE/gt_report.py" finish --file "$RUN_JSON" >/dev/null || true

cp "$RUN_JSON" "$GT_OUT_DIR/last-run.json" 2>/dev/null || true
[ -n "$JSON_OUT" ] && cp "$RUN_JSON" "$JSON_OUT" 2>/dev/null || true
ln -sfn "$RUN_DIR" "$GT_OUT_DIR/latest" 2>/dev/null || true

FAIL_LAYERS=0; SKIP_LAYERS=0
for i in "${!L_NAMES[@]}"; do
    case "${L_STATUS[$i]}" in
        fail|error) FAIL_LAYERS=$((FAIL_LAYERS + 1)) ;;
        skip)       SKIP_LAYERS=$((SKIP_LAYERS + 1)) ;;
    esac
done

echo
gt_log "================ 汇总 ================"
printf '  %-12s %-6s %-14s %-8s %s\n' "层" "状态" "pass/fail/skip" "耗时" "日志"
for i in "${!L_NAMES[@]}"; do
    printf '  %-12s %-6s %-14s %-8s %s\n' \
        "${L_NAMES[$i]}" "${L_STATUS[$i]}" \
        "${L_PASS[$i]}/${L_FAIL[$i]}/${L_SKIP[$i]}" "${L_DUR[$i]}s" "${L_LOG[$i]}"
done

echo
if [ "$FAIL_LAYERS" -gt 0 ]; then
    gt_err "❌ 有 $FAIL_LAYERS 层未通过"
    for i in "${!L_NAMES[@]}"; do
        case "${L_STATUS[$i]}" in
            fail|error) gt_err "  - ${L_NAMES[$i]}：${L_DETAIL[$i]:-见日志}" ;;
        esac
    done
    RC=1
    [ "$INFRA_FAIL" -eq 1 ] && RC=2
elif [ "$SKIP_LAYERS" -gt 0 ]; then
    gt_warn "⏭  $SKIP_LAYERS 层按参数跳过（未请求的层不算失败）"
    RC=0
else
    gt_log "✅ 全部通过"
    RC=0
fi

echo
gt_log "JSON：$GT_OUT_DIR/last-run.json"
gt_log "本次运行：$RUN_DIR"
[ -d "$GT_OUT_DIR/latest" ] && gt_log "最新目录软链：$GT_OUT_DIR/latest"

exit "$RC"
