#!/usr/bin/env bash
# Rebuilds the slim sing-box-lx core used by 3vpn into android/libs/.
# Kept: VLESS/VMess/Trojan/Shadowsocks, Reality/uTLS, XHTTP, Clash API.
# Dropped for size: gVisor, QUIC (Hysteria2/TUIC), WireGuard/AmneziaWG,
# TrustTunnel, lx command/chain/idle-suspend.
# Requires: Go 1.26+, Android SDK + NDK, JDK 17/21, git.
set -euo pipefail
PLUGIN_DIR="$(mktemp -d)/sing_box"
# Fetch the plugin sources (contains scripts/build_libbox.sh):
git clone --depth 1 https://github.com/QUSAD-prod/sing_box "$PLUGIN_DIR" || true
export LIBBOX_TAGS="with_utls,with_clash_api,with_xhttp,badlinkname,tfogo_checklinkname0"
export ANDROID_TARGETS="android/arm,android/arm64,android/amd64"
cd "$PLUGIN_DIR"
bash scripts/build_libbox.sh android --core lx
cp build/libbox-lx/libbox-lx.aar "$(dirname "$0")/../android/libs/libbox-lx-slim.aar"
echo "Done: android/libs/libbox-lx-slim.aar"
