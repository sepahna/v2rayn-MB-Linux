#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
channel=stable
check=0
for arg in "$@"; do
  case "$arg" in --preview) channel=preview;; --stable|--update) ;; --check) check=1;; --help) echo "Usage: bash install.sh [--preview|--stable] [--update|--check]"; exit 0;; *) echo "Unknown option: $arg" >&2; exit 2;; esac
done
stage_name="Starting"
if [[ -t 1 && -z ${NO_COLOR:-} ]]; then red=
[[ $EUID != 0 ]] || die "Run as your regular user, not root."
[[ "$(uname -m)" == x86_64 ]] || die "Only x86_64 is supported."
[[ -r /etc/os-release ]] || die "Cannot detect distribution."
. /etc/os-release
case " $ID ${ID_LIKE:-} " in
 *ubuntu*|*debian*) family=deb; manager=apt-get;;
 *arch*|*manjaro*) family=arch; manager=pacman;;
 *fedora*|*rhel*) family=portable; manager=dnf;;
 *suse*) family=portable; manager=zypper;;
 *) die "Unsupported distribution: $ID. See manual guide.";;
esac
command -v "$manager" >/dev/null || die "Package manager not found: $manager"
ok "${PRETTY_NAME:-$ID} | x86_64 | $family | $channel"
command -v sudo >/dev/null || die "sudo is required for system packages."
# Avoid package changes while the application is open.
if (( ! check )); then
  if command -v pgrep >/dev/null && pgrep -u "$UID" -x v2rayN >/dev/null; then die "Disconnect VPN and exit Barani Core first."; fi
fi
step 2 "Checking required tools"
deps=()
for cmd in curl python3 sha256sum; do
  if ! command -v "$cmd" >/dev/null; then
    case "$cmd" in sha256sum) deps+=(coreutils);; python3) if [[ $family == arch ]]; then deps+=(python); else deps+=(python3); fi;; *) deps+=("$cmd");; esac
  fi
done
if (("${#deps[@]}")); then
  case "$manager" in
    apt-get) sudo apt-get update; sudo apt-get install -y "${deps[@]}";;
    pacman) sudo pacman -S --needed "${deps[@]}";;
    dnf) sudo dnf install -y "${deps[@]}";;
    zypper) sudo zypper --non-interactive install "${deps[@]}";;
  esac
fi
ok "Required download tools are available."
step 3 "Finding the latest release"
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
api=https://api.github.com/repos/sepahna/v2rayn-MB-Linux/releases
if [[ $channel == stable ]]; then curl -fsSL --retry 3 "$api/latest" -o "$tmp/release.json"; else curl -fsSL --retry 3 "$api?per_page=100" -o "$tmp/release.json"; fi
python3 - "$tmp/release.json" "$channel" "$family" > "$tmp/manifest" <<'PY'
import json,re,sys
data=json.load(open(sys.argv[1]))
channel,family=sys.argv[2:]
if channel=="preview": data=next((x for x in data if x.get("prerelease") and not x.get("draft")),None)
if not data or data.get("draft") or bool(data.get("prerelease"))!=(channel=="preview"): sys.exit("No matching release")
tag=data["tag_name"]
if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]*",tag): sys.exit("Invalid tag")
print(tag)
patterns={"deb":[r"barani-core_[A-Za-z0-9.+~_-]+_amd64\.deb"],"arch":[r"PKGBUILD",r"barani-core-linux-x64\.tar\.gz"],"portable":[r"barani-core-linux-x64\.tar\.gz"]}[family]
for p in patterns:
    a=[x for x in data["assets"] if re.fullmatch(p,x["name"])]
    if len(a)!=1: sys.exit("Missing release asset")
    a=a[0]; digest=a.get("digest") or ""; url=a["browser_download_url"]
    if not re.fullmatch(r"sha256:[0-9a-fA-F]{64}",digest) or not url.startswith("https://github.com/sepahna/v2rayn-MB-Linux/releases/download/"): sys.exit("Missing digest or invalid URL")
    print(a["name"]+"\t"+url+"\t"+digest[7:].lower())
PY
read -r tag < "$tmp/manifest"
version=${tag%%-linux-*}
installed=""
if [[ $family == deb ]]; then installed=$(dpkg-query -W -f='${Version}' barani-core 2>/dev/null || true)
elif [[ $family == arch ]]; then installed=$(pacman -Q barani-core 2>/dev/null | awk '{print $2}' || true)
elif [[ -f "$HOME/.local/opt/barani-core/.release-tag" ]]; then installed=$(cat "$HOME/.local/opt/barani-core/.release-tag"); fi
ok "Installed: ${installed:-none} | Available: $tag"
(( check )) && exit 0
if [[ $family == portable && $installed == "$tag" ]]; then ok "Already installed."; launch_help; exit 0; fi
if [[ -n $installed && $family != portable ]] && [[ $installed == "$version" || $installed == "$version-1" ]]; then
  echo "Same package version already installed; skipping. Preview and stable can share a package number. For channel switching use the manual guide."
  launch_help
  exit 0
fi
if [[ -n $installed ]]; then
  python3 - "$installed" "$version" <<'PY'
import re,sys
def v(s): return tuple(map(int,re.match(r"\d+(?:\.\d+)*",s).group().split(".")))
try:
    if v(sys.argv[1])>v(sys.argv[2]): sys.exit("Downgrade blocked; use manual recovery guide.")
except AttributeError: sys.exit("Unknown installed version; use manual guide.")
PY
fi
step 4 "Downloading verified release files"
# Use curl's full progress meter: percent, received size, speed, elapsed and remaining time.
# An independent hash is checked before any package is installed.
while IFS=
# Back up known data locations before changing packages.
backup=""
data="${BARANI_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/barani-core}"
for p in "$data/guiConfigs" /opt/barani-core/guiConfigs "$HOME/.local/share/v2rayN/guiConfigs" "$HOME/.local/opt/barani-core/guiConfigs"; do
  if [[ -d "$p" ]]; then
    if [[ -z "$backup" ]]; then backup=$(mktemp -d "$HOME/barani-backup.XXXXXX"); fi
    slot=$(mktemp -d "$backup/config.XXXXXX")
    cp -a -- "$p" "$slot/guiConfigs" || die "Backup failed; installation cancelled."
    printf '%s\n' "$p" > "$slot/original-path.txt"
  fi
done
if [[ -n "$backup" ]]; then ok "Backup saved: $backup"; else ok "No existing configuration found in known locations."; fi
step 6 "Installing Barani Core and system dependencies"
printf "Your system may request your sudo password. Password characters are not displayed.\n"
case "$family" in
 deb)
   sudo apt-get install -y "$tmp/"*.deb
   dpkg-query -W barani-core
   ;;
 arch)
   sudo pacman -S --needed base-devel
   # Use the verified local tarball, never allow the old PKGBUILD to skip the source digest.
   python3 - "$tmp/PKGBUILD" "$tmp/barani-core-linux-x64.tar.gz" <<'PY'
import hashlib,pathlib,re,sys
p=pathlib.Path(sys.argv[1]); archive=pathlib.Path(sys.argv[2])
s=p.read_text()
s,n=re.subn(r'^source=.*$',"source=('barani-core-linux-x64.tar.gz')",s,flags=re.M)
if n!=1: sys.exit("Unsupported PKGBUILD source declaration")
s,n=re.subn(r'^sha256sums=.*$',"sha256sums=('"+hashlib.sha256(archive.read_bytes()).hexdigest()+"')",s,flags=re.M)
if n!=1: sys.exit("Unsupported PKGBUILD checksum declaration")
p.write_text(s)
PY
   (cd "$tmp" && makepkg --syncdeps --install --needed)
   pacman -Q barani-core
   ;;
 portable)
   case "$manager" in
    dnf) sudo dnf install -y fontconfig freetype libX11 libXrandr libXi libXcursor libXext libICE libSM mesa-libGL gtk3 dbus ca-certificates xdg-utils tar;;
    zypper) sudo zypper --non-interactive install fontconfig freetype2 libX11-6 libXrandr2 libXi6 libXcursor1 libXext6 libICE6 libSM6 libGL1 gtk3 dbus-1 ca-certificates xdg-utils tar;;
   esac
   dest="$HOME/.local/opt/barani-core"
   mkdir -p "$HOME/.local/opt" "$HOME/.local/bin" "$HOME/.local/share/applications"
   [[ ! -L "$dest" ]] || die "Install path is a symlink."
   stage=$(mktemp -d "$HOME/.local/opt/.barani-stage.XXXXXX")
   tar -xzf "$tmp/barani-core-linux-x64.tar.gz" -C "$stage"
   [[ -x "$stage/barani-core/v2rayN" ]] || die "Invalid portable package."
   printf '%s\n' "$tag" > "$stage/barani-core/.release-tag"
   old=""
   if [[ -e "$dest" ]]; then
     old=$(mktemp -d "$HOME/.local/opt/barani-previous.XXXXXX")
     rmdir "$old"
     mv "$dest" "$old"
     if [[ -d "$old/guiConfigs" ]]; then cp -a "$old/guiConfigs" "$stage/barani-core/guiConfigs"; fi
   fi
   if ! mv "$stage/barani-core" "$dest"; then
     [[ -z "$old" ]] || mv "$old" "$dest"
     die "Cannot activate new portable installation."
   fi
   rmdir "$stage"
   # Direct launcher avoids the legacy script selecting /opt instead.
   cat > "$HOME/.local/bin/barani-core" <<'LAUNCH'
#!/bin/sh
set -eu
cd "$HOME/.local/opt/barani-core"
exec ./barani-core "$@"
LAUNCH
   chmod 755 "$HOME/.local/bin/barani-core"
   cat > "$HOME/.local/share/applications/barani-core.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Barani Core
Exec="$HOME/.local/bin/barani-core"
Icon=$dest/v2rayN.png
Terminal=false
Categories=Network;
EOF
   echo "Launch: $HOME/.local/bin/barani-core"
   [[ -z "$old" ]] || echo "Previous installation retained: $old"
   ;;
esac
step 7 "Checking installation and application shortcut"
if [[ $family == portable ]]; then executable="$HOME/.local/bin/barani-core"; desktop="$HOME/.local/share/applications/barani-core.desktop"; else executable="/usr/bin/barani-core"; desktop="/usr/share/applications/barani-core.desktop"; fi
[[ -x "$executable" ]] || die "Launcher not found: $executable"
ok "Launcher: $executable"
if [[ -f "$desktop" ]]; then ok "Application menu shortcut is available."; else printf '[NOTICE] Shortcut not found; use the terminal command below.\n'; fi
step 8 "Installation completed"
ok "Barani Core $tag ($channel) installed successfully."
[[ -z "$backup" ]] || printf 'Keep your backup: %s\n' "$backup"
launch_help
\033[31m'; green=
[[ $EUID != 0 ]] || die "Run as your regular user, not root."
[[ "$(uname -m)" == x86_64 ]] || die "Only x86_64 is supported."
[[ -r /etc/os-release ]] || die "Cannot detect distribution."
. /etc/os-release
case " $ID ${ID_LIKE:-} " in
 *ubuntu*|*debian*) family=deb; manager=apt-get;;
 *arch*|*manjaro*) family=arch; manager=pacman;;
 *fedora*|*rhel*) family=portable; manager=dnf;;
 *suse*) family=portable; manager=zypper;;
 *) die "Unsupported distribution: $ID. See manual guide.";;
esac
command -v "$manager" >/dev/null || die "Package manager not found: $manager"
printf 'Barani Core | %s | %s | %s\n' "$ID" "$family" "$channel"
command -v sudo >/dev/null || die "sudo is required for system packages."
# Avoid package changes while the application is open.
if (( ! check )); then
  if command -v pgrep >/dev/null && pgrep -u "$UID" -x v2rayN >/dev/null; then die "Disconnect VPN and exit Barani Core first."; fi
