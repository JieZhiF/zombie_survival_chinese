#!/usr/bin/env bash
# ============================================================================
# tools/gmod-test/visual-check.sh — L3：拉起 Windows GMod 客户端 → 连入 →
#                                        打开 !debugmenu → 截图 → 落到工作区
# ============================================================================
# [用法]
#   tools/gmod-test/visual-check.sh --attach              # 附着到已起的测试服（常用）
#   tools/gmod-test/visual-check.sh --attach --no-menu    # 不开菜单，只验证链路能出图
#   tools/gmod-test/visual-check.sh --port 27088          # 指向任意在跑的服
#   tools/gmod-test/visual-check.sh --attach --connect 192.168.1.213:27099
#   tools/gmod-test/visual-check.sh --attach --no-strict   # 只出图，不用断言卡退出码
#
#   GT_PORT=27099 tools/gmod-test/visual-check.sh --attach
#
# [流程]
#   1. 校验 RCON 可用（就绪判据 = status 有内容，不是「认证通过」）
#   2. 记下 zs_debugmenu_access 原值 → 置 1（让测试客户端能拿到服务端调试项快照）
#   3. 把客户端驱动脚本放到客户端 data/（不是 autorun —— 见下）
#   4. 杀掉已有 gmod.exe → 用 +connect <WSL 局域网 IP>:<端口> 起一个干净客户端
#   5. 轮询服务端 status 直到有 1 个真人玩家
#   6. 经 RCON 注入驱动脚本 → 客户端自跑：开菜单 → 等布局稳定 → 写完成标记
#   7. 等完成标记「发生变化」（不是「存在」—— 防上一轮的陈旧标记造成假通过）
#   8. PowerShell 按窗口截图 → 拷到 tools/gmod-test/out/
#   9. 还原 zs_debugmenu_access
#
# [为什么客户端脚本走 SendLua 而不是 lua/autorun/client]
#   2026-09-20 实测：客户端 `lua/autorun/` 里的文件**不会被枚举更不会被执行**
#   （3 个位置 × 4 次冷启动，含 `sv_allowcslua 1` 与 `-allowcslua`），
#   客户端内部自问自答给出的证据是 file.Read 成功但 file.Exists=false、
#   file.Find 里看不到新文件。详见 lib.sh 顶部注释。
#   可用的通道是：RCON → lua_run → player.GetHumans()[1]:SendLua(...)，
#   实测在 sv_allowcslua=0（生产默认）下同样可用。
#
# [写 /mnt/d 会触发沙箱升级] 属正常，见 TASK 文档 §7.6；附理由即可。
# ============================================================================

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "$HERE/lib.sh"

# ---------------------------------------------------------------------------
# 参数
# ---------------------------------------------------------------------------
ATTACH=0
OPEN_MENU=1
KEEP_CLIENT=1
WAIT_CLIENT=240
WAIT_SHOT=120
GAME_MODE=""          # 空 = 不指定，用服务器当前模式
CONNECT_TARGET=""     # 空 = 自动用 WSL 局域网 IP
ACCESS_ORIG=""        # zs_debugmenu_access 原值，收尾还原
ACCESS_SET=0          # 是否真的改过（trap 据此决定要不要还原）
STRICT=1              # 客户端断言失败 → 退出码 1（--no-strict 关掉）
VIS_JSON="$GT_OUT_DIR/last-visual.json"
VIS_START=$(date +%s%N)
VIS_START_ISO=$(date -Is)
VIS_STATUS=""
VIS_DETAIL=""
VIS_PASS=0
VIS_FAIL=0
VIS_WARN=0
VIS_SHOT=""
VIS_FIRED=0
CONSOLE_INCLUDE=0

while [ $# -gt 0 ]; do
    case "$1" in
        --attach)      ATTACH=1; shift ;;
        --no-menu)     OPEN_MENU=0; shift ;;
        --no-strict)   STRICT=0; shift ;;
        --close-after) KEEP_CLIENT=0; shift ;;
        --port)        GT_PORT="${2:-}"; shift 2 ;;
        --password)    GT_RCON_PASSWORD="${2:-}"; shift 2 ;;
        --connect)     CONNECT_TARGET="${2:-}"; shift 2 ;;
        --wait-client) WAIT_CLIENT="${2:-240}"; shift 2 ;;
        --wait-shot)   WAIT_SHOT="${2:-120}"; shift 2 ;;
        --gamemode)    GAME_MODE="${2:-}"; shift 2 ;;
        -h|--help)     sed -n '2,32p' "$0"; exit 0 ;;
        *) gt_die "未知参数：$1（--help 看用法）" ;;
    esac
done

