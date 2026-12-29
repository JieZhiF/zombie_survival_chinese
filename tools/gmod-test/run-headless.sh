#!/usr/bin/env bash
# ============================================================================
# tools/gmod-test/run-headless.sh — L1 + L2：起无头测试服 → 跑 GLua 断言 → 退出码
# ============================================================================
# 一条命令完成：
#   1. 装 harness（幂等）
#   2. 找空闲端口、在独立 tmux socket 里拉起测试服
#   3. 等服务器启动完成（同时检查启动日志里的 include 错误 —— 坑 1 的核心断言）
#   4. 跑 GLua 测试套件，解析 [ZS-TEST] PASS/FAIL
#   5. 收尾：杀测试服，确认生产实例毫发无损
#   6. 退出码：有任何 FAIL（含启动日志的 Couldn't include）→ 1，否则 0
#
# 用法：
#   tools/gmod-test/run-headless.sh                 # 全跑
#   tools/gmod-test/run-headless.sh --filter debugmenu/   # 只跑名字含该串的
#   tools/gmod-test/run-headless.sh --keep          # 跑完不杀服务器（人工调试）
#   tools/gmod-test/run-headless.sh --no-luajit     # 跳过 LuaJIT 语法预检
#   tools/gmod-test/run-headless.sh --verbose       # 打印完整日志
#
# 环境变量：
#   GT_MAP=zs_cliffside_v2  指定地图
#   GT_TIMEOUT_BOOT=240     启动超时（秒）
#   GT_TIMEOUT_TEST=180     测试超时（秒）
# ============================================================================

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "$HERE/lib.sh"

# ---------------------------------------------------------------------------
# 参数
# ---------------------------------------------------------------------------
FILTER=""
KEEP=0
RUN_LUAJIT=1
VERBOSE=0
ATTACH=0
ATTACH_PORT=""
ATTACH_PASSWORD=""

while [ $# -gt 0 ]; do
    case "$1" in
        --filter)    FILTER="${2:-}"; shift 2 ;;
        --keep)      KEEP=1; shift ;;
        --attach)    ATTACH=1; KEEP=1; shift ;;   # 附着到已在运行的服务器
        --port)      ATTACH_PORT="${2:-}"; ATTACH=1; KEEP=1; shift 2 ;;
        --password)  ATTACH_PASSWORD="${2:-}"; shift 2 ;;
        --no-luajit) RUN_LUAJIT=0; shift ;;
        --verbose|-v) VERBOSE=1; shift ;;
        -h|--help)   sed -n '2,30p' "$0"; exit 0 ;;
        *) gt_die "未知参数：$1（--help 看用法）" ;;
    esac
done

GT_TIMEOUT_BOOT="${GT_TIMEOUT_BOOT:-240}"
GT_TIMEOUT_TEST="${GT_TIMEOUT_TEST:-180}"

LOGFILE="$GT_RUN_DIR/server.log"
REPORT="$GT_OUT_DIR/last-headless-report.txt"

# ---------------------------------------------------------------------------
# 退出码汇总
# ---------------------------------------------------------------------------
EXIT_CODE=0
FAIL_COUNT=0
PASS_COUNT=0
SKIP_COUNT=0
INCLUDE_ERRORS=0
PROD_BEFORE=""
PROD_AFTER=""

cleanup() {
    local rc=$?
    if [ "${ATTACH:-0}" -eq 1 ]; then
        return $rc          # attach 模式下服务器归用户，不清理
    fi
    if [ "$KEEP" -eq 0 ]; then
        gt_log "收尾：清理测试服"
        gt_kill_test_server "${GT_PORT:-}"
    else
        gt_warn "--keep：测试服仍然活着。手动清理："
        gt_warn "  tmux -L $GT_TMUX_SOCKET kill-session -t $GT_SERVER_SESSION"
    fi
    return $rc
}
trap cleanup EXIT

# ---------------------------------------------------------------------------
# 0. 前置
# ---------------------------------------------------------------------------
gt_preflight
PROD_BEFORE="$(gt_prod_fingerprint)"
gt_log "生产实例状态（测试前）：$PROD_BEFORE"