fi
deps=()
for cmd in curl python3 sha256sum; do
  if ! command -v "$cmd" >/dev/null; then
    case "$cmd" in sha256sum) deps+=(coreutils);; python3) if [[ $family == arch ]]; then deps+=(python); else deps+=(python3); fi;; *) deps+=("$cmd");; esac
  fi
done
if (("${#deps[@]}")); then
  case "$manager" in
    apt-get) sudo apt-get update; sudo apt-get install -y "${deps[@]}";;
    pacman) sudo pacman -S --needed "${deps[@]}";;
    dnf) sudo dnf install -y "${deps[@]}";;
    zypper) sudo zypper --non-interactive install "${deps[@]}";;
  esac
fi
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
api=https://api.github.com/repos/sepahna/v2rayn-MB-Linux/releases
if [[ $channel == stable ]]; then curl -fsSL --retry 3 "$api/latest" -o "$tmp/release.json"; else curl -fsSL --retry 3 "$api?per_page=100" -o "$tmp/release.json"; fi
python3 - "$tmp/release.json" "$channel" "$family" > "$tmp/manifest" <<'PY'
import json,re,sys
data=json.load(open(sys.argv[1]))
channel,family=sys.argv[2:]
if channel=="preview": data=next((x for x in data if x.get("prerelease") and not x.get("draft")),None)
if not data or data.get("draft") or bool(data.get("prerelease"))!=(channel=="preview"): sys.exit("No matching release")
tag=data["tag_name"]
if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]*",tag): sys.exit("Invalid tag")
print(tag)
patterns={"deb":[r"barani-core_[A-Za-z0-9.+~_-]+_amd64\.deb"],"arch":[r"PKGBUILD",r"barani-core-linux-x64\.tar\.gz"],"portable":[r"barani-core-linux-x64\.tar\.gz"]}[family]
for p in patterns:
    a=[x for x in data["assets"] if re.fullmatch(p,x["name"])]
    if len(a)!=1: sys.exit("Missing release asset")
    a=a[0]; digest=a.get("digest") or ""; url=a["browser_download_url"]
    if not re.fullmatch(r"sha256:[0-9a-fA-F]{64}",digest) or not url.startswith("https://github.com/sepahna/v2rayn-MB-Linux/releases/download/"): sys.exit("Missing digest or invalid URL")
    print(a["name"]+"\t"+url+"\t"+digest[7:].lower())
PY
read -r tag < "$tmp/manifest"
version=${tag%%-linux-*}
installed=""
if [[ $family == deb ]]; then installed=$(dpkg-query -W -f='${Version}' barani-core 2>/dev/null || true)
elif [[ $family == arch ]]; then installed=$(pacman -Q barani-core 2>/dev/null | awk '{print $2}' || true)
elif [[ -f "$HOME/.local/opt/barani-core/.release-tag" ]]; then installed=$(cat "$HOME/.local/opt/barani-core/.release-tag"); fi
echo "Installed: ${installed:-none} | Available: $tag"
(( check )) && exit 0
if [[ $family == portable && $installed == "$tag" ]]; then echo "Already installed."; exit 0; fi
if [[ -n $installed && $family != portable ]] && [[ $installed == "$version" || $installed == "$version-1" ]]; then
  echo "Same package version already installed; skipping. Preview and stable can share a package number. For channel switching use the manual guide."
  exit 0
fi
if [[ -n $installed ]]; then
  python3 - "$installed" "$version" <<'PY'
import re,sys
def v(s): return tuple(map(int,re.match(r"\d+(?:\.\d+)*",s).group().split(".")))
try:
    if v(sys.argv[1])>v(sys.argv[2]): sys.exit("Downgrade blocked; use manual recovery guide.")
except AttributeError: sys.exit("Unknown installed version; use manual guide.")
PY
fi
while IFS=$'\t' read -r name url hash; do
  curl -fsSL --retry 3 "$url" -o "$tmp/$name"
  (cd "$tmp" && printf '%s  %s\n' "$hash" "$name" | sha256sum -c -)
done < <(tail -n +2 "$tmp/manifest")
# Back up known data locations before changing packages.
backup=""
data="${BARANI_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/barani-core}"
for p in "$data/guiConfigs" /opt/barani-core/guiConfigs "$HOME/.local/share/v2rayN/guiConfigs" "$HOME/.local/opt/barani-core/guiConfigs"; do
  if [[ -d "$p" ]]; then
    if [[ -z "$backup" ]]; then backup=$(mktemp -d "$HOME/barani-backup.XXXXXX"); fi
    slot=$(mktemp -d "$backup/config.XXXXXX")
    cp -a -- "$p" "$slot/guiConfigs" || die "Backup failed; installation cancelled."
    printf '%s\n' "$p" > "$slot/original-path.txt"
  fi
done
[[ -z "$backup" ]] || echo "Backup: $backup"
case "$family" in
 deb)
   sudo apt-get install -y "$tmp/"*.deb
   dpkg-query -W barani-core
   ;;
 arch)
   sudo pacman -S --needed base-devel
   # Use the verified local tarball, never allow the old PKGBUILD to skip the source digest.
   python3 - "$tmp/PKGBUILD" "$tmp/barani-core-linux-x64.tar.gz" <<'PY'
import hashlib,pathlib,re,sys
p=pathlib.Path(sys.argv[1]); archive=pathlib.Path(sys.argv[2])
s=p.read_text()
s,n=re.subn(r'^source=.*$',"source=('barani-core-linux-x64.tar.gz')",s,flags=re.M)
if n!=1: sys.exit("Unsupported PKGBUILD source declaration")
s,n=re.subn(r'^sha256sums=.*$',"sha256sums=('"+hashlib.sha256(archive.read_bytes()).hexdigest()+"')",s,flags=re.M)
if n!=1: sys.exit("Unsupported PKGBUILD checksum declaration")
p.write_text(s)
PY
   (cd "$tmp" && makepkg --syncdeps --install --needed)
   pacman -Q barani-core
   ;;
 portable)
   case "$manager" in
    dnf) sudo dnf install -y fontconfig freetype libX11 libXrandr libXi libXcursor libXext libICE libSM mesa-libGL gtk3 dbus ca-certificates xdg-utils tar;;
    zypper) sudo zypper --non-interactive install fontconfig freetype2 libX11-6 libXrandr2 libXi6 libXcursor1 libXext6 libICE6 libSM6 libGL1 gtk3 dbus-1 ca-certificates xdg-utils tar;;
   esac
   dest="$HOME/.local/opt/barani-core"
   mkdir -p "$HOME/.local/opt" "$HOME/.local/bin" "$HOME/.local/share/applications"
   [[ ! -L "$dest" ]] || die "Install path is a symlink."
   stage=$(mktemp -d "$HOME/.local/opt/.barani-stage.XXXXXX")
   tar -xzf "$tmp/barani-core-linux-x64.tar.gz" -C "$stage"
   [[ -x "$stage/barani-core/v2rayN" ]] || die "Invalid portable package."
   printf '%s\n' "$tag" > "$stage/barani-core/.release-tag"
   old=""
   if [[ -e "$dest" ]]; then
     old=$(mktemp -d "$HOME/.local/opt/barani-previous.XXXXXX")
     rmdir "$old"
     mv "$dest" "$old"
     if [[ -d "$old/guiConfigs" ]]; then cp -a "$old/guiConfigs" "$stage/barani-core/guiConfigs"; fi
   fi
   if ! mv "$stage/barani-core" "$dest"; then
     [[ -z "$old" ]] || mv "$old" "$dest"
     die "Cannot activate new portable installation."
   fi
   rmdir "$stage"
   # Direct launcher avoids the legacy script selecting /opt instead.
   cat > "$HOME/.local/bin/barani-core" <<'LAUNCH'
#!/bin/sh
set -eu
cd "$HOME/.local/opt/barani-core"
exec ./barani-core "$@"
LAUNCH
   chmod 755 "$HOME/.local/bin/barani-core"
   cat > "$HOME/.local/share/applications/barani-core.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Barani Core
Exec="$HOME/.local/bin/barani-core"
Icon=$dest/v2rayN.png
Terminal=false
Categories=Network;
EOF
   echo "Launch: $HOME/.local/bin/barani-core"
   [[ -z "$old" ]] || echo "Previous installation retained: $old"
   ;;
esac
echo "Installation completed. Launch Barani Core from your application menu."
\033[32m'; bold=
[[ $EUID != 0 ]] || die "Run as your regular user, not root."
[[ "$(uname -m)" == x86_64 ]] || die "Only x86_64 is supported."
[[ -r /etc/os-release ]] || die "Cannot detect distribution."
. /etc/os-release
case " $ID ${ID_LIKE:-} " in
 *ubuntu*|*debian*) family=deb; manager=apt-get;;
 *arch*|*manjaro*) family=arch; manager=pacman;;
 *fedora*|*rhel*) family=portable; manager=dnf;;
 *suse*) family=portable; manager=zypper;;
 *) die "Unsupported distribution: $ID. See manual guide.";;
esac
command -v "$manager" >/dev/null || die "Package manager not found: $manager"
printf 'Barani Core | %s | %s | %s\n' "$ID" "$family" "$channel"
command -v sudo >/dev/null || die "sudo is required for system packages."
# Avoid package changes while the application is open.
if (( ! check )); then
  if command -v pgrep >/dev/null && pgrep -u "$UID" -x v2rayN >/dev/null; then die "Disconnect VPN and exit Barani Core first."; fi
fi
deps=()
for cmd in curl python3 sha256sum; do
  if ! command -v "$cmd" >/dev/null; then
    case "$cmd" in sha256sum) deps+=(coreutils);; python3) if [[ $family == arch ]]; then deps+=(python); else deps+=(python3); fi;; *) deps+=("$cmd");; esac
  fi
done
if (("${#deps[@]}")); then
  case "$manager" in
    apt-get) sudo apt-get update; sudo apt-get install -y "${deps[@]}";;
    pacman) sudo pacman -S --needed "${deps[@]}";;
    dnf) sudo dnf install -y "${deps[@]}";;
    zypper) sudo zypper --non-interactive install "${deps[@]}";;
  esac
fi
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
api=https://api.github.com/repos/sepahna/v2rayn-MB-Linux/releases
if [[ $channel == stable ]]; then curl -fsSL --retry 3 "$api/latest" -o "$tmp/release.json"; else curl -fsSL --retry 3 "$api?per_page=100" -o "$tmp/release.json"; fi
python3 - "$tmp/release.json" "$channel" "$family" > "$tmp/manifest" <<'PY'
import json,re,sys
data=json.load(open(sys.argv[1]))
channel,family=sys.argv[2:]
if channel=="preview": data=next((x for x in data if x.get("prerelease") and not x.get("draft")),None)
if not data or data.get("draft") or bool(data.get("prerelease"))!=(channel=="preview"): sys.exit("No matching release")
tag=data["tag_name"]
if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]*",tag): sys.exit("Invalid tag")
print(tag)
patterns={"deb":[r"barani-core_[A-Za-z0-9.+~_-]+_amd64\.deb"],"arch":[r"PKGBUILD",r"barani-core-linux-x64\.tar\.gz"],"portable":[r"barani-core-linux-x64\.tar\.gz"]}[family]
for p in patterns:
    a=[x for x in data["assets"] if re.fullmatch(p,x["name"])]
    if len(a)!=1: sys.exit("Missing release asset")
    a=a[0]; digest=a.get("digest") or ""; url=a["browser_download_url"]
    if not re.fullmatch(r"sha256:[0-9a-fA-F]{64}",digest) or not url.startswith("https://github.com/sepahna/v2rayn-MB-Linux/releases/download/"): sys.exit("Missing digest or invalid URL")
    print(a["name"]+"\t"+url+"\t"+digest[7:].lower())
