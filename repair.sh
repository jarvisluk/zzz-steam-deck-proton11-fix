#!/usr/bin/env bash
set -Eeuo pipefail

DWPROTON_VERSION="${DWPROTON_VERSION:-11.0-2}"
TOOL_NAME="dwproton-${DWPROTON_VERSION}-x86_64"
ARCHIVE_NAME="${TOOL_NAME}.tar.xz"
DOWNLOAD_BASE="https://dawn.wine/dawn-winery/dwproton/releases/download/dwproton-${DWPROTON_VERSION}"
ARCHIVE_URL="${DOWNLOAD_BASE}/${ARCHIVE_NAME}"

# Pinned checksum published with dwproton 11.0-2. Override only when deliberately
# testing another version and after verifying its release checksum independently.
if [[ "$DWPROTON_VERSION" == "11.0-2" ]]; then
  EXPECTED_SHA512="adbf8d3bfce0436525b10e3e18817592a906546b7b6cdcb6f084c7e1ecd913003c5f40b005cba79c8bea792804f571485202f429e1265fefcb5d04f0026f5f17"
else
  EXPECTED_SHA512="${DWPROTON_SHA512:-}"
fi

MATCH_EXE="${ZZZ_MATCH_EXE:-ZenlessZoneZero.exe}"
REQUIRED_LAUNCH_ENV="PROTON_USE_XALIA=0"
REPAIR_ROOT="${ZZZ_REPAIR_ROOT:-$HOME/.local/share/zzz-proton11-repair}"
DOWNLOAD_DIR="$REPAIR_ROOT/downloads"
BACKUP_ROOT="$REPAIR_ROOT/backups"
LATEST_BACKUP_FILE="$REPAIR_ROOT/latest-backup"

log() {
  printf '[zzz-repair] %s\n' "$*"
}

die() {
  printf '[zzz-repair] error: %s\n' "$*" >&2
  exit 1
}

usage() {
  cat <<'EOF'
Steam Deck《绝区零》Proton 11 修复工具

用法：
  repair.sh status       检查快捷方式、兼容层、启动参数和游戏 DLL
  repair.sh install      下载、校验并安装 dwproton 11.0-2
  repair.sh apply        备份 Steam 配置并应用兼容层/启动参数
  repair.sh ensure       缺少修复时才安装/应用，已生效则只检查
  repair.sh all          ensure 的别名
  repair.sh launch       检查/修复后启动 Steam 里的《绝区零》
  repair.sh install-desktop  在 Deck 桌面创建一键启动图标
  repair.sh rollback     恢复最近一次 apply 前的 Steam 配置

可选环境变量：
  ZZZ_STEAM_ROOT         Steam 根目录（默认自动检测）
  ZZZ_REPAIR_ROOT        下载和备份目录
  ZZZ_MATCH_EXE          快捷方式 exe 匹配文本
  ZZZ_NO_RESTART=1       修改后不自动重启 Steam

本脚本不替换 MHYPBase.dll，也不会删除游戏、前缀或 Proton。
EOF
}

require_command() {
  command -v "$1" >/dev/null 2>&1 || die "缺少命令：$1"
}

detect_steam_root() {
  if [[ -n "${ZZZ_STEAM_ROOT:-}" ]]; then
    STEAM_ROOT="$ZZZ_STEAM_ROOT"
  elif [[ -d "$HOME/.local/share/Steam" ]]; then
    STEAM_ROOT="$HOME/.local/share/Steam"
  elif [[ -d "$HOME/.steam/root" ]]; then
    STEAM_ROOT="$HOME/.steam/root"
  else
    die "找不到 Steam 根目录；请设置 ZZZ_STEAM_ROOT"
  fi

  COMPAT_TOOLS_DIR="$STEAM_ROOT/compatibilitytools.d"
  STEAM_CONFIG="$STEAM_ROOT/config/config.vdf"
  STEAM_SCRIPT="$STEAM_ROOT/steam.sh"
  [[ -f "$STEAM_CONFIG" ]] || die "找不到 Steam 配置：$STEAM_CONFIG"
}

