#!/bin/bash
# Discord build (revenge-mod via LSPatch)
source ./src/build/utils.sh

dl_gh "LSPatch" "JingMatrix" "latest"
dl_gh "revenge-xposed" "revenge-mod" "latest"
get_apk "com.discord" "discord" "bundle" || exit 1
lspatch "discord" "app-release" "discord-universal-revenge"
