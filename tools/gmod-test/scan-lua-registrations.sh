#!/usr/bin/env bash
# ============================================================================
# tools/gmod-test/scan-lua-registrations.sh — 静态扫描：include ↔ AddCSLuaFile 一致性
# ============================================================================
# [为什么这个检查必须在壳侧做]
#   实测 GLua 的 file.Find / file.Read **只在被引擎挂载过的路径上工作**：
#       file.Find("gamemodes/zombiesurvival/gamemode/*.lua", "LUA")       → 有效
#       file.Find("gamemodes/zombiesurvival/gamemode/itemstocks/*","LUA") → 0
#       file.Read("gamemodes/zombiesurvival/gamemode/itemstocks/sv_stock.lua","LUA") → nil
#   子目录枚举不到，用它做全仓库一致性检查会漏检。壳侧有真实文件系统，可以完整遍历。
#
# [两条关键实测结论 —— 写这个扫描器必须遵守，否则满屏假失败]
#   1. AddCSLuaFile("x") 的路径是**相对于调用它的那个文件所在目录**解析的。
#      例：itemstocks/sv_stock.lua 里的 AddCSLuaFile("cl_stock.lua")
#          注册的是 itemstocks/cl_stock.lua，不是 gamemode/cl_stock.lua。
#      （第一版按 gamemode/ 根解析，一次报了 8 个假 "注册目标不存在"。）
#   2. 必须先把注释剥掉再扫。仓库里有被注释掉的注册代码，
#      把注释也算注册会额外引入假失败。
#
# [检查项]
#   A. 每个字面量 AddCSLuaFile("x") 的解析目标是否存在    （不存在 = FAIL / 跨文件 = 计入统计）
#   B. cl_init.lua / shared.lua 的客户端 include 是否有注册覆盖
#      （服务端专属、include_library 动态目录除外；legacy 降级为 WARN）
#   C. 【坑 1 直接检出】客户端文件是否比服务器进程更新
#      （比进程新 = 服务器启动后才加到磁盘 = 必须重启才生效）
#
# [退出码] 0 = 通过；1 = 有 FAIL
#
# [用法]
#   tools/gmod-test/scan-lua-registrations.sh
#   tools/gmod-test/scan-lua-registrations.sh --strict        # legacy 告警也算失败
#   tools/gmod-test/scan-lua-registrations.sh --server-pid N
# ============================================================================

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "$HERE/lib.sh"

STRICT=0
SERVER_PID=""

while [ $# -gt 0 ]; do
    case "$1" in
        --strict)     STRICT=1; shift ;;
        --server-pid) SERVER_PID="${2:-}"; shift 2 ;;
        -h|--help)    sed -n '2,38p' "$0"; exit 0 ;;
        *) gt_die "未知参数：$1" ;;
    esac
done

GM_ROOT="$GT_ADDON_DIR/gamemodes/zombiesurvival"
GM_DIR="$GM_ROOT/gamemode"
[ -d "$GM_DIR" ] || gt_die "找不到 gamemode 目录：$GM_DIR"

FAILURES=0
WARNINGS=0

fail() { gt_err "FAIL  $*"; FAILURES=$((FAILURES + 1)); }
warn() { gt_warn "WARN  $*"; WARNINGS=$((WARNINGS + 1)); }
pass() { gt_log "PASS  $*"; }

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

# ---------------------------------------------------------------------------
# 剥注释（保留行内字符串与长字符串），输出到 stdout
# ---------------------------------------------------------------------------
strip_comments() {
    python3 - "$1" <<'PY'
import re, sys

try:
    src = open(sys.argv[1], encoding='utf-8', errors='replace').read()
except OSError:
    sys.exit(0)

out, i, n = [], 1, len(src)

def long_bracket(s, pos):
    m = re.match(r'\[(=*)\[', s[pos:])
    if not m:
        return None
    close = ']' + m.group(1) + ']'
    start = pos + len(m.group(0))
    end = s.find(close, start)
    return (start, len(s) if end == -1 else end + len(close))

while i <= n:
    if src[i-1:i+1] == '--':
        lb = long_bracket(src, i + 1)
        if lb:
            out.append(' ' * (lb[1] - (i - 1)))
            i = lb[1] + 1
            continue
        e = src.find('\n', i - 1)
        e = n if e == -1 else e
        out.append(' ' * (e - (i - 1)))
        i = e + 1
        continue

    c = src[i-1]

    if c == '[':
        lb = long_bracket(src, i - 1)
        if lb:
            out.append(src[i-1:lb[1]])
            i = lb[1] + 1
            continue

    if c in '"\'':
        j = i + 1
        while j <= n:
            if src[j-1] == '\\':
                j += 2
                continue
            if src[j-1] == c:
                j += 1
                break
            j += 1
        out.append(src[i-1:j-1])
        i = j
        continue

    out.append(c)
    i += 1

sys.stdout.write(''.join(out))
PY
}