PY
read -r tag < "$tmp/manifest"
version=${tag%%-linux-*}
installed=""
if [[ $family == deb ]]; then installed=$(dpkg-query -W -f='${Version}' barani-core 2>/dev/null || true)
elif [[ $family == arch ]]; then installed=$(pacman -Q barani-core 2>/dev/null | awk '{print $2}' || true)
elif [[ -f "$HOME/.local/opt/barani-core/.release-tag" ]]; then installed=$(cat "$HOME/.local/opt/barani-core/.release-tag"); fi
echo "Installed: ${installed:-none} | Available: $tag"
(( check )) && exit 0
if [[ $family == portable && $installed == "$tag" ]]; then echo "Already installed."; exit 0; fi
if [[ -n $installed && $family != portable ]] && [[ $installed == "$version" || $installed == "$version-1" ]]; then
  echo "Same package version already installed; skipping. Preview and stable can share a package number. For channel switching use the manual guide."
  exit 0
fi
if [[ -n $installed ]]; then
  python3 - "$installed" "$version" <<'PY'
import re,sys
def v(s): return tuple(map(int,re.match(r"\d+(?:\.\d+)*",s).group().split(".")))
try:
    if v(sys.argv[1])>v(sys.argv[2]): sys.exit("Downgrade blocked; use manual recovery guide.")
except AttributeError: sys.exit("Unknown installed version; use manual guide.")
PY
fi
while IFS=$'\t' read -r name url hash; do
  curl -fsSL --retry 3 "$url" -o "$tmp/$name"
  (cd "$tmp" && printf '%s  %s\n' "$hash" "$name" | sha256sum -c -)
done < <(tail -n +2 "$tmp/manifest")
# Back up known data locations before changing packages.
backup=""
data="${BARANI_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/barani-core}"
for p in "$data/guiConfigs" /opt/barani-core/guiConfigs "$HOME/.local/share/v2rayN/guiConfigs" "$HOME/.local/opt/barani-core/guiConfigs"; do
  if [[ -d "$p" ]]; then
    if [[ -z "$backup" ]]; then backup=$(mktemp -d "$HOME/barani-backup.XXXXXX"); fi
    slot=$(mktemp -d "$backup/config.XXXXXX")
    cp -a -- "$p" "$slot/guiConfigs" || die "Backup failed; installation cancelled."
    printf '%s\n' "$p" > "$slot/original-path.txt"
  fi
done
[[ -z "$backup" ]] || echo "Backup: $backup"
case "$family" in
 deb)
   sudo apt-get install -y "$tmp/"*.deb
   dpkg-query -W barani-core
   ;;
 arch)
   sudo pacman -S --needed base-devel
   # Use the verified local tarball, never allow the old PKGBUILD to skip the source digest.
   python3 - "$tmp/PKGBUILD" "$tmp/barani-core-linux-x64.tar.gz" <<'PY'
import hashlib,pathlib,re,sys
p=pathlib.Path(sys.argv[1]); archive=pathlib.Path(sys.argv[2])
s=p.read_text()
s,n=re.subn(r'^source=.*$',"source=('barani-core-linux-x64.tar.gz')",s,flags=re.M)
if n!=1: sys.exit("Unsupported PKGBUILD source declaration")
s,n=re.subn(r'^sha256sums=.*$',"sha256sums=('"+hashlib.sha256(archive.read_bytes()).hexdigest()+"')",s,flags=re.M)
if n!=1: sys.exit("Unsupported PKGBUILD checksum declaration")
p.write_text(s)
PY
   (cd "$tmp" && makepkg --syncdeps --install --needed)
   pacman -Q barani-core
   ;;
 portable)
   case "$manager" in
    dnf) sudo dnf install -y fontconfig freetype libX11 libXrandr libXi libXcursor libXext libICE libSM mesa-libGL gtk3 dbus ca-certificates xdg-utils tar;;
    zypper) sudo zypper --non-interactive install fontconfig freetype2 libX11-6 libXrandr2 libXi6 libXcursor1 libXext6 libICE6 libSM6 libGL1 gtk3 dbus-1 ca-certificates xdg-utils tar;;
   esac
   dest="$HOME/.local/opt/barani-core"
   mkdir -p "$HOME/.local/opt" "$HOME/.local/bin" "$HOME/.local/share/applications"
   [[ ! -L "$dest" ]] || die "Install path is a symlink."
   stage=$(mktemp -d "$HOME/.local/opt/.barani-stage.XXXXXX")
   tar -xzf "$tmp/barani-core-linux-x64.tar.gz" -C "$stage"
   [[ -x "$stage/barani-core/v2rayN" ]] || die "Invalid portable package."
   printf '%s\n' "$tag" > "$stage/barani-core/.release-tag"
   old=""
   if [[ -e "$dest" ]]; then
     old=$(mktemp -d "$HOME/.local/opt/barani-previous.XXXXXX")
     rmdir "$old"
     mv "$dest" "$old"
     if [[ -d "$old/guiConfigs" ]]; then cp -a "$old/guiConfigs" "$stage/barani-core/guiConfigs"; fi
   fi
   if ! mv "$stage/barani-core" "$dest"; then
     [[ -z "$old" ]] || mv "$old" "$dest"
     die "Cannot activate new portable installation."
   fi
   rmdir "$stage"
   # Direct launcher avoids the legacy script selecting /opt instead.
   cat > "$HOME/.local/bin/barani-core" <<'LAUNCH'
#!/bin/sh
set -eu
cd "$HOME/.local/opt/barani-core"
exec ./barani-core "$@"
LAUNCH
   chmod 755 "$HOME/.local/bin/barani-core"
   cat > "$HOME/.local/share/applications/barani-core.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Barani Core
Exec="$HOME/.local/bin/barani-core"
Icon=$dest/v2rayN.png
Terminal=false
Categories=Network;
EOF
   echo "Launch: $HOME/.local/bin/barani-core"
   [[ -z "$old" ]] || echo "Previous installation retained: $old"
   ;;
esac
echo "Installation completed. Launch Barani Core from your application menu."
\033[1m'; reset=
[[ $EUID != 0 ]] || die "Run as your regular user, not root."
[[ "$(uname -m)" == x86_64 ]] || die "Only x86_64 is supported."
[[ -r /etc/os-release ]] || die "Cannot detect distribution."
. /etc/os-release
case " $ID ${ID_LIKE:-} " in
 *ubuntu*|*debian*) family=deb; manager=apt-get;;
 *arch*|*manjaro*) family=arch; manager=pacman;;
 *fedora*|*rhel*) family=portable; manager=dnf;;
 *suse*) family=portable; manager=zypper;;
 *) die "Unsupported distribution: $ID. See manual guide.";;
esac
command -v "$manager" >/dev/null || die "Package manager not found: $manager"
printf 'Barani Core | %s | %s | %s\n' "$ID" "$family" "$channel"
command -v sudo >/dev/null || die "sudo is required for system packages."
# Avoid package changes while the application is open.
if (( ! check )); then
  if command -v pgrep >/dev/null && pgrep -u "$UID" -x v2rayN >/dev/null; then die "Disconnect VPN and exit Barani Core first."; fi
fi
deps=()
for cmd in curl python3 sha256sum; do
  if ! command -v "$cmd" >/dev/null; then
    case "$cmd" in sha256sum) deps+=(coreutils);; python3) if [[ $family == arch ]]; then deps+=(python); else deps+=(python3); fi;; *) deps+=("$cmd");; esac
  fi
done
if (("${#deps[@]}")); then
  case "$manager" in
    apt-get) sudo apt-get update; sudo apt-get install -y "${deps[@]}";;
    pacman) sudo pacman -S --needed "${deps[@]}";;
    dnf) sudo dnf install -y "${deps[@]}";;
    zypper) sudo zypper --non-interactive install "${deps[@]}";;
  esac
fi
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
api=https://api.github.com/repos/sepahna/v2rayn-MB-Linux/releases
if [[ $channel == stable ]]; then curl -fsSL --retry 3 "$api/latest" -o "$tmp/release.json"; else curl -fsSL --retry 3 "$api?per_page=100" -o "$tmp/release.json"; fi
python3 - "$tmp/release.json" "$channel" "$family" > "$tmp/manifest" <<'PY'
import json,re,sys
data=json.load(open(sys.argv[1]))
channel,family=sys.argv[2:]
if channel=="preview": data=next((x for x in data if x.get("prerelease") and not x.get("draft")),None)
if not data or data.get("draft") or bool(data.get("prerelease"))!=(channel=="preview"): sys.exit("No matching release")
tag=data["tag_name"]
if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]*",tag): sys.exit("Invalid tag")
print(tag)
patterns={"deb":[r"barani-core_[A-Za-z0-9.+~_-]+_amd64\.deb"],"arch":[r"PKGBUILD",r"barani-core-linux-x64\.tar\.gz"],"portable":[r"barani-core-linux-x64\.tar\.gz"]}[family]
for p in patterns:
    a=[x for x in data["assets"] if re.fullmatch(p,x["name"])]
    if len(a)!=1: sys.exit("Missing release asset")
    a=a[0]; digest=a.get("digest") or ""; url=a["browser_download_url"]
    if not re.fullmatch(r"sha256:[0-9a-fA-F]{64}",digest) or not url.startswith("https://github.com/sepahna/v2rayn-MB-Linux/releases/download/"): sys.exit("Missing digest or invalid URL")
    print(a["name"]+"\t"+url+"\t"+digest[7:].lower())
PY
read -r tag < "$tmp/manifest"
version=${tag%%-linux-*}
installed=""
if [[ $family == deb ]]; then installed=$(dpkg-query -W -f='${Version}' barani-core 2>/dev/null || true)
elif [[ $family == arch ]]; then installed=$(pacman -Q barani-core 2>/dev/null | awk '{print $2}' || true)
elif [[ -f "$HOME/.local/opt/barani-core/.release-tag" ]]; then installed=$(cat "$HOME/.local/opt/barani-core/.release-tag"); fi
echo "Installed: ${installed:-none} | Available: $tag"
(( check )) && exit 0
if [[ $family == portable && $installed == "$tag" ]]; then echo "Already installed."; exit 0; fi
if [[ -n $installed && $family != portable ]] && [[ $installed == "$version" || $installed == "$version-1" ]]; then
  echo "Same package version already installed; skipping. Preview and stable can share a package number. For channel switching use the manual guide."
  exit 0
fi
if [[ -n $installed ]]; then
  python3 - "$installed" "$version" <<'PY'
import re,sys
def v(s): return tuple(map(int,re.match(r"\d+(?:\.\d+)*",s).group().split(".")))
try:
    if v(sys.argv[1])>v(sys.argv[2]): sys.exit("Downgrade blocked; use manual recovery guide.")
except AttributeError: sys.exit("Unknown installed version; use manual guide.")
PY
fi
while IFS=$'\t' read -r name url hash; do
  curl -fsSL --retry 3 "$url" -o "$tmp/$name"
  (cd "$tmp" && printf '%s  %s\n' "$hash" "$name" | sha256sum -c -)
done < <(tail -n +2 "$tmp/manifest")
# Back up known data locations before changing packages.
backup=""
data="${BARANI_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/barani-core}"
for p in "$data/guiConfigs" /opt/barani-core/guiConfigs "$HOME/.local/share/v2rayN/guiConfigs" "$HOME/.local/opt/barani-core/guiConfigs"; do
  if [[ -d "$p" ]]; then
    if [[ -z "$backup" ]]; then backup=$(mktemp -d "$HOME/barani-backup.XXXXXX"); fi
    slot=$(mktemp -d "$backup/config.XXXXXX")
    cp -a -- "$p" "$slot/guiConfigs" || die "Backup failed; installation cancelled."
    printf '%s\n' "$p" > "$slot/original-path.txt"
  fi