SHOT_DIR="$(gt_out_day)/visual"
mkdir -p "$SHOT_DIR"
SHOT_OUT="$SHOT_DIR/debugmenu-$(gt_stamp).png"
DONE_MARKER="$GT_CLIENT_DATA_DIR/zs_ai_shot_done.txt"

# 收尾必须无条件执行：原来只在「全部成功」的路径末尾还原 zs_debugmenu_access，
# 中途 exit（连不上/注入失败/断言失败）会把权限留在 1 —— 这是真实的状态泄漏。
finalize_visual() {
    local rc=$?

    if [ "$ACCESS_SET" -eq 1 ] && [ -n "$ACCESS_ORIG" ]; then
        gt_rcon "zs_debugmenu_access $ACCESS_ORIG" >/dev/null 2>&1 \
            && gt_log "已还原 zs_debugmenu_access=$ACCESS_ORIG" \
            || gt_warn "还原 zs_debugmenu_access 失败（请手动设回 $ACCESS_ORIG）"
        ACCESS_SET=0
    fi

    if [ "$KEEP_CLIENT" -eq 0 ]; then
        gt_log "--close-after：关闭客户端"
        gt_client_shutdown
    fi

    # JSON 报告：即使中途失败也要留下结构化结论（AI 读这个，不读 stdout）
    if command -v python3 >/dev/null 2>&1 && [ -f "$HERE/gt_report.py" ]; then
        local status="$VIS_STATUS"
        [ -z "$status" ] && { [ "$rc" -eq 0 ] && status="pass" || status="fail"; }
        local dur
        dur=$(awk -v a="$VIS_START" -v b="$(date +%s%N)" 'BEGIN { printf "%.3f", (b-a)/1000000000 }')
        python3 "$HERE/gt_report.py" init --file "$VIS_JSON" --kind visual \
            --started "$VIS_START_ISO" \
            --meta port="$GT_PORT" --meta connect="${CONNECT_TARGET:-}" >/dev/null 2>&1 || true
        python3 "$HERE/gt_report.py" add --file "$VIS_JSON" --name visual --status "$status" \
            --pass "$VIS_PASS" --fail "$VIS_FAIL" --warn "$VIS_WARN" \
            --duration "$dur" --log "$GT_CLIENT_DATA_DIR/zs_ai_visual_log.txt" \
            --detail "${VIS_DETAIL:-$status}" \
            --extra screenshot="$VIS_SHOT" >/dev/null 2>&1 || true
        python3 "$HERE/gt_report.py" finish --file "$VIS_JSON" >/dev/null 2>&1 || true
    fi

    if [ "$rc" -ne 0 ]; then exit "$rc"; fi
}
trap finalize_visual EXIT

gt_log "==================== L3 视觉验证 ===================="

# 输出目录不可写就别往下走了：截图和报告最后都会静默消失，看起来像「跑完了没产物」
gt_require_writable "$SHOT_DIR" "L3 截图落盘" || exit 2

# ---------------------------------------------------------------------------
# 1. 服务器侧就绪
# ---------------------------------------------------------------------------
if [ "$ATTACH" -eq 1 ] && [ -f "$GT_META" ]; then
    GT_PORT=$(sed -n 's/^port=//p' "$GT_META" | head -1)
    LOGFILE=$(sed -n 's/^logfile=//p' "$GT_META" | head -1)
fi
GT_PORT="${GT_PORT:-27099}"
LOGFILE="${LOGFILE:-$GT_RUN_DIR/server.log}"

if ! gt_rcon_status_ok 15; then
    gt_err "RCON 连不上或 status 无响应（$GT_RCON_HOST:$GT_PORT）。"
    gt_err "服务器需要先起好："
    gt_err "    cd /home/viola && ./gmodserver start          # 主服（27088）"
    gt_err "    tools/gmod-test/start-test-server.sh          # 隔离测试服（27099+）"
    exit 1
fi
gt_log "RCON 就绪（端口 $GT_PORT）"

# 连入地址：WSL 局域网 IP（**不能用 127.0.0.1** —— 实测连不上，会一直 Retrying）
if [ -z "$CONNECT_TARGET" ]; then
    WSL_IP=$(gt_wsl_ip)
    [ -n "$WSL_IP" ] || gt_die "拿不到 WSL 局域网 IP（hostname -I 为空）"
    CONNECT_TARGET="$WSL_IP:$GT_PORT"
fi
gt_log "客户端连入地址：$CONNECT_TARGET"

