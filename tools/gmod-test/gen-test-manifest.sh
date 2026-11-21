#!/usr/bin/env bash
# ============================================================================
# tools/gmod-test/gen-test-manifest.sh — 生成测试清单（壳侧文件发现）
# ============================================================================
# [为什么由壳侧生成清单]
#   实测 GLua 的 file.Read 读不到 gamemode 的子目录：
#       file.Read("gamemodes/zombiesurvival/gamemode/zz_ai_test.lua", "LUA")      → OK
#       file.Read("gamemodes/zombiesurvival/gamemode/tests/*.luatest", "LUA")     → nil
#   未被子系统挂载过的目录，GLua 侧既枚举不到也读不到。
#   所以「发现测试文件」这件事放在壳侧做（有真实文件系统），
#   生成一份 Lua 清单让 harness 读取。副作用是好的：
#   改测试套件只需重跑本脚本 + 发一次 zs_test_now，**不用重启服务器**。
#
# [清单格式] 写到 <addon>/lua/zz_ai_test_manifest.lua，形如：
#   return {
#     generated = "2026-09-19T22:50:00+08:00",
#     tests = {
#       { name = "01_debugmenu", path = "gamemodes/zombiesurvival/gamemode/tests/01_debugmenu.luatest" },
#       ...
#     },
#   }
#   harness 侧只 include 这一个文件（它在 lua/ 根下，可读）。
#
# [用法]
#   tools/gmod-test/gen-test-manifest.sh            # 生成并做 LuaJIT 语法预检
#   tools/gmod-test/gen-test-manifest.sh --no-luajit
# ============================================================================

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "$HERE/lib.sh"

RUN_LUAJIT=1
[ "${1:-}" = "--no-luajit" ] && RUN_LUAJIT=0

# 源（仓库，可版本控制）与目标（srcds 运行时）
SRC_TESTS="$HERE/harness/lua/gamemodes/zombiesurvival/gamemode/tests"
HARNESS_DIR="$GT_SRCDS_ROOT/garrysmod/addons/zz_ai_testharness"
MANIFEST="$HARNESS_DIR/lua/zz_ai_test_manifest.lua"

# 清单里的 path 是「GLua LUA 搜索路径」视角下的相对路径
LUA_REL_PREFIX="gamemodes/zombiesurvival/gamemode/tests"

[ -d "$SRC_TESTS" ] || gt_die "找不到测试目录：$SRC_TESTS"

# ---------------------------------------------------------------------------
# 收集测试文件（按文件名排序，保证执行顺序稳定）
# ---------------------------------------------------------------------------
mapfile -t TESTS < <(find "$SRC_TESTS" -maxdepth 1 -type f -name '*.luatest' -printf '%f\n' | sort)

if [ "${#TESTS[@]}" -eq 0 ]; then
    gt_die "在 $SRC_TESTS 下没找到任何 .luatest 测试文件"
fi

# ---------------------------------------------------------------------------
# LuaJIT 语法预检（在起服/触发之前就失败，省时间）
# ---------------------------------------------------------------------------
if [ "$RUN_LUAJIT" -eq 1 ]; then
    if command -v luajit >/dev/null 2>&1; then
        bad=0
        for f in "${TESTS[@]}"; do
            if ! luajit -bl "$SRC_TESTS/$f" >/dev/null 2>&1; then
                gt_err "语法错误：$f"
                luajit -bl "$SRC_TESTS/$f" 2>&1 | head -3 | sed 's/^/    /'
                bad=$((bad + 1))
            fi
        done
        [ "$bad" -gt 0 ] && gt_die "$bad 个测试文件语法错误，先修再生成清单"
        gt_log "LuaJIT 预检通过（${#TESTS[@]} 个测试文件）"
    else
        gt_warn "未安装 luajit，跳过语法预检"
    fi
fi

# ---------------------------------------------------------------------------
# 写清单
# ---------------------------------------------------------------------------
mkdir -p "$(dirname "$MANIFEST")"

{
    echo "-- 由 tools/gmod-test/gen-test-manifest.sh 自动生成，请勿手改"
    echo "-- 生成时间: $(date -Is)"
    echo "-- 源目录  : $SRC_TESTS"
    echo "return {"
    echo "	generated = \"$(date -Is)\","
    echo "	tests = {"
    for f in "${TESTS[@]}"; do
        name="${f%.luatest}"
        echo "		{ name = \"$name\", path = \"$LUA_REL_PREFIX/$f\" },"
    done
    echo "	},"
    echo "}"
} > "$MANIFEST"

gt_log "已生成清单：$MANIFEST"
gt_log "测试项（${#TESTS[@]} 个）："
for f in "${TESTS[@]}"; do
    printf '    %s (%s 字节)\n' "${f%.luatest}" "$(stat -c %s "$SRC_TESTS/$f")"
done
