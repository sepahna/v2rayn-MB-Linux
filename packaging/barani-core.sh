#!/bin/sh
set -eu
umask 077
here=$(CDPATH= cd -- "$(dirname -- "$(readlink -f "$0")")" && pwd)
if [ ! -x "$here/v2rayN" ]; then
  echo "Barani Core executable not found" >&2; exit 1
fi
data="${BARANI_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/barani-core}"
mkdir -p "$data"
# Migrate readable existing data once, never delete the original.
if [ ! -e "$data/guiConfigs" ] && [ -d "$here/guiConfigs" ] && [ -r "$here/guiConfigs" ]; then
  tmp=$(mktemp -d "$data/.migration.XXXXXX")
  if cp -R "$here/guiConfigs" "$tmp/guiConfigs"; then
    chmod -R u+rwX,go-rwx "$tmp/guiConfigs"
    mv "$tmp/guiConfigs" "$data/guiConfigs"
  else
    rm -rf "$tmp"; echo "Could not migrate old settings; original data is unchanged." >&2; exit 1
  fi
  rmdir "$tmp"
fi
mkdir -p "$data/bin"
# Seed missing cores only; user-installed updates are preserved.
cp -an "$here/bin/." "$data/bin/"
chmod -R u+rwX "$data/bin"
export BARANI_DATA_DIR="$data"
cd "$here"
exec "$here/v2rayN" "$@"
