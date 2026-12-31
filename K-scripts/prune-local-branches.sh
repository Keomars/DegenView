#!/usr/bin/env bash
#
# prune-local-branches.sh —— 清理已在 origin 同步的本地分支
#
# 用途：只要 origin 上存在同名远程分支，就删除对应的本地分支，只保留本地缓存，
# 未来可随时从 origin 重新拉取（git checkout <分支>）。
#
# 使用方法：
#   ./scripts/prune-local-branches.sh          # 交互式确认后删除
#   ./scripts/prune-local-branches.sh --dry-run # 仅预览，不删除
#   ./scripts/prune-local-branches.sh --protected=main,develop,release  # 自定义保护分支
#   ./scripts/prune-local-branches.sh -h        # 显示帮助
#
# 参数：
#   --dry-run|-n      仅列出可删除分支，不执行删除（适合 CI 预览）
#   --protected=...   以逗号分隔的保护分支名，默认 "main master develop"
#
# 注意事项：
#   1. 执行前会自动 `git fetch --prune origin` 同步远程 ref。
#   2. 仅删除 origin 上存在同名分支的本地分支；远程不存在的分支会被跳过。
#   3. 若本地分支领先于远程（有未推送提交），会被跳过，避免丢失数据。
#   4. 白名单中的分支（在脚本内 WHITELIST_RAW 中定义，支持 # 注释）、
#      当前所在分支与受保护分支（main/master/develop 及自定义）不会被删除。
#   5. 删除需输入 y 确认；--dry-run 模式不会提示确认，也不执行删除。
#   6. 远程分支已被删除且 remote-tracking ref 已 prune 的本地分支会被跳过，
#      不会误删，但可能残留“孤儿”本地分支，需人工处理。
#
set -euo pipefail

DRY_RUN=0
PROTECTED="main master develop"

# ==================== 内置白名单（在此处增删分支名） ====================
# 每行一个分支名；# 开头或行内 # 及其后为注释；空行忽略。
# main/master/develop 已通过 PROTECTED 受保护，无需在此重复。
WHITELIST_RAW="
personal/tools   # 工具集合，永远保留，即使 origin 上也存在
main             # 主分支，同步upstream release
temp             # 临时分支
"
# ======================================================================

# 解析白名单：去除注释与空白，得到纯净分支名数组
WHITELIST=()
while IFS= read -r line; do
  line="${line%%\#*}"          # 删除 # 及其后（注释）
  line="$(printf '%s' "$line" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"  # 修剪空白
  [[ -z "$line" ]] && continue
  WHITELIST+=("$line")
done <<< "$WHITELIST_RAW"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run|-n) DRY_RUN=1 ;;
    --protected=*) PROTECTED="${1#*=}" ;;
    -h|--help) echo "用法: $0 [--dry-run] [--protected=main,master]"; exit 0 ;;
    *) echo "未知参数: $1" >&2; exit 1 ;;
  esac
  shift
done

git fetch --prune origin

current=$(git rev-parse --abbrev-ref HEAD)

all=$(git branch --format='%(refname:short)' | sed 's/[* ]//g')

to_delete=()
skipped_ahead=()
skipped_no_remote=()
skipped_whitelist=()
for b in $all; do
  case " $PROTECTED " in
    *" $b "*) continue ;;
  esac
  # 白名单检查
  is_whitelisted=0
  for w in "${WHITELIST[@]}"; do
    [[ "$b" == "$w" ]] && { is_whitelisted=1; break; }
  done
  [[ $is_whitelisted -eq 1 ]] && { skipped_whitelist+=("$b"); continue; }
  [[ "$b" == "$current" ]] && continue
  git rev-parse --verify "refs/remotes/origin/$b" >/dev/null 2>&1 || {
    skipped_no_remote+=("$b")
    continue
  }
  # 若本地分支 $b 不是 origin/$b 的祖先，说明本地有未推送提交，跳过以免丢数据
  if ! git merge-base --is-ancestor "refs/heads/$b" "origin/$b" >/dev/null 2>&1; then
    skipped_ahead+=("$b")
    continue
  fi
  to_delete+=("$b")
done

if [[ ${#to_delete[@]} -gt 0 ]]; then
  echo "以下本地分支在 origin 上存在且可安全删除："
  for b in "${to_delete[@]}"; do echo "  - $b"; done
fi

if [[ ${#skipped_whitelist[@]} -gt 0 ]]; then
  echo "以下分支在白名单中，已跳过："
  for b in "${skipped_whitelist[@]}"; do echo "  - $b"; done
fi
if [[ ${#skipped_ahead[@]} -gt 0 ]]; then
  echo "以下分支本地有未推送提交，已跳过（避免丢数据）："
  for b in "${skipped_ahead[@]}"; do echo "  - $b"; done
fi
if [[ ${#skipped_no_remote[@]} -gt 0 ]]; then
  echo "以下分支远程不存在，已跳过："
  for b in "${skipped_no_remote[@]}"; do echo "  - $b"; done
fi

if [[ ${#to_delete[@]} -eq 0 ]]; then
  echo "没有可删除的本地分支。"
  exit 0
fi

if [[ $DRY_RUN -eq 1 ]]; then
  echo "(dry-run 未执行删除)"
  exit 0
fi

read -rp "确认删除以上分支? [y/N] " ans
[[ "$ans" =~ ^[Yy]$ ]] || { echo "已取消"; exit 0; }

for b in "${to_delete[@]}"; do
  git branch -d "$b" && echo "已删除: $b" || echo "删除失败: $b" >&2
done

echo "完成。未来可随时从 origin 重新拉取：git checkout <分支>"