#!/usr/bin/env bash
set -euo pipefail

# 一键推送脚本（支持 HTTPS/PAT 与 SSH）
# 用法示例：
# 1) HTTPS:
#    ./push_to_github.sh --repo https://github.com/<user>/<repo>.git --branch work --mode https
# 2) SSH:
#    ./push_to_github.sh --repo git@github.com:<user>/<repo>.git --branch work --mode ssh
# 3) HTTPS 失败后自动回退到 SSH：
#    ./push_to_github.sh --repo https://github.com/<user>/<repo>.git --branch work --mode https --auto-fallback
# 4) 关闭代理后推送（可选）：
#    ./push_to_github.sh --repo https://github.com/<user>/<repo>.git --branch work --mode https --no-proxy

REPO_URL=""
BRANCH=""
MODE="https"
NO_PROXY_PUSH="false"
AUTO_FALLBACK="false"
SSH_REPO_URL=""

print_help() {
  cat <<USAGE
Usage:
  $0 --repo <repo_url> --branch <branch_name> [--mode https|ssh] [--no-proxy] [--auto-fallback] [--ssh-repo <ssh_repo_url>]

Options:
  --repo           远程仓库地址（必填）
  --branch         需要推送的本地分支（必填）
  --mode           推送模式：https 或 ssh（默认 https）
  --no-proxy       推送时临时清空代理环境变量
  --auto-fallback  https 推送失败时，自动切换到 ssh 再试一次
  --ssh-repo       指定回退使用的 SSH 仓库地址（默认由 --repo 自动转换）
  -h, --help       显示帮助
USAGE
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --repo)
      REPO_URL="${2:-}"
      shift 2
      ;;
    --branch)
      BRANCH="${2:-}"
      shift 2
      ;;
    --mode)
      MODE="${2:-}"
      shift 2
      ;;
    --no-proxy)
      NO_PROXY_PUSH="true"
      shift
      ;;
    --auto-fallback)
      AUTO_FALLBACK="true"
      shift
      ;;
    --ssh-repo)
      SSH_REPO_URL="${2:-}"
      shift 2
      ;;
    -h|--help)
      print_help
      exit 0
      ;;
    *)
      echo "[ERROR] 未知参数: $1"
      print_help
      exit 1
      ;;
  esac
done

if [[ -z "$REPO_URL" || -z "$BRANCH" ]]; then
  echo "[ERROR] --repo 与 --branch 为必填参数。"
  print_help
  exit 1
fi

if [[ "$MODE" != "https" && "$MODE" != "ssh" ]]; then
  echo "[ERROR] --mode 只能是 https 或 ssh。"
  exit 1
fi

if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo "[ERROR] 当前目录不是 git 仓库。"
  exit 1
fi

if ! git show-ref --verify --quiet "refs/heads/$BRANCH"; then
  echo "[ERROR] 本地分支不存在: $BRANCH"
  exit 1
fi

CURRENT_BRANCH="$(git branch --show-current)"
if [[ "$CURRENT_BRANCH" != "$BRANCH" ]]; then
  echo "[INFO] 当前分支为 $CURRENT_BRANCH，切换到 $BRANCH"
  git checkout "$BRANCH"
fi

if [[ -n "$(git status --short)" ]]; then
  echo "[WARN] 工作区有未提交修改，建议先提交后再推送。"
fi

push_once() {
  if [[ "$NO_PROXY_PUSH" == "true" ]]; then
    echo "[INFO] 推送时临时禁用代理环境变量。"
    env -u http_proxy -u https_proxy -u HTTP_PROXY -u HTTPS_PROXY git push -u origin "$BRANCH"
  else
    git push -u origin "$BRANCH"
  fi
}

derive_ssh_url() {
  local input="$1"
  if [[ "$input" =~ ^https://github.com/(.+)/(.+)\.git$ ]]; then
    echo "git@github.com:${BASH_REMATCH[1]}/${BASH_REMATCH[2]}.git"
    return 0
  fi
  return 1
}

set_origin() {
  local url="$1"
  if git remote get-url origin >/dev/null 2>&1; then
    git remote set-url origin "$url"
    echo "[INFO] 已更新 origin: $url"
  else
    git remote add origin "$url"
    echo "[INFO] 已新增 origin: $url"
  fi
}

# 首次推送
set_origin "$REPO_URL"

if [[ "$MODE" == "ssh" ]]; then
  echo "[INFO] 使用 SSH 推送。"
  if ! ssh -T git@github.com >/dev/null 2>&1; then
    echo "[WARN] SSH 连通测试未通过，可能首次连接或未配置公钥，仍继续尝试 push。"
  fi
fi

set +e
push_once
PUSH_RC=$?
set -e

if [[ $PUSH_RC -eq 0 ]]; then
  echo "[OK] 推送完成。"
  exit 0
fi

if [[ "$AUTO_FALLBACK" != "true" || "$MODE" != "https" ]]; then
  echo "[ERROR] 推送失败，退出码: $PUSH_RC"
  exit $PUSH_RC
fi

echo "[WARN] HTTPS 推送失败，尝试回退到 SSH..."

if [[ -z "$SSH_REPO_URL" ]]; then
  if ! SSH_REPO_URL="$(derive_ssh_url "$REPO_URL")"; then
    echo "[ERROR] 无法从 --repo 自动推导 SSH 地址，请通过 --ssh-repo 明确传入。"
    exit $PUSH_RC
  fi
fi

set_origin "$SSH_REPO_URL"
if ! ssh -T git@github.com >/dev/null 2>&1; then
  echo "[WARN] SSH 连通测试未通过，仍继续尝试 SSH push。"
fi

if push_once; then
  echo "[OK] 已通过 SSH 回退推送成功。"
  exit 0
fi

echo "[ERROR] HTTPS 与 SSH 推送均失败。"
exit 1
