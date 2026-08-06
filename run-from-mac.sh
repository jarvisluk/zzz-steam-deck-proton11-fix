#!/usr/bin/env bash
set -euo pipefail

target=${1:-steamdeck}
action=${2:-all}
script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
repair_script="$script_dir/repair.sh"
remote_dir=".local/share/zzz-proton11-repair"

case "$action" in
  all|ensure|status|install|apply|launch|install-desktop|rollback)
    ;;
  *)
    printf '用法：%s [SSH目标，默认 steamdeck] [all|ensure|status|install|apply|launch|install-desktop|rollback]\n' "$0" >&2
    exit 2
    ;;
esac

[[ -f "$repair_script" ]] || {
  printf '找不到 Deck 脚本：%s\n' "$repair_script" >&2
  exit 1
}

printf '[zzz-repair] 目标：%s；操作：%s\n' "$target" "$action"
ssh "$target" "mkdir -p \"\$HOME/$remote_dir\""
scp "$repair_script" "$target:$remote_dir/repair.sh"
ssh -t "$target" "chmod +x \"\$HOME/$remote_dir/repair.sh\" && \"\$HOME/$remote_dir/repair.sh\" '$action'"
