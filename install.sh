#!/bin/sh
# NavQL installer for macOS and Linux (x64).
#
#   curl -fsSL https://navql.com/install.sh | sh
#
# macOS: installs the latest NavQL.app in /Applications (in ~/Applications when /Applications is not
# writable), no sudo. The download is checked against the release's SHA256SUMS.txt and the app's code
# signature (NavQL's team) before it replaces anything. A file curl downloads carries no quarantine, so
# macOS opens the app without the "Apple could not verify" prompt that a .dmg from the browser gets.
# Linux: installs the latest NavQL AppImage for the current user (no sudo): the app in
# ~/.local/share/navql, a `navql` command in ~/.local/bin and an entry in the applications menu.
# The app updates itself afterwards. Run it again to reinstall; uninstall with
#
#   curl -fsSL https://navql.com/install.sh | sh -s -- --uninstall
#
# By installing NavQL you agree to its Terms of Use (https://navql.com/terms.html) and
# Privacy Policy (https://navql.com/privacy.html).
set -eu

APP_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/navql"
BIN_DIR="$HOME/.local/bin"
DESKTOP_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
ICON_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/icons/hicolor/scalable/apps"
APPIMAGE="$APP_DIR/NavQL.AppImage"
# Named after the app's id, so the dock groups its window under this entry. NavQL 0.4's was navql.desktop.
DESKTOP=com.navql.desktop.desktop
API="https://api.github.com/repos/navql/releases/releases/latest"

say() { printf '%s\n' "$*"; }
fail() { printf 'navql: %s\n' "$*" >&2; exit 1; }

fetch() { # fetch URL [FILE]: prints to stdout, or saves to FILE
  if command -v curl >/dev/null 2>&1; then
    if [ $# -gt 1 ]; then curl -fL --progress-bar -o "$2" "$1"; else curl -fsSL "$1"; fi
  elif command -v wget >/dev/null 2>&1; then
    if [ $# -gt 1 ]; then wget -q --show-progress -O "$2" "$1"; else wget -qO- "$1"; fi
  else
    fail "curl or wget is needed"
  fi
}

# NavQL's Apple teams, one of which signs every NavQL.app: the current one, and the one up to 0.9.9.
MAC_TEAMS="F4K8RYBJL4 4QWYXQML56"

mac_app_path() { # where NavQL.app is installed, or where it goes
  for d in /Applications "$HOME/Applications"; do
    [ -d "$d/NavQL.app" ] && { printf '%s\n' "$d/NavQL.app"; return; }
  done
  if [ -w /Applications ]; then printf '%s\n' /Applications/NavQL.app; else printf '%s\n' "$HOME/Applications/NavQL.app"; fi
}

uninstall_mac() {
  app=$(mac_app_path)
  [ -d "$app" ] && rm -rf "$app"
  say "NavQL uninstalled. Your connections and settings are still in ~/Library/Application Support/com.navql.desktop (and NavQL 0.4's in ~/Library/Application Support/NavQL): delete those folders to remove them."
}

install_mac() {
  major=$(sw_vers -productVersion | cut -d. -f1)
  [ "$major" -ge 12 ] || fail "NavQL needs macOS 12 (Monterey) or later; this Mac has $(sw_vers -productVersion)"
  command -v curl >/dev/null 2>&1 || fail "curl is needed"

  say "Finding the latest NavQL…"
  url=$(curl -fsSL "$API" | grep -o '"browser_download_url": *"[^"]*-mac\.zip"' | head -n 1 | sed 's/.*"\(https:[^"]*\)"/\1/')
  [ -n "$url" ] || fail "could not find the macOS app in the latest release (https://github.com/navql/releases/releases)"
  zip=${url##*/}
  version=$(printf '%s' "$zip" | sed 's/^NavQL-\(.*\)-mac\.zip$/\1/')

  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  say "Downloading NavQL ${version}…"
  curl -fL --progress-bar -o "$tmp/$zip" "$url"
  curl -fsSL -o "$tmp/SHA256SUMS.txt" "${url%/*}/SHA256SUMS.txt" || fail "could not download the release's SHA256SUMS.txt"
  want=$(awk -v f="$zip" '$2 == f { print $1 }' "$tmp/SHA256SUMS.txt")
  got=$(shasum -a 256 "$tmp/$zip" | cut -d' ' -f1)
  [ -n "$want" ] && [ "$want" = "$got" ] || fail "the download does not match the release's checksum: nothing was installed"

  ditto -x -k "$tmp/$zip" "$tmp/app"
  new="$tmp/app/NavQL.app"
  [ -d "$new" ] || fail "the download has no NavQL.app: nothing was installed"
  codesign --verify --deep --strict "$new" 2>/dev/null || fail "NavQL.app's code signature is not valid: nothing was installed"
  team=$(codesign -dv "$new" 2>&1 | sed -n 's/^TeamIdentifier=//p')
  case " $MAC_TEAMS " in
    *" ${team:-none} "*) ;;
    *) fail "NavQL.app is not signed by NavQL (team ${team:-none}): nothing was installed" ;;
  esac

  app=$(mac_app_path)
  if pgrep -xq NavQL; then
    say "NavQL is open: quit it to finish the installation…"
    while pgrep -xq NavQL; do sleep 1; done
  fi
  mkdir -p "${app%/*}"
  rm -rf "$app"
  ditto "$new" "$app"
  xattr -dr com.apple.quarantine "$app" 2>/dev/null || true # an earlier copy downloaded in the browser

  say ""
  say "NavQL $version is installed in ${app%/*}: open it from Launchpad or Spotlight, or run: open -a NavQL"
  say ""
  say "By installing NavQL you agree to its Terms of Use (https://navql.com/terms.html) and Privacy Policy (https://navql.com/privacy.html)."
}

uninstall() {
  rm -f "$APPIMAGE" "$BIN_DIR/navql" "$DESKTOP_DIR/$DESKTOP" "$DESKTOP_DIR/navql.desktop" "$ICON_DIR/navql.svg"
  rmdir "$APP_DIR" 2>/dev/null || true
  command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database "$DESKTOP_DIR" 2>/dev/null || true
  say "NavQL uninstalled. Your connections and settings are still in ${XDG_DATA_HOME:-$HOME/.local/share}/com.navql.desktop (and NavQL 0.4's in ~/.config/NavQL): delete those folders to remove them."
}

case "${1:-}" in
  --uninstall | "") ;;
  *) fail "unknown option: $1 (the only option is --uninstall)" ;;
