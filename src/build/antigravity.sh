#!/bin/bash
# Antigravity build (ryuya0124 antigravity-microg-patches, includes Android 13+ support in v0.4.0+)
source ./src/build/utils.sh

morphe_requirements "ryuya0124/antigravity-microg-patches"
get_patches_key "antigravity-morphe"
get_apk "com.google.android.apps.antigravity" "antigravity-arm64-v8a" "bundle" "arm64-v8a" || exit 1
MORPHE_STRICT=1 patch "antigravity-arm64-v8a" "antigravity" "antigravity-arm64-v8a-ryuya0124"
