#!/usr/bin/env bash
# ============================================================================
# tools/gmod-test/lib.sh — GMod 自动化测试公共函数库
# ============================================================================
# 被 run-headless.sh / visual-check.sh 以 `source` 方式加载。
#
# [设计约束 — 来自 TASK-AI-GMOD-AUTOTEST.md §7]
#   1. 绝不碰用户的 tmux socket `gmodserver-e65b19c2` / session `gmodserver`；
#   2. 绝不 `pkill -f srcds`（会误杀生产实例，坑 2）；
#   3. 测试实例用独立端口段（27099+）+ 独立进程组 + 独立日志文件。
#
# [启动后端：为什么默认不是 tmux]
#   task 文档建议用 tmux 拉起测试服，但**实测在 DSH 沙箱里 tmux 起不来**：
#       $ tmux -L probe new-session -d -s x 'sleep 30'
#       create window failed: fork failed: Permission denied
#   tmux server 在 fork 出 pane 进程时被沙箱拒绝，而 setsid / nohup / 后台作业
#   都正常（均已实测）。
#
#   因此本库把「启动后端」抽象成两层，对外接口一致，调用方无感：
#     * setsid（默认）：setsid + nohup 拉起，PID 落文件，
#       控制台命令通过 FIFO 注入（等效 tmux send-keys）。
#     * tmux（可选）：在沙箱外（真实用户环境）可用。
#     * auto：先探测 tmux，能用就用，否则回落 setsid。
# ============================================================================

set -uo pipefail

# ---------------------------------------------------------------------------
# 路径常量
# ---------------------------------------------------------------------------
GT_SRCDS_ROOT="${GT_SRCDS_ROOT:-/home/viola/gmod/serverfiles}"
GT_ADDON_DIR="${GT_ADDON_DIR:-$GT_SRCDS_ROOT/garrysmod/addons/zombie_survival_modified_edition}"
GT_OUT_DIR="${GT_OUT_DIR:-$GT_ADDON_DIR/tools/gmod-test/out}"
GT_RUN_DIR="${GT_RUN_DIR:-/tmp/zs-gmod-test}"

# 结果目录按「日期 / 项目 / 时间戳」分桶，避免 out/ 顶层堆满文件：
#   out/<YYYY-MM-DD>/<项目>/<时间戳>/{report.json,logs/}
# 稳定入口（last-run.json / latest）仍放在 out/ 顶层，方便工具与 AI 读取。
gt_out_day() { printf '%s/%s' "$GT_OUT_DIR" "$(date +%Y-%m-%d)"; }
gt_stamp()   { date +%Y%m%d-%H%M%S; }

# 测试实例的隔离命名空间（tmux 后端用；setsid 后端只用 RUN_DIR 里的文件）
GT_TMUX_SOCKET="zs-gmod-test"
GT_SERVER_SESSION="zstest"

# 生产实例（只读观察用，绝不干预）
GT_PROD_SOCKET="gmodserver-e65b19c2"
GT_PROD_SESSION="gmodserver"
GT_PROD_PORT=27088

# 测试端口段：从 27099 起，避开生产 27078/27088/27093
GT_PORT_BASE="${GT_PORT_BASE:-27099}"

GT_MAP="${GT_MAP:-zs_cliffside_v2}"

# 后端选择：auto | setsid | tmux
GT_BACKEND="${GT_BACKEND:-auto}"

GT_MARK_READY="[ZS-TEST] READY"
GT_MARK_DONE="[ZS-TEST] DONE"

# ---------------------------------------------------------------------------
# RCON
# ---------------------------------------------------------------------------
# GMod 专用服务器没有可用的 stdout 控制台回显（实测：带 -console + 重定向也读不到
# `echo` 的输出）。所以「注入命令」和「回读响应」都走 RCON。
# 密码来源优先级：环境变量 > gmodserver.cfg 里的 rcon_password
GT_RCON_PASSWORD="${GT_RCON_PASSWORD:-}"
if [ -z "$GT_RCON_PASSWORD" ] && [ -f "$GT_SRCDS_ROOT/garrysmod/cfg/gmodserver.cfg" ]; then
    GT_RCON_PASSWORD=$(sed -n 's/^[[:space:]]*rcon_password[[:space:]]*"\(.*\)".*/\1/p' \
        "$GT_SRCDS_ROOT/garrysmod/cfg/gmodserver.cfg" | head -1)
fi
GT_RCON_HOST="${GT_RCON_HOST:-127.0.0.1}"
GT_RCON="${GT_RCON:-$GT_ADDON_DIR/tools/gmod-test/rcon.py}"

mkdir -p "$GT_RUN_DIR" "$GT_OUT_DIR"

GT_PIDFILE="$GT_RUN_DIR/server.pid"
GT_FIFO="$GT_RUN_DIR/server.fifo"
GT_META="$GT_RUN_DIR/server.meta"

# ---------------------------------------------------------------------------
# 日志
# ---------------------------------------------------------------------------
gt_log()  { printf '\033[36m[gmod-test]\033[0m %s\n' "$*"; }
gt_warn() { printf '\033[33m[gmod-test]\033[0m %s\n' "$*" >&2; }
gt_err()  { printf '\033[31m[gmod-test]\033[0m %s\n' "$*" >&2; }
gt_die()  { gt_err "$*"; exit 1; }

