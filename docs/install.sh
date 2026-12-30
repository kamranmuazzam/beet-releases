#!/usr/bin/env bash
set -euo pipefail

# Beet Interactive Installer, Updater, Repair & Uninstaller for macOS.
#
# Usage:
#   curl -fsSL https://kamranmuazzam.github.io/beet-releases/install.sh | bash
#   curl -fsSL https://kamranmuazzam.github.io/beet-releases/install.sh | bash -s -- --repair
#   curl -fsSL https://kamranmuazzam.github.io/beet-releases/install.sh | bash -s -- --menu

MANIFEST_URL="https://kamranmuazzam.github.io/beet-releases/latest.json"
FALLBACK_DMG_URL="https://github.com/kamranmuazzam/beet-releases/releases/latest/download/Beet_aarch64.dmg"
BUNDLE_ID="com.kamranmuazzam.beet"
APP_NAME="Beet.app"

ACTION="auto"
ASSUME_YES=0
NO_LAUNCH=0
PURGE_DATA=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --auto)       ACTION="auto"; shift ;;
    --menu)       ACTION="menu"; shift ;;
    --install)    ACTION="install"; shift ;;
    --update)     ACTION="update"; shift ;;
    --repair)     ACTION="repair"; shift ;;
    --uninstall)  ACTION="uninstall"; shift ;;
    --status)     ACTION="status"; shift ;;
    -y|--yes)     ASSUME_YES=1; shift ;;
    --no-launch)  NO_LAUNCH=1; shift ;;
    --purge-data) PURGE_DATA=1; shift ;;
    -h|--help)
      echo "Usage: install.sh [--auto|--install|--update|--repair|--uninstall|--status|--menu] [-y|--yes] [--no-launch] [--purge-data]"
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 1
      ;;
  esac
done

C_RESET="" C_CYAN="" C_GREEN="" C_YELLOW="" C_RED="" C_MAGENTA="" C_DIM=""
if [[ -t 1 ]] || [[ -e /dev/tty ]]; then
  C_RESET=$'\033[0m'
  C_CYAN=$'\033[36m'
  C_GREEN=$'\033[32m'
  C_YELLOW=$'\033[33m'
  C_RED=$'\033[31m'
  C_MAGENTA=$'\033[35m'
  C_DIM=$'\033[2m'
fi

info() { printf '  %s[*]%s %s\n' "$C_CYAN" "$C_RESET" "$*"; }
ok()   { printf '  %s[+]%s %s\n' "$C_GREEN" "$C_RESET" "$*"; }
warn() { printf '  %s[!]%s %s\n' "$C_YELLOW" "$C_RESET" "$*" >&2; }
err()  { printf '  %s[x]%s %s\n' "$C_RED" "$C_RESET" "$*" >&2; }

show_logo() {
  echo ""
  printf '  %s██████╗  ███████╗ ███████╗ ████████╗%s\n' "$C_MAGENTA" "$C_RESET"
  printf '  %s██╔══██╗ ██╔════╝ ██╔════╝ ╚══██╔══╝%s\n' "$C_MAGENTA" "$C_RESET"
  printf '  %s██████╔╝ █████╗   █████╗      ██║   %s\n' "$C_MAGENTA" "$C_RESET"
  printf '  %s██╔══██╗ ██╔══╝   ██╔══╝      ██║   %s\n' "$C_MAGENTA" "$C_RESET"
  printf '  %s██████╔╝ ███████╗ ███████╗    ██║   %s\n' "$C_MAGENTA" "$C_RESET"
  printf '  %s╚═════╝  ╚══════╝ ╚══════╝    ╚═╝   %s\n' "$C_MAGENTA" "$C_RESET"
  printf '  %sBeet Enterprise Meetings  —  macOS Installer%s\n\n' "$C_DIM" "$C_RESET"
}

show_bar() {
  local pct="$1" label="$2" final="${3:-0}"
  [[ "$pct" -lt 0 ]] && pct=0
  [[ "$pct" -gt 100 ]] && pct=100
  local width=26
  local filled=$(( pct * width / 100 ))
  local empty=$(( width - filled ))
  local bar_fill="" bar_empty=""
  for (( i = 0; i < filled; i++ )); do bar_fill="${bar_fill}█"; done
  for (( i = 0; i < empty; i++ )); do bar_empty="${bar_empty}░"; done
  if [[ "$final" -eq 1 ]]; then
    printf '\r  %s[%s%s] %3d%%%s  %s\n' "$C_GREEN" "$bar_fill" "$bar_empty" "$pct" "$C_RESET" "$label"
  else
    printf '\r  %s[%s%s] %3d%%%s  %-44s' "$C_CYAN" "$bar_fill" "$bar_empty" "$pct" "$C_RESET" "$label"
  fi
}

