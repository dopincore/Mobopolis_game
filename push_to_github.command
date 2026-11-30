#!/bin/zsh
# Mobopolis: آپلود پروژه روی github.com/dopincore/Mobopolis_game
cd "$(dirname "$0")" || exit 1
set -e
if ! command -v git-lfs >/dev/null 2>&1; then
  echo "نصب git-lfs ..."
  brew install git-lfs
fi
git lfs install
[ -d .git ] || git init -b main
git add -A
git -c core.quotepath=off status --short | head -20
git commit -m "Initial import: Mobopolis (Godot 4.7.2) - characters, cars, Crescent Sound environment

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
Claude-Session: https://claude.ai/code/session_01UP2svrSte2YW4S8USAmBH3" || true
git remote remove origin 2>/dev/null || true
git remote add origin https://github.com/dopincore/Mobopolis_game.git
git push -u origin main
echo ""
echo "تمام شد. https://github.com/dopincore/Mobopolis_game"
read -k 1 "?یک کلید بزن تا بسته شود..."
