#!/usr/bin/env bash
# СТЕНД: сборка MotionBg.app на Linux через omarchy-apple-dev.
# Установка: xtool install xtool/MotionBg.app
set -euo pipefail
OAD="${OAD:-$HOME/omarchy-apple-dev}"
cd "$(dirname "$(readlink -f "$0")")"
CONFIGURATION=debug "$OAD/ship.sh" --device