prompt_tty() {
  local message="$1" reply=""
  if [[ -r /dev/tty ]]; then
    printf '%s' "$message" > /dev/tty
    IFS= read -r reply < /dev/tty || true
  elif [[ -t 0 ]]; then
    printf '%s' "$message"
    IFS= read -r reply || true
  fi
  printf '%s' "$reply"
}

confirm_choice() {
  local message="$1" default_yes="${2:-0}"
  if [[ "$ASSUME_YES" -eq 1 ]]; then return 0; fi
  local suffix="[y/N]"
  [[ "$default_yes" -eq 1 ]] && suffix="[Y/n]"
  local ans
  ans="$(prompt_tty "  $message $suffix: ")"
  ans="$(printf '%s' "$ans" | tr '[:upper:]' '[:lower:]' | xargs)"
  if [[ -z "$ans" ]]; then
    [[ "$default_yes" -eq 1 ]] && return 0 || return 1
  fi
  [[ "$ans" == y* ]]
}

fetch_manifest_fields() {
  local raw
  raw="$(curl -fsSL --max-time 12 "$MANIFEST_URL" 2>/dev/null || true)"
  [[ -n "$raw" ]] || return 0
  /usr/bin/osascript -l JavaScript -e '
    function run(argv) {
      try {
        var d = JSON.parse(argv[0]);
        var p = (d.platforms && d.platforms.macosAarch64) ? d.platforms.macosAarch64 : {};
        return [d.version || "", p.url || "", p.sha256 || ""].join("\n");
      } catch (e) { return ""; }
    }
  ' "$raw" 2>/dev/null || true
}

find_installed_apps() {
  for app in "/Applications/$APP_NAME" "$HOME/Applications/$APP_NAME"; do
    [[ -d "$app" ]] && printf '%s\n' "$app"
  done
}

app_version() {
  defaults read "$1/Contents/Info.plist" CFBundleShortVersionString 2>/dev/null || echo "unknown"
}

close_beet_instances() {
  if pgrep -x "beet" >/dev/null 2>&1 || pgrep -x "Beet" >/dev/null 2>&1; then
    info "Closing running Beet instances..."
    osascript -e 'tell application "Beet" to quit' >/dev/null 2>&1 || true
    pkill -x "beet" >/dev/null 2>&1 || true
    pkill -x "Beet" >/dev/null 2>&1 || true
    sleep 1
  fi
}

remove_app_bundle() {
  local target="$1"
  [[ ! -e "$target" ]] && return 0
  if rm -rf "$target" 2>/dev/null; then return 0; fi
  info "Requesting administrator permission to remove $target..."
  sudo rm -rf "$target"
}

uninstall_all() {
  local purge_data="$1"
  show_bar 10 "Closing Beet instances..." 0
  close_beet_instances

  local removed=0
  local apps=()
  while IFS= read -r app; do
    [[ -n "$app" ]] && apps+=("$app")
  done < <(find_installed_apps)

  for app in "${apps[@]+"${apps[@]}"}"; do
    show_bar 55 "Removing $app..." 0
    remove_app_bundle "$app"
    removed=1
  done

  show_bar 85 "Cleaning caches & saved state..." 0
  rm -rf "$HOME/Library/Caches/$BUNDLE_ID" \
         "$HOME/Library/Saved Application State/${BUNDLE_ID}.savedState" 2>/dev/null || true

  if [[ "$purge_data" -eq 1 ]]; then
    rm -rf "$HOME/Library/Application Support/$BUNDLE_ID" 2>/dev/null || true
  fi

  if [[ "$removed" -eq 1 ]]; then
    show_bar 100 "Beet removed cleanly." 1
  else
    show_bar 100 "No existing Beet.app found." 1
  fi
}

download_with_progress() {
  local url="$1" dest="$2" label="$3"
  local total_bytes=""
  total_bytes="$(curl -fsSIL --max-time 10 "$url" 2>/dev/null | awk 'tolower($1) == "content-length:" { v=$2 } END { gsub(/\r/, "", v); print v }' || true)"

  curl -fsSL "$url" -o "$dest" &
  local cpid=$!
  local t_start
  t_start="$(date +%s)"

  while kill -0 "$cpid" 2>/dev/null; do
    local cur_bytes=0
    [[ -f "$dest" ]] && cur_bytes="$(stat -f%z "$dest" 2>/dev/null || echo 0)"
    local mb_done
    mb_done="$(awk -v b="$cur_bytes" 'BEGIN { printf "%.1f", b / 1048576 }')"
    if [[ -n "$total_bytes" ]] && [[ "$total_bytes" -gt 0 ]]; then
      local pct=$(( cur_bytes * 99 / total_bytes ))
      local mb_tot
      mb_tot="$(awk -v b="$total_bytes" 'BEGIN { printf "%.1f", b / 1048576 }')"
      show_bar "$pct" "Downloading $label (${mb_done}/${mb_tot} MB)" 0
    else
      show_bar 45 "Downloading $label (${mb_done} MB)" 0
    fi
    sleep 0.25
  done

  wait "$cpid"
  show_bar 100 "Downloaded $label." 1
}