done
[[ -z "$backup" ]] || echo "Backup: $backup"
case "$family" in
 deb)
   sudo apt-get install -y "$tmp/"*.deb
   dpkg-query -W barani-core
   ;;
 arch)
   sudo pacman -S --needed base-devel
   # Use the verified local tarball, never allow the old PKGBUILD to skip the source digest.
   python3 - "$tmp/PKGBUILD" "$tmp/barani-core-linux-x64.tar.gz" <<'PY'
import hashlib,pathlib,re,sys
p=pathlib.Path(sys.argv[1]); archive=pathlib.Path(sys.argv[2])
s=p.read_text()
s,n=re.subn(r'^source=.*$',"source=('barani-core-linux-x64.tar.gz')",s,flags=re.M)
if n!=1: sys.exit("Unsupported PKGBUILD source declaration")
s,n=re.subn(r'^sha256sums=.*$',"sha256sums=('"+hashlib.sha256(archive.read_bytes()).hexdigest()+"')",s,flags=re.M)
if n!=1: sys.exit("Unsupported PKGBUILD checksum declaration")
p.write_text(s)
PY
   (cd "$tmp" && makepkg --syncdeps --install --needed)
   pacman -Q barani-core
   ;;
 portable)
   case "$manager" in
    dnf) sudo dnf install -y fontconfig freetype libX11 libXrandr libXi libXcursor libXext libICE libSM mesa-libGL gtk3 dbus ca-certificates xdg-utils tar;;
    zypper) sudo zypper --non-interactive install fontconfig freetype2 libX11-6 libXrandr2 libXi6 libXcursor1 libXext6 libICE6 libSM6 libGL1 gtk3 dbus-1 ca-certificates xdg-utils tar;;
   esac
   dest="$HOME/.local/opt/barani-core"
   mkdir -p "$HOME/.local/opt" "$HOME/.local/bin" "$HOME/.local/share/applications"
   [[ ! -L "$dest" ]] || die "Install path is a symlink."
   stage=$(mktemp -d "$HOME/.local/opt/.barani-stage.XXXXXX")
   tar -xzf "$tmp/barani-core-linux-x64.tar.gz" -C "$stage"
   [[ -x "$stage/barani-core/v2rayN" ]] || die "Invalid portable package."
   printf '%s\n' "$tag" > "$stage/barani-core/.release-tag"
   old=""
   if [[ -e "$dest" ]]; then
     old=$(mktemp -d "$HOME/.local/opt/barani-previous.XXXXXX")
     rmdir "$old"
     mv "$dest" "$old"
     if [[ -d "$old/guiConfigs" ]]; then cp -a "$old/guiConfigs" "$stage/barani-core/guiConfigs"; fi
   fi
   if ! mv "$stage/barani-core" "$dest"; then
     [[ -z "$old" ]] || mv "$old" "$dest"
     die "Cannot activate new portable installation."
   fi
   rmdir "$stage"
   # Direct launcher avoids the legacy script selecting /opt instead.
   cat > "$HOME/.local/bin/barani-core" <<'LAUNCH'
#!/bin/sh
set -eu
cd "$HOME/.local/opt/barani-core"
exec ./barani-core "$@"
LAUNCH
   chmod 755 "$HOME/.local/bin/barani-core"
   cat > "$HOME/.local/share/applications/barani-core.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Barani Core
Exec="$HOME/.local/bin/barani-core"
Icon=$dest/v2rayN.png
Terminal=false
Categories=Network;
EOF
   echo "Launch: $HOME/.local/bin/barani-core"
   [[ -z "$old" ]] || echo "Previous installation retained: $old"
   ;;
esac
echo "Installation completed. Launch Barani Core from your application menu."
\033[0m'; else red=""; green=""; bold=""; reset=""; fi
step(){ stage_name="$2"; printf '\n%s[%s/8] %s%s\n' "$bold" "$1" "$2" "$reset"; }
ok(){ printf '%s[OK]%s %s\n' "$green" "$reset" "$*"; }
die(){ printf '%s[ERROR]%s %s\n' "$red" "$reset" "$*" >&2; exit 1; }
trap 'rc=$?; printf "\n[ERROR] Stage: %s (exit %s). See the error above. Retry after resolving it.\n" "$stage_name" "$rc" >&2; exit "$rc"' ERR
trap 'printf "\nInstallation cancelled. Existing backups are retained.\n" >&2; exit 130' INT
launch_help(){
  printf '\n%sHow to open Barani Core%s\n' "$bold" "$reset"
  printf '  1. Open your Applications menu and search for Barani Core.\n'
  if [[ $family == portable ]]; then printf '  2. Or run: %q\n' "$HOME/.local/bin/barani-core"; else printf '  2. Or run: barani-core\n'; fi
  printf '  3. Import a configuration or subscription, select a server and connect.\n'
  printf '  Guide: https://github.com/sepahna/v2rayn-MB-Linux\n'
  printf '  To update: rerun the official installer.\n'
}
printf '\n%sBARANI CORE | SMART INSTALLER%s\n' "$bold" "$reset"
step 1 "Detecting your Linux system"
[[ $EUID != 0 ]] || die "Run as your regular user, not root."
[[ "$(uname -m)" == x86_64 ]] || die "Only x86_64 is supported."
[[ -r /etc/os-release ]] || die "Cannot detect distribution."
. /etc/os-release
case " $ID ${ID_LIKE:-} " in
 *ubuntu*|*debian*) family=deb; manager=apt-get;;
 *arch*|*manjaro*) family=arch; manager=pacman;;
 *fedora*|*rhel*) family=portable; manager=dnf;;
 *suse*) family=portable; manager=zypper;;
 *) die "Unsupported distribution: $ID. See manual guide.";;
esac
command -v "$manager" >/dev/null || die "Package manager not found: $manager"
printf 'Barani Core | %s | %s | %s\n' "$ID" "$family" "$channel"
command -v sudo >/dev/null || die "sudo is required for system packages."
# Avoid package changes while the application is open.
if (( ! check )); then
  if command -v pgrep >/dev/null && pgrep -u "$UID" -x v2rayN >/dev/null; then die "Disconnect VPN and exit Barani Core first."; fi
fi
deps=()
for cmd in curl python3 sha256sum; do
  if ! command -v "$cmd" >/dev/null; then
    case "$cmd" in sha256sum) deps+=(coreutils);; python3) if [[ $family == arch ]]; then deps+=(python); else deps+=(python3); fi;; *) deps+=("$cmd");; esac
  fi
done
if (("${#deps[@]}")); then
  case "$manager" in
    apt-get) sudo apt-get update; sudo apt-get install -y "${deps[@]}";;
    pacman) sudo pacman -S --needed "${deps[@]}";;
    dnf) sudo dnf install -y "${deps[@]}";;
    zypper) sudo zypper --non-interactive install "${deps[@]}";;
  esac
fi
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
api=https://api.github.com/repos/sepahna/v2rayn-MB-Linux/releases
if [[ $channel == stable ]]; then curl -fsSL --retry 3 "$api/latest" -o "$tmp/release.json"; else curl -fsSL --retry 3 "$api?per_page=100" -o "$tmp/release.json"; fi
python3 - "$tmp/release.json" "$channel" "$family" > "$tmp/manifest" <<'PY'
import json,re,sys
data=json.load(open(sys.argv[1]))
channel,family=sys.argv[2:]
if channel=="preview": data=next((x for x in data if x.get("prerelease") and not x.get("draft")),None)
if not data or data.get("draft") or bool(data.get("prerelease"))!=(channel=="preview"): sys.exit("No matching release")
tag=data["tag_name"]
if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]*",tag): sys.exit("Invalid tag")
print(tag)
patterns={"deb":[r"barani-core_[A-Za-z0-9.+~_-]+_amd64\.deb"],"arch":[r"PKGBUILD",r"barani-core-linux-x64\.tar\.gz"],"portable":[r"barani-core-linux-x64\.tar\.gz"]}[family]
for p in patterns:
    a=[x for x in data["assets"] if re.fullmatch(p,x["name"])]
    if len(a)!=1: sys.exit("Missing release asset")
    a=a[0]; digest=a.get("digest") or ""; url=a["browser_download_url"]
    if not re.fullmatch(r"sha256:[0-9a-fA-F]{64}",digest) or not url.startswith("https://github.com/sepahna/v2rayn-MB-Linux/releases/download/"): sys.exit("Missing digest or invalid URL")
    print(a["name"]+"\t"+url+"\t"+digest[7:].lower())
PY
read -r tag < "$tmp/manifest"
version=${tag%%-linux-*}
installed=""
if [[ $family == deb ]]; then installed=$(dpkg-query -W -f='${Version}' barani-core 2>/dev/null || true)
elif [[ $family == arch ]]; then installed=$(pacman -Q barani-core 2>/dev/null | awk '{print $2}' || true)
elif [[ -f "$HOME/.local/opt/barani-core/.release-tag" ]]; then installed=$(cat "$HOME/.local/opt/barani-core/.release-tag"); fi
echo "Installed: ${installed:-none} | Available: $tag"
(( check )) && exit 0
if [[ $family == portable && $installed == "$tag" ]]; then echo "Already installed."; exit 0; fi
if [[ -n $installed && $family != portable ]] && [[ $installed == "$version" || $installed == "$version-1" ]]; then
  echo "Same package version already installed; skipping. Preview and stable can share a package number. For channel switching use the manual guide."
  exit 0
fi
if [[ -n $installed ]]; then
  python3 - "$installed" "$version" <<'PY'
import re,sys
def v(s): return tuple(map(int,re.match(r"\d+(?:\.\d+)*",s).group().split(".")))
try:
    if v(sys.argv[1])>v(sys.argv[2]): sys.exit("Downgrade blocked; use manual recovery guide.")
except AttributeError: sys.exit("Unknown installed version; use manual guide.")
PY
fi
while IFS=$'\t' read -r name url hash; do
  curl -fsSL --retry 3 "$url" -o "$tmp/$name"
  (cd "$tmp" && printf '%s  %s\n' "$hash" "$name" | sha256sum -c -)
done < <(tail -n +2 "$tmp/manifest")
# Back up known data locations before changing packages.
backup=""
data="${BARANI_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/barani-core}"
for p in "$data/guiConfigs" /opt/barani-core/guiConfigs "$HOME/.local/share/v2rayN/guiConfigs" "$HOME/.local/opt/barani-core/guiConfigs"; do
  if [[ -d "$p" ]]; then
    if [[ -z "$backup" ]]; then backup=$(mktemp -d "$HOME/barani-backup.XXXXXX"); fi
    slot=$(mktemp -d "$backup/config.XXXXXX")
    cp -a -- "$p" "$slot/guiConfigs" || die "Backup failed; installation cancelled."
    printf '%s\n' "$p" > "$slot/original-path.txt"
  fi
done
[[ -z "$backup" ]] || echo "Backup: $backup"
case "$family" in
 deb)
   sudo apt-get install -y "$tmp/"*.deb
   dpkg-query -W barani-core
   ;;
 arch)
   sudo pacman -S --needed base-devel
   # Use the verified local tarball, never allow the old PKGBUILD to skip the source digest.
   python3 - "$tmp/PKGBUILD" "$tmp/barani-core-linux-x64.tar.gz" <<'PY'
