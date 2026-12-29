#!/usr/bin/env bash
# ============================================================================
# tools/deploy-docs.sh — 把 docs/ 构建产物推到 1Panel 的静态站点（自托管文档）
# ============================================================================
# [为什么需要]
#   文档站不再只走 GitHub Pages：正式地址是 https://zxyycommunity.dpdns.org/，
#   由 1Panel 的静态站点提供。产物要跨机落到 OpenResty 容器的挂载目录里，
#   那个目录 root 所有，本机普通账号写不进去，只能 docker cp 进容器再解包。
#   这条链路有五个环节（构建 / 打包 / 上传 / 解包 / 探测），任何一环失败
#   都不该让人再手敲一遍，所以收敛成一条命令。
#
# [用法]
#   tools/deploy-docs.sh                 # 构建 + 部署 + 探测
#   tools/deploy-docs.sh --skip-build    # 不重新构建，直接推现有 dist
#   tools/deploy-docs.sh --dry-run       # 只构建打包，不碰服务器
#   tools/deploy-docs.sh --help
#
# [环境变量]
#   DOCS_SSH         ssh 目标（部署时必填，例如 user@host）
#   DOCS_SSH_KEY     私钥路径，默认 ~/.ssh/id_rsa（文件不存在则交给 ssh 自己挑）
#   DOCS_SSH_STRICT_HOST_KEY_CHECKING  SSH 主机密钥校验策略，默认 yes
#   DOCS_CONTAINER   1Panel 的 OpenResty 容器名（部署时必填）
#   DOCS_SITE_DIR    容器内站点根目录，默认 /www/sites/zxyycommunity/index
#   DOCS_URL         部署后探测的地址，默认 https://zxyycommunity.dpdns.org/
#   DOCS_PROBE_PATH  额外探测的一个子路径，默认 /ui/inventory
#
# 退出码：0 = 部署且探测通过；1 = 构建/上传/解包/探测失败；2 = 环境缺失。
# ============================================================================

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DOCS_DIR="$REPO_ROOT/docs"
DIST_DIR="$DOCS_DIR/.vitepress/dist"

DOCS_SSH="${DOCS_SSH:-}"
DOCS_SSH_KEY="${DOCS_SSH_KEY:-$HOME/.ssh/id_rsa}"
DOCS_SSH_STRICT_HOST_KEY_CHECKING="${DOCS_SSH_STRICT_HOST_KEY_CHECKING:-yes}"
DOCS_CONTAINER="${DOCS_CONTAINER:-}"
DOCS_SITE_DIR="${DOCS_SITE_DIR:-/www/sites/zxyycommunity/index}"
DOCS_URL="${DOCS_URL:-https://zxyycommunity.dpdns.org/}"
DOCS_PROBE_PATH="${DOCS_PROBE_PATH:-/ui/inventory}"
REMOTE_TARBALL="/tmp/zs-docs-dist.tar.gz"

SKIP_BUILD=0
DRY_RUN=0

usage() {
    sed -n '2,30p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --skip-build) SKIP_BUILD=1 ;;
        --dry-run) DRY_RUN=1 ;;
        -h|--help) usage; exit 0 ;;
        *)
            echo "未知参数：$1（用 --help 看用法）" >&2
            exit 2
            ;;
    esac
    shift
done

log() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
die() { printf '\033[1;31m[fail]\033[0m %s\n' "$*" >&2; exit 1; }

# ---------------------------------------------------------------- 环境检查 ---
command -v node >/dev/null || die "找不到 node（需要 Node 18+）"
command -v tar >/dev/null || die "找不到 tar"

if [[ "$DRY_RUN" -eq 0 ]]; then
    command -v ssh >/dev/null || die "找不到 ssh"
    command -v scp >/dev/null || die "找不到 scp"
    [[ -n "$DOCS_SSH" ]] || die "未设置 DOCS_SSH（请显式提供 user@host）"
    [[ -n "$DOCS_CONTAINER" ]] || die "未设置 DOCS_CONTAINER（请显式提供容器名）"
    [[ "$DOCS_CONTAINER" =~ ^[A-Za-z0-9][A-Za-z0-9_.-]*$ ]] || die "DOCS_CONTAINER 含非法字符：$DOCS_CONTAINER"
    [[ "$DOCS_SITE_DIR" =~ ^/www/sites/[A-Za-z0-9._-]+(/[A-Za-z0-9._-]+)*$ ]] || die "DOCS_SITE_DIR 必须位于 /www/sites/ 下且不含特殊字符或 ..：$DOCS_SITE_DIR"
    [[ "$DOCS_SITE_DIR" != *".."* ]] || die "DOCS_SITE_DIR 不允许包含 ..：$DOCS_SITE_DIR"
    [[ "$REMOTE_TARBALL" =~ ^/tmp/[A-Za-z0-9._-]+$ ]] || die "REMOTE_TARBALL 非法：$REMOTE_TARBALL"
