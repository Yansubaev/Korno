#!/bin/sh
# ПРОТОТИП (Korno#30): swiftc для SKIE — линуксовый swiftc с ресурсами Swift из darwin SDK.
echo "swiftc $*" >> "${TMPDIR:-/tmp}/omarchy-skie-swiftc.log"
exec /usr/lib/swift/usr/bin/swiftc -resource-dir /home/ians/.config/swiftpm/swift-sdks/darwin.artifactbundle/Developer/Toolchains/XcodeDefault.xctoolchain/usr/lib/swift "$@"