# ---------------------------------------------------------------------------
# 0.5 LuaJIT 语法预检（快速失败，省得白等一次服务器启动）
# ---------------------------------------------------------------------------
if [ "$RUN_LUAJIT" -eq 1 ]; then
    if command -v luajit >/dev/null 2>&1; then
        gt_log "LuaJIT 语法预检：tools/gmod-test/harness/**.lua"
        lj_fail=0
        while IFS= read -r f; do
            if ! luajit -bl "$f" >/dev/null 2>&1; then
                gt_err "语法错误：$f"
                luajit -bl "$f" 2>&1 | head -3 | sed 's/^/    /'
                lj_fail=1
            fi
        done < <(find "$HERE/harness" -name '*.lua' | sort)

        if [ "$lj_fail" -ne 0 ]; then
            gt_die "LuaJIT 预检失败；先修语法再起服务器"
        fi
        gt_log "LuaJIT 预检通过"
    else
        gt_warn "未安装 luajit，跳过语法预检（见 AGENTS.md「LUA VALIDATION」）"
    fi
fi

# ---------------------------------------------------------------------------
# 1. 装 harness
# ---------------------------------------------------------------------------
"$HERE/install-testharness.sh" >/dev/null || gt_die "harness 安装失败"

# ---------------------------------------------------------------------------
# 1.5 --attach：附着到"已由用户在自己终端启动"的测试服
#   为什么需要这个模式：DSH 沙箱里 fork 出来的 srcds 会卡死在 SteamAPI_Init
#   （见 start-test-server.sh 头部说明），所以服务器由用户/沙箱外启动，
#   AI 侧只负责注入测试命令 + 读结果 + 截图。
# ---------------------------------------------------------------------------
if [ "$ATTACH" -eq 1 ]; then
    # 端口来源优先级：--port > 环境变量 GT_PORT > meta 文件 > 默认 27099
    if [ -n "$ATTACH_PORT" ]; then
        GT_PORT="$ATTACH_PORT"
    fi
    if [ -z "${GT_PORT:-}" ] && [ -f "$GT_META" ]; then
        GT_PORT=$(sed -n 's/^port=//p' "$GT_META" | head -1)
    fi
    GT_PORT="${GT_PORT:-27099}"
    GT_CLIENT_PORT="${GT_CLIENT_PORT:-$((GT_PORT + 10))}"
    GT_TV_PORT="${GT_TV_PORT:-$((GT_PORT + 20))}"

    # 日志：--port 显式指定时可能没有对应的测试服日志，允许缺省
    if [ -z "${LOGFILE:-}" ] && [ -f "$GT_META" ]; then
        LOGFILE=$(sed -n 's/^logfile=//p' "$GT_META" | head -1)
    fi
    LOGFILE="${LOGFILE:-$GT_RUN_DIR/server.log}"

    [ -n "$ATTACH_PASSWORD" ] && GT_RCON_PASSWORD="$ATTACH_PASSWORD"

    gt_log "--attach 模式：附着到端口 $GT_PORT"
    gt_log "日志：$LOGFILE（仅用于解析结果；文件不存在也能跑）"

    # ------------------------------------------------------------------
    # 就绪判据：RCON status 有响应
    #   这一步同时验证了「端口可连 + 密码正确 + 引擎主循环在跑」。
    # ------------------------------------------------------------------
    if ! gt_rcon_wait_ready 30; then
        gt_err "RCON 无响应（$GT_RCON_HOST:$GT_PORT）—— 服务器没起来，或还没初始化完。"
        gt_err "如果是你自己起的测试服，用 start-test-server.sh --status 复查；"
        gt_err "如果是别的端口，用 --port 指定。"
        exit 1
    fi
    gt_log "RCON status 有响应 ✅（服务器可用）"
    GT_RCON_OK=1

    # 没有日志文件时：结果只能从 RCON 拿（harness 也会把报告写到服务端 data/）
    if [ ! -f "$LOGFILE" ]; then
        gt_warn "没有日志文件 $LOGFILE；本次只靠服务端 data/zs_test_report.txt 取结果"
        REPORT_MODE="data"
    else
        REPORT_MODE="log"
    fi

    # ------------------------------------------------------------------
    # 结果来源：两路都试，data 报告是权威（不受 RCON 响应长度限制）
    #   A) 服务端 data/zs_test_report.txt —— harness 每次跑完整份写盘
    #   B) 服务器日志里的 [ZS-TEST] 行  —— 若这次触发的日志可见
    # ------------------------------------------------------------------
    DATA_REPORT="$GT_SRCDS_ROOT/garrysmod/data/zs_test_report.txt"
    DATA_BEFORE=0
    [ -f "$DATA_REPORT" ] && DATA_BEFORE=$(stat -c %Y "$DATA_REPORT" 2>/dev/null || echo 0)

    MARK_BEFORE=$(gt_log_lines "$LOGFILE" 2>/dev/null || echo 0)
    gt_log "触发前：data 报告 mtime=$DATA_BEFORE，日志行数=$MARK_BEFORE"

    # 触发测试：直接调 harness 的控制台命令（比依赖启动参数可靠）
    gt_log "触发测试套件（RCON: zs_test_now）…"
    if [ -n "$FILTER" ]; then
        gt_rcon "zs_test_gmfilter \"$FILTER\"" >/dev/null 2>&1 || true
    fi

    if ! gt_rcon "zs_test_now" >/dev/null 2>&1; then
        gt_err "zs_test_now 注入失败（harness 没加载？先跑 install-testharness.sh 并重启服务器）"
        exit 1
    fi

    # 等 harness 跑完：优先看 data 报告是否更新
    gt_log "等待测试完成（最多 ${GT_TIMEOUT_TEST}s）…"
    deadline=$(( $(date +%s) + GT_TIMEOUT_TEST ))
    found_done=0
    while [ "$(date +%s)" -lt "$deadline" ]; do
        if [ -f "$DATA_REPORT" ]; then
            NOW_MT=$(stat -c %Y "$DATA_REPORT" 2>/dev/null || echo 0)
            if [ "$NOW_MT" -gt "$DATA_BEFORE" ] && grep -qaF -- "[ZS-TEST] DONE" "$DATA_REPORT" 2>/dev/null; then
                found_done=1
                break
            fi
        fi
        if [ -f "$LOGFILE" ] && tail -n +"$((MARK_BEFORE + 1))" "$LOGFILE" 2>/dev/null | grep -qF -- "[ZS-TEST] DONE"; then
            found_done=1
            break
        fi
        sleep 1
    done

    if [ "$found_done" -ne 1 ]; then
        gt_err "测试未在 ${GT_TIMEOUT_TEST}s 内完成"
        [ -f "$DATA_REPORT" ] && { gt_err "data 报告尾部："; tail -5 "$DATA_REPORT" | sed 's/^/    /'; }
        exit 1
    fi

    # 优先用 data 报告（完整、不被截断），否则回落日志
    NEW=$(mktemp)
    if [ -f "$DATA_REPORT" ] && [ "$(stat -c %Y "$DATA_REPORT" 2>/dev/null || echo 0)" -gt "$DATA_BEFORE" ]; then
        cp "$DATA_REPORT" "$NEW"
        gt_log "结果来源：服务端 data/zs_test_report.txt ✅"
    elif [ -f "$LOGFILE" ]; then
        tail -n +"$((MARK_BEFORE + 1))" "$LOGFILE" > "$NEW"
        gt_log "结果来源：服务器日志"
    else
        gt_err "既没有 data 报告也没有日志，拿不到结果"
        rm -f "$NEW"
        exit 1
    fi

    PASS_COUNT=$(grep -ac '\[ZS-TEST\] PASS ' "$NEW" || true)
    FAIL_COUNT=$(grep -ac '\[ZS-TEST\] FAIL ' "$NEW" || true)
    SKIP_COUNT=$(grep -ac '\[ZS-TEST\] SKIP ' "$NEW" || true)
    INCLUDE_ERRORS=$(grep -ac "Couldn't include file" "$NEW" || true)
    DRIFT_ADDED=$(grep -a '\[ZS-TEST\] DRIFT-ADDED' "$NEW" | head -1 || true)
    DRIFT_REMOVED=$(grep -a '\[ZS-TEST\] DRIFT-REMOVED' "$NEW" | head -1 || true)

    echo
    gt_log "================ 测试结果 ================"
    grep -a '\[ZS-TEST\] \(PASS\|FAIL\|SKIP\|SUMMARY\|DRIFT\)' "$NEW" | sed 's/^/  /' || true
    echo

    : > "$REPORT"
    {
        echo "============================================================"
        echo " GMod 无头测试报告（--attach 模式）"
        echo " 时间   : $(date '+%Y-%m-%d %H:%M:%S %Z')"
        echo " 端口   : $GT_PORT"
        echo " 日志   : $LOGFILE"
        echo " 过滤器 : ${FILTER:-<无>}"
        echo "============================================================"
        echo
        grep -a '\[ZS-TEST\]' "$NEW" | sed 's/^/  /'
        echo
        echo "---- 汇总 ----"
        printf '  PASS=%s  FAIL=%s  SKIP=%s  include错误=%s\n' \
            "$PASS_COUNT" "$FAIL_COUNT" "$SKIP_COUNT" "$INCLUDE_ERRORS"
        [ -n "$DRIFT_ADDED" ] && echo "  ★ $DRIFT_ADDED"
        [ -n "$DRIFT_REMOVED" ] && echo "  ★ $DRIFT_REMOVED"
    } >> "$REPORT"

    rm -f "$NEW"

    # ------------------------------------------------------------------
    # total=0 必须判失败：一条断言都没跑，不能算通过（否则是假通过）
    # ------------------------------------------------------------------
    TOTAL_COUNT=$(grep -aoE '\[ZS-TEST\] SUMMARY total=[0-9]+' "$REPORT" | grep -oE '[0-9]+$' | tail -1)
    TOTAL_COUNT="${TOTAL_COUNT:-0}"

    if [ "$TOTAL_COUNT" -eq 0 ]; then
        gt_err "没有任何断言被执行（SUMMARY total=0）→ 判为失败"
        gt_err "常见原因：测试清单缺失（跑 tools/gmod-test/install-testharness.sh 或 gen-test-manifest.sh），"
        gt_err "          或 harness 未加载（需重启服务器让 addon 生效）。"
        gt_err "服务端报告尾部："
        tail -8 /home/viola/serverfiles/garrysmod/data/zs_test_report.txt 2>/dev/null | sed 's/^/    /'
        exit 1
    fi

    if [ "$FAIL_COUNT" -gt 0 ]; then
        gt_err "$FAIL_COUNT 条测试失败（共 $TOTAL_COUNT 条）："
        grep -a '\[ZS-TEST\] FAIL ' "$REPORT" | sed 's/^/    /'
        exit 1
    fi

    if [ -n "$DRIFT_ADDED" ] || [ -n "$DRIFT_REMOVED" ]; then
        gt_err "检测到 AddCSLuaFile 漂移（坑 1）：新增/删除了客户端文件但服务器没重启"
        [ -n "$DRIFT_ADDED" ] && gt_err "  $DRIFT_ADDED"
        [ -n "$DRIFT_REMOVED" ] && gt_err "  $DRIFT_REMOVED"
        exit 1
    fi

    if [ "$INCLUDE_ERRORS" -gt 0 ]; then
        gt_err "启动日志发现 include 错误"
        exit 1
    fi

    gt_log "✅ 全部通过（total=$TOTAL_COUNT PASS=$PASS_COUNT SKIP=$SKIP_COUNT）"
    gt_log "报告：$REPORT"
    exit 0
