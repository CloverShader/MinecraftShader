#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
MC_INSTANCE="/Applications/.minecraft/versions/1.21.1-NeoForge"
SHADERPACKS_DIR="${MC_INSTANCE}/shaderpacks"
TARGET_LINK="${SHADERPACKS_DIR}/CloverShader"

if [[ "${1:-}" == "--pack" ]]; then
  DIST_DIR="${PROJECT_DIR}/dist"
  OUT_ZIP="${DIST_DIR}/CloverShader.zip"
  mkdir -p "${DIST_DIR}"
  rm -f "${OUT_ZIP}"
  (cd "${PROJECT_DIR}" && zip -r "${OUT_ZIP}" shaders -x "*.DS_Store" "*._*")
  echo "Packed shader pack to: ${OUT_ZIP}"
  exit 0
fi

mkdir -p "${SHADERPACKS_DIR}"

if [[ -L "${TARGET_LINK}" || -d "${TARGET_LINK}" ]]; then
  CURRENT="$(readlink "${TARGET_LINK}" || true)"
  if [[ "${CURRENT}" == "${PROJECT_DIR}" ]]; then
    echo "Already linked: ${TARGET_LINK} -> ${PROJECT_DIR}"
    exit 0
  fi
  echo "Removing existing entry at ${TARGET_LINK} (previous: ${CURRENT:-directory})"
  rm -rf "${TARGET_LINK}"
fi

ln -s "${PROJECT_DIR}" "${TARGET_LINK}"
echo "Linked successfully: ${TARGET_LINK} -> ${PROJECT_DIR}"
echo "Launch HMCL (1.21.1-NeoForge), open Shaders, select CloverShader, and press R to hot-reload."