import hashlib,pathlib,re,sys
p=pathlib.Path(sys.argv[1]); archive=pathlib.Path(sys.argv[2])
s=p.read_text()
s,n=re.subn(r'^source=.*$',"source=('barani-core-linux-x64.tar.gz')",s,flags=re.M)
if n!=1: sys.exit("Unsupported PKGBUILD source declaration")
s,n=re.subn(r'^sha256sums=.*$',"sha256sums=('"+hashlib.sha256(archive.read_bytes()).hexdigest()+"')",s,flags=re.M)
if n!=1: sys.exit("Unsupported PKGBUILD checksum declaration")
p.write_text(s)
PY
   (cd "$tmp" && makepkg --syncdeps --install --needed)
   pacman -Q barani-core
   ;;
 portable)
   case "$manager" in
    dnf) sudo dnf install -y fontconfig freetype libX11 libXrandr libXi libXcursor libXext libICE libSM mesa-libGL gtk3 dbus ca-certificates xdg-utils tar;;
    zypper) sudo zypper --non-interactive install fontconfig freetype2 libX11-6 libXrandr2 libXi6 libXcursor1 libXext6 libICE6 libSM6 libGL1 gtk3 dbus-1 ca-certificates xdg-utils tar;;
   esac
   dest="$HOME/.local/opt/barani-core"
   mkdir -p "$HOME/.local/opt" "$HOME/.local/bin" "$HOME/.local/share/applications"
   [[ ! -L "$dest" ]] || die "Install path is a symlink."
   stage=$(mktemp -d "$HOME/.local/opt/.barani-stage.XXXXXX")
   tar -xzf "$tmp/barani-core-linux-x64.tar.gz" -C "$stage"
   [[ -x "$stage/barani-core/v2rayN" ]] || die "Invalid portable package."
   printf '%s\n' "$tag" > "$stage/barani-core/.release-tag"
   old=""
   if [[ -e "$dest" ]]; then
     old=$(mktemp -d "$HOME/.local/opt/barani-previous.XXXXXX")
     rmdir "$old"
     mv "$dest" "$old"
     if [[ -d "$old/guiConfigs" ]]; then cp -a "$old/guiConfigs" "$stage/barani-core/guiConfigs"; fi
   fi
   if ! mv "$stage/barani-core" "$dest"; then
     [[ -z "$old" ]] || mv "$old" "$dest"
     die "Cannot activate new portable installation."
   fi
   rmdir "$stage"
   # Direct launcher avoids the legacy script selecting /opt instead.
   cat > "$HOME/.local/bin/barani-core" <<'LAUNCH'
#!/bin/sh
set -eu
cd "$HOME/.local/opt/barani-core"
exec ./barani-core "$@"
LAUNCH
   chmod 755 "$HOME/.local/bin/barani-core"
   cat > "$HOME/.local/share/applications/barani-core.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Barani Core
Exec="$HOME/.local/bin/barani-core"
Icon=$dest/v2rayN.png
Terminal=false
Categories=Network;
EOF
   echo "Launch: $HOME/.local/bin/barani-core"
   [[ -z "$old" ]] || echo "Previous installation retained: $old"
   ;;
esac
echo "Installation completed. Launch Barani Core from your application menu."
\t' read -r name url hash; do
  printf '\nDownloading: %s\n' "$name"
  printf 'Progress columns: Total %% | Received %% | Average speed | Time left\n'
  curl --fail --location --show-error --retry 3 --connect-timeout 20 --speed-limit 1024 --speed-time 90 "$url" -o "$tmp/$name"
  printf '\nChecking SHA-256: %s\n' "$name"
  (cd "$tmp" && printf '%s  %s\n' "$hash" "$name" | sha256sum -c -)
  ok "$name downloaded and verified."
done < <(tail -n +2 "$tmp/manifest")
step 5 "Backing up existing configurations"
# Back up known data locations before changing packages.
backup=""
data="${BARANI_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/barani-core}"
for p in "$data/guiConfigs" /opt/barani-core/guiConfigs "$HOME/.local/share/v2rayN/guiConfigs" "$HOME/.local/opt/barani-core/guiConfigs"; do
  if [[ -d "$p" ]]; then
    if [[ -z "$backup" ]]; then backup=$(mktemp -d "$HOME/barani-backup.XXXXXX"); fi
    slot=$(mktemp -d "$backup/config.XXXXXX")
    cp -a -- "$p" "$slot/guiConfigs" || die "Backup failed; installation cancelled."
    printf '%s\n' "$p" > "$slot/original-path.txt"
  fi
done
[[ -z "$backup" ]] || echo "Backup: $backup"
case "$family" in
 deb)
   sudo apt-get install -y "$tmp/"*.deb
   dpkg-query -W barani-core
   ;;
 arch)
   sudo pacman -S --needed base-devel
   # Use the verified local tarball, never allow the old PKGBUILD to skip the source digest.
   python3 - "$tmp/PKGBUILD" "$tmp/barani-core-linux-x64.tar.gz" <<'PY'
import hashlib,pathlib,re,sys
p=pathlib.Path(sys.argv[1]); archive=pathlib.Path(sys.argv[2])
s=p.read_text()
s,n=re.subn(r'^source=.*$',"source=('barani-core-linux-x64.tar.gz')",s,flags=re.M)
if n!=1: sys.exit("Unsupported PKGBUILD source declaration")
s,n=re.subn(r'^sha256sums=.*$',"sha256sums=('"+hashlib.sha256(archive.read_bytes()).hexdigest()+"')",s,flags=re.M)
if n!=1: sys.exit("Unsupported PKGBUILD checksum declaration")
p.write_text(s)
PY
   (cd "$tmp" && makepkg --syncdeps --install --needed)
   pacman -Q barani-core
   ;;
 portable)
   case "$manager" in
    dnf) sudo dnf install -y fontconfig freetype libX11 libXrandr libXi libXcursor libXext libICE libSM mesa-libGL gtk3 dbus ca-certificates xdg-utils tar;;
    zypper) sudo zypper --non-interactive install fontconfig freetype2 libX11-6 libXrandr2 libXi6 libXcursor1 libXext6 libICE6 libSM6 libGL1 gtk3 dbus-1 ca-certificates xdg-utils tar;;
   esac
   dest="$HOME/.local/opt/barani-core"
   mkdir -p "$HOME/.local/opt" "$HOME/.local/bin" "$HOME/.local/share/applications"
   [[ ! -L "$dest" ]] || die "Install path is a symlink."
   stage=$(mktemp -d "$HOME/.local/opt/.barani-stage.XXXXXX")
   tar -xzf "$tmp/barani-core-linux-x64.tar.gz" -C "$stage"
   [[ -x "$stage/barani-core/v2rayN" ]] || die "Invalid portable package."
   printf '%s\n' "$tag" > "$stage/barani-core/.release-tag"
   old=""
   if [[ -e "$dest" ]]; then
     old=$(mktemp -d "$HOME/.local/opt/barani-previous.XXXXXX")
     rmdir "$old"
     mv "$dest" "$old"
     if [[ -d "$old/guiConfigs" ]]; then cp -a "$old/guiConfigs" "$stage/barani-core/guiConfigs"; fi
   fi
   if ! mv "$stage/barani-core" "$dest"; then
     [[ -z "$old" ]] || mv "$old" "$dest"
     die "Cannot activate new portable installation."
   fi
   rmdir "$stage"
   # Direct launcher avoids the legacy script selecting /opt instead.
   cat > "$HOME/.local/bin/barani-core" <<'LAUNCH'
#!/bin/sh
set -eu
cd "$HOME/.local/opt/barani-core"
exec ./barani-core "$@"
LAUNCH
   chmod 755 "$HOME/.local/bin/barani-core"
   cat > "$HOME/.local/share/applications/barani-core.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Barani Core
Exec="$HOME/.local/bin/barani-core"
Icon=$dest/v2rayN.png
Terminal=false
Categories=Network;
EOF
   echo "Launch: $HOME/.local/bin/barani-core"
   [[ -z "$old" ]] || echo "Previous installation retained: $old"
   ;;
esac
echo "Installation completed. Launch Barani Core from your application menu."
\033[31m'; green=
[[ $EUID != 0 ]] || die "Run as your regular user, not root."
[[ "$(uname -m)" == x86_64 ]] || die "Only x86_64 is supported."
[[ -r /etc/os-release ]] || die "Cannot detect distribution."
. /etc/os-release
case " $ID ${ID_LIKE:-} " in
 *ubuntu*|*debian*) family=deb; manager=apt-get;;
 *arch*|*manjaro*) family=arch; manager=pacman;;
 *fedora*|*rhel*) family=portable; manager=dnf;;
 *suse*) family=portable; manager=zypper;;
 *) die "Unsupported distribution: $ID. See manual guide.";;
esac
command -v "$manager" >/dev/null || die "Package manager not found: $manager"
printf 'Barani Core | %s | %s | %s\n' "$ID" "$family" "$channel"
command -v sudo >/dev/null || die "sudo is required for system packages."
# Avoid package changes while the application is open.
if (( ! check )); then
  if command -v pgrep >/dev/null && pgrep -u "$UID" -x v2rayN >/dev/null; then die "Disconnect VPN and exit Barani Core first."; fi
fi
deps=()
for cmd in curl python3 sha256sum; do
  if ! command -v "$cmd" >/dev/null; then
    case "$cmd" in sha256sum) deps+=(coreutils);; python3) if [[ $family == arch ]]; then deps+=(python); else deps+=(python3); fi;; *) deps+=("$cmd");; esac
  fi
done
if (("${#deps[@]}")); then
  case "$manager" in
    apt-get) sudo apt-get update; sudo apt-get install -y "${deps[@]}";;
    pacman) sudo pacman -S --needed "${deps[@]}";;
    dnf) sudo dnf install -y "${deps[@]}";;
    zypper) sudo zypper --non-interactive install "${deps[@]}";;
  esac
fi
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
api=https://api.github.com/repos/sepahna/v2rayn-MB-Linux/releases
if [[ $channel == stable ]]; then curl -fsSL --retry 3 "$api/latest" -o "$tmp/release.json"; else curl -fsSL --retry 3 "$api?per_page=100" -o "$tmp/release.json"; fi
python3 - "$tmp/release.json" "$channel" "$family" > "$tmp/manifest" <<'PY'
import json,re,sys
data=json.load(open(sys.argv[1]))
channel,family=sys.argv[2:]
if channel=="preview": data=next((x for x in data if x.get("prerelease") and not x.get("draft")),None)
if not data or data.get("draft") or bool(data.get("prerelease"))!=(channel=="preview"): sys.exit("No matching release")
tag=data["tag_name"]
if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]*",tag): sys.exit("Invalid tag")
print(tag)
patterns={"deb":[r"barani-core_[A-Za-z0-9.+~_-]+_amd64\.deb"],"arch":[r"PKGBUILD",r"barani-core-linux-x64\.tar\.gz"],"portable":[r"barani-core-linux-x64\.tar\.gz"]}[family]
for p in patterns:
    a=[x for x in data["assets"] if re.fullmatch(p,x["name"])]
    if len(a)!=1: sys.exit("Missing release asset")
    a=a[0]; digest=a.get("digest") or ""; url=a["browser_download_url"]
    if not re.fullmatch(r"sha256:[0-9a-fA-F]{64}",digest) or not url.startswith("https://github.com/sepahna/v2rayn-MB-Linux/releases/download/"): sys.exit("Missing digest or invalid URL")
    print(a["name"]+"\t"+url+"\t"+digest[7:].lower())