check_platform() {
  [[ "$(uname -s)" == "Linux" ]] || die "请在 Steam Deck/Linux 上运行此脚本"
  require_command python3
  require_command sha512sum
  detect_steam_root
}

# Emits one field per line: shortcuts file, entry, app name, exe, launch
# options, computed 32-bit app id, computed 64-bit game id.
find_shortcut() {
  python3 - "$STEAM_ROOT" "$MATCH_EXE" <<'PY'
import binascii
import glob
import struct
import sys

OBJECT, STRING, INT32, FLOAT32, POINTER64 = 0, 1, 2, 3, 4
WSTRING, COLOR, UINT64, END, INT64 = 5, 6, 7, 8, 9

def read_cstring(data, offset):
    end = data.index(0, offset)
    return data[offset:end].decode("utf-8", "surrogateescape"), end + 1

def read_wstring(data, offset):
    end = offset
    while data[end:end + 2] != b"\0\0":
        end += 2
    return data[offset:end].decode("utf-16-le", "surrogatepass"), end + 2

def parse_object(data, offset=0):
    fields = []
    fixed = {INT32: 4, FLOAT32: 4, POINTER64: 8, COLOR: 4, UINT64: 8, INT64: 8}
    while True:
        field_type = data[offset]
        offset += 1
        if field_type == END:
            return fields, offset
        key, offset = read_cstring(data, offset)
        if field_type == OBJECT:
            value, offset = parse_object(data, offset)
        elif field_type == STRING:
            value, offset = read_cstring(data, offset)
        elif field_type == WSTRING:
            value, offset = read_wstring(data, offset)
        elif field_type in fixed:
            size = fixed[field_type]
            value = data[offset:offset + size]
            offset += size
        else:
            raise ValueError(f"unsupported binary VDF type {field_type}")
        fields.append([field_type, key, value])

def value(fields, wanted):
    for field_type, key, item in fields:
        if key.casefold() != wanted.casefold():
            continue
        if field_type == INT32:
            return str(struct.unpack("<I", item)[0])
        return item
    return ""

steam_root, match = sys.argv[1:]
matches = []
pattern = steam_root + "/userdata/*/config/shortcuts.vdf"
for path in glob.glob(pattern):
    try:
        data = open(path, "rb").read()
        root, offset = parse_object(data)
        if offset != len(data) or len(root) != 1 or root[0][1].casefold() != "shortcuts":
            continue
        for field_type, entry_key, entry in root[0][2]:
            if field_type != OBJECT:
                continue
            exe = value(entry, "Exe")
            if match.casefold() not in exe.casefold():
                continue
            name = value(entry, "AppName")
            options = value(entry, "LaunchOptions")
            appid = binascii.crc32((exe + name).encode("utf-8", "surrogateescape")) | 0x80000000
            gameid = (appid << 32) | 0x02000000
            matches.append((path, entry_key, name, exe, options, str(appid), str(gameid)))
    except (OSError, ValueError, IndexError):
        continue

if len(matches) != 1:
    print(f"expected exactly one shortcut matching {match!r}, found {len(matches)}", file=sys.stderr)
    raise SystemExit(2)
print("\n".join(matches[0]))
PY
}

load_shortcut() {
  local -a shortcut_fields
  mapfile -t shortcut_fields < <(find_shortcut) || die "无法唯一定位《绝区零》快捷方式"
  [[ "${#shortcut_fields[@]}" -eq 7 ]] || die "快捷方式信息字段数量异常"
  SHORTCUT_FILE="${shortcut_fields[0]}"
  SHORTCUT_ENTRY="${shortcut_fields[1]}"
  SHORTCUT_NAME="${shortcut_fields[2]}"
  SHORTCUT_EXE="${shortcut_fields[3]}"
  SHORTCUT_OPTIONS="${shortcut_fields[4]}"
  ZZZ_APPID="${shortcut_fields[5]}"
  ZZZ_GAMEID="${shortcut_fields[6]}"
  [[ -n "$SHORTCUT_FILE" && -n "$ZZZ_APPID" ]] || die "快捷方式信息不完整"
}