# ---------------------------------------------------------------------------
# 写权限自检（检测前先看路）
# ---------------------------------------------------------------------------
# 背景：测试报告由 srcds 写进 <srcds>/garrysmod/data/；该目录不可写时
# file.Write 静默失败，run-headless 等到超时也拿不到 DONE，看起来像「测试卡住」。
# 同样，out/ 不可写会让报告丢失、addons/ 不可写会让 harness 安装失败。
# 统一在这里变成明确报错，退出码 2（环境未就绪，不等于代码失败）。
gt_require_writable() {
    local path="$1" why="$2"
    if [ ! -d "$path" ]; then
        gt_err "缺少目录：$path（$why）"
        return 2
    fi
    local probe="$path/.gt_write_probe.$$"
    if ! ( : > "$probe" ) 2>/dev/null; then
        gt_err "目录不可写：$path（$why）"
        # 这台机器上十有八九是 DSH 沙箱拦的，不是权限位：曾经用 ls 看到 755、
        # 也用 root 试过，都改不动 —— 沙箱在 syscall 层就拒了，chmod 白改。
        gt_err "  修法：用 danger-full-access 提权重跑（默认 workspace-write 只允许写 addons/）"
        gt_err "        确认真是权限位问题再 chmod：ls -ld '$path'"
        return 2
    fi
    rm -f -- "$probe" 2>/dev/null
    return 0
}

gt_check_env_writable() {
    local rc=0
    gt_require_writable "$GT_OUT_DIR" "测试结果与日志输出" || rc=2
    gt_require_writable "$GT_SRCDS_ROOT/garrysmod/data" "harness 报告 zs_test_report.txt" || rc=2
    gt_require_writable "$GT_SRCDS_ROOT/garrysmod/addons" "安装 / 覆盖测试 harness" || rc=2
    return "$rc"
}

# ---------------------------------------------------------------------------
# 前置检查
# ---------------------------------------------------------------------------
gt_preflight() {
    [ -x "$GT_SRCDS_ROOT/srcds_run_x64" ] \
        || gt_die "找不到可执行文件 $GT_SRCDS_ROOT/srcds_run_x64"
    [ -d "$GT_ADDON_DIR" ] \
        || gt_die "找不到 addon 目录 $GT_ADDON_DIR"
    [ -f "$GT_SRCDS_ROOT/garrysmod/maps/${GT_MAP}.bsp" ] \
        || gt_die "地图 $GT_MAP 不存在（可用：$(ls "$GT_SRCDS_ROOT/garrysmod/maps"/*.bsp 2>/dev/null | xargs -n1 basename | tr '\n' ' ')）"
    command -v ss >/dev/null || gt_die "缺少 ss（iproute2）"
    gt_check_env_writable || exit 2
}

# ---------------------------------------------------------------------------
# 端口
# ---------------------------------------------------------------------------
gt_port_free() {
    local port="$1"
    ! ss -lun 2>/dev/null | awk '{print $5}' | grep -qE "[:.]${port}\$"
}

gt_pick_port() {
    local p
    for (( p = GT_PORT_BASE; p <= GT_PORT_BASE + 400; p += 10 )); do
        if gt_port_free "$p" && gt_port_free "$((p + 10))" && gt_port_free "$((p + 20))"; then
            GT_PORT="$p"
            GT_CLIENT_PORT="$((p + 10))"
            GT_TV_PORT="$((p + 20))"
            return 0
        fi
    done
    gt_die "在 $GT_PORT_BASE..$((GT_PORT_BASE + 400)) 找不到连续空闲端口组"
}

# ---------------------------------------------------------------------------
# 生产实例（只读观察）
# ---------------------------------------------------------------------------
gt_prod_pid() {
    pgrep -f "srcds.*-port[= ]${GT_PROD_PORT}([^0-9]|$)" 2>/dev/null | head -1
}

gt_prod_fingerprint() {
    local pid
    pid=$(gt_prod_pid)
    if [ -n "${pid:-}" ]; then
        echo "alive pid=$pid"
    else
        echo "absent"
    fi
}

# ---------------------------------------------------------------------------
# 后端探测
# ---------------------------------------------------------------------------
gt_tmux_works() {
    local probe_sock="zs-gmod-test-probe"
    local sock_path="/tmp/tmux-$(id -u)/$probe_sock"

    tmux -L "$probe_sock" kill-server 2>/dev/null
    rm -f "$sock_path" 2>/dev/null

    if tmux -L "$probe_sock" new-session -d -s probe 'sleep 2' 2>/dev/null; then
        tmux -L "$probe_sock" kill-session -t probe 2>/dev/null
        tmux -L "$probe_sock" kill-server 2>/dev/null
        rm -f "$sock_path" 2>/dev/null
        return 0
    fi

    tmux -L "$probe_sock" kill-server 2>/dev/null
    rm -f "$sock_path" 2>/dev/null
    return 1
}

GT_RESOLVED_BACKEND=""