PY
read -r tag < "$tmp/manifest"
version=${tag%%-linux-*}
installed=""
if [[ $family == deb ]]; then installed=$(dpkg-query -W -f='${Version}' barani-core 2>/dev/null || true)
elif [[ $family == arch ]]; then installed=$(pacman -Q barani-core 2>/dev/null | awk '{print $2}' || true)
elif [[ -f "$HOME/.local/opt/barani-core/.release-tag" ]]; then installed=$(cat "$HOME/.local/opt/barani-core/.release-tag"); fi
echo "Installed: ${installed:-none} | Available: $tag"
(( check )) && exit 0
if [[ $family == portable && $installed == "$tag" ]]; then echo "Already installed."; exit 0; fi
if [[ -n $installed && $family != portable ]] && [[ $installed == "$version" || $installed == "$version-1" ]]; then
  echo "Same package version already installed; skipping. Preview and stable can share a package number. For channel switching use the manual guide."
  exit 0
fi
if [[ -n $installed ]]; then
  python3 - "$installed" "$version" <<'PY'
import re,sys
def v(s): return tuple(map(int,re.match(r"\d+(?:\.\d+)*",s).group().split(".")))
try:
    if v(sys.argv[1])>v(sys.argv[2]): sys.exit("Downgrade blocked; use manual recovery guide.")
except AttributeError: sys.exit("Unknown installed version; use manual guide.")
PY
fi
while IFS=$'\t' read -r name url hash; do
  curl -fsSL --retry 3 "$url" -o "$tmp/$name"
  (cd "$tmp" && printf '%s  %s\n' "$hash" "$name" | sha256sum -c -)
done < <(tail -n +2 "$tmp/manifest")
# Back up known data locations before changing packages.
backup=""
data="${BARANI_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/barani-core}"
for p in "$data/guiConfigs" /opt/barani-core/guiConfigs "$HOME/.local/share/v2rayN/guiConfigs" "$HOME/.local/opt/barani-core/guiConfigs"; do
  if [[ -d "$p" ]]; then
    if [[ -z "$backup" ]]; then backup=$(mktemp -d "$HOME/barani-backup.XXXXXX"); fi
    slot=$(mktemp -d "$backup/config.XXXXXX")
    cp -a -- "$p" "$slot/guiConfigs" || die "Backup failed; installation cancelled."
    printf '%s\n' "$p" > "$slot/original-path.txt"
  fi
done
[[ -z "$backup" ]] || echo "Backup: $backup"
case "$family" in
 deb)
   sudo apt-get install -y "$tmp/"*.deb
   dpkg-query -W barani-core
   ;;
 arch)
   sudo pacman -S --needed base-devel
   # Use the verified local tarball, never allow the old PKGBUILD to skip the source digest.
   python3 - "$tmp/PKGBUILD" "$tmp/barani-core-linux-x64.tar.gz" <<'PY'
import hashlib,pathlib,re,sys
p=pathlib.Path(sys.argv[1]); archive=pathlib.Path(sys.argv[2])
s=p.read_text()
s,n=re.subn(r'^source=.*$',"source=('barani-core-linux-x64.tar.gz')",s,flags=re.M)
if n!=1: sys.exit("Unsupported PKGBUILD source declaration")
s,n=re.subn(r'^sha256sums=.*$',"sha256sums=('"+hashlib.sha256(archive.read_bytes()).hexdigest()+"')",s,flags=re.M)
if n!=1: sys.exit("Unsupported PKGBUILD checksum declaration")
p.write_text(s)
PY
   (cd "$tmp" && makepkg --syncdeps --install --needed)
   pacman -Q barani-core
   ;;
 portable)
   case "$manager" in
    dnf) sudo dnf install -y fontconfig freetype libX11 libXrandr libXi libXcursor libXext libICE libSM mesa-libGL gtk3 dbus ca-certificates xdg-utils tar;;
    zypper) sudo zypper --non-interactive install fontconfig freetype2 libX11-6 libXrandr2 libXi6 libXcursor1 libXext6 libICE6 libSM6 libGL1 gtk3 dbus-1 ca-certificates xdg-utils tar;;
   esac
   dest="$HOME/.local/opt/barani-core"
   mkdir -p "$HOME/.local/opt" "$HOME/.local/bin" "$HOME/.local/share/applications"
   [[ ! -L "$dest" ]] || die "Install path is a symlink."
   stage=$(mktemp -d "$HOME/.local/opt/.barani-stage.XXXXXX")
   tar -xzf "$tmp/barani-core-linux-x64.tar.gz" -C "$stage"
   [[ -x "$stage/barani-core/v2rayN" ]] || die "Invalid portable package."
   printf '%s\n' "$tag" > "$stage/barani-core/.release-tag"
   old=""
   if [[ -e "$dest" ]]; then
     old=$(mktemp -d "$HOME/.local/opt/barani-previous.XXXXXX")
     rmdir "$old"
     mv "$dest" "$old"
     if [[ -d "$old/guiConfigs" ]]; then cp -a "$old/guiConfigs" "$stage/barani-core/guiConfigs"; fi
   fi
   if ! mv "$stage/barani-core" "$dest"; then
     [[ -z "$old" ]] || mv "$old" "$dest"
     die "Cannot activate new portable installation."
   fi
   rmdir "$stage"
   # Direct launcher avoids the legacy script selecting /opt instead.
   cat > "$HOME/.local/bin/barani-core" <<'LAUNCH'
#!/bin/sh
set -eu
cd "$HOME/.local/opt/barani-core"
exec ./barani-core "$@"
LAUNCH
   chmod 755 "$HOME/.local/bin/barani-core"
   cat > "$HOME/.local/share/applications/barani-core.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Barani Core
Exec="$HOME/.local/bin/barani-core"
Icon=$dest/v2rayN.png
Terminal=false
Categories=Network;
EOF
   echo "Launch: $HOME/.local/bin/barani-core"
   [[ -z "$old" ]] || echo "Previous installation retained: $old"
   ;;
esac
echo "Installation completed. Launch Barani Core from your application menu."
\033[32m'; bold=
[[ $EUID != 0 ]] || die "Run as your regular user, not root."
[[ "$(uname -m)" == x86_64 ]] || die "Only x86_64 is supported."
[[ -r /etc/os-release ]] || die "Cannot detect distribution."
. /etc/os-release
case " $ID ${ID_LIKE:-} " in
 *ubuntu*|*debian*) family=deb; manager=apt-get;;
 *arch*|*manjaro*) family=arch; manager=pacman;;
 *fedora*|*rhel*) family=portable; manager=dnf;;
 *suse*) family=portable; manager=zypper;;
 *) die "Unsupported distribution: $ID. See manual guide.";;
esac
command -v "$manager" >/dev/null || die "Package manager not found: $manager"
printf 'Barani Core | %s | %s | %s\n' "$ID" "$family" "$channel"
command -v sudo >/dev/null || die "sudo is required for system packages."
# Avoid package changes while the application is open.
if (( ! check )); then
  if command -v pgrep >/dev/null && pgrep -u "$UID" -x v2rayN >/dev/null; then die "Disconnect VPN and exit Barani Core first."; fi
fi
deps=()
for cmd in curl python3 sha256sum; do
  if ! command -v "$cmd" >/dev/null; then
    case "$cmd" in sha256sum) deps+=(coreutils);; python3) if [[ $family == arch ]]; then deps+=(python); else deps+=(python3); fi;; *) deps+=("$cmd");; esac
  fi
done
if (("${#deps[@]}")); then
  case "$manager" in
    apt-get) sudo apt-get update; sudo apt-get install -y "${deps[@]}";;
    pacman) sudo pacman -S --needed "${deps[@]}";;
    dnf) sudo dnf install -y "${deps[@]}";;
    zypper) sudo zypper --non-interactive install "${deps[@]}";;
  esac
fi
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
api=https://api.github.com/repos/sepahna/v2rayn-MB-Linux/releases
if [[ $channel == stable ]]; then curl -fsSL --retry 3 "$api/latest" -o "$tmp/release.json"; else curl -fsSL --retry 3 "$api?per_page=100" -o "$tmp/release.json"; fi
python3 - "$tmp/release.json" "$channel" "$family" > "$tmp/manifest" <<'PY'
import json,re,sys
data=json.load(open(sys.argv[1]))
channel,family=sys.argv[2:]
if channel=="preview": data=next((x for x in data if x.get("prerelease") and not x.get("draft")),None)
if not data or data.get("draft") or bool(data.get("prerelease"))!=(channel=="preview"): sys.exit("No matching release")
tag=data["tag_name"]
if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]*",tag): sys.exit("Invalid tag")
print(tag)
patterns={"deb":[r"barani-core_[A-Za-z0-9.+~_-]+_amd64\.deb"],"arch":[r"PKGBUILD",r"barani-core-linux-x64\.tar\.gz"],"portable":[r"barani-core-linux-x64\.tar\.gz"]}[family]
for p in patterns:
    a=[x for x in data["assets"] if re.fullmatch(p,x["name"])]
    if len(a)!=1: sys.exit("Missing release asset")
    a=a[0]; digest=a.get("digest") or ""; url=a["browser_download_url"]
    if not re.fullmatch(r"sha256:[0-9a-fA-F]{64}",digest) or not url.startswith("https://github.com/sepahna/v2rayn-MB-Linux/releases/download/"): sys.exit("Missing digest or invalid URL")
    print(a["name"]+"\t"+url+"\t"+digest[7:].lower())
PY
read -r tag < "$tmp/manifest"
version=${tag%%-linux-*}
installed=""
if [[ $family == deb ]]; then installed=$(dpkg-query -W -f='${Version}' barani-core 2>/dev/null || true)
elif [[ $family == arch ]]; then installed=$(pacman -Q barani-core 2>/dev/null | awk '{print $2}' || true)
elif [[ -f "$HOME/.local/opt/barani-core/.release-tag" ]]; then installed=$(cat "$HOME/.local/opt/barani-core/.release-tag"); fi
echo "Installed: ${installed:-none} | Available: $tag"
(( check )) && exit 0
if [[ $family == portable && $installed == "$tag" ]]; then echo "Already installed."; exit 0; fi
if [[ -n $installed && $family != portable ]] && [[ $installed == "$version" || $installed == "$version-1" ]]; then
  echo "Same package version already installed; skipping. Preview and stable can share a package number. For channel switching use the manual guide."
  exit 0
fi
if [[ -n $installed ]]; then
  python3 - "$installed" "$version" <<'PY'
import re,sys
def v(s): return tuple(map(int,re.match(r"\d+(?:\.\d+)*",s).group().split(".")))
try:
    if v(sys.argv[1])>v(sys.argv[2]): sys.exit("Downgrade blocked; use manual recovery guide.")
except AttributeError: sys.exit("Unknown installed version; use manual guide.")
PY
fi
while IFS=$'\t' read -r name url hash; do
  curl -fsSL --retry 3 "$url" -o "$tmp/$name"
  (cd "$tmp" && printf '%s  %s\n' "$hash" "$name" | sha256sum -c -)
done < <(tail -n +2 "$tmp/manifest")
# Back up known data locations before changing packages.
backup=""
data="${BARANI_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/barani-core}"
for p in "$data/guiConfigs" /opt/barani-core/guiConfigs "$HOME/.local/share/v2rayN/guiConfigs" "$HOME/.local/opt/barani-core/guiConfigs"; do
  if [[ -d "$p" ]]; then
    if [[ -z "$backup" ]]; then backup=$(mktemp -d "$HOME/barani-backup.XXXXXX"); fi
    slot=$(mktemp -d "$backup/config.XXXXXX")
    cp -a -- "$p" "$slot/guiConfigs" || die "Backup failed; installation cancelled."
    printf '%s\n' "$p" > "$slot/original-path.txt"
  fi
done
[[ -z "$backup" ]] || echo "Backup: $backup"
case "$family" in
 deb)
   sudo apt-get install -y "$tmp/"*.deb
   dpkg-query -W barani-core
   ;;
 arch)
   sudo pacman -S --needed base-devel
   # Use the verified local tarball, never allow the old PKGBUILD to skip the source digest.
   python3 - "$tmp/PKGBUILD" "$tmp/barani-core-linux-x64.tar.gz" <<'PY'