fi

# ---------------------------------------------------------------------------
# 2. 端口 + 起服
# ---------------------------------------------------------------------------
gt_pick_port
gt_log "选用端口：游戏 $GT_PORT / client $GT_CLIENT_PORT / tv $GT_TV_PORT"

# 兼容旧残留：先清一次同端口的孤儿（只针对该端口）
gt_kill_test_server "$GT_PORT"

# 参数走「生成的 Lua 配置文件」——命令行 +ConVar 在 srcds 里实测读不到（见 lib.sh 注释）
gt_write_harness_config "1" "1" "8" "$FILTER"

DATA_REPORT="$GT_SRCDS_ROOT/garrysmod/data/zs_test_report.txt"
DATA_BEFORE=0
[ -f "$DATA_REPORT" ] && DATA_BEFORE=$(stat -c %Y "$DATA_REPORT" 2>/dev/null || echo 0)

gt_start_server "$LOGFILE" \
    "+zs_test_run 1" \
    "+zs_test_quit 1" \
    "+zs_test_delay 8" \
    "+zs_test_gmfilter $FILTER"

# ---------------------------------------------------------------------------
# 3. 等启动完成
# ---------------------------------------------------------------------------
gt_log "等待服务器启动（最多 ${GT_TIMEOUT_BOOT}s）…"
gt_log "就绪判据：RCON status 有响应（服务端真的在跑主循环），而不是日志锚点。"
gt_log "提示：srcds 在 'Initializing Steam libraries' 之后会有长静默期（实测 1~3 分钟），属正常。"

