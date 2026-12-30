#!/usr/bin/env bash
#
# merge-integration.sh —— 从 main 建立集成分支并合并多个 origin/ 分支
#
# 用法:
#   ./scripts/merge-integration.sh
#   或: bash scripts/merge-integration.sh
#
# 行为:
#   1. 确认当前在 main 分支，并拉取最新 origin/main
#   2. 新建分支 personal/integration<YYYYMMDD>
#   3. 逐个合并 MERGE_BRANCHES 中列出的 origin/<分支>
#   4. 合并若报错，执行 git merge --abort，跳过该分支，继续下一只
#   5. 最后在控制台打印合并报告（成功 / 失败 / 跳过）
#
# 注意事项:
#   - 请先在脚本内 MERGE_BRANCHES 数组中维护要合并的分支，每条可加行注释
#     （注释从 '#' 开始，不会影响合并）。
#   - 合并过程中若产生冲突，脚本会 abort 并记为失败，不会自动解决冲突。
#   - 新建分支若已存在，脚本会退出，避免覆盖。
#   - 建议在干净的工作区（git status 无未提交更改）下运行。
#   - 该脚本只读取 origin 远程分支，不会推送新建分支。

set -uo pipefail

BASE_BRANCH="main"
REMOTE="origin"
DATE_SUFFIX="$(date +%Y%m%d)"
NEW_BRANCH="personal/integration${DATE_SUFFIX}"

# 要合并的分支列表，每条格式: "origin/<分支名> # 行注释"
# 分支名与注释之间用空格 + # 分隔，脚本会在 '#' 处截断取分支名。
MERGE_BRANCHES=(
  "origin/feature/watchlist-add-local-source       # watchlist: 添加本地数据源"
  "origin/fix/indicator-legend-disappearing-in-sub-panes  # 指标图例在子面板消失"
   "origin/fix/improve-icon-clarity-pine-studio  # 脚本Pine icon"
   "origin/feature/data-sources-toolbar  # 读取所有local source"
   "origin/feat/object-tree-settings     # 对象树object设置"
   "origin/feat/price-axis-lock          # 锁定Y轴"
   "origin/fix/setting-popover-switch    # 对象设置切换"
   "origin/feat/indicators-toolbar-menu  # 指标收藏下拉菜单"
   "origin/feat/chart-values-line-stats  # 年化, 最大回撤, 卡玛, 夏普, 波动"
   "origin/feat/pine-plot-dashed-dotted  # 指标脚本pine支持虚线/断点"
   "origin/feat/high-low-price-lines     # 指标脚本pine支持虚线/断点"

  # 下面示例，按需取消注释并添加：
  # "origin/fix/setting-popover-switch             # 设置弹窗开关修复"
)

log()  { printf '%s\n' "$*"; }
err()  { printf '错误: %s\n' "$*" >&2; }

# 拆分条目：取 '#' 前的内容，去掉首尾空白
branch_of() {
  local entry="$1"
  entry="${entry%%#*}"
  local trimmed
  trimmed="$(printf '%s' "$entry" | xargs)"
  printf '%s' "$trimmed"
}

main() {
  # 工作区干净检查
  if ! git diff --quiet || ! git diff --cached --quiet; then
    err "工作区有未提交更改，请先提交或暂存后再运行。"
    exit 1
  fi

  local current
  current="$(git rev-parse --abbrev-ref HEAD)"
  if [ "$current" != "$BASE_BRANCH" ]; then
    log "当前在分支 '$current'，切换到 '$BASE_BRANCH'..."
    git checkout "$BASE_BRANCH" || { err "无法切换到 $BASE_BRANCH"; exit 1; }
  fi

  log "拉取 $REMOTE/$BASE_BRANCH 最新..."
  git fetch "$REMOTE" "$BASE_BRANCH" || { err "获取 $REMOTE/$BASE_BRANCH 失败"; exit 1; }
  git merge --ff-only "$REMOTE/$BASE_BRANCH" || { err "主分支非快进，请手动处理后再运行"; exit 1; }

  # 检查新分支是否已存在
  if git rev-parse --verify "$NEW_BRANCH" >/dev/null 2>&1; then
    err "分支 '$NEW_BRANCH' 已存在，请先删除或更换日期后再运行。"
    exit 1
  fi

  log "新建集成分支 '$NEW_BRANCH'..."
  git checkout -b "$NEW_BRANCH" || { err "无法新建分支 $NEW_BRANCH"; exit 1; }

  local ok=0 fail=0 skipped=0
  local ok_list=() fail_list=()

  for entry in "${MERGE_BRANCHES[@]}"; do
    local br
    br="$(branch_of "$entry")"
    [ -z "$br" ] && continue

    log "------------------------------------------------------------"
    log "合并: $br"
    git fetch "$REMOTE" "${br#origin/}" >/dev/null 2>&1 || true

    if git merge --no-edit "$br" >/dev/null 2>&1; then
      log "  -> 合并成功: $br"
      ok=$((ok + 1))
      ok_list+=("$br")
    else
      err "  -> 合并失败: $br"
      git merge --abort >/dev/null 2>&1 || true
      fail=$((fail + 1))
      fail_list+=("$br")
    fi
  done

  # 报告
  log ""
  log "================ 集成合并报告 ================"
  log "目标分支: $NEW_BRANCH (基于 $REMOTE/$BASE_BRANCH)"
  log "成功: $ok  失败: $fail  跳过: $skipped"
  if [ "${#ok_list[@]}" -gt 0 ]; then
    log "--- 成功 ---"
    for b in "${ok_list[@]}"; do log "  [OK] $b"; done
  fi
  if [ "${#fail_list[@]}" -gt 0 ]; then
    log "--- 失败 ---"
    for b in "${fail_list[@]}"; do log "  [FAIL] $b"; done
  fi
  log "============================================="
}

main "$@"