# ---------------------------------------------------------------------------
# 2. 调试菜单权限（记原值，收尾还原）
# ---------------------------------------------------------------------------
if [ "$OPEN_MENU" -eq 1 ]; then
    ACCESS_ORIG=$(gt_rcon "zs_debugmenu_access" 2>/dev/null \
        | sed -n 's/^"zs_debugmenu_access" *= *"\([0-9]*\)".*/\1/p' | head -1)
    [ -n "$ACCESS_ORIG" ] || ACCESS_ORIG="0"

    if gt_rcon "zs_debugmenu_access 1" >/dev/null 2>&1; then
        ACCESS_SET=1
        gt_log "已设 zs_debugmenu_access=1（原值 $ACCESS_ORIG，收尾还原）"
    else
        gt_warn "设置 zs_debugmenu_access 失败"
    fi
fi

# ---------------------------------------------------------------------------
# 3. 客户端脚本就位
# ---------------------------------------------------------------------------
gt_log "客户端驱动脚本 → $GT_CLIENT_DATA_DIR/$GT_CLIENT_DRIVER"

gt_client_check || exit 1
cp "$HERE/client-autotest.lua" "$GT_CLIENT_DATA_DIR/$GT_CLIENT_DRIVER" || {
    gt_err "拷贝客户端脚本失败（沙箱限制？需要 danger-full-access 升级）"
    exit 1
}
gt_log "已安装（$(wc -c < "$GT_CLIENT_DATA_DIR/$GT_CLIENT_DRIVER") 字节）"

# ---------------------------------------------------------------------------
# 4. 记下完成标记的「当前签名」—— 后面要等它变化，而不是等它存在
# ---------------------------------------------------------------------------
marker_sig() {
    if [ -f "$DONE_MARKER" ]; then
        printf '%s|%s' "$(stat -c %s "$DONE_MARKER" 2>/dev/null)" \
                       "$(stat -c %Y "$DONE_MARKER" 2>/dev/null)"
    else
        printf 'absent'
    fi
}
SIG_BEFORE=$(marker_sig)
gt_log "完成标记注入前签名：$SIG_BEFORE"

# ---------------------------------------------------------------------------
# 5. 拉起客户端
# ---------------------------------------------------------------------------
GT_CLIENT_EXTRA=""
[ -n "$GAME_MODE" ] && GT_CLIENT_EXTRA="+gamemode $GAME_MODE"
gt_client_launch "$CONNECT_TARGET" $GT_CLIENT_EXTRA

gt_log "等待客户端连入（最多 ${WAIT_CLIENT}s）…"
if gt_client_wait_connect "$WAIT_CLIENT"; then
    gt_log "客户端已连入 ✅（humans=$(gt_client_humans)）"
else
    gt_err "在 ${WAIT_CLIENT}s 内没有真人玩家连入。"
    gt_err "排查：① 客户端是否真的起来了（tasklist | grep gmod）"
    gt_err "      ② 连入地址是否为 WSL 局域网 IP（$CONNECT_TARGET），不是 127.0.0.1"
    gt_err "      ③ 客户端 console.log 里的 'Retrying' 行"
    exit 1
fi

# ---------------------------------------------------------------------------
# 6. 注入驱动脚本
# ---------------------------------------------------------------------------
if [ "$OPEN_MENU" -eq 1 ]; then
    # 让客户端先进地图、LocalPlayer 有效（驱动自身还会再等 zs_aiv_wait 秒）
    sleep 6
    if ! gt_client_run_script "$HERE/client-autotest.lua" "$GT_CLIENT_DRIVER"; then
        gt_err "驱动脚本注入失败"
        exit 1
    fi

    gt_log "等待客户端写完完成标记（最多 ${WAIT_SHOT}s）…"
    deadline=$(( $(date +%s) + WAIT_SHOT ))
    fired=0
    while [ "$(date +%s)" -lt "$deadline" ]; do
        # 判据必须是「**存在**且与注入前不同」。
        # 只比「不同」会踩坑：驱动在 Arm() 开头会 file.Delete 掉陈旧标记，
        # 签名从 "<旧内容>" 变成 "absent"，会被误判成"流程完成"——
        # 实测因此提前约 7 秒截图，拍到的是还没开菜单的画面。
        if [ -f "$DONE_MARKER" ] && [ "$(marker_sig)" != "$SIG_BEFORE" ]; then
            fired=1
            break
        fi
        sleep 2
    done

    # 标记是在「开菜单 + 等布局稳定 + jpeg」之后才写的，再给 2 秒余量最稳
    [ "$fired" -eq 1 ] && sleep 2

    if [ "$fired" -eq 1 ]; then
        gt_log "客户端流程完成 ✅（标记：$(cat "$DONE_MARKER" 2>/dev/null | tr -d '\n')）"
    else
        gt_warn "没等到完成标记变化 —— 客户端可能没跑起来，仍尝试截图"
    fi

    # 客户端侧进度日志（驱动每一步都写一行）
    CLIENT_LOG="$GT_CLIENT_DATA_DIR/zs_ai_visual_log.txt"
    if [ -f "$CLIENT_LOG" ]; then
        gt_log "客户端进度日志："
        sed 's/^/    /' "$CLIENT_LOG"
    else
        gt_warn "客户端没写进度日志 —— SendLua 注入是否被拒？看上面的 RCON 回显"
    fi

    # 客户端 console.log 里的 include 报错 —— 坑 1 的客户端侧权威证据
    CLIENT_CONSOLE="$GT_GMOD_DIR/garrysmod/console.log"
    if [ -f "$CLIENT_CONSOLE" ]; then
        n=$(grep -ac "Couldn't include file" "$CLIENT_CONSOLE" 2>/dev/null || true)
        CONSOLE_INCLUDE="${n:-0}"
        if [ "${n:-0}" -gt 0 ]; then
            gt_err "★ 客户端 console.log 里有 $n 条 \"Couldn't include file\"（坑 1 复现）："
            grep -a "Couldn't include file" "$CLIENT_CONSOLE" | sort -u | sed 's/^/    /'
        else
            gt_log "客户端 console.log 无 include 报错 ✅"
        fi
    fi