gt_resolve_backend() {
    if [ -n "$GT_RESOLVED_BACKEND" ]; then
        echo "$GT_RESOLVED_BACKEND"
        return
    fi

    case "$GT_BACKEND" in
        setsid)
            GT_RESOLVED_BACKEND="setsid"
            ;;
        tmux)
            if gt_tmux_works; then
                GT_RESOLVED_BACKEND="tmux"
            else
                gt_die "GT_BACKEND=tmux 但 tmux 不可用（沙箱内 fork 受限）；改用 GT_BACKEND=setsid 或 auto"
            fi
            ;;
        auto|*)
            if gt_tmux_works; then
                GT_RESOLVED_BACKEND="tmux"
            else
                GT_RESOLVED_BACKEND="setsid"
            fi
            ;;
    esac

    echo "$GT_RESOLVED_BACKEND"
}

# ---------------------------------------------------------------------------
# 测试实例存活判定（后端无关）
# ---------------------------------------------------------------------------
gt_test_pid() {
    [ -f "$GT_PIDFILE" ] || return 1
    local pid
    pid=$(cat "$GT_PIDFILE" 2>/dev/null)
    [ -n "${pid:-}" ] || return 1
    kill -0 "$pid" 2>/dev/null || return 1
    echo "$pid"
}

gt_test_alive() {
    case "$(gt_resolve_backend)" in
        tmux)
            tmux -L "$GT_TMUX_SOCKET" has-session -t "$GT_SERVER_SESSION" 2>/dev/null
            ;;
        *)
            gt_test_pid >/dev/null 2>&1
            ;;
    esac
}

# ---------------------------------------------------------------------------
# gt_write_harness_config <run> <quit> <delay> <filter>
#   往 harness addon 里写一个 Lua 配置文件，作为参数的**权威来源**。
#   为什么不用命令行/ConVar（实测结论）：
#     * srcds 的 Lua 里 GetCommandLine() 返回空串，`+zs_test_run 1` 读不到；
#     * GetConVar("command_line") 也不含 `+` 参数；
#     * CreateConVar 的默认值会盖掉命令行传进来的值。
#   所以改成"启动前生成一个 Lua 表"，harness 直接 include 它，零不确定性。
#   注意：每次启动前都重写/删除，避免上一轮的参数被静默继承。
# ---------------------------------------------------------------------------
GT_HARNESS_DIR="$GT_SRCDS_ROOT/garrysmod/addons/zz_ai_testharness"
GT_HARNESS_CFG="$GT_HARNESS_DIR/lua/zz_ai_test_config.lua"