current_mapping() {
  python3 - "$STEAM_CONFIG" "$ZZZ_APPID" <<'PY'
import re
import sys

text = open(sys.argv[1], encoding="utf-8").read()
appid = re.escape(sys.argv[2])
pattern = re.compile(
    rf'"{appid}"\s*\{{\s*"name"\s*"([^"]*)"\s*'
    rf'"config"\s*"[^"]*"\s*"priority"\s*"[^"]*"\s*\}}'
)
matches = pattern.findall(text)
print(matches[-1] if matches else "<未设置>")
PY
}

stop_steam() {
  if ! pgrep -x steam >/dev/null 2>&1 && ! pgrep -x steamwebhelper >/dev/null 2>&1; then
    log "Steam 已停止"
    return
  fi

  require_command steam
  log "正在正常退出 Steam…"
  steam -shutdown >"$REPAIR_ROOT/steam-shutdown.log" 2>&1 &
  local shutdown_pid=$!
  local i
  for i in $(seq 1 40); do
    if ! pgrep -x steam >/dev/null 2>&1 && ! pgrep -x steamwebhelper >/dev/null 2>&1; then
      wait "$shutdown_pid" 2>/dev/null || true
      log "Steam 已退出"
      return
    fi
    sleep 1
  done
  die "Steam 在 40 秒内未退出；未修改配置，请手动退出 Steam 后重试"
}

restart_steam() {
  if [[ "${ZZZ_NO_RESTART:-0}" == "1" ]]; then
    log "已按 ZZZ_NO_RESTART=1 跳过 Steam 重启"
    return
  fi
  [[ -x "$STEAM_SCRIPT" ]] || die "找不到 Steam 启动脚本：$STEAM_SCRIPT"
  local restart_log="$REPAIR_ROOT/steam-restart.log"
  log "正在重启 Steam…"
  nohup "$STEAM_SCRIPT" -silent >"$restart_log" 2>&1 < /dev/null &
  disown || true
}

install_tool() {
  check_platform
  require_command curl
  require_command tar
  [[ -n "$EXPECTED_SHA512" ]] || die "非默认版本必须设置 DWPROTON_SHA512"

  mkdir -p "$DOWNLOAD_DIR" "$COMPAT_TOOLS_DIR"
  local archive="$DOWNLOAD_DIR/$ARCHIVE_NAME"
  local target="$COMPAT_TOOLS_DIR/$TOOL_NAME"

  if [[ -x "$target/proton" && -f "$target/compatibilitytool.vdf" ]]; then
    log "$TOOL_NAME 已安装：$target"
    return
  fi
  [[ ! -e "$target" ]] || die "目标目录存在但安装不完整：$target"

  if [[ -f "$archive" ]]; then
    local cached_sha
    cached_sha="$(sha512sum "$archive" | awk '{print $1}')"
    if [[ "$cached_sha" != "$EXPECTED_SHA512" ]]; then
      local rejected_archive="${archive}.invalid.$(date +%Y%m%d-%H%M%S)"
      mv "$archive" "$rejected_archive"
      log "缓存包校验失败，已保留为：$rejected_archive"
    fi
  fi

  if [[ ! -f "$archive" ]]; then
    log "正在下载 $ARCHIVE_URL"
    curl --fail --location --retry 3 --output "$archive" "$ARCHIVE_URL"
  fi

  local actual
  actual="$(sha512sum "$archive" | awk '{print $1}')"
  [[ "$actual" == "$EXPECTED_SHA512" ]] || die "SHA-512 校验失败：$archive"
  log "SHA-512 校验通过"

  local extract_root
  extract_root="$(mktemp -d "$REPAIR_ROOT/extract.XXXXXX")"
  cleanup_extract() {
    if [[ -n "${extract_root:-}" && -d "$extract_root" ]]; then
      rm -rf -- "$extract_root"
    fi
  }
  trap cleanup_extract RETURN
  tar -xJf "$archive" -C "$extract_root"
  [[ -x "$extract_root/$TOOL_NAME/proton" ]] || die "压缩包内缺少 Proton 启动器"
  [[ ! -e "$target" ]] || die "安装期间目标目录被其他进程创建：$target"
  mv "$extract_root/$TOOL_NAME" "$target"
  rmdir "$extract_root"
  extract_root=""
  trap - RETURN
  log "已安装：$target"
}