import hashlib,pathlib,re,sys
p=pathlib.Path(sys.argv[1]); archive=pathlib.Path(sys.argv[2])
s=p.read_text()
s,n=re.subn(r'^source=.*$',"source=('barani-core-linux-x64.tar.gz')",s,flags=re.M)
if n!=1: sys.exit("Unsupported PKGBUILD source declaration")
s,n=re.subn(r'^sha256sums=.*$',"sha256sums=('"+hashlib.sha256(archive.read_bytes()).hexdigest()+"')",s,flags=re.M)
if n!=1: sys.exit("Unsupported PKGBUILD checksum declaration")
p.write_text(s)
PY
   (cd "$tmp" && makepkg --syncdeps --install --needed)
   pacman -Q barani-core
   ;;
 portable)
   case "$manager" in
    dnf) sudo dnf install -y fontconfig freetype libX11 libXrandr libXi libXcursor libXext libICE libSM mesa-libGL gtk3 dbus ca-certificates xdg-utils tar;;
    zypper) sudo zypper --non-interactive install fontconfig freetype2 libX11-6 libXrandr2 libXi6 libXcursor1 libXext6 libICE6 libSM6 libGL1 gtk3 dbus-1 ca-certificates xdg-utils tar;;
   esac
   dest="$HOME/.local/opt/barani-core"
   mkdir -p "$HOME/.local/opt" "$HOME/.local/bin" "$HOME/.local/share/applications"
   [[ ! -L "$dest" ]] || die "Install path is a symlink."
   stage=$(mktemp -d "$HOME/.local/opt/.barani-stage.XXXXXX")
   tar -xzf "$tmp/barani-core-linux-x64.tar.gz" -C "$stage"
   [[ -x "$stage/barani-core/v2rayN" ]] || die "Invalid portable package."
   printf '%s\n' "$tag" > "$stage/barani-core/.release-tag"
   old=""
   if [[ -e "$dest" ]]; then
     old=$(mktemp -d "$HOME/.local/opt/barani-previous.XXXXXX")
     rmdir "$old"
     mv "$dest" "$old"
     if [[ -d "$old/guiConfigs" ]]; then cp -a "$old/guiConfigs" "$stage/barani-core/guiConfigs"; fi
   fi
   if ! mv "$stage/barani-core" "$dest"; then
     [[ -z "$old" ]] || mv "$old" "$dest"
     die "Cannot activate new portable installation."
   fi
   rmdir "$stage"
   # Direct launcher avoids the legacy script selecting /opt instead.
   cat > "$HOME/.local/bin/barani-core" <<'LAUNCH'
#!/bin/sh
set -eu
cd "$HOME/.local/opt/barani-core"
exec ./barani-core "$@"
LAUNCH
   chmod 755 "$HOME/.local/bin/barani-core"
   cat > "$HOME/.local/share/applications/barani-core.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Barani Core
Exec="$HOME/.local/bin/barani-core"
Icon=$dest/v2rayN.png
Terminal=false
Categories=Network;
EOF
   echo "Launch: $HOME/.local/bin/barani-core"
   [[ -z "$old" ]] || echo "Previous installation retained: $old"
   ;;
esac
echo "Installation completed. Launch Barani Core from your application menu."
\033[1m'; reset=
[[ $EUID != 0 ]] || die "Run as your regular user, not root."
[[ "$(uname -m)" == x86_64 ]] || die "Only x86_64 is supported."
[[ -r /etc/os-release ]] || die "Cannot detect distribution."
. /etc/os-release
case " $ID ${ID_LIKE:-} " in
 *ubuntu*|*debian*) family=deb; manager=apt-get;;
 *arch*|*manjaro*) family=arch; manager=pacman;;
 *fedora*|*rhel*) family=portable; manager=dnf;;
 *suse*) family=portable; manager=zypper;;
 *) die "Unsupported distribution: $ID. See manual guide.";;
esac
command -v "$manager" >/dev/null || die "Package manager not found: $manager"
printf 'Barani Core | %s | %s | %s\n' "$ID" "$family" "$channel"
command -v sudo >/dev/null || die "sudo is required for system packages."
# Avoid package changes while the application is open.
if (( ! check )); then
  if command -v pgrep >/dev/null && pgrep -u "$UID" -x v2rayN >/dev/null; then die "Disconnect VPN and exit Barani Core first."; fi
fi
deps=()
for cmd in curl python3 sha256sum; do
  if ! command -v "$cmd" >/dev/null; then
    case "$cmd" in sha256sum) deps+=(coreutils);; python3) if [[ $family == arch ]]; then deps+=(python); else deps+=(python3); fi;; *) deps+=("$cmd");; esac
  fi
done
if (("${#deps[@]}")); then
  case "$manager" in
    apt-get) sudo apt-get update; sudo apt-get install -y "${deps[@]}";;
    pacman) sudo pacman -S --needed "${deps[@]}";;
    dnf) sudo dnf install -y "${deps[@]}";;
    zypper) sudo zypper --non-interactive install "${deps[@]}";;
  esac
fi
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
api=https://api.github.com/repos/sepahna/v2rayn-MB-Linux/releases
if [[ $channel == stable ]]; then curl -fsSL --retry 3 "$api/latest" -o "$tmp/release.json"; else curl -fsSL --retry 3 "$api?per_page=100" -o "$tmp/release.json"; fi
python3 - "$tmp/release.json" "$channel" "$family" > "$tmp/manifest" <<'PY'
import json,re,sys
data=json.load(open(sys.argv[1]))
channel,family=sys.argv[2:]
if channel=="preview": data=next((x for x in data if x.get("prerelease") and not x.get("draft")),None)
if not data or data.get("draft") or bool(data.get("prerelease"))!=(channel=="preview"): sys.exit("No matching release")
tag=data["tag_name"]
if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]*",tag): sys.exit("Invalid tag")
print(tag)
patterns={"deb":[r"barani-core_[A-Za-z0-9.+~_-]+_amd64\.deb"],"arch":[r"PKGBUILD",r"barani-core-linux-x64\.tar\.gz"],"portable":[r"barani-core-linux-x64\.tar\.gz"]}[family]
for p in patterns:
    a=[x for x in data["assets"] if re.fullmatch(p,x["name"])]
    if len(a)!=1: sys.exit("Missing release asset")
    a=a[0]; digest=a.get("digest") or ""; url=a["browser_download_url"]
    if not re.fullmatch(r"sha256:[0-9a-fA-F]{64}",digest) or not url.startswith("https://github.com/sepahna/v2rayn-MB-Linux/releases/download/"): sys.exit("Missing digest or invalid URL")
    print(a["name"]+"\t"+url+"\t"+digest[7:].lower())
PY
read -r tag < "$tmp/manifest"
version=${tag%%-linux-*}
installed=""
if [[ $family == deb ]]; then installed=$(dpkg-query -W -f='${Version}' barani-core 2>/dev/null || true)
elif [[ $family == arch ]]; then installed=$(pacman -Q barani-core 2>/dev/null | awk '{print $2}' || true)
elif [[ -f "$HOME/.local/opt/barani-core/.release-tag" ]]; then installed=$(cat "$HOME/.local/opt/barani-core/.release-tag"); fi
echo "Installed: ${installed:-none} | Available: $tag"
(( check )) && exit 0
if [[ $family == portable && $installed == "$tag" ]]; then echo "Already installed."; exit 0; fi
if [[ -n $installed && $family != portable ]] && [[ $installed == "$version" || $installed == "$version-1" ]]; then
  echo "Same package version already installed; skipping. Preview and stable can share a package number. For channel switching use the manual guide."
  exit 0
fi
if [[ -n $installed ]]; then
  python3 - "$installed" "$version" <<'PY'
import re,sys
def v(s): return tuple(map(int,re.match(r"\d+(?:\.\d+)*",s).group().split(".")))
try:
    if v(sys.argv[1])>v(sys.argv[2]): sys.exit("Downgrade blocked; use manual recovery guide.")
except AttributeError: sys.exit("Unknown installed version; use manual guide.")
PY
fi
while IFS=$'\t' read -r name url hash; do
  curl -fsSL --retry 3 "$url" -o "$tmp/$name"
  (cd "$tmp" && printf '%s  %s\n' "$hash" "$name" | sha256sum -c -)
done < <(tail -n +2 "$tmp/manifest")
# Back up known data locations before changing packages.
backup=""
data="${BARANI_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/barani-core}"
for p in "$data/guiConfigs" /opt/barani-core/guiConfigs "$HOME/.local/share/v2rayN/guiConfigs" "$HOME/.local/opt/barani-core/guiConfigs"; do
  if [[ -d "$p" ]]; then
    if [[ -z "$backup" ]]; then backup=$(mktemp -d "$HOME/barani-backup.XXXXXX"); fi
    slot=$(mktemp -d "$backup/config.XXXXXX")
    cp -a -- "$p" "$slot/guiConfigs" || die "Backup failed; installation cancelled."
    printf '%s\n' "$p" > "$slot/original-path.txt"
  fi
done
[[ -z "$backup" ]] || echo "Backup: $backup"
case "$family" in
 deb)
   sudo apt-get install -y "$tmp/"*.deb
   dpkg-query -W barani-core
   ;;
 arch)
   sudo pacman -S --needed base-devel
   # Use the verified local tarball, never allow the old PKGBUILD to skip the source digest.
   python3 - "$tmp/PKGBUILD" "$tmp/barani-core-linux-x64.tar.gz" <<'PY'
import hashlib,pathlib,re,sys
p=pathlib.Path(sys.argv[1]); archive=pathlib.Path(sys.argv[2])
s=p.read_text()
s,n=re.subn(r'^source=.*$',"source=('barani-core-linux-x64.tar.gz')",s,flags=re.M)
if n!=1: sys.exit("Unsupported PKGBUILD source declaration")
s,n=re.subn(r'^sha256sums=.*$',"sha256sums=('"+hashlib.sha256(archive.read_bytes()).hexdigest()+"')",s,flags=re.M)
if n!=1: sys.exit("Unsupported PKGBUILD checksum declaration")
p.write_text(s)
PY
   (cd "$tmp" && makepkg --syncdeps --install --needed)
   pacman -Q barani-core
   ;;
 portable)
   case "$manager" in
    dnf) sudo dnf install -y fontconfig freetype libX11 libXrandr libXi libXcursor libXext libICE libSM mesa-libGL gtk3 dbus ca-certificates xdg-utils tar;;
    zypper) sudo zypper --non-interactive install fontconfig freetype2 libX11-6 libXrandr2 libXi6 libXcursor1 libXext6 libICE6 libSM6 libGL1 gtk3 dbus-1 ca-certificates xdg-utils tar;;
   esac
   dest="$HOME/.local/opt/barani-core"
   mkdir -p "$HOME/.local/opt" "$HOME/.local/bin" "$HOME/.local/share/applications"
   [[ ! -L "$dest" ]] || die "Install path is a symlink."
   stage=$(mktemp -d "$HOME/.local/opt/.barani-stage.XXXXXX")
   tar -xzf "$tmp/barani-core-linux-x64.tar.gz" -C "$stage"
   [[ -x "$stage/barani-core/v2rayN" ]] || die "Invalid portable package."
   printf '%s\n' "$tag" > "$stage/barani-core/.release-tag"
   old=""
   if [[ -e "$dest" ]]; then
     old=$(mktemp -d "$HOME/.local/opt/barani-previous.XXXXXX")
     rmdir "$old"
     mv "$dest" "$old"
     if [[ -d "$old/guiConfigs" ]]; then cp -a "$old/guiConfigs" "$stage/barani-core/guiConfigs"; fi
   fi
   if ! mv "$stage/barani-core" "$dest"; then
     [[ -z "$old" ]] || mv "$old" "$dest"
     die "Cannot activate new portable installation."
   fi
   rmdir "$stage"
   # Direct launcher avoids the legacy script selecting /opt instead.
   cat > "$HOME/.local/bin/barani-core" <<'LAUNCH'