install_from_dmg() {
  local mode="$1"
  local ver="" dmg_url="" expected_sha=""
  {
    IFS= read -r ver || true
    IFS= read -r dmg_url || true
    IFS= read -r expected_sha || true
  } < <(fetch_manifest_fields)

  [[ -z "$dmg_url" ]] && dmg_url="$FALLBACK_DMG_URL"
  local label="Beet"
  [[ -n "$ver" ]] && label="Beet v${ver}"

  local tmp_dir
  tmp_dir="$(mktemp -d -t beet-install.XXXXXX)"
  local dmg_path="$tmp_dir/Beet.dmg"
  local mount_dir="$tmp_dir/mnt"
  mkdir -p "$mount_dir"

  cleanup() {
    hdiutil detach "$mount_dir" -quiet >/dev/null 2>&1 || true
    rm -rf "$tmp_dir"
  }
  trap cleanup EXIT

  info "Preparing $mode for $label..."
  download_with_progress "$dmg_url" "$dmg_path" "$label"

  if [[ -n "$expected_sha" ]]; then
    local actual_sha
    actual_sha="$(shasum -a 256 "$dmg_path" | awk '{print $1}')"
    if [[ "$actual_sha" != "$expected_sha" ]]; then
      err "SHA-256 verification failed!"
      exit 1
    fi
    ok "Verified SHA-256 checksum."
  fi

  show_bar 30 "Mounting installer image..." 0
  hdiutil attach "$dmg_path" -mountpoint "$mount_dir" -nobrowse -quiet

  local src_app="$mount_dir/$APP_NAME"
  if [[ ! -d "$src_app" ]]; then
    err "Could not find $APP_NAME inside DMG."
    exit 1
  fi

  close_beet_instances
  show_bar 65 "Installing to /Applications/$APP_NAME..." 0
  remove_app_bundle "/Applications/$APP_NAME"
  if ! cp -R "$src_app" "/Applications/$APP_NAME" 2>/dev/null; then
    sudo cp -R "$src_app" "/Applications/$APP_NAME"
  fi
  xattr -dr com.apple.quarantine "/Applications/$APP_NAME" >/dev/null 2>&1 || true
  show_bar 100 "$label installed to /Applications/$APP_NAME." 1

  if [[ "$NO_LAUNCH" -eq 0 ]]; then
    ok "Launching Beet..."
    open -a "/Applications/$APP_NAME"
  fi
}

show_status() {
  local apps=()
  while IFS= read -r app; do
    [[ -n "$app" ]] && apps+=("$app")
  done < <(find_installed_apps)

  if [[ "${#apps[@]}" -eq 0 ]]; then
    info "Beet is not currently installed."
  else
    for app in "${apps[@]}"; do
      ok "Installed: $app (v$(app_version "$app"))"
    done
  fi
}

show_logo

case "$ACTION" in
  status)
    show_status
    ;;
  uninstall)
    if confirm_choice "Remove Beet from this Mac?" 0; then
      uninstall_all "$PURGE_DATA"
    fi
    ;;
  repair)
    uninstall_all 0
    install_from_dmg "repair"
    ;;
  install|update)
    install_from_dmg "$ACTION"
    ;;
  menu)
    show_status
    echo ""
    echo "  1) Install / Update Beet"
    echo "  2) Repair installation"
    echo "  3) Uninstall Beet"
    echo "  4) Quit"
    echo ""
    choice="$(prompt_tty "  Select [1-4]: ")"
    case "$choice" in
      1) install_from_dmg "install" ;;
      2) uninstall_all 0; install_from_dmg "repair" ;;
      3) uninstall_all "$PURGE_DATA" ;;
      *) exit 0 ;;
    esac
    ;;
  auto|*)
    if [[ -d "/Applications/$APP_NAME" ]]; then
      ok "Existing Beet v$(app_version "/Applications/$APP_NAME") found."
      install_from_dmg "update"
    else
      install_from_dmg "install"
    fi
    ;;
esac