create_backup() {
  local timestamp backup_dir
  timestamp="$(date +%Y%m%d-%H%M%S)"
  backup_dir="$BACKUP_ROOT/$timestamp"
  mkdir -p "$backup_dir"
  cp -p "$STEAM_CONFIG" "$backup_dir/config.vdf"
  cp -p "$SHORTCUT_FILE" "$backup_dir/shortcuts.vdf"
  {
    printf 'steam_config=%s\n' "$STEAM_CONFIG"
    printf 'shortcut_file=%s\n' "$SHORTCUT_FILE"
    printf 'appid=%s\n' "$ZZZ_APPID"
    printf 'gameid=%s\n' "$ZZZ_GAMEID"
    printf 'previous_tool=%s\n' "$(current_mapping)"
    printf 'previous_launch_options=%s\n' "$SHORTCUT_OPTIONS"
  } >"$backup_dir/metadata.txt"
  printf '%s\n' "$backup_dir" >"$LATEST_BACKUP_FILE"
  log "备份已保存：$backup_dir"
}

update_steam_config() {
  python3 - "$STEAM_CONFIG" "$ZZZ_APPID" "$TOOL_NAME" <<'PY'
import os
import re
import sys
import tempfile

path, appid, tool = sys.argv[1:]
original = open(path, "rb").read()
text = original.decode("utf-8")

marker = re.search(r'"CompatToolMapping"\s*\{', text)
if not marker:
    raise SystemExit("CompatToolMapping block not found")
start = text.find("{", marker.start())
depth = 0
in_string = False
escape = False
end = None
for index in range(start, len(text)):
    char = text[index]
    if in_string:
        if escape:
            escape = False
        elif char == "\\":
            escape = True
        elif char == '"':
            in_string = False
        continue
    if char == '"':
        in_string = True
    elif char == "{":
        depth += 1
    elif char == "}":
        depth -= 1
        if depth == 0:
            end = index
            break
if end is None:
    raise SystemExit("unterminated CompatToolMapping block")

block = text[start:end + 1]
entry_pattern = re.compile(
    rf'("{re.escape(appid)}"\s*\{{\s*"name"\s*)"[^"]*"'
    rf'(\s*"config"\s*"[^"]*"\s*"priority"\s*"[^"]*"\s*\}})'
)
updated_block, count = entry_pattern.subn(rf'\1"{tool}"\2', block)
if count > 1:
    raise SystemExit(f"found {count} mappings for appid {appid}")
if count == 0:
    indent = "\t\t\t\t"
    entry = (
        f'\n{indent}"{appid}"\n{indent}\{{\n'
        f'{indent}\t"name"\t\t"{tool}"\n'
        f'{indent}\t"config"\t\t""\n'
        f'{indent}\t"priority"\t\t"250"\n'
        f'{indent}\}}\n'
    )
    updated_block = block[:-1] + entry + block[-1]

updated = (text[:start] + updated_block + text[end + 1:]).encode("utf-8")
directory = os.path.dirname(os.path.abspath(path))
fd, temporary = tempfile.mkstemp(prefix="config.vdf.zzz.", dir=directory)
try:
    with os.fdopen(fd, "wb") as handle:
        handle.write(updated)
        handle.flush()
        os.fsync(handle.fileno())
    os.replace(temporary, path)
finally:
    if os.path.exists(temporary):
        os.unlink(temporary)
PY
}

