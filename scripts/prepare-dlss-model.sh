#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
if [ "$#" -ne 1 ] || [ ! -f "$1" ]; then
  echo "Usage: $0 /path/to/nvngx_dlssnr.dll" >&2
  exit 64
fi

DLL="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
WORK="$ROOT/.dlss-model-tools"
VENDOR="$WORK/MLX-DLSS"
REVISION="0ca2dea"

mkdir -p "$WORK" "$ROOT/Models"
if [ ! -d "$VENDOR/.git" ]; then
  git clone --filter=blob:none https://github.com/iamwavecut/MLX-DLSS.git "$VENDOR"
fi
git -C "$VENDOR" fetch --depth 1 origin "$REVISION"
git -C "$VENDOR" checkout --detach FETCH_HEAD

python3 -m venv "$WORK/.venv"
"$WORK/.venv/bin/python" -m pip install --upgrade pip
"$WORK/.venv/bin/python" -m pip install "numpy>=2,<3" "safetensors>=0.4,<1"

TOOLS="$VENDOR/python/mlxdlss/tools"
"$WORK/.venv/bin/python" "$TOOLS/extract_dlssnr_weights.py" "$DLL" "$ROOT/Models/dlssnr-weights-packed.safetensors"
"$WORK/.venv/bin/python" "$TOOLS/unpack_dlssnr_weights.py" "$ROOT/Models/dlssnr-weights-packed.safetensors" "$ROOT/Models/dlssnr-weights-logical.safetensors"
PACKAGE_STAGE="$ROOT/Models/NR.dlss.new"
rm -rf "$PACKAGE_STAGE"
"$WORK/.venv/bin/python" "$TOOLS/package_neural_rendering_transformer.py" "$ROOT/Models/dlssnr-weights-logical.safetensors" "$PACKAGE_STAGE"
rm -rf "$ROOT/Models/NR.dlss"
mv "$PACKAGE_STAGE" "$ROOT/Models/NR.dlss"

SUPPORT="$HOME/Library/Application Support/NeuralEnhancer/Models"
mkdir -p "$SUPPORT"
if [ -e "$SUPPORT/NR.dlss" ]; then
  echo "An installed NR.dlss already exists at:"
  echo "  $SUPPORT/NR.dlss"
  echo "Keeping the existing installation. The newly prepared package remains in Models/."
else
  ditto "$ROOT/Models/NR.dlss" "$SUPPORT/NR.dlss"
fi

echo
echo "Neural rendering model prepared:"
echo "  $ROOT/Models/NR.dlss"
echo "Installed for the app at:"
echo "  $SUPPORT/NR.dlss"
echo "Model files are local-only and must not be committed to Git."