gt_write_harness_config() {
    local run="$1" quit="$2" delay="$3" filter="$4"

    if [ ! -d "$GT_HARNESS_DIR" ]; then
        gt_warn "harness 未安装，跳过配置生成（先跑 install-testharness.sh）"
        return 1
    fi

    mkdir -p "$(dirname "$GT_HARNESS_CFG")"

    # Lua 字符串转义：反斜杠、双引号、换行与回车
    local escFilter
    escFilter=$(printf '%s' "$filter" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' -e 's/\r//g' | awk 'BEGIN{ORS=""} NR>1{print "\\n"} {print}')

    cat > "$GT_HARNESS_CFG" <<EOF
-- 由 tools/gmod-test/lib.sh 自动生成，请勿手改（每次启动前会被重写）
-- 生成时间: $(date -Is)
return {
	run    = "$run",
	quit   = "$quit",
	delay  = "$delay",
	["filter"] = "$escFilter",
}
EOF

    gt_log "已生成 harness 配置：$GT_HARNESS_CFG（run=$run quit=$quit delay=$delay filter='${filter}'）"
}

# ---------------------------------------------------------------------------
# gt_start_server <logfile> [额外 convar 参数...]
# ---------------------------------------------------------------------------
gt_start_server() {
    local logfile="$1"; shift
    local backend
    backend=$(gt_resolve_backend)

    if gt_test_alive; then
        gt_die "已有一个测试实例在跑（PID $(gt_test_pid 2>/dev/null)）；先跑一次清理"
    fi

    : > "$logfile"
    rm -f "$GT_FIFO"
    mkfifo "$GT_FIFO"
    chmod 600 "$GT_FIFO"

    local args=(
        -game garrysmod -console -insecure
        # -ip 0.0.0.0 不能省：这台机器的 /etc/hosts 把主机名解析到 127.0.1.1，
        # 不指定 -ip 时 srcds 只把 RCON 绑到 127.0.1.1，工具连 127.0.0.1
        # 就永远等不到 —— 表现为「启动卡在 SteamInternal_SetMinidumpSteamID」，
        # 实际服务端早已跑起来（2026-11-02 实测，输入 status 有响应）。
        -strictportbind -ip 0.0.0.0
        -port "$GT_PORT" +clientport "$GT_CLIENT_PORT" +tv_port "$GT_TV_PORT"
        +sv_lan 1 +sv_hibernate_think 1 -maxplayers 2 -tickrate 66
        +gamemode zombiesurvival +map "$GT_MAP"
    )

    # RCON：优先写入 chmod 600 临时 cfg 并用 +exec 载入，避免密码暴露在进程命令行。
    local rcon_cfg_name=""
    local rcon_cfg_path=""
    if [ -n "$GT_RCON_PASSWORD" ]; then
        rcon_cfg_name="gt_rcon_${GT_PORT}.cfg"
        rcon_cfg_path="$GT_SRCDS_ROOT/garrysmod/cfg/$rcon_cfg_name"
        if (umask 077 && [ -d "$GT_SRCDS_ROOT/garrysmod/cfg" ] && [ -w "$GT_SRCDS_ROOT/garrysmod/cfg" ]); then
            local esc_rcon_pw
            esc_rcon_pw=$(printf '%s' "$GT_RCON_PASSWORD" | tr -d '\r\n' | sed -e 's/"//g')
            (
                umask 077
                printf 'rcon_password "%s"\n' "$esc_rcon_pw" > "$rcon_cfg_path"
            )
            chmod 600 "$rcon_cfg_path"
            args+=( +exec "$rcon_cfg_name" )
        else
            gt_warn "cfg/ 不可写，回落通过 +rcon_password 传参（密码会在进程命令行可见）"
            args+=( +rcon_password "$GT_RCON_PASSWORD" )
        fi
    fi

    args+=( "$@" )

    gt_log "后端: $backend"
    gt_log "启动测试服：端口 $GT_PORT（client $GT_CLIENT_PORT / tv $GT_TV_PORT）地图 $GT_MAP"
    gt_log "日志：$logfile"

    if [ "$backend" = "tmux" ]; then
        # ---- tmux 后端（沙箱外可用）----
        local escaped_args=""
        local a q_root q_log
        for a in "${args[@]}"; do
            printf -v a '%q' "$a"
            escaped_args+=" $a"
        done
        printf -v q_root '%q' "$GT_SRCDS_ROOT"
        printf -v q_log '%q' "$logfile"
        tmux -L "$GT_TMUX_SOCKET" new-session -d -x 200 -y 50 -s "$GT_SERVER_SESSION" \
            "cd ${q_root} && exec ./srcds_run_x64${escaped_args} >${q_log} 2>&1"

        sleep 2
        local pid
        pid=$(pgrep -f "srcds.*-port[= ]${GT_PORT}([^0-9]|$)" | head -1)
        [ -n "$pid" ] && echo "$pid" > "$GT_PIDFILE"
    else
        # ---- setsid 后端（默认；沙箱内唯一可用）----
        # srcds 从 stdin 读控制台命令 → 挂 FIFO。
        # 另起一个常开写端，避免 FIFO 无写者时 srcds 的 read 立即 EOF 空转。
        setsid bash -c "exec 3>'$GT_FIFO'; sleep 86400" >/dev/null 2>&1 &
        echo $! > "$GT_RUN_DIR/fifo-keeper.pid"

        # 稍等一下让写端就位
        sleep 0.3

        (
            cd "$GT_SRCDS_ROOT" || exit 1
            exec setsid nohup ./srcds_run_x64 "${args[@]}" \
                < "$GT_FIFO" > "$logfile" 2>&1
        ) &
        local launcher=$!

        # 等真实 srcds 进程出现
        local i pid
        pid=""
        for i in $(seq 1 30); do
            pid=$(pgrep -f "srcds.*-port[= ]${GT_PORT}([^0-9]|$)" | head -1)
            [ -n "$pid" ] && break
            sleep 1
        done

        if [ -z "$pid" ]; then
            gt_warn "30s 内没看到 srcds 进程（launcher PID $launcher），先记 launcher"
            pid="$launcher"
        fi
        echo "$pid" > "$GT_PIDFILE"
    fi

    {
        echo "backend=$backend"
        echo "port=$GT_PORT"
        echo "clientport=$GT_CLIENT_PORT"
        echo "tvport=$GT_TV_PORT"
        echo "map=$GT_MAP"
        echo "logfile=$logfile"
        echo "pidfile=$GT_PIDFILE"
        echo "fifo=$GT_FIFO"
        echo "started=$(date -Is)"
    } > "$GT_META"

    gt_log "测试服 PID $(cat "$GT_PIDFILE" 2>/dev/null)"
}

# ---------------------------------------------------------------------------
# 日志等待
# ---------------------------------------------------------------------------
gt_log_lines() { wc -l < "$1" 2>/dev/null | tr -d ' '; }

gt_wait_log() {
    local logfile="$1" marker="$2" timeout="${3:-180}"
    local deadline
    deadline=$(( $(date +%s) + timeout ))

    while [ "$(date +%s)" -lt "$deadline" ]; do
        if [ -f "$logfile" ] && grep -qF -- "$marker" "$logfile" 2>/dev/null; then
            return 0
        fi
        if ! gt_test_alive; then
            gt_warn "测试实例已消失（服务器提前退出？）"
            return 2
        fi
        sleep 1
    done
    return 1
}

gt_await_marker() {
    local logfile="$1" marker="$2" timeout="${3:-180}"
    local from deadline
    from=$(gt_log_lines "$logfile")
    deadline=$(( $(date +%s) + timeout ))

    while [ "$(date +%s)" -lt "$deadline" ]; do
        if [ -f "$logfile" ] && tail -n +"$((from + 1))" "$logfile" 2>/dev/null | grep -qF -- "$marker"; then
            return 0
        fi
        if ! gt_test_alive; then return 2; fi
        sleep 1
    done
    return 1
}

# ---------------------------------------------------------------------------
# RCON 助手
# ---------------------------------------------------------------------------

# gt_rcon_ready [超时秒] — 端口可连 + 认证通过（只证明连接层可用）
gt_rcon_ready() {
    local timeout="${1:-10}"
    [ -n "$GT_RCON_PASSWORD" ] || return 1
    [ -x "$GT_RCON" ] || [ -f "$GT_RCON" ] || return 1
    GT_RCON_PASSWORD="$GT_RCON_PASSWORD" python3 "$GT_RCON" --host "$GT_RCON_HOST" \
        --port "${GT_PORT:-0}" --timeout "$timeout" >/dev/null 2>&1
}

# gt_rcon_status_ok [超时秒] — 真正执行 status 并拿到内容
#   [为什么不能只看认证]
#     认证通过只说明 TCP 已 bind + RCON 密码对，不能证明引擎主循环在正常跑
#     （srcds 在 Steam 初始化阶段会长时间不 bind，但一旦 bind，认证就通）。
#     "服务器启动成功" 的判据取「status 能返回 map/hostname/players 之类内容」。
gt_rcon_status_ok() {
    local timeout="${1:-10}"
    local out
    out=$(GT_RCON_PASSWORD="$GT_RCON_PASSWORD" python3 "$GT_RCON" --host "$GT_RCON_HOST" \
            --port "${GT_PORT:-0}" --timeout "$timeout" "status" 2>/dev/null) || return 1
    # status 正常输出里一定有 hostname / map / players 中的至少一个
    printf '%s' "$out" | grep -qaE "hostname|map *:|players *:"
}

# gt_rcon_wait_ready <超时秒> — 轮询到 RCON 可用
gt_rcon_wait_ready() {
    local timeout="${1:-120}"
    local start now deadline
    start=$(date +%s)
    deadline=$(( start + timeout ))
    local warned=0

    while [ "$(date +%s)" -lt "$deadline" ]; do
        # 以 status 有内容为就绪判据（比单纯认证通过更硬）
        if gt_rcon_status_ok 8; then return 0; fi
        if ! gt_test_alive; then return 2; fi

        # 60 秒还没就绪：把「引擎监听在哪」打出来。
        # [为什么需要] 不加 -ip 时 srcds 会绑到 127.0.1.1，检查连 127.0.0.1，
        # 等到超时都等不到，看起来像 SteamAPI 卡死（2026-11-02 踩过）。
        now=$(date +%s)
        if [ "$warned" -eq 0 ] && [ $(( now - start )) -ge 60 ] \
                && command -v ss >/dev/null 2>&1 && [ -n "${GT_PORT:-}" ]; then
            warned=1
            local listen
            listen=$(ss -ltn 2>/dev/null | awk -v p=":${GT_PORT}$" '$4 ~ p {print $4}' | head -3 | tr '\n' ' ')
            if [ -z "$listen" ]; then
                gt_warn "RCON 还没就绪，端口 $GT_PORT 尚无 TCP 监听（可能仍在 Steam 初始化）"
            elif printf '%s' "$listen" | grep -qE "(^| )(0\.0\.0\.0|\*|\[::\]):${GT_PORT}"; then
                gt_warn "RCON 端口已监听（$listen），但 status 还没返回 —— 引擎仍在初始化"
            elif ! printf '%s' "$listen" | grep -q "${GT_RCON_HOST}:${GT_PORT}"; then
                gt_warn "端口监听在 $listen，而检查地址是 $GT_RCON_HOST:$GT_PORT"
                gt_warn "两者不一致 —— 很可能启动参数漏了 -ip 0.0.0.0（RCON 会绑到主机名解析地址）"
            fi
        fi
        sleep 2
    done

    if command -v ss >/dev/null 2>&1 && [ -n "${GT_PORT:-}" ]; then
        gt_err "RCON 等待超时，当前 TCP 监听："
        ss -ltnp 2>/dev/null | grep -E ":${GT_PORT}\b" | sed 's/^/    /' || echo "    （端口 $GT_PORT 无 TCP 监听）"
        gt_err "引擎日志尾部："
        tail -5 "$GT_RUN_DIR/server.log" 2>/dev/null | sed 's/^/    /' || true
    fi
    return 1
}

# gt_rcon <命令...> — 在测试服上执行 rcon 命令并回显响应
gt_rcon() {
    if [ -z "$GT_RCON_PASSWORD" ]; then
        gt_warn "未配置 RCON 密码（GT_RCON_PASSWORD / cfg/gmodserver.cfg 都拿不到），跳过"
        return 1
    fi

    GT_RCON_PASSWORD="$GT_RCON_PASSWORD" python3 "$GT_RCON" --host "$GT_RCON_HOST" \
        --port "${GT_PORT:-0}" --timeout "${GT_RCON_TIMEOUT:-15}" "$@" 2>&1
}

# gt_run_console <命令...> — 往测试服控制台注入一条命令（语义同 tmux send-keys）
#   优先 RCON；rcon 不可用时回落到 FIFO（srcds 的 stdin 也能读控制台命令）
gt_run_console() {
    local cmd="$*"

    gt_log "控制台 → $cmd"

    if [ -n "$GT_RCON_PASSWORD" ] && gt_rcon_ready 5; then
        gt_rcon "$cmd" >/dev/null 2>&1 && return 0
        gt_warn "RCON 注入失败，回落 FIFO"
    fi

    if [ -p "$GT_FIFO" ]; then
        printf '%s\n' "$cmd" > "$GT_FIFO" 2>/dev/null || gt_warn "写入 FIFO 失败"
    else
        gt_warn "FIFO 不存在，命令未送达：$GT_FIFO"
        return 1
    fi
}

# ---------------------------------------------------------------------------
# gt_kill_test_server — 只杀「本次测试实例」，绝不误伤生产
#   三重保险：① PID 文件 ② FIFO 常开写端 ③ 命令行含本测试端口的 srcds
# ---------------------------------------------------------------------------
gt_kill_test_server() {
    local port="${1:-${GT_PORT:-}}"
    local backend
    backend=$(gt_resolve_backend)

    if [ "$backend" = "tmux" ] && tmux -L "$GT_TMUX_SOCKET" has-session -t "$GT_SERVER_SESSION" 2>/dev/null; then
        tmux -L "$GT_TMUX_SOCKET" kill-session -t "$GT_SERVER_SESSION" 2>/dev/null || true
        tmux -L "$GT_TMUX_SOCKET" kill-server 2>/dev/null || true
    fi

    if [ -f "$GT_PIDFILE" ]; then
        local pid
        pid=$(cat "$GT_PIDFILE" 2>/dev/null)
        if [ -n "${pid:-}" ] && kill -0 "$pid" 2>/dev/null; then
            kill -TERM "$pid" 2>/dev/null || true
        fi
    fi

    if [ -f "$GT_RUN_DIR/fifo-keeper.pid" ]; then
        local kp
        kp=$(cat "$GT_RUN_DIR/fifo-keeper.pid" 2>/dev/null)
        [ -n "${kp:-}" ] && kill -TERM "$kp" 2>/dev/null
        rm -f "$GT_RUN_DIR/fifo-keeper.pid"
    fi

    if [ -n "$port" ]; then
        local pids i
        pids=$(pgrep -f "srcds.*-port[= ]${port}([^0-9]|$)" 2>/dev/null || true)
        for pid in $pids; do
            [ "$pid" = "$$" ] && continue
            gt_warn "清理残留 srcds PID=$pid（端口 $port）"
            kill -TERM "$pid" 2>/dev/null || true
        done

        for i in $(seq 1 10); do
            pids=$(pgrep -f "srcds.*-port[= ]${port}([^0-9]|$)" 2>/dev/null || true)
            [ -z "$pids" ] && break
            sleep 1
        done

        pids=$(pgrep -f "srcds.*-port[= ]${port}([^0-9]|$)" 2>/dev/null || true)
        for pid in $pids; do
            gt_warn "强制结束 srcds PID=$pid"
            kill -KILL "$pid" 2>/dev/null || true
        done
    fi

    rm -f "$GT_PIDFILE" "$GT_FIFO"
    # meta 记录的是「刚停掉的那个实例」的端口/日志，留着会让 doctor 与
    # 后续 --attach 误以为它还在（2026-11-02 实测 doctor 因此报残留）。
    rm -f "$GT_META"

    # 清掉本轮生成的 harness 与临时 rcon 配置，避免下一轮静默继承或残留凭据
    rm -f "$GT_HARNESS_CFG"
    if [ -n "$port" ] && [ -f "$GT_SRCDS_ROOT/garrysmod/cfg/gt_rcon_${port}.cfg" ]; then
        rm -f "$GT_SRCDS_ROOT/garrysmod/cfg/gt_rcon_${port}.cfg" 2>/dev/null || true
    fi
}

# ---------------------------------------------------------------------------
# gt_assert_no_zombies — 收尾断言：测试端口段没有残留 srcds
# ---------------------------------------------------------------------------
gt_assert_no_zombies() {
    local zombies
    zombies=$(pgrep -af "srcds.*-port[= ]27[0-9][0-9][0-9]([^0-9]|$)" 2>/dev/null \
        | grep -v -- "-port[= ]${GT_PROD_PORT}" || true)

    if [ -n "$zombies" ]; then
        gt_err "发现残留测试 srcds："
        echo "$zombies" | sed 's/^/    /'
        return 1
    fi
    return 0
}

# ===========================================================================
# L3：客户端控制通道（Windows 侧 GMod 客户端）
# ===========================================================================
# [为什么不用客户端 `lua/autorun/`]
#   2026-09-20 实测（4 次冷启动、3 个位置、两种服务端设置）：
#     位置 ① `garrysmod/lua/autorun/client/`         → 不执行
#     位置 ② `garrysmod/lua/autorun/`                → 不执行
#     位置 ③ `addons/<x>/lua/autorun/client/`        → 不执行（addon 确实已挂载）
#   并且从客户端内部自问自答拿到了权威证据：
#     file.Read("autorun/client/zz_probe_root.lua","LUA")  → 成功（LEN=444）
#     file.Exists(同一个路径,"LUA")                        → false
#     file.Find("autorun/client/*.lua","LUA")              → 只有 6 个随游戏发行的文件，
#                                                            新放进去的一个都不出现
#   即：文件对引擎「可读但不可枚举」，客户端维护着一份 autorun 清单，
#   后放进去的文件不在清单里，因此既不被枚举也不被执行。
#   服务端改 `sv_allowcslua 1`、客户端加 `-allowcslua` 均无改变。
#   （同一次实测也证明：客户端下发的 Lua 正常执行 —— 调试菜单面板正常渲染。）
#
# [采用的控制通道]
#   服务端 RCON → `lua_run` → `player.GetHumans()[1]:SendLua(<code>)`
#   已实测可用，且**不依赖任何客户端安装**、不需要 `sv_allowcslua 1`
#   （实测 `sv_allowcslua 0` 下 SendLua 照常生效），因此可以留在生产服上安全使用。
#
# [RCON 命令长度上限 —— 实测]
#   超长会得到 `WARNING: Command too long... ignoring!` + `Cbuf_AddText: buffer overflow`。
#   所以长脚本一律「先落到客户端 data/ 目录，再注入一段读文件 + CompileString 的引导代码」，
#   引导代码固定一百来个字符，永远不会超限。
#
# [客户端 data/ 在哪]
#   Windows 侧 <GarrysMod>/garrysmod/data/。WSL 从 /mnt/d 直接写该目录即可，
#   客户端侧用 file.Read("名字") （默认 DATA 路径）就能读到 —— 已实测。
# ---------------------------------------------------------------------------

GT_WIN_STEAM_DIR="${GT_WIN_STEAM_DIR:-/mnt/d/Steam}"
GT_GMOD_DIR="${GT_GMOD_DIR:-$GT_WIN_STEAM_DIR/steamapps/common/GarrysMod}"
GT_GMOD_EXE_WIN="${GT_GMOD_EXE_WIN:-D:\\Steam\\steamapps\\common\\GarrysMod\\gmod.exe}"
GT_CLIENT_DATA_DIR="$GT_GMOD_DIR/garrysmod/data"
GT_CLIENT_SHOT_DIR="$GT_GMOD_DIR/garrysmod/screenshots"
GT_WIN_WORK_DIR="${GT_WIN_WORK_DIR:-/mnt/d/gmod-ai-test}"
GT_WIN_WORK_DIR_WIN="${GT_WIN_WORK_DIR_WIN:-D:\\gmod-ai-test}"

# 注入给客户端的脚本名（放在客户端 data/ 下）
GT_CLIENT_DRIVER="${GT_CLIENT_DRIVER:-zz_ai_visual.lua}"

# 单条 RCON 命令的安全长度上限（实测超限即被丢弃）
GT_RCON_CMD_MAX="${GT_RCON_CMD_MAX:-240}"

# gt_wsl_ip — 客户端 `+connect` 该用的地址
#   实测：这台机器 WSL 拿到的是局域网 IP（192.168.1.213），Windows 侧**不能**用
#   127.0.0.1 访问 WSL 服务 —— 客户端会一直 `Retrying 127.0.0.1:27088...` 连不上。
gt_wsl_ip() {
    hostname -I 2>/dev/null | awk '{print $1}'
}

# gt_client_humans — `status` 里报的「几个真人」（**只是参考值**）
#   ⚠ 不能拿它当注入就绪判据：玩家处于 `spawning` 状态时 status 已经把他计入
#     `players : 1 humans`，但此时 Lua 侧 `player.GetAll()` / `player.GetHumans()`
#     仍是空表 —— 直接 SendLua 会 `attempt to index a nil value`。实测踩到。
gt_client_humans() {
    local out
    out=$(gt_rcon "status" 2>/dev/null) || return 1
    printf '%s' "$out" \
        | sed -n 's/.*players *: *\([0-9]\{1,\}\) *humans.*/\1/p' \
        | head -1
}

# gt_client_humans_lua — 问 Lua 要「真正可用的真人玩家数」（注入就绪的权威判据）
gt_client_humans_lua() {
    gt_rcon 'lua_run print("ZZHUMANS="..#player.GetHumans())' 2>/dev/null \
        | sed -n 's/.*ZZHUMANS=\([0-9]\{1,\}\).*/\1/p' \
        | head -1
}

# gt_client_wait_connect <超时秒> — 轮询到「真人玩家对象真的存在」
#   判据用 Lua 的 #player.GetHumans()，而不是 status 的 humans 计数：
#   调服后者的那一次实测就是栽在这里（玩家还在 spawning）。
gt_client_wait_connect() {
    local timeout="${1:-180}"
    local deadline=$(( $(date +%s) + timeout ))
    local n

    while [ "$(date +%s)" -lt "$deadline" ]; do
        n=$(gt_client_humans_lua 2>/dev/null || echo 0)
        if [ "${n:-0}" -ge 1 ] 2>/dev/null; then return 0; fi
        sleep 3
    done
    return 1
}

# gt_client_check — 前置检查：Windows 侧 GMod 目录与 data/ 可用
gt_client_check() {
    [ -d "$GT_GMOD_DIR" ] || { gt_err "找不到 Windows 侧 GMod 目录：$GT_GMOD_DIR"; return 1; }
    mkdir -p "$GT_CLIENT_DATA_DIR" 2>/dev/null \
        || { gt_err "无法写 $GT_CLIENT_DATA_DIR（沙箱限制？需要 danger-full-access 升级）"; return 1; }
    return 0
}

# gt_client_send_lua <lua 源码> — 把一段**短**客户端 Lua 注入第一个真人客户端
#   超长请改用 gt_client_run_script（先落盘再引导）。
gt_client_send_lua() {
    local lua="$1"
    local cmd="lua_run player.GetHumans()[1]:SendLua([==[$lua]==])"

    if [ "${#cmd}" -gt "$GT_RCON_CMD_MAX" ]; then
        gt_err "注入命令 ${#cmd} 字符，超过 RCON 上限 $GT_RCON_CMD_MAX —— 请改用 gt_client_run_script"
        return 1
    fi

    local out
    out=$(gt_rcon "$cmd" 2>&1) || return 1

    # srcds 对超长/非法命令只回告警，退出码仍是 0，必须查文本
    if printf '%s' "$out" | grep -qaE "Command too long|buffer overflow|attempt to index|\[ERROR\]"; then
        gt_err "客户端注入被拒："
        printf '%s\n' "$out" | sed 's/^/    /'
        return 1
    fi
    return 0
}

# gt_client_run_script <本地 .lua 路径> [远端文件名] — 在客户端执行一份任意长度的脚本
#   步骤：① 脚本复制到客户端 data/ ；② 注入 CompileString(file.Read(...))() 引导代码
#   注入会重试：客户端刚进服时玩家对象可能还没就绪（spawning 状态），
#   此时 SendLua 的目标是 nil，必须等它变成真正的玩家对象。
gt_client_run_script() {
    local src="$1"
    local remote="${2:-$GT_CLIENT_DRIVER}"
    local tries="${3:-40}"

    [ -f "$src" ] || { gt_err "找不到客户端脚本：$src"; return 1; }
    gt_client_check || return 1

    cp "$src" "$GT_CLIENT_DATA_DIR/$remote" \
        || { gt_err "复制脚本到客户端 data/ 失败：$GT_CLIENT_DATA_DIR/$remote"; return 1; }

    gt_log "客户端脚本已就位：$GT_CLIENT_DATA_DIR/$remote（$(wc -c < "$src") 字节）"

    # chunk 名不能带 .lua 之后的怪字符，去掉后缀即可；对文件名和 chunk 做 Lua 字符串转义
    local chunk="${remote%.lua}"
    local esc_remote esc_chunk
    esc_remote=$(printf '%s' "$remote" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' -e 's/\r//g' | awk 'BEGIN{ORS=""} NR>1{print "\\n"} {print}')
    esc_chunk=$(printf '%s' "$chunk" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' -e 's/\r//g' | awk 'BEGIN{ORS=""} NR>1{print "\\n"} {print}')
    local lua="CompileString(file.Read(\"$esc_remote\") or \"\",\"$esc_chunk\")()"
    local i

    for i in $(seq 1 "$tries"); do
        if gt_client_send_lua "$lua" >/dev/null 2>&1; then
            gt_log "引导代码已注入（第 $i 次尝试）"
            return 0
        fi
        sleep 2
    done

    gt_err "引导代码注入连续失败 $tries 次，最后一次的错误："
    gt_client_send_lua "$lua" || true
    return 1
}

# gt_client_launch [额外参数...] — 拉起一个干净的 Windows GMod 客户端并连入
#   依赖：GT_PORT 已就绪、GT_CLIENT_CONNECT 已确定
gt_client_launch() {
    local target="${1:-}"
    shift || true

    if [ -z "$target" ]; then
        gt_err "gt_client_launch 需要 <host:port>"
        return 1
    fi

    gt_log "结束已有 gmod.exe …"
    powershell.exe -NoProfile -Command \
        "Get-Process gmod -ErrorAction SilentlyContinue | Stop-Process -Force; Start-Sleep -Seconds 3" \
        2>&1 | tr -d '\r' >/dev/null || true

    gt_log "拉起 GMod 客户端 → +connect $target"
    # 注意：不加 -allowcslua（实测对 autorun 无影响，且会放宽客户端脚本权限）
    cmd.exe /c start "" "$GT_GMOD_EXE_WIN" \
        -console -windowed -noborder -w 1280 -h 720 -condebug \
        +connect "$target" >/dev/null 2>&1 || gt_warn "start 返回非 0（不一定是失败）"
    return 0
}

# gt_client_shutdown — 关掉 Windows 侧 gmod.exe
gt_client_shutdown() {
    powershell.exe -NoProfile -Command \
        "Get-Process gmod -ErrorAction SilentlyContinue | Stop-Process -Force" \
        >/dev/null 2>&1 || true
}

# gt_shot <输出 png 的 WSL 路径> [进程名] — 按窗口截图并拷回工作区
#   走 Windows 侧 PowerShell + PrintWindow（不抓整个桌面，见坑 5）。
gt_shot() {
    local out="$1" proc="${2:-gmod}"
    local win_tmp="$GT_WIN_WORK_DIR_WIN\\gmod-test-shot.png"
    local ps1="$GT_ADDON_DIR/tools/gmod-test/screenshot.ps1"

    mkdir -p "$GT_WIN_WORK_DIR" 2>/dev/null || true

    local result
    result=$(powershell.exe -NoProfile -ExecutionPolicy Bypass \
        -File "$(wslpath -w "$ps1" 2>/dev/null || echo 'D:\gmod-ai-test\screenshot.ps1')" \
        -Out "$win_tmp" -ProcessName "$proc" -Method auto -MaxWidth 1280 2>&1 | tr -d '\r')

    if ! printf '%s' "$result" | grep -q "SHOT_OK"; then
        gt_err "截图失败："
        printf '%s\n' "$result" | sed 's/^/    /'
        return 1
    fi

    mkdir -p "$(dirname "$out")"
    cp "$GT_WIN_WORK_DIR/gmod-test-shot.png" "$out" \
        || { gt_err "拷贝截图到工作区失败"; return 1; }

    gt_log "截图：$out（$(stat -c %s "$out") 字节）"
    return 0
}
