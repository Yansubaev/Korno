#!/usr/bin/env bash
# ПРОТОТИП: сборка KornoProto.app на Linux через omarchy-apple-dev.
# Установка: xtool install iosApp/xtool/KornoProto.app
set -euo pipefail
OAD="${OAD:-$HOME/omarchy-apple-dev}"
root=$(dirname "$(readlink -f "$0")")
out="$root/shared/build/omarchy-kmp/ios_arm64"

"$root/build-framework-skie.sh" "$root" --module :shared --dynamic --xcframework

cd "$root/iosApp"
rm -rf Frameworks && mkdir Frameworks && cp -a "$out/Shared.xcframework" Frameworks/
CONFIGURATION=debug "$OAD/ship.sh" --device