# ---------------------------------------------------------------------------
# A. 汇总字面量注册（按调用文件所在目录解析 —— 见头部实测结论 1）
# ---------------------------------------------------------------------------
REG_LIST="$WORK/registered.txt"
: > "$REG_LIST"

FILE_LIST="$WORK/files.txt"
find "$GM_DIR" -name '*.lua' -type f 2>/dev/null | sort > "$FILE_LIST"

while IFS= read -r f; do
    reldir="$(dirname "${f#"$GM_DIR"/}")"
    [ "$reldir" = "." ] && reldir=""

    strip_comments "$f" > "$WORK/stripped.lua" 2>/dev/null || continue

    grep -oE 'AddCSLuaFile[[:space:]]*\([[:space:]]*"[^"]+"' "$WORK/stripped.lua" 2>/dev/null \
        | sed -E 's/.*"([^"]+)"$/\1/' \
        | while IFS= read -r target; do
            target="${target//\\//}"
            case "$target" in
                */) echo "DIR:$reldir/$target" ;;
                *)  if [ -n "$reldir" ]; then echo "$reldir/$target"; else echo "$target"; fi ;;
            esac
        done >> "$REG_LIST"

    # 无参数 AddCSLuaFile() → 注册自身
    if grep -qE 'AddCSLuaFile[[:space:]]*\([[:space:]]*\)' "$WORK/stripped.lua" 2>/dev/null; then
        echo "${f#"$GM_DIR"/}" >> "$REG_LIST"
    fi
done < "$FILE_LIST"

sort -u -o "$REG_LIST" "$REG_LIST"
REG_COUNT=$(grep -vc '^DIR:' "$REG_LIST" 2>/dev/null || echo 0)
DIR_COUNT=$(grep -c '^DIR:' "$REG_LIST" 2>/dev/null || echo 0)

gt_log "扫描 $GM_DIR"
gt_log "剥离注释后：字面量注册 $REG_COUNT 项，目录式注册 $DIR_COUNT 项"

# ---------------------------------------------------------------------------
# B. 注册目标必须存在
# ---------------------------------------------------------------------------
missing=0
crossfile=0
while IFS= read -r rel; do
    [ -z "$rel" ] && continue
    case "$rel" in DIR:*) continue ;; esac
    [ -f "$GM_DIR/$rel" ] && continue

    base="$(basename "$rel")"
    if [ -n "$(find "$GM_DIR" -name "$base" -type f -print -quit 2>/dev/null)" ]; then
        crossfile=$((crossfile + 1))
        continue
    fi

    fail "注册目标不存在: $rel"
    missing=$((missing + 1))
done < "$REG_LIST"

if [ "$missing" -eq 0 ]; then
    pass "全部 $REG_COUNT 个字面量注册目标都能解析到真实文件（其中 $crossfile 项为跨文件注册）"
fi

# ---------------------------------------------------------------------------
# C. cl_init.lua / shared.lua 的客户端 include 必须有注册覆盖
# ---------------------------------------------------------------------------
DYNAMIC_LIST="$WORK/dynamic.txt"
: > "$DYNAMIC_LIST"
while IFS= read -r f; do
    strip_comments "$f" 2>/dev/null
done < "$FILE_LIST" \
    | grep -oE 'include_library[[:space:]]*\([[:space:]]*"[^"]+"' \
    | sed -E 's/.*"([^"]+)"$/\1/' | sort -u > "$DYNAMIC_LIST"