#!/bin/sh
set -eu
cd "$HOME/.local/opt/barani-core"
exec ./barani-core "$@"
LAUNCH
   chmod 755 "$HOME/.local/bin/barani-core"
   cat > "$HOME/.local/share/applications/barani-core.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Barani Core
Exec="$HOME/.local/bin/barani-core"
Icon=$dest/v2rayN.png
Terminal=false
Categories=Network;
EOF
   echo "Launch: $HOME/.local/bin/barani-core"
   [[ -z "$old" ]] || echo "Previous installation retained: $old"
   ;;
esac
echo "Installation completed. Launch Barani Core from your application menu."
\033[0m'; else red=""; green=""; bold=""; reset=""; fi
step(){ stage_name="$2"; printf '\n%s[%s/8] %s%s\n' "$bold" "$1" "$2" "$reset"; }
ok(){ printf '%s[OK]%s %s\n' "$green" "$reset" "$*"; }
die(){ printf '%s[ERROR]%s %s\n' "$red" "$reset" "$*" >&2; exit 1; }
trap 'rc=$?; printf "\n[ERROR] Stage: %s (exit %s). See the error above. Retry after resolving it.\n" "$stage_name" "$rc" >&2; exit "$rc"' ERR
trap 'printf "\nInstallation cancelled. Existing backups are retained.\n" >&2; exit 130' INT
launch_help(){
  printf '\n%sHow to open Barani Core%s\n' "$bold" "$reset"
  printf '  1. Open your Applications menu and search for Barani Core.\n'
  if [[ $family == portable ]]; then printf '  2. Or run: %q\n' "$HOME/.local/bin/barani-core"; else printf '  2. Or run: barani-core\n'; fi
  printf '  3. Import a configuration or subscription, select a server and connect.\n'
  printf '  Guide: https://github.com/sepahna/v2rayn-MB-Linux\n'
  printf '  To update: rerun the official installer.\n'
}
printf '\n%sBARANI CORE | SMART INSTALLER%s\n' "$bold" "$reset"
step 1 "Detecting your Linux system"
[[ $EUID != 0 ]] || die "Run as your regular user, not root."
[[ "$(uname -m)" == x86_64 ]] || die "Only x86_64 is supported."
[[ -r /etc/os-release ]] || die "Cannot detect distribution."
. /etc/os-release
case " $ID ${ID_LIKE:-} " in
 *ubuntu*|*debian*) family=deb; manager=apt-get;;
 *arch*|*manjaro*) family=arch; manager=pacman;;
 *fedora*|*rhel*) family=portable; manager=dnf;;
 *suse*) family=portable; manager=zypper;;
 *) die "Unsupported distribution: $ID. See manual guide.";;
esac
command -v "$manager" >/dev/null || die "Package manager not found: $manager"
printf 'Barani Core | %s | %s | %s\n' "$ID" "$family" "$channel"
command -v sudo >/dev/null || die "sudo is required for system packages."
# Avoid package changes while the application is open.
if (( ! check )); then
  if command -v pgrep >/dev/null && pgrep -u "$UID" -x v2rayN >/dev/null; then die "Disconnect VPN and exit Barani Core first."; fi
fi
deps=()
for cmd in curl python3 sha256sum; do
  if ! command -v "$cmd" >/dev/null; then
    case "$cmd" in sha256sum) deps+=(coreutils);; python3) if [[ $family == arch ]]; then deps+=(python); else deps+=(python3); fi;; *) deps+=("$cmd");; esac
  fi
done
if (("${#deps[@]}")); then
  case "$manager" in
    apt-get) sudo apt-get update; sudo apt-get install -y "${deps[@]}";;
    pacman) sudo pacman -S --needed "${deps[@]}";;
    dnf) sudo dnf install -y "${deps[@]}";;
    zypper) sudo zypper --non-interactive install "${deps[@]}";;
  esac
fi
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
api=https://api.github.com/repos/sepahna/v2rayn-MB-Linux/releases
if [[ $channel == stable ]]; then curl -fsSL --retry 3 "$api/latest" -o "$tmp/release.json"; else curl -fsSL --retry 3 "$api?per_page=100" -o "$tmp/release.json"; fi
python3 - "$tmp/release.json" "$channel" "$family" > "$tmp/manifest" <<'PY'
import json,re,sys
data=json.load(open(sys.argv[1]))
channel,family=sys.argv[2:]
if channel=="preview": data=next((x for x in data if x.get("prerelease") and not x.get("draft")),None)
if not data or data.get("draft") or bool(data.get("prerelease"))!=(channel=="preview"): sys.exit("No matching release")
tag=data["tag_name"]
if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]*",tag): sys.exit("Invalid tag")
print(tag)
patterns={"deb":[r"barani-core_[A-Za-z0-9.+~_-]+_amd64\.deb"],"arch":[r"PKGBUILD",r"barani-core-linux-x64\.tar\.gz"],"portable":[r"barani-core-linux-x64\.tar\.gz"]}[family]
for p in patterns:
    a=[x for x in data["assets"] if re.fullmatch(p,x["name"])]
    if len(a)!=1: sys.exit("Missing release asset")
    a=a[0]; digest=a.get("digest") or ""; url=a["browser_download_url"]
    if not re.fullmatch(r"sha256:[0-9a-fA-F]{64}",digest) or not url.startswith("https://github.com/sepahna/v2rayn-MB-Linux/releases/download/"): sys.exit("Missing digest or invalid URL")
    print(a["name"]+"\t"+url+"\t"+digest[7:].lower())
PY
read -r tag < "$tmp/manifest"
version=${tag%%-linux-*}
installed=""
if [[ $family == deb ]]; then installed=$(dpkg-query -W -f='${Version}' barani-core 2>/dev/null || true)
elif [[ $family == arch ]]; then installed=$(pacman -Q barani-core 2>/dev/null | awk '{print $2}' || true)
elif [[ -f "$HOME/.local/opt/barani-core/.release-tag" ]]; then installed=$(cat "$HOME/.local/opt/barani-core/.release-tag"); fi
echo "Installed: ${installed:-none} | Available: $tag"
(( check )) && exit 0
if [[ $family == portable && $installed == "$tag" ]]; then echo "Already installed."; exit 0; fi
if [[ -n $installed && $family != portable ]] && [[ $installed == "$version" || $installed == "$version-1" ]]; then
  echo "Same package version already installed; skipping. Preview and stable can share a package number. For channel switching use the manual guide."
  exit 0
fi
if [[ -n $installed ]]; then
  python3 - "$installed" "$version" <<'PY'
import re,sys
def v(s): return tuple(map(int,re.match(r"\d+(?:\.\d+)*",s).group().split(".")))
try:
    if v(sys.argv[1])>v(sys.argv[2]): sys.exit("Downgrade blocked; use manual recovery guide.")
except AttributeError: sys.exit("Unknown installed version; use manual guide.")
PY
fi
while IFS=$'\t' read -r name url hash; do
  curl -fsSL --retry 3 "$url" -o "$tmp/$name"
  (cd "$tmp" && printf '%s  %s\n' "$hash" "$name" | sha256sum -c -)
done < <(tail -n +2 "$tmp/manifest")
# Back up known data locations before changing packages.
backup=""
data="${BARANI_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/barani-core}"
for p in "$data/guiConfigs" /opt/barani-core/guiConfigs "$HOME/.local/share/v2rayN/guiConfigs" "$HOME/.local/opt/barani-core/guiConfigs"; do
  if [[ -d "$p" ]]; then
    if [[ -z "$backup" ]]; then backup=$(mktemp -d "$HOME/barani-backup.XXXXXX"); fi
    slot=$(mktemp -d "$backup/config.XXXXXX")
    cp -a -- "$p" "$slot/guiConfigs" || die "Backup failed; installation cancelled."
    printf '%s\n' "$p" > "$slot/original-path.txt"
  fi
done
[[ -z "$backup" ]] || echo "Backup: $backup"
case "$family" in
 deb)
   sudo apt-get install -y "$tmp/"*.deb
   dpkg-query -W barani-core
   ;;
 arch)
   sudo pacman -S --needed base-devel
   # Use the verified local tarball, never allow the old PKGBUILD to skip the source digest.
   python3 - "$tmp/PKGBUILD" "$tmp/barani-core-linux-x64.tar.gz" <<'PY'
import hashlib,pathlib,re,sys
p=pathlib.Path(sys.argv[1]); archive=pathlib.Path(sys.argv[2])
s=p.read_text()
s,n=re.subn(r'^source=.*$',"source=('barani-core-linux-x64.tar.gz')",s,flags=re.M)
if n!=1: sys.exit("Unsupported PKGBUILD source declaration")
s,n=re.subn(r'^sha256sums=.*$',"sha256sums=('"+hashlib.sha256(archive.read_bytes()).hexdigest()+"')",s,flags=re.M)
if n!=1: sys.exit("Unsupported PKGBUILD checksum declaration")
p.write_text(s)
PY
   (cd "$tmp" && makepkg --syncdeps --install --needed)
   pacman -Q barani-core
   ;;
 portable)
   case "$manager" in
    dnf) sudo dnf install -y fontconfig freetype libX11 libXrandr libXi libXcursor libXext libICE libSM mesa-libGL gtk3 dbus ca-certificates xdg-utils tar;;
    zypper) sudo zypper --non-interactive install fontconfig freetype2 libX11-6 libXrandr2 libXi6 libXcursor1 libXext6 libICE6 libSM6 libGL1 gtk3 dbus-1 ca-certificates xdg-utils tar;;
   esac
   dest="$HOME/.local/opt/barani-core"
   mkdir -p "$HOME/.local/opt" "$HOME/.local/bin" "$HOME/.local/share/applications"
   [[ ! -L "$dest" ]] || die "Install path is a symlink."
   stage=$(mktemp -d "$HOME/.local/opt/.barani-stage.XXXXXX")
   tar -xzf "$tmp/barani-core-linux-x64.tar.gz" -C "$stage"
   [[ -x "$stage/barani-core/v2rayN" ]] || die "Invalid portable package."
   printf '%s\n' "$tag" > "$stage/barani-core/.release-tag"
   old=""
   if [[ -e "$dest" ]]; then
     old=$(mktemp -d "$HOME/.local/opt/barani-previous.XXXXXX")
     rmdir "$old"
     mv "$dest" "$old"
     if [[ -d "$old/guiConfigs" ]]; then cp -a "$old/guiConfigs" "$stage/barani-core/guiConfigs"; fi
   fi
   if ! mv "$stage/barani-core" "$dest"; then
     [[ -z "$old" ]] || mv "$old" "$dest"
     die "Cannot activate new portable installation."
   fi
   rmdir "$stage"
   # Direct launcher avoids the legacy script selecting /opt instead.
   cat > "$HOME/.local/bin/barani-core" <<'LAUNCH'
#!/bin/sh
set -eu
cd "$HOME/.local/opt/barani-core"
exec ./barani-core "$@"
LAUNCH
   chmod 755 "$HOME/.local/bin/barani-core"
   cat > "$HOME/.local/share/applications/barani-core.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Barani Core
Exec="$HOME/.local/bin/barani-core"
Icon=$dest/v2rayN.png
Terminal=false
Categories=Network;
EOF
   echo "Launch: $HOME/.local/bin/barani-core"
   [[ -z "$old" ]] || echo "Previous installation retained: $old"
   ;;
esac
echo "Installation completed. Launch Barani Core from your application menu."