update_shortcut_options() {
  python3 - "$SHORTCUT_FILE" "$MATCH_EXE" "$REQUIRED_LAUNCH_ENV" <<'PY'
import os
import struct
import sys
import tempfile

OBJECT, STRING, INT32, FLOAT32, POINTER64 = 0, 1, 2, 3, 4
WSTRING, COLOR, UINT64, END, INT64 = 5, 6, 7, 8, 9

def read_cstring(data, offset):
    end = data.index(0, offset)
    return data[offset:end].decode("utf-8", "surrogateescape"), end + 1

def read_wstring(data, offset):
    end = offset
    while data[end:end + 2] != b"\0\0":
        end += 2
    return data[offset:end].decode("utf-16-le", "surrogatepass"), end + 2

def parse_object(data, offset=0):
    fields = []
    fixed = {INT32: 4, FLOAT32: 4, POINTER64: 8, COLOR: 4, UINT64: 8, INT64: 8}
    while True:
        field_type = data[offset]
        offset += 1
        if field_type == END:
            return fields, offset
        key, offset = read_cstring(data, offset)
        if field_type == OBJECT:
            item, offset = parse_object(data, offset)
        elif field_type == STRING:
            item, offset = read_cstring(data, offset)
        elif field_type == WSTRING:
            item, offset = read_wstring(data, offset)
        elif field_type in fixed:
            size = fixed[field_type]
            item = data[offset:offset + size]
            offset += size
        else:
            raise ValueError(f"unsupported binary VDF type {field_type}")
        fields.append([field_type, key, item])

def encode_cstring(value):
    return value.encode("utf-8", "surrogateescape") + b"\0"

def serialize(fields):
    chunks = []
    for field_type, key, item in fields:
        chunks.extend((bytes([field_type]), encode_cstring(key)))
        if field_type == OBJECT:
            chunks.append(serialize(item))
        elif field_type == STRING:
            chunks.append(encode_cstring(item))
        elif field_type == WSTRING:
            chunks.append(item.encode("utf-16-le", "surrogatepass") + b"\0\0")
        else:
            chunks.append(item)
    chunks.append(bytes([END]))
    return b"".join(chunks)

def field(fields, wanted):
    for item in fields:
        if item[1].casefold() == wanted.casefold():
            return item
    return None

path, match, required = sys.argv[1:]
original = open(path, "rb").read()
root, offset = parse_object(original)
if offset != len(original) or len(root) != 1 or root[0][1].casefold() != "shortcuts":
    raise SystemExit("unexpected shortcuts.vdf structure")

matches = []
for field_type, entry_key, entry in root[0][2]:
    if field_type != OBJECT:
        continue
    exe_field = field(entry, "Exe")
    if exe_field and match.casefold() in exe_field[2].casefold():
        matches.append(entry)
if len(matches) != 1:
    raise SystemExit(f"expected one matching shortcut, found {len(matches)}")

entry = matches[0]
options_field = field(entry, "LaunchOptions")
if options_field is None:
    options_field = [STRING, "LaunchOptions", ""]
    entry.append(options_field)
if options_field[0] != STRING:
    raise SystemExit("LaunchOptions is not a string")

old = options_field[2].strip()
if required not in old.split():
    if "%command%" in old:
        new = required + " " + old
    elif old:
        new = required + " %command% " + old
    else:
        new = required + " %command%"
    options_field[2] = new

updated = serialize(root)
reparsed, reparsed_offset = parse_object(updated)
if reparsed_offset != len(updated) or serialize(reparsed) != updated:
    raise SystemExit("updated shortcuts.vdf failed round-trip validation")

directory = os.path.dirname(os.path.abspath(path))
fd, temporary = tempfile.mkstemp(prefix="shortcuts.vdf.zzz.", dir=directory)
try:
    with os.fdopen(fd, "wb") as handle:
        handle.write(updated)
        handle.flush()
        os.fsync(handle.fileno())
    os.replace(temporary, path)
finally:
    if os.path.exists(temporary):
        os.unlink(temporary)
PY
}