is_dynamic() {
    local rel="$1" d
    while IFS= read -r d; do
        [ -z "$d" ] && continue
        case "$rel" in "$d"/*) return 0 ;; esac
    done < "$DYNAMIC_LIST"
    return 1
}

unreg=0
for entry in "cl_init.lua" "shared.lua"; do
    [ -f "$GM_DIR/$entry" ] || continue
    strip_comments "$GM_DIR/$entry" > "$WORK/entry.lua"

    while IFS= read -r inc; do
        [ -z "$inc" ] && continue
        inc="${inc//\\//}"

        case "$inc" in
            sv_*|*_sv.lua|*/server/*|mapeditor.lua|*/) continue ;;
        esac

        if [ ! -f "$GM_DIR/$inc" ]; then
            fail "$entry include 了不存在的文件: $inc"
            unreg=$((unreg + 1))
            continue
        fi

        grep -qxF "$inc" "$REG_LIST" && continue
        is_dynamic "$inc" && continue
        grep -qE 'AddCSLuaFile[[:space:]]*\([[:space:]]*\)' "$GM_DIR/$inc" 2>/dev/null && continue

        case "$inc" in
            noxapi/*|workshopfix.lua)
                warn "legacy 未单独注册（历史遗留，非本次改动引入）: $entry → $inc"
                continue ;;
        esac

        fail "$entry include 了 $inc，但整个 gamemode 目录里没有 AddCSLuaFile 覆盖它"
        unreg=$((unreg + 1))
    done < <(grep -oE 'include[[:space:]]*\([[:space:]]*"[^"]+"' "$WORK/entry.lua" 2>/dev/null \
                | sed -E 's/.*"([^"]+)"$/\1/')
done

if [ "$unreg" -eq 0 ]; then
    pass "cl_init.lua / shared.lua 的客户端 include 全部有注册覆盖"
fi

# ---------------------------------------------------------------------------
# D. 【坑 1 直接检出】客户端文件是否比服务器进程更新
# ---------------------------------------------------------------------------
if [ -z "$SERVER_PID" ]; then
    SERVER_PID=$(gt_prod_pid 2>/dev/null || true)
fi

if [ -n "${SERVER_PID:-}" ] && [ -d "/proc/$SERVER_PID" ]; then
    START_TS=$(stat -c %Y "/proc/$SERVER_PID" 2>/dev/null || echo 0)

    if [ "${START_TS:-0}" -gt 0 ]; then
        newer=0
        while IFS= read -r f; do
            m=$(stat -c %Y "$f" 2>/dev/null || echo 0)
            if [ "$m" -gt "$START_TS" ]; then
                fail "坑1：客户端文件比服务器进程新（启动后才改动）→ 必须重启 srcds 才生效: ${f#"$GM_DIR"/}"
                newer=$((newer + 1))
            fi
        done < <(find "$GM_DIR" -type f -name '*.lua' \
                    \( -name 'cl_*' -o -path '*/vgui/*' -o -name 'sh_*' \) 2>/dev/null)

        if [ "$newer" -eq 0 ]; then
            pass "客户端 Lua 均早于服务器进程启动时间（PID $SERVER_PID，$(date -d "@$START_TS" '+%H:%M:%S')）"
        fi
    fi
else
    gt_warn "没拿到服务器 PID，跳过坑 1 时间戳比对（可用 --server-pid 指定）"
fi

# ---------------------------------------------------------------------------
# 汇总
# ---------------------------------------------------------------------------
echo
gt_log "==================== 静态扫描汇总 ===================="
gt_log "FAIL=$FAILURES  WARN=$WARNINGS"

if [ "$FAILURES" -gt 0 ]; then
    gt_err "❌ 有 $FAILURES 个问题"
    exit 1
fi

if [ "$STRICT" -eq 1 ] && [ "$WARNINGS" -gt 0 ]; then
    gt_err "❌ --strict：有 $WARNINGS 个告警"
    exit 1
fi

gt_log "✅ 通过（$WARNINGS 个 legacy 告警）"
exit 0