fi

TARBALL="$(mktemp -t zs-docs-dist.XXXXXX.tar.gz)"
trap 'rm -f "$TARBALL"' EXIT

# ------------------------------------------------------------------ 构建 ---
if [[ "$SKIP_BUILD" -eq 0 ]]; then
    log "生成文件地图 + 构建（docs/）"
    if [[ ! -d "$DOCS_DIR/node_modules" ]]; then
        log "node_modules 缺失，先 npm ci"
        (cd "$DOCS_DIR" && npm ci) || die "npm ci 失败"
    fi
    (cd "$DOCS_DIR" && node scripts/gen-filemap.mjs) || die "gen-filemap 失败"
    (cd "$DOCS_DIR" && npm run build) || die "vitepress build 失败"
else
    log "跳过构建，使用现有 dist"
fi

[[ -f "$DIST_DIR/index.html" ]] || die "产物不存在：$DIST_DIR/index.html"

# ------------------------------------------------------------------ 打包 ---
log "打包产物"
tar czf "$TARBALL" -C "$DIST_DIR" .
SIZE="$(du -h "$TARBALL" | cut -f1)"
log "包大小 $SIZE"

if [[ "$DRY_RUN" -eq 1 ]]; then
    log "dry-run：跳过上传，临时包在 $TARBALL"
    trap - EXIT
    exit 0
fi

# ------------------------------------------------------------------ 上传 ---
SSH_OPTS=(-o BatchMode=yes -o ConnectTimeout=10 -o "StrictHostKeyChecking=$DOCS_SSH_STRICT_HOST_KEY_CHECKING")
SSH_BIN=(ssh "${SSH_OPTS[@]}")
SCP_BIN=(scp "${SSH_OPTS[@]}")
if [[ -f "$DOCS_SSH_KEY" ]]; then
    SSH_BIN+=(-i "$DOCS_SSH_KEY")
    SCP_BIN+=(-i "$DOCS_SSH_KEY")
fi

log "上传到 $DOCS_SSH:$REMOTE_TARBALL"
"${SCP_BIN[@]}" "$TARBALL" "$DOCS_SSH:$REMOTE_TARBALL" || die "scp 失败"

# ------------------------------------------------------------------ 解包 ---
# 保留 .well-known（ACME 验证）与 .user.ini/.htaccess，其余旧文件清掉再解包，
# 否则 VitePress 每次 hash 变更都会把旧 assets 留在目录里。
log "写入 $DOCS_CONTAINER:$DOCS_SITE_DIR"
printf -v q_tarball '%q' "$REMOTE_TARBALL"
printf -v q_container '%q' "$DOCS_CONTAINER"
printf -v q_site_dir '%q' "$DOCS_SITE_DIR"
remote_cmd="set -eu
tarball=${q_tarball}
container=${q_container}
site_dir=${q_site_dir}
docker cp -- \"\$tarball\" \"\${container}:\${tarball}\"
docker exec \"\$container\" sh -eu -c '
  site_dir=\"\$1\"
  tarball=\"\$2\"
  case \"\$site_dir\" in
    /www/sites/*) ;;
    *) echo \"refusing unsafe site_dir: \$site_dir\" >&2; exit 1 ;;
  esac
  cd \"\$site_dir\"
  find . -mindepth 1 -maxdepth 1 ! -name \".well-known\" ! -name \".user.ini\" ! -name \".htaccess\" -exec rm -rf {} +
  tar -xzf \"\$tarball\"
  chmod -R a+rX .
  rm -f \"\$tarball\"
' _ \"\$site_dir\" \"\$tarball\"
rm -f -- \"\$tarball\""
"${SSH_BIN[@]}" "$DOCS_SSH" "$remote_cmd" || die "远端解包失败"

# ------------------------------------------------------------------ 探测 ---
log "探测 $DOCS_URL"
code_root="$(curl -s -o /dev/null -w '%{http_code}' --max-time 20 "$DOCS_URL" || true)"
code_probe="$(curl -s -o /dev/null -w '%{http_code}' --max-time 20 "${DOCS_URL%/}$DOCS_PROBE_PATH" || true)"

if [[ "$code_root" != "200" || "$code_probe" != "200" ]]; then
    die "探测失败：首页 $code_root，$DOCS_PROBE_PATH $code_probe"
fi

log "完成：首页 200，$DOCS_PROBE_PATH 200"