else
    gt_log "--no-menu：跳过菜单，等 10s 让画面稳定"
    sleep 10
fi

# ---------------------------------------------------------------------------
# 7. 截图
# ---------------------------------------------------------------------------
gt_log "截图（PowerShell，按 gmod 窗口抓）…"
gt_shot "$SHOT_OUT" gmod || exit 1
VIS_SHOT="$SHOT_OUT"

# ---------------------------------------------------------------------------
# 8. 客户端断言判定（不再只凭「有截图」就算通过）
#    [CHECK] 行来自 client-autotest.lua；SUMMARY fail>0 或流程没跑完 → 失败。
# ---------------------------------------------------------------------------
PROBLEMS=""
if [ "$OPEN_MENU" -eq 1 ]; then
    CLIENT_LOG="${GT_CLIENT_DATA_DIR}/zs_ai_visual_log.txt"
    VIS_FIRED="${fired:-0}"

    if [ -f "$CLIENT_LOG" ]; then
        VIS_PASS=$(grep -ac '\[CHECK\] PASS ' "$CLIENT_LOG" || true)
        VIS_FAIL=$(grep -ac '\[CHECK\] FAIL ' "$CLIENT_LOG" || true)
        VIS_WARN=$(grep -ac '\[CHECK\] WARN ' "$CLIENT_LOG" || true)
    else
        PROBLEMS="$PROBLEMS；客户端没有进度日志（注入失败？）"
    fi

    if [ "$VIS_FIRED" -ne 1 ]; then
        PROBLEMS="$PROBLEMS；客户端流程没有写完成标记"
    fi
    if [ -f "$CLIENT_LOG" ] && ! grep -qaF -- "[CHECK] SUMMARY" "$CLIENT_LOG"; then
        PROBLEMS="$PROBLEMS；没有 [CHECK] SUMMARY（流程未跑完）"
    fi
    if [ "${VIS_FAIL:-0}" -gt 0 ]; then
        PROBLEMS="$PROBLEMS；$VIS_FAIL 条客户端断言失败"
        grep -a '\[CHECK\] FAIL ' "$CLIENT_LOG" | sed 's/^/    /' >&2 || true
    fi
    if [ "${CONSOLE_INCLUDE:-0}" -gt 0 ]; then
        PROBLEMS="$PROBLEMS；客户端 console.log 有 $CONSOLE_INCLUDE 条 include 报错（坑 1）"
    fi

    if [ -n "$PROBLEMS" ]; then
        VIS_STATUS="fail"
        VIS_DETAIL="${PROBLEMS#；}"
        if [ "$STRICT" -eq 1 ]; then
            gt_err "L3 断言失败：$VIS_DETAIL"
            exit 1
        fi
        gt_warn "L3 断言失败（--no-strict，仅告警）：$VIS_DETAIL"
    else
        VIS_STATUS="pass"
        VIS_DETAIL="checks pass=$VIS_PASS warn=$VIS_WARN；menu 已显示"
        gt_log "客户端断言全部通过 ✅（pass=$VIS_PASS warn=$VIS_WARN）"
    fi
else
    VIS_STATUS="pass"
    VIS_DETAIL="--no-menu：只验证截图链路"
fi

gt_log "==================== 完成 ===================="
gt_log "截图：$SHOT_OUT"
echo
echo "下一步（AI 侧）：read_image(\"$SHOT_OUT\")"
echo
exit 0
