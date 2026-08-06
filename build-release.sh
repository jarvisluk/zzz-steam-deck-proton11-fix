#!/usr/bin/env bash
set -Eeuo pipefail

repository_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
release_dir="$repository_dir/dist"
archive_path="${1:-$release_dir/zzz-steam-deck-oneclick.tar.gz}"
checksum_path="${archive_path}.sha256"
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
install -m 755 "$repository_dir/Zenless Zone Zero (Proton 11 Fix Launcher).desktop" \
  "$staging_dir/$bundle_name/Zenless Zone Zero (Proton 11 Fix Launcher).desktop"
install -m 644 "$repository_dir/README.md" \
  "$staging_dir/$bundle_name/README.md"
install -m 644 "$repository_dir/README.zh-CN.md" \
  "$staging_dir/$bundle_name/README.zh-CN.md"

tar -czf "$archive_path" -C "$staging_dir" "$bundle_name"
printf '已生成：%s\n' "$archive_path"
if command -v sha256sum >/dev/null 2>&1; then
  digest="$(sha256sum "$archive_path" | awk '{print $1}')"
elif command -v shasum >/dev/null 2>&1; then
  digest="$(shasum -a 256 "$archive_path" | awk '{print $1}')"
else
  printf '错误：需要 sha256sum 或 shasum 来生成校验文件\n' >&2
  exit 1
fi
printf '%s  %s\n' "$digest" "$(basename "$archive_path")" >"$checksum_path"
printf 'SHA-256：%s\n' "$digest"
printf '校验文件：%s\n' "$checksum_path"
