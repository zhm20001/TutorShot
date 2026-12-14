#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if [[ -z "${INSTALL_DIR:-}" ]]; then
    if [[ -d "/opt/homebrew/bin" && -w "/opt/homebrew/bin" ]]; then
        INSTALL_DIR="/opt/homebrew/bin"
    elif [[ -d "/usr/local/bin" && -w "/usr/local/bin" ]]; then
        INSTALL_DIR="/usr/local/bin"
    else
        INSTALL_DIR="$HOME/.local/bin"
    fi
fi

echo "==> Building standalone tutorshot CLI (release)..."
cd "$ROOT_DIR"
swift build -c release --product tutorshot-cli

BIN_DIR="$(swift build -c release --show-bin-path)"
CLI_BIN="$BIN_DIR/tutorshot-cli"
if [[ ! -x "$CLI_BIN" ]]; then
    echo "ERROR: Built tutorshot-cli binary not found at $CLI_BIN" >&2
    exit 1
fi

if [[ ! -d "$INSTALL_DIR" ]]; then
    mkdir -p "$INSTALL_DIR"
fi

echo "==> Installing to $INSTALL_DIR/tutorshot (and tutorshot-cli symlink)..."
TMP_DEST="$INSTALL_DIR/.tutorshot.tmp.$$"
cp "$CLI_BIN" "$TMP_DEST"
chmod 755 "$TMP_DEST"
mv -f "$TMP_DEST" "$INSTALL_DIR/tutorshot"
ln -sf "tutorshot" "$INSTALL_DIR/tutorshot-cli"
chmod a+rx "$INSTALL_DIR/tutorshot"

echo "==> Installed successfully:"
ls -la "$INSTALL_DIR/tutorshot" "$INSTALL_DIR/tutorshot-cli"
if [[ ":$PATH:" != *":$INSTALL_DIR:"* ]]; then
    echo "NOTE: Add '$INSTALL_DIR' to your PATH to invoke 'tutorshot' directly."
fi