# 后台进度心跳：让等待过程可见（否则看起来像卡死）
(
    hb_start=$(date +%s)
    while true; do
        sleep 15
        [ -f "$GT_PIDFILE" ] || break
        lines=$(wc -l < "$LOGFILE" 2>/dev/null || echo 0)
        age=$(( $(date +%s) - $(stat -c %Y "$LOGFILE" 2>/dev/null || echo $(date +%s)) ))
        last=$(tail -1 "$LOGFILE" 2>/dev/null | sed 's/\x1b\[[0-9;]*m//g' | cut -c1-90)
        printf '\033[90m[gmod-test +%3ds]\033[0m 日志 %s 行，静默 %ss │ %s\n' \
            "$(( $(date +%s) - hb_start ))" "$lines" "$age" "$last"
    done
) &
GT_HEARTBEAT_PID=$!

# ---------------------------------------------------------------------------
# 就绪判定：以 RCON 能否回应 status 为准
# ---------------------------------------------------------------------------
# [为什么不用日志锚点]
#   早先的实现等日志里出现 "[ZS-TEST] READY"。那个字符串由 harness 自己打印，
#   一旦 harness 没加载（或参数没生效），就永远等不到 —— 服务器明明起来了也判失败。
#   而 "Initializing Steam libraries" 之后引擎仍会继续输出，日志锚点不等于"服务可用"。
#
#   RCON 能回应 status 才是硬证据：它要求引擎主循环在跑、且 TCP 端口已 bind。
#   日志锚点保留为诊断信息，不再作为门禁。
if ! gt_rcon_wait_ready "$GT_TIMEOUT_BOOT"; then
    rc=$?
    gt_err "服务器未在 ${GT_TIMEOUT_BOOT}s 内就绪（RCON 无响应，rc=$rc）"
    gt_err "日志尾部："
    tail -60 "$LOGFILE" 2>/dev/null | sed 's/^/    /'
    EXIT_CODE=1
    exit $EXIT_CODE