apply_fix() {
  check_platform
  load_shortcut
  [[ -x "$COMPAT_TOOLS_DIR/$TOOL_NAME/proton" ]] || die "$TOOL_NAME 尚未安装；请先执行 install"
  mkdir -p "$REPAIR_ROOT" "$BACKUP_ROOT"

  log "快捷方式：$SHORTCUT_NAME"
  log "AppID：$ZZZ_APPID；GameID：$ZZZ_GAMEID"
  log "当前兼容层：$(current_mapping)"
  stop_steam
  create_backup

  local backup_dir
  backup_dir="$(<"$LATEST_BACKUP_FILE")"
  restore_apply_backup() {
    local rc=$?
    trap - ERR
    cp -p "$backup_dir/config.vdf" "$STEAM_CONFIG"
    cp -p "$backup_dir/shortcuts.vdf" "$SHORTCUT_FILE"
    log "应用失败，已自动恢复本轮备份：$backup_dir"
    return "$rc"
  }
  trap restore_apply_backup ERR
  update_steam_config
  update_shortcut_options
  trap - ERR
  log "已设置兼容层：$TOOL_NAME"
  log "已确保启动参数：$REQUIRED_LAUNCH_ENV"
  restart_steam
}

show_status() {
  check_platform
  load_shortcut
  local tool_state="未安装"
  [[ -x "$COMPAT_TOOLS_DIR/$TOOL_NAME/proton" ]] && tool_state="已安装"

  printf '快捷方式：%s\n' "$SHORTCUT_NAME"
  printf 'Exe：%s\n' "$SHORTCUT_EXE"
  printf 'AppID：%s\n' "$ZZZ_APPID"
  printf 'GameID：%s\n' "$ZZZ_GAMEID"
  printf 'dwproton：%s（%s）\n' "$TOOL_NAME" "$tool_state"
  printf '当前兼容层：%s\n' "$(current_mapping)"
  printf '启动参数：%s\n' "${SHORTCUT_OPTIONS:-<空>}"

  local game_path dll_path
  game_path="${SHORTCUT_EXE%\"}"
  game_path="${game_path#\"}"
  dll_path="${game_path%/*}/MHYPBase.dll"
  if [[ -f "$dll_path" ]]; then
    printf 'MHYPBase.dll SHA-256：%s\n' "$(sha256sum "$dll_path" | awk '{print $1}')"
  else
    printf 'MHYPBase.dll：未从快捷方式路径找到\n'
  fi

  if [[ "$(current_mapping)" == "$TOOL_NAME" && "$SHORTCUT_OPTIONS" == *"$REQUIRED_LAUNCH_ENV"* ]]; then
    printf '状态：修复已应用\n'
  else
    printf '状态：修复未完整应用\n'
  fi
}

fix_is_applied() {
  check_platform
  load_shortcut
  [[ -x "$COMPAT_TOOLS_DIR/$TOOL_NAME/proton" ]] \
    && [[ "$(current_mapping)" == "$TOOL_NAME" ]] \
    && [[ "$SHORTCUT_OPTIONS" == *"$REQUIRED_LAUNCH_ENV"* ]]
}

ensure_fix() {
  check_platform
  load_shortcut
  if fix_is_applied; then
    log "修复已经生效，无需停止或重启 Steam"
    show_status
    return
  fi

  install_tool
  apply_fix
  show_status
}

launch_game() {
  ensure_fix
  load_shortcut
  require_command steam

  # When apply_fix just restarted Steam, wait for its IPC endpoint before
  # dispatching the non-Steam game URI. If Steam was already healthy this loop
  # normally completes immediately.
  local steam_pipe="$HOME/.steam/steam.pipe"
  local i
  if ! pgrep -x steam >/dev/null 2>&1; then
    restart_steam
  fi
  log "正在等待 Steam 接收启动请求…"
  for i in $(seq 1 45); do
    if pgrep -x steam >/dev/null 2>&1 && [[ -e "$steam_pipe" ]]; then
      break
    fi
    sleep 1
  done
  if (( i == 45 )) && { ! pgrep -x steam >/dev/null 2>&1 || [[ ! -e "$steam_pipe" ]]; }; then
    die "Steam 在 45 秒内未准备好；请先确认 Steam 能在桌面模式正常启动"
  fi

  local steam_command
  steam_command="$(command -v steam)"
  local game_uri="steam://rungameid/$ZZZ_GAMEID"
  if command -v systemd-run >/dev/null 2>&1; then
    local unit="zzz-fixed-launch-$(date +%s)"
    systemd-run --user --quiet --collect --no-block --unit "$unit" \
      "$steam_command" "$game_uri"
  else
    nohup "$steam_command" "$game_uri" \
      >"$REPAIR_ROOT/game-launch.log" 2>&1 < /dev/null &
    disown || true
  fi
  log "启动请求已发送：$SHORTCUT_NAME"
  log "可以关闭此终端窗口"
}

