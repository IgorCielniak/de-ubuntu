#!/usr/bin/env bash
# Phase 18: text recognition for "copy text from screen" (Super+Shift+T): tesseract (English + Polish) + slop (area selection).
# Run:  sudo bash ~/de-ubuntu/18-extras.sh
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Run with sudo."; exit 1; }
apt-get update -qq
apt-get install -y --no-install-recommends tesseract-ocr tesseract-ocr-eng tesseract-ocr-pol slop
echo "languages: $(tesseract --list-langs 2>/dev/null | tail -n +2 | paste -sd' ')"
echo "Phase 18 done. Try Super+Shift+T and select some text on the screen."
