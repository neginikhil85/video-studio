#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

echo "==> Morph Video Studio Setup"

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "ERROR: Morph Video Studio currently requires macOS (uses CoreGraphics + AVFoundation)."
  echo "See README.md Roadmap for planned Linux/Windows support."
  exit 1
fi

if ! command -v python3 >/dev/null 2>&1; then
  echo "ERROR: python3 not found. Install Python 3.10+ (e.g. brew install python)."
  exit 1
fi

if ! command -v swiftc >/dev/null 2>&1; then
  echo "ERROR: swiftc not found. Install Xcode Command Line Tools: xcode-select --install"
  exit 1
fi

if [[ ! -d ".venv" ]]; then
  echo "==> Creating virtual environment (.venv)..."
  python3 -m venv .venv
fi

echo "==> Installing Python dependencies..."
./.venv/bin/pip install --quiet --upgrade pip
./.venv/bin/pip install --quiet -r requirements.txt

echo "==> Compiling native Swift Morph renderer..."
swiftc -O \
  engine/SwiftRenderer/Models.swift \
  engine/SwiftRenderer/Render.swift \
  engine/SwiftRenderer/Muxer.swift \
  engine/SwiftRenderer/main.swift \
  -o engine/morph_render \
  -framework AppKit \
  -framework AVFoundation \
  -framework CoreGraphics \
  -framework CoreVideo \
  -framework CoreMedia

chmod +x studio setup.sh
mkdir -p output

echo ""
echo "✅ Setup complete! Try generating your first video:"
echo "   ./studio build decks/starter_dual_lang.json --pptx"
echo "   ./studio voices"
