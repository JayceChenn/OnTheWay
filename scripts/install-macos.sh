#!/bin/bash
# Install the latest published release. Draft releases are intentionally excluded.
set -euo pipefail

release_base='https://github.com/JayceChenn/OnTheWay/releases/latest/download'
work_dir=''
install_stage=''

fail() { printf 'OnTheWay: %s\n' "$*" >&2; exit 1; }
cleanup() {
  if [[ -n "$work_dir" ]]; then rm -rf "$work_dir"; fi
  if [[ -n "$install_stage" ]]; then rm -rf "$install_stage"; fi
}
fetch() {
  curl --fail --location --silent --show-error --retry 2 \
    --connect-timeout 15 --max-time 180 --proto '=https' --proto-redir '=https' \
    "$1" --output "$2"
}

existing_app() {
  local candidate
  for candidate in "$HOME/Applications/OnTheWay.app" /Applications/OnTheWay.app; do
    if [[ -e "$candidate" || -L "$candidate" ]]; then
      printf '%s\n' "$candidate"
      return 0
    fi
  done
}

main() {
  [[ "$(uname -s)" == Darwin ]] || fail 'Requires macOS on Apple Silicon.'
  local arch version major minor
  arch="$(uname -m)"
  if [[ "$arch" != arm64 && "$(sysctl -n hw.optional.arm64 2>/dev/null || true)" != 1 ]]; then
    fail 'Requires an Apple Silicon Mac.'
  fi
  version="$(sw_vers -productVersion)"
  IFS=. read -r major minor _ <<< "$version"
  [[ "$major" =~ ^[0-9]+$ && "${minor:-0}" =~ ^[0-9]+$ ]] || fail 'Cannot determine macOS version.'
  (( major > 13 || (major == 13 && ${minor:-0} >= 5) )) || fail 'Requires macOS 13.5 or later.'

  local apps="$HOME/Applications" destination existing
  destination="$apps/OnTheWay.app"
  existing="$(existing_app)"
  if [[ -n "$existing" ]]; then
    printf 'OnTheWay is already installed at %s. No files or preferences were changed.\n' "$existing"
    printf 'Open that app, or update it manually using the official Releases page.\n'
    return 0
  fi

  trap cleanup EXIT
  work_dir="$(mktemp -d "${TMPDIR:-/tmp}/ontheway-download.XXXXXX")"
  printf 'Downloading the latest published OnTheWay release…\n'
  fetch "$release_base/SHA256SUMS" "$work_dir/SHA256SUMS" || fail \
    'Cannot download a published release. Check your connection and the official Releases page; a private repository or draft release is not a public download.'

  local entry expected filename actual archive
  entry="$(awk 'NF == 2 && $2 ~ /^OnTheWay-[0-9]+\.[0-9]+\.[0-9]+(-[A-Za-z0-9.-]+)?-macOS-arm64\.zip$/ {print $0}' "$work_dir/SHA256SUMS")"
  [[ -n "$entry" && "$entry" != *$'\n'* ]] || fail 'Expected exactly one Apple Silicon ZIP in SHA256SUMS.'
  read -r expected filename <<< "$entry"
  [[ "$expected" =~ ^[a-f0-9]{64}$ ]] || fail 'Invalid SHA-256 entry.'
  archive="$work_dir/$filename"
  fetch "$release_base/$filename" "$archive" || fail 'Could not download the installation archive.'
  actual="$(shasum -a 256 "$archive" | awk '{print $1}')"
  [[ "$actual" == "$expected" ]] || fail 'SHA-256 mismatch. Nothing was installed; retry the download.'

  # Reject unexpected archive roots and parent-directory paths before extraction.
  unzip -Z1 "$archive" > "$work_dir/entries" || fail 'Cannot read the installation archive.'
  awk '
    /^\// || /(^|\/)\.\.($|\/)/ {exit 1}
    !/^OnTheWay\.app(\/|$)/ && !/^__MACOSX(\/|$)/ {exit 1}
    END {if (NR == 0) exit 1}
  ' "$work_dir/entries" || fail 'Unexpected installation archive paths.'
  mkdir "$work_dir/unpacked"
  ditto -x -k "$archive" "$work_dir/unpacked" || fail 'Could not unpack the app.'
  local app="$work_dir/unpacked/OnTheWay.app"
  [[ -d "$app/Contents/MacOS" && -f "$app/Contents/Info.plist" && ! -L "$app" ]] || fail 'Invalid app bundle.'
  codesign --verify --deep --strict "$app" || fail 'App integrity verification failed. Nothing was installed.'
  spctl --assess --type execute --verbose=2 "$app" || fail \
    'macOS did not accept this app. Nothing was installed. Check the official release; do not disable system security.'

  mkdir -p "$apps"
  install_stage="$(mktemp -d "$apps/.ontheway-install.XXXXXX")"
  ditto "$app" "$install_stage/OnTheWay.app" || fail 'Could not stage the app.'
  [[ ! -e "$destination" && ! -L "$destination" ]] || fail 'An installation appeared while downloading; it was left unchanged.'
  mv -n "$install_stage/OnTheWay.app" "$apps/"
  [[ ! -e "$install_stage/OnTheWay.app" ]] || fail 'Could not move the app into Applications.'
  printf 'Installed: %s\n' "$destination"
  printf 'Opening OnTheWay. Choose task-sharing permissions yourself in the app.\n'
  open "$destination" || fail 'Installed successfully, but could not open the app. Open it from ~/Applications.'
}

if [[ "${BASH_SOURCE[0]:-}" == "$0" ]]; then main "$@"; fi
