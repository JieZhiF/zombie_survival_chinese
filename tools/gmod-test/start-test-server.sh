#!/usr/bin/env bash
# ============================================================================
# tools/gmod-test/start-test-server.sh — 启动一个隔离的 GMod 测试服（人工终端跑）
# ============================================================================
# [启动后端与沙箱]
#   旧版本写着「沙箱内 fork 的 srcds 必然卡死在 SteamAPI_Init」——该结论已被
#   2026-09-20 的实测推翻（见 AGENTS.md 坑 9：LinuxGSM 正常路径可用）。
#   本脚本通过 lib.sh 的后端抽象起服：
#     * tmux 可用 → tmux 后端；
#     * 沙箱拒绝 tmux fork → 自动回落 setsid 后端（默认）；
#     * 仍起不来时，AI 侧可改走 `run-headless.sh --attach` / `visual-check.sh --attach`。
#   需要写 addons/ 与 /mnt/d 时要有 danger-full-access。
#   test-all.sh 会自动调用本脚本并在结束后 `--stop`（不会碰生产实例）。
#
# [这个脚本做什么]
#   1. 装 harness（把仓库里的测试套件同步进 addons）
#   2. 生成 harness 配置（参数走配置文件——实测 srcds 的 Lua 读不到 +参数）
#   3. 在独立 tmux socket/session 里拉起测试服，端口 27099 / 27109 / 27119
#   4. 等就绪，打印后续可用的命令
#
# [绝不做什么]
#   * 不碰 tmux socket `gmodserver-e65b19c2` / session `gmodserver`
#   * 不用 `pkill -f srcds`（会误杀生产，TASK 坑 2）
#   * 不改用户的生产配置
#
# [用法]
#   ./tools/gmod-test/start-test-server.sh              # 起服（不自动跑测试）
#   ./tools/gmod-test/start-test-server.sh --autorun    # 起服并立刻跑一遍测试后自动退出
#   ./tools/gmod-test/start-test-server.sh --stop       # 停掉测试服
#   ./tools/gmod-test/start-test-server.sh --status     # 看状态
#
# [起好之后]
#   AI 侧（DSH 里）执行：
#     ./tools/gmod-test/run-headless.sh --attach            # 跑 L2 逻辑测试，拿退出码
#     ./tools/gmod-test/visual-check.sh --attach            # 跑 L3 视觉验证 + 断言 + 截图
#   通常不用手动起：`test-all.sh` 会自动完成「起服 → 跑 → 停」。
# ============================================================================

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "$HERE/lib.sh"

MODE="serve"     # serve | autorun | stop | status

while [ $# -gt 0 ]; do
    case "$1" in
        --autorun) MODE="autorun"; shift ;;
        --stop)    MODE="stop";    shift ;;
        --status)  MODE="status";  shift ;;
        -h|--help) sed -n '2,40p' "$0"; exit 0 ;;
        *) gt_die "未知参数：$1（--help 看用法）" ;;
    esac
done

LOGFILE="$GT_RUN_DIR/server.log"

# ---------------------------------------------------------------------------
# --stop / --status
# ---------------------------------------------------------------------------
if [ "$MODE" = "stop" ]; then
    # 端口从 meta 里读回，避免杀掉别的端口
    port=""
    [ -f "$GT_META" ] && port=$(sed -n 's/^port=//p' "$GT_META" | head -1)
    gt_log "停止测试服（端口 ${port:-未知}）"
    gt_kill_test_server "$port"
    gt_log "已停止。生产实例（27088）未被触碰。"
    exit 0
fi

if [ "$MODE" = "status" ]; then
    if [ -f "$GT_META" ]; then
        gt_log "测试服元信息："
        sed 's/^/    /' "$GT_META"
    else
        gt_warn "没有 $GT_META（测试服可能没起过）"
    fi

    if [ -n "${GT_RCON_PASSWORD:-}" ] && [ -f "$GT_META" ]; then
        p=$(sed -n 's/^port=//p' "$GT_META" | head -1)
        if [ -n "$p" ] && python3 "$GT_RCON" --port "$p" --password "$GT_RCON_PASSWORD" \
                --timeout 6 >/dev/null 2>&1; then
            gt_log "RCON 可用（端口 $p）"
            python3 "$GT_RCON" --port "$p" --password "$GT_RCON_PASSWORD" --timeout 8 status 2>&1 | sed 's/^/    /'
        else
            gt_warn "RCON 不可用（端口 ${p:-?}）—— 服务器没起来或还在启动中"
        fi
    fi
    exit 0
fi

# ---------------------------------------------------------------------------
# 起服
# ---------------------------------------------------------------------------
gt_preflight

gt_log "==================== 启动隔离测试服 ===================="
gt_log "生产实例（27088）不会被触碰。"
echo

# 1. 装 harness
"$HERE/install-testharness.sh" | sed 's/^/  /'

# 2. 清掉上一轮同端口的残留（只针对测试端口段）
#    ⚠ 必须在 gt_write_harness_config 之前：gt_kill_test_server 会把上一轮的
#    配置文件删掉，先写后清会导致新写的配置被删（2026-11-02 实测，autorun 失效）。
gt_pick_port
gt_kill_test_server "$GT_PORT"

# 3. 生成配置（此时才不会被清理逻辑误删）
if [ "$MODE" = "autorun" ]; then
    gt_write_harness_config "1" "1" "8" ""
else
    gt_write_harness_config "0" "0" "0" ""
fi

# 4. 起服
gt_start_server "$LOGFILE"

# 5. 等就绪
echo
gt_log "等待服务器启动（最多 ${GT_TIMEOUT_BOOT:-300}s）…"
gt_log "注意：'Initializing Steam libraries' 之后会有长静默期，属正常。"

# ---------------------------------------------------------------------------
# 就绪判据：RCON 能否回应 status（服务端真的在跑主循环）
#   不用日志锚点：那要求 harness 自己打印，harness 没加载时会假失败。
#   "Initializing Steam libraries" 之后引擎仍会继续输出，不等于服务可用。
# ---------------------------------------------------------------------------
if gt_rcon_wait_ready "${GT_TIMEOUT_BOOT:-600}"; then
    gt_log "RCON 就绪 ✅（服务器可用）"
else
    gt_err "RCON 在 ${GT_TIMEOUT_BOOT:-600}s 内无响应；日志尾部："
    tail -30 "$LOGFILE" | sed 's/^/    /'
    exit 1
fi

# harness 加载状态 = 诊断信息（不阻塞）
if grep -qaF -- "[ZS-TEST] HARNESS-LOADED" "$LOGFILE" 2>/dev/null; then
    gt_log "harness 已加载 ✅"
else
    gt_warn "日志里没有 [ZS-TEST] HARNESS-LOADED —— harness 可能未加载（先跑 install-testharness.sh）"
fi

gt_log "日志：$LOGFILE"
gt_log "元信息：$GT_META"
echo
gt_log "==================== 后续命令 ===================="
cat <<'EOF'

  在 DSH 里（AI 侧）执行：

    tools/gmod-test/run-headless.sh --attach      # L2 逻辑测试 + 退出码
    tools/gmod-test/visual-check.sh --attach      # L3 视觉验证 + 截图

  或手动触发一次测试（RCON）：

    python3 tools/gmod-test/rcon.py --port 27099 --password <同 cfg> "zs_test_now"

  停服：

    tools/gmod-test/start-test-server.sh --stop

EOF

if [ "$MODE" = "autorun" ]; then
    gt_log "--autorun：测试跑完会自动 quit，跑完服务器就没了。"
fi
