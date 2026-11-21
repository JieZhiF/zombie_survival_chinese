#!/usr/bin/env bash
# ============================================================================
# tools/gmod-test/install-testharness.sh — 把测试 harness 同步进 srcds
# ============================================================================
# harness 源码在仓库里（可版本控制、可 review），运行时安装到
#   <srcds>/garrysmod/addons/zz_ai_testharness/
# 这样既「进了 git」，又不污染被测对象 zombie_survival_change。
#
# 幂等：每次全量 rsync --delete，删掉源里已移除的文件。
# ============================================================================

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "$HERE/lib.sh"

SRC="$HERE/harness"
DST="$GT_SRCDS_ROOT/garrysmod/addons/zz_ai_testharness"

[ -d "$SRC" ] || gt_die "找不到 harness 源目录：$SRC"

gt_log "安装测试 harness：$SRC → $DST"

command -v rsync >/dev/null || gt_die "缺少 rsync"

# 先确保目标存在（rsync --delete 需要目录已存在）
mkdir -p "$DST"

rsync -a --delete \
    --exclude '.git*' \
    --exclude '*.log' \
    "$SRC/" "$DST/"

# 打印装了些什么，便于人工核对
gt_log "安装内容："
( cd "$DST" && find . -type f | sort | sed 's/^/    /' )

# ---------------------------------------------------------------------------
# 关键：rsync --delete 会把「生成物」一起删掉
#   测试清单 lua/zz_ai_test_manifest.lua 不在源目录里（由 gen-test-manifest.sh
#   生成），所以每次安装都会被 --delete 清掉，导致 harness 报
#   "读不到测试清单" 且 total=0。这里安装完立刻重建清单。
# ---------------------------------------------------------------------------
if [ -x "$HERE/gen-test-manifest.sh" ]; then
    "$HERE/gen-test-manifest.sh" >/dev/null 2>&1 \
        && gt_log "已重建测试清单（gen-test-manifest.sh）" \
        || gt_warn "清单重建失败；手动跑一次 gen-test-manifest.sh"
fi

gt_log "完成。"
