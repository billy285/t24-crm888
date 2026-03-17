#!/usr/bin/env bash
set -euo pipefail

# 一键推送脚本（支持 HTTPS/PAT 与 SSH）
# 用法示例：
# 1) HTTPS:
#    ./push_to_github.sh --repo https://github.com/<user>/<repo>.git --branch work --mode https
# 2) SSH:
#    ./push_to_github.sh --repo git@github.com:<user>/<repo>.git --branch work --mode ssh
# 3) 关闭代理后推送（可选）：
#    ./push_to_github.sh --repo https://github.com/<user>/<repo>.git --branch work --mode https --no-proxy

REPO_URL=""
BRANCH=""
MODE="https"
NO_PROXY_PUSH="false"

print_help() {
  cat <<USAGE
Usage:
  $0 --repo <repo_url> --branch <branch_name> [--mode https|ssh] [--no-proxy]

Options:
  --repo      远程仓库地址（必填）
  --branch    需要推送的本地分支（必填）
  --mode      推送模式：https 或 ssh（默认 https）
  --no-proxy  推送时临时清空代理环境变量
  -h, --help  显示帮助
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

if git remote get-url origin >/dev/null 2>&1; then
  git remote set-url origin "$REPO_URL"
  echo "[INFO] 已更新 origin: $REPO_URL"
else
  git remote add origin "$REPO_URL"
  echo "[INFO] 已新增 origin: $REPO_URL"
fi

if [[ "$MODE" == "ssh" ]]; then
  echo "[INFO] 使用 SSH 推送。"
  if ! ssh -T git@github.com >/dev/null 2>&1; then
    echo "[WARN] SSH 连通测试未通过，可能首次连接或未配置公钥，仍继续尝试 push。"
  fi
fi

if [[ "$NO_PROXY_PUSH" == "true" ]]; then
  echo "[INFO] 推送时临时禁用代理环境变量。"
  env -u http_proxy -u https_proxy -u HTTP_PROXY -u HTTPS_PROXY \
    git push -u origin "$BRANCH"
else
  git push -u origin "$BRANCH"
fi

echo "[OK] 推送完成。"
