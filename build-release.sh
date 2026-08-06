#!/usr/bin/env bash
set -Eeuo pipefail

repository_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
release_dir="$repository_dir/dist"
archive_path="${1:-$release_dir/zzz-steam-deck-oneclick.tar.gz}"
bundle_name="zzz-steam-deck-oneclick"

mkdir -p "$release_dir"
staging_dir=$(mktemp -d "${TMPDIR:-/tmp}/zzz-steam-deck-release.XXXXXX")
cleanup_staging() {
  [[ -d "$staging_dir" ]] && rm -rf -- "$staging_dir"
}
trap cleanup_staging EXIT

mkdir "$staging_dir/$bundle_name"
install -m 755 "$repository_dir/repair.sh" \
  "$staging_dir/$bundle_name/repair.sh"
install -m 755 "$repository_dir/绝区零（Proton 11 修复启动）.desktop" \
  "$staging_dir/$bundle_name/绝区零（Proton 11 修复启动）.desktop"
install -m 644 "$repository_dir/README.md" \
  "$staging_dir/$bundle_name/README.md"

tar -czf "$archive_path" -C "$staging_dir" "$bundle_name"
printf '已生成：%s\n' "$archive_path"
if command -v sha256sum >/dev/null 2>&1; then
  sha256sum "$archive_path"
elif command -v shasum >/dev/null 2>&1; then
  shasum -a 256 "$archive_path"
fi