esac

case "$(uname -s)" in
  Linux) [ "${1:-}" = --uninstall ] && { uninstall; exit 0; } ;;
  Darwin) if [ "${1:-}" = --uninstall ]; then uninstall_mac; else install_mac; fi; exit 0 ;;
  *) fail "this script is for macOS and Linux. On Windows, in PowerShell: irm https://navql.com/install.ps1 | iex (or download from https://navql.com)" ;;
esac
case "$(uname -m)" in
  x86_64 | amd64) ;;
  *) fail "NavQL for Linux is x64 only for now ($(uname -m) is not supported yet)" ;;
esac

say "Finding the latest NavQL…"
url=$(fetch "$API" | grep -o '"browser_download_url": *"[^"]*x86_64\.AppImage"' | head -n 1 | sed 's/.*"\(https:[^"]*\)"/\1/')
[ -n "$url" ] || fail "could not find the AppImage in the latest release (https://github.com/navql/releases/releases)"
version=$(printf '%s' "$url" | sed 's/.*NavQL-\(.*\)-x86_64\.AppImage/\1/')

mkdir -p "$APP_DIR" "$BIN_DIR" "$DESKTOP_DIR" "$ICON_DIR"
tmp="$APPIMAGE.download"
trap 'rm -f "$tmp"' EXIT
say "Downloading NavQL ${version}…"
fetch "$url" "$tmp"
chmod 755 "$tmp"
mv -f "$tmp" "$APPIMAGE"
ln -sf "$APPIMAGE" "$BIN_DIR/navql"

fetch "https://navql.com/assets/navql-icone.svg" "$ICON_DIR/navql.svg" 2>/dev/null || true
rm -f "$DESKTOP_DIR/navql.desktop" # NavQL 0.4's entry: this one takes its place
cat > "$DESKTOP_DIR/$DESKTOP" <<EOF
[Desktop Entry]
Type=Application
Name=NavQL
Comment=Database client for PostgreSQL, MySQL, SQL Server, MongoDB, Redis and SQLite
Exec="$APPIMAGE" %U
Icon=navql
Terminal=false
Categories=Development;Database;
StartupWMClass=com.navql.desktop
EOF
command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database "$DESKTOP_DIR" 2>/dev/null || true

if command -v dpkg-query >/dev/null 2>&1 && dpkg-query -W -f='${Status}' navql 2>/dev/null | grep -q 'install ok'; then
  say ""
  say "NavQL 0.4 is also installed as a system package (.deb): remove it with  sudo apt remove navql"
fi
say ""
say "NavQL $version is installed: open it from the applications menu, or run: navql"
case ":$PATH:" in
  *":$BIN_DIR:"*) ;;
  *) say "(Add $BIN_DIR to your PATH to use the navql command.)" ;;
esac
# AppImages need FUSE 2; Ubuntu 22.04 and later do not install it by default.
if ! { ldconfig -p 2>/dev/null | grep -q 'libfuse\.so\.2'; } && ! [ -e /usr/lib/x86_64-linux-gnu/libfuse.so.2 ] && ! [ -e /lib/x86_64-linux-gnu/libfuse.so.2 ]; then
  say ""
  say "NavQL needs FUSE 2, which this system does not seem to have. Install it with:"
  if [ -r /etc/os-release ] && grep -q 'VERSION_ID="2[4-9]' /etc/os-release && grep -qi ubuntu /etc/os-release; then
    say "  sudo apt install libfuse2t64"
  elif command -v apt-get >/dev/null 2>&1; then
    say "  sudo apt install libfuse2"
  elif command -v dnf >/dev/null 2>&1; then
    say "  sudo dnf install fuse-libs"
  elif command -v pacman >/dev/null 2>&1; then
    say "  sudo pacman -S fuse2"
  else
    say "  (the package is usually called libfuse2 or fuse2)"
  fi
fi
say ""
say "By installing NavQL you agree to its Terms of Use (https://navql.com/terms.html) and Privacy Policy (https://navql.com/privacy.html)."
