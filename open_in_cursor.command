#!/bin/zsh
# تنظیمات اجرای بازی در Cursor را نصب می‌کند و پروژه را در Cursor باز می‌کند
cd "$(dirname "$0")" || exit 1
mkdir -p .vscode
cp -f tools/cursor/*.json .vscode/
if [ -d "/Applications/Cursor.app" ] || [ -d "$HOME/Applications/Cursor.app" ]; then
  open -a Cursor "$PWD"
else
  echo "Cursor پیدا نشد. اول Cursor را نصب کن (cursor.com)."
  read -k 1
fi