fi

# harness 是否加载 = 诊断信息（不阻塞）
if grep -qaF -- "[ZS-TEST] HARNESS-LOADED" "$LOGFILE" 2>/dev/null; then
    gt_log "harness 已加载 ✅"
else
    gt_warn "日志里没有 [ZS-TEST] HARNESS-LOADED —— harness 可能未加载（先跑 install-testharness.sh）"
fi

kill "${GT_HEARTBEAT_PID:-0}" 2>/dev/null || true
gt_log "服务器就绪，开始跑测试"

if gt_rcon_ready 10; then
    gt_log "RCON 自检通过（${GT_RCON_HOST}:${GT_PORT}）"
    GT_RCON_OK=1
    # 空服默认 sv_hibernate_think 0 会暂停 CurTime 与 timer.Simple，确保 server.cfg 未关闭它。
    gt_rcon "sv_hibernate_think 1" >/dev/null 2>&1 || true
else
    gt_warn "RCON 不可用，本次运行无法回读控制台响应（注入会回落 FIFO）"
    GT_RCON_OK=0
fi

# ---------------------------------------------------------------------------
# 4. 等测试跑完（优先监测 data/zs_test_report.txt，避免 srcds stdout 块缓冲漏掉末尾 DONE）
# ---------------------------------------------------------------------------
gt_log "等待测试完成（最多 ${GT_TIMEOUT_TEST}s）…"

