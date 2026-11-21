#!/usr/bin/env bash
# ============================================================================
# tools/gmod-test/pure-logic/run.sh — 纯逻辑测试（不启 srcds，luajit 直跑）
# ============================================================================
# [为什么有这层] run-headless.sh 一次 gate 要起服 1~3 分钟；而 damage-rule
# sequence / effect-tick 调度器 / world-object health module 的核心是纯逻辑
# （假 dmginfo、假 ent、假玩家即可驱动）。这层用 luajit 直跑 module 文件 +
# 假对象测试，秒级反馈，也是工单 09/10/23「规则层具备假 dmginfo 的纯逻辑
# 测试 / 调度器具备纯逻辑测试」的载体。
#
# [module 加载方式] 测试 dofile 仓库里的 gamemode 源文件本体（sv_objecthealth.lua
# 等）——module 文件本身无引擎依赖（只在调用期用 GLua 全局，测试负责打桩），
# 所以测的就是上线的那份代码，不是复制品。
#
# [用法] tools/gmod-test/pure-logic/run.sh
# [退出码] 0 = 全部通过；1 = 有失败
# ============================================================================
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export ZS_GAMEMODE_DIR="${ZS_GAMEMODE_DIR:-$HERE/../../../gamemodes/zombiesurvival/gamemode}"

command -v luajit >/dev/null 2>&1 || { echo "[pure-logic] 找不到 luajit"; exit 1; }

STATUS=0
for t in "$HERE"/test_*.lua; do
    name="$(basename "$t")"
    if out="$(luajit "$t" 2>&1)"; then
        echo "[pure-logic] PASS $name"
        echo "$out" | sed -n 's/^/    /p'
    else
        echo "[pure-logic] FAIL $name"
        echo "$out" | sed -n 's/^/    /p'
        STATUS=1
    fi
done

if [ "$STATUS" -eq 0 ]; then
    echo "[pure-logic] ✅ 全部通过"
else
    echo "[pure-logic] ❌ 有失败"
fi
exit "$STATUS"
