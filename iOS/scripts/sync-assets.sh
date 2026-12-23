#!/usr/bin/env bash
set -euo pipefail

# Copies Zoneborough's raw game assets (textures, music, SFX, and pre-built
# regional city atlas) into iOS/Zoneborough/Resources/GameAssets/ for the native
# Swift + Metal app. The atlas is prebuilt so Xcode doesn't need Node.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IOS_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
REPO_DIR="$(cd "${IOS_DIR}/.." && pwd)"
DEST_DIR="${IOS_DIR}/Zoneborough/Resources/GameAssets"

mkdir -p "${DEST_DIR}/materials" "${DEST_DIR}/music" "${DEST_DIR}/sfx"

sync_dir() {
  local src="$1"
  local dst="$2"
  if command -v rsync >/dev/null 2>&1; then
    rsync -a --delete "${src}/" "${dst}/"
  else
    rm -rf "${dst}"
    mkdir -p "${dst}"
    cp -R "${src}/." "${dst}/"
  fi
}

sync_dir "${REPO_DIR}/public/materials" "${DEST_DIR}/materials"
sync_dir "${REPO_DIR}/public/music" "${DEST_DIR}/music"
sync_dir "${REPO_DIR}/public/sfx" "${DEST_DIR}/sfx"
cp "${IOS_DIR}/Generated/atlas.json" "${DEST_DIR}/atlas.json"

echo "Synced game assets -> ${DEST_DIR} ($(du -sh "${DEST_DIR}" | awk '{print $1}'))."