RESULT_FILE=""
deadline=$(( $(date +%s) + GT_TIMEOUT_TEST ))
while [ "$(date +%s)" -lt "$deadline" ]; do
    if [ -f "$DATA_REPORT" ]; then
        NOW_MT=$(stat -c %Y "$DATA_REPORT" 2>/dev/null || echo 0)
        if [ "$NOW_MT" -gt "$DATA_BEFORE" ] && grep -qaF -- "[ZS-TEST] DONE" "$DATA_REPORT" 2>/dev/null; then
            RESULT_FILE="$DATA_REPORT"
            break
        fi
    fi
    if [ -f "$LOGFILE" ] && grep -qF -- "[ZS-TEST] DONE" "$LOGFILE" 2>/dev/null; then
        RESULT_FILE="$LOGFILE"
        break
    fi
    if ! gt_test_alive; then
        if [ -f "$DATA_REPORT" ]; then
            NOW_MT=$(stat -c %Y "$DATA_REPORT" 2>/dev/null || echo 0)
            if [ "$NOW_MT" -gt "$DATA_BEFORE" ] && grep -qaF -- "[ZS-TEST] DONE" "$DATA_REPORT" 2>/dev/null; then
                RESULT_FILE="$DATA_REPORT"
                break
            fi
        fi
        gt_warn "测试实例已退出但未检测到 [ZS-TEST] DONE"
        break
    fi
    sleep 1
done

if [ -z "$RESULT_FILE" ]; then
    gt_err "测试未在 ${GT_TIMEOUT_TEST}s 内完成"
    gt_err "已产出的结果："
    grep -a '\[ZS-TEST\]' "$LOGFILE" | sed 's/^/    /' || true
    EXIT_CODE=1
    exit $EXIT_CODE
fi

if [ "$RESULT_FILE" = "$DATA_REPORT" ]; then
    gt_log "结果来源：服务端 data/zs_test_report.txt ✅"
else
    gt_log "结果来源：服务器日志"
fi

# ---------------------------------------------------------------------------
# 5. 解析结果
# ---------------------------------------------------------------------------
PASS_COUNT=$(grep -ac '\[ZS-TEST\] PASS ' "$RESULT_FILE" || true)
FAIL_COUNT=$(grep -ac '\[ZS-TEST\] FAIL ' "$RESULT_FILE" || true)
SKIP_COUNT=$(grep -ac '\[ZS-TEST\] SKIP ' "$RESULT_FILE" || true)

# ---------------------------------------------------------------------------
# 6. 启动日志里的 include 错误（坑 1 的核心断言）
#    这两类都只出现在客户端连接时；服务端日志里也可能出现（Lua 侧转发）。
# ---------------------------------------------------------------------------
INCLUDE_ERRORS=$(grep -ac "Couldn't include file" "$LOGFILE" || true)

