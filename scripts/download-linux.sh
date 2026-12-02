#!/usr/bin/env bash
# Download verified official Linux release assets; never install as root here.
set -euo pipefail
umask 077
repo=sepahna/v2rayn-MB-Linux
channel=stable
format=deb
while (($#)); do
  case "$1" in
    --stable) channel=stable;;
    --preview) channel=preview;;
    deb|arch|portable) format="$1";;
    *) echo "Usage: bash download-linux.sh [--stable|--preview] [deb|arch|portable]" >&2; exit 2;;
  esac
  shift
done
[[ "$(uname -m)" == x86_64 ]] || { echo "Only x86_64 is supported." >&2; exit 1; }
for cmd in curl python3 sha256sum; do
  command -v "$cmd" >/dev/null || { echo "Missing dependency: $cmd" >&2; exit 1; }
done
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
api="https://api.github.com/repos/$repo/releases"
if [[ "$channel" == stable ]]; then
  curl -fsSL --retry 3 "$api/latest" -o "$tmp/release.json"
else
  curl -fsSL --retry 3 "$api?per_page=100" -o "$tmp/release.json"
fi
python3 - "$tmp/release.json" "$channel" "$format" > "$tmp/manifest" <<'PY'
import json,re,sys
data=json.load(open(sys.argv[1]))
channel,fmt=sys.argv[2:]
if channel=="preview":
    data=next((x for x in data if x.get("prerelease") and not x.get("draft")),None)
if not data or data.get("draft") or bool(data.get("prerelease")) != (channel=="preview"):
    sys.exit("No matching published release")
tag=data["tag_name"]
if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]*",tag): sys.exit("Invalid tag")
assets=data["assets"]
pattern={"deb":r"barani-core_[A-Za-z0-9.+~_-]+_amd64\.deb","arch":r"PKGBUILD","portable":r"barani-core-linux-x64\.tar\.gz"}[fmt]
found=[a for a in assets if re.fullmatch(pattern,a["name"])]
if len(found)!=1: sys.exit("Missing or ambiguous release asset")
print(tag)
for a in found:
    name=a["name"]
    url=a["browser_download_url"]
    if not url.startswith("https://github.com/sepahna/v2rayn-MB-Linux/releases/download/"): sys.exit("Unexpected download URL")
    digest=a.get("digest") or ""
    if not re.fullmatch(r"sha256:[0-9a-fA-F]{64}",digest): sys.exit("Release has no trustworthy SHA-256 metadata; download aborted")
    print(name+"\t"+url+"\t"+digest.split(":")[1].lower())
PY
IFS= read -r tag < "$tmp/manifest"
out=$(mktemp -d "$PWD/barani-$tag-$format.XXXXXX")
while IFS=$'\t' read -r name url hash; do
  curl -fsSL --retry 3 "$url" -o "$tmp/$name"
  (cd "$tmp" && printf '%s  %s\n' "$hash" "$name" | sha256sum -c -)
  mv -- "$tmp/$name" "$out/$name"
done < <(tail -n +2 "$tmp/manifest")
printf '\nRelease: %s (%s)\nVerified download: %s\n' "$tag" "$channel" "$out"
printf 'cd %q\n' "$out"
case "$format" in
 deb) printf 'sudo apt install ./*.deb\n';;
 arch) printf 'Review PKGBUILD, then run: makepkg -si\n';;
 portable) printf 'tar -xzf barani-core-linux-x64.tar.gz\ncd barani-core\n./barani-core\n';;
esac