install_desktop_shortcut() {
  check_platform
  require_command readlink
  require_command konsole
  local canonical_script="$REPAIR_ROOT/repair.sh"
  local source_script
  source_script="$(readlink -f "${BASH_SOURCE[0]}")"
  mkdir -p "$REPAIR_ROOT"
  if [[ "$source_script" != "$canonical_script" ]]; then
    cp -p "$source_script" "$canonical_script"
  fi
  chmod +x "$canonical_script"

  local desktop_dir
  if command -v xdg-user-dir >/dev/null 2>&1; then
    desktop_dir="$(xdg-user-dir DESKTOP)"
  else
    desktop_dir="$HOME/Desktop"
  fi
  [[ -n "$desktop_dir" && "$desktop_dir" == "$HOME"/* ]] \
    || die "无法安全确定桌面目录：$desktop_dir"
  mkdir -p "$desktop_dir"

  local desktop_file="$desktop_dir/Zenless Zone Zero (Proton 11 Fix Launcher).desktop"
  local temporary
  temporary="$(mktemp "$desktop_dir/.zzz-proton11.XXXXXX.desktop")"
  cat >"$temporary" <<EOF
[Desktop Entry]
Type=Application
Version=1.0
Name=Zenless Zone Zero (Proton 11 Fix Launcher)
Name[zh_CN]=绝区零（Proton 11 修复启动）
Comment=Check the Proton 11 repair state, repair it when needed, and launch the game
Comment[zh_CN]=检查 Proton 11 修复状态，必要时自动修复，然后启动游戏
Icon=applications-games
Exec=konsole --hold -e $canonical_script launch
Path=$HOME
Terminal=false
Categories=Game;Utility;
StartupNotify=true
X-KDE-SubstituteUID=false
EOF
  chmod 755 "$temporary"
  mv "$temporary" "$desktop_file"
  if command -v gio >/dev/null 2>&1; then
    gio set "$desktop_file" metadata::trusted true >/dev/null 2>&1 || true
  fi
  log "Deck 桌面图标已创建：$desktop_file"
  log "点击“Zenless Zone Zero (Proton 11 Fix Launcher)”即可检查/修复并启动游戏"
}

rollback_fix() {
  check_platform
  [[ -f "$LATEST_BACKUP_FILE" ]] || die "没有可用的最近备份"
  local backup_dir metadata shortcut_file
  backup_dir="$(<"$LATEST_BACKUP_FILE")"
  [[ "$backup_dir" == "$BACKUP_ROOT"/* && -d "$backup_dir" ]] || die "最近备份路径无效"
  [[ -f "$backup_dir/config.vdf" && -f "$backup_dir/shortcuts.vdf" && -f "$backup_dir/metadata.txt" ]] \
    || die "备份不完整：$backup_dir"
  shortcut_file="$(sed -n 's/^shortcut_file=//p' "$backup_dir/metadata.txt")"
  [[ "$shortcut_file" == "$STEAM_ROOT"/userdata/*/config/shortcuts.vdf ]] \
    || die "备份中的快捷方式路径无效"

  stop_steam
  cp -p "$backup_dir/config.vdf" "$STEAM_CONFIG"
  cp -p "$backup_dir/shortcuts.vdf" "$shortcut_file"
  log "已恢复：$backup_dir"
  restart_steam
}

main() {
  mkdir -p "$REPAIR_ROOT"
  case "${1:-}" in
    status)
      show_status
      ;;
    install)
      install_tool
      ;;
    apply)
      apply_fix
      ;;
    ensure|all)
      ensure_fix
      ;;
    launch)
      launch_game
      ;;
    install-desktop)
      install_desktop_shortcut
      ;;
    rollback)
      rollback_fix
      ;;
    -h|--help|help|"")
      usage
      ;;
    *)
      usage >&2
      exit 2
      ;;
  esac
}

main "$@"