# ---------------------------------------------------------------------------
# 7. 生成报告
# ---------------------------------------------------------------------------
{
    echo "============================================================"
    echo " GMod 无头测试报告"
    echo " 时间      : $(date '+%Y-%m-%d %H:%M:%S %Z')"
    echo " 地图      : $GT_MAP"
    echo " 端口      : $GT_PORT"
    echo " 过滤器    : ${FILTER:-<无>}"
    echo " 日志      : $LOGFILE"
    echo "============================================================"
    echo
    echo "---- 测试结果 ----"
    grep -a '\[ZS-TEST\]' "$RESULT_FILE" | sed 's/^/  /' || true
    echo
    echo "---- RCON 回读（服务器实际状态） ----"
    if [ "${GT_RCON_OK:-0}" -eq 1 ]; then
        gt_rcon "status" 2>/dev/null | sed 's/^/  /' || echo "  （status 无响应）"
    else
        echo "  （RCON 不可用，跳过）"
    fi
    echo
    echo "---- 启动日志 include 错误 ----"
    if [ "$INCLUDE_ERRORS" -eq 0 ]; then
        echo "  （无）✅"
    else
        grep -a "Couldn't include file" "$LOGFILE" | sort -u | sed 's/^/  /'
    fi
    echo
    echo "---- 汇总 ----"
    printf '  PASS=%s  FAIL=%s  SKIP=%s  include错误=%s\n' \
        "$PASS_COUNT" "$FAIL_COUNT" "$SKIP_COUNT" "$INCLUDE_ERRORS"
    printf '  生产实例（前）: %s\n' "$PROD_BEFORE"
    printf '  生产实例（后）: %s\n' "$PROD_AFTER"
    echo
    if [ "$EXIT_CODE" -eq 0 ]; then
        echo "  结论: ✅ 通过"
    else
        echo "  结论: ❌ 失败"
    fi
} > "$REPORT"

# 清理日志里的 ANSI / 控制字符，避免污染输出
sed -i 's/\x1b\[[0-9;]*m//g' "$REPORT" 2>/dev/null || true

# ---------------------------------------------------------------------------
# 8. 汇总 & 退出码
# ---------------------------------------------------------------------------
echo
gt_log "================ 测试结果 ================"
grep -a '\[ZS-TEST\] \(PASS\|FAIL\|SKIP\|SUMMARY\)' "$RESULT_FILE" | sed 's/^/  /' || true
echo

if [ "$INCLUDE_ERRORS" -gt 0 ]; then
    gt_err "启动日志发现 $INCLUDE_ERRORS 条 \"Couldn't include file\"："
    grep -a "Couldn't include file" "$LOGFILE" | sort -u | sed 's/^/    /'
    EXIT_CODE=1
fi

TOTAL_COUNT=$(grep -aoE '\[ZS-TEST\] SUMMARY total=[0-9]+' "$RESULT_FILE" | grep -oE '[0-9]+$' | tail -1)
TOTAL_COUNT="${TOTAL_COUNT:-0}"
if [ "$TOTAL_COUNT" -eq 0 ]; then
    gt_err "没有任何断言被执行（SUMMARY total=0）→ 判为失败"
    gt_err "常见原因：测试清单缺失，或 harness 未加载。先跑 install-testharness.sh。"
    EXIT_CODE=1
fi

if [ "$FAIL_COUNT" -gt 0 ]; then
    gt_err "$FAIL_COUNT 条测试失败："
    grep -a '\[ZS-TEST\] FAIL ' "$RESULT_FILE" | sed 's/^/    /'
    EXIT_CODE=1
fi

# ---------------------------------------------------------------------------
# 9. 断言没有影响生产实例
# ---------------------------------------------------------------------------
PROD_AFTER="$(gt_prod_fingerprint)"
if [ "$PROD_BEFORE" != "$PROD_AFTER" ]; then
    gt_err "生产实例状态发生了变化！前：$PROD_BEFORE  后：$PROD_AFTER"
    EXIT_CODE=1
else
    gt_log "生产实例未受影响（$PROD_AFTER）"
fi

echo
if [ "$EXIT_CODE" -eq 0 ]; then
    gt_log "✅ 全部通过（total=$TOTAL_COUNT PASS=$PASS_COUNT SKIP=$SKIP_COUNT）"
else
    gt_err "❌ 存在失败（PASS=$PASS_COUNT FAIL=$FAIL_COUNT include错误=$INCLUDE_ERRORS）"
fi
gt_log "报告：$REPORT"

if [ "$VERBOSE" -eq 1 ]; then
    echo
    gt_log "---- 服务器日志尾部 ----"
    tail -80 "$LOGFILE"
fi

exit $EXIT_CODE
