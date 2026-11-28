#!/bin/bash
# Собирает Notchius и устанавливает в /Applications (Программы), затем запускает.
set -euo pipefail
cd "$(dirname "$0")"

./build.sh
pkill -x Notchius 2>/dev/null || true
# До переименования приложение называлось Darik — убираем старую копию.
pkill -x Darik 2>/dev/null || true
sleep 0.5
rm -rf /Applications/Darik.app /Applications/Notchius.app
# Переносим, а не копируем, чтобы в Spotlight/Launchpad не было второй копии.
mv build/Notchius.app /Applications/Notchius.app
open /Applications/Notchius.app
echo "Установлено: /Applications/Notchius.app"
