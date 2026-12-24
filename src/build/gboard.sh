#!/bin/bash
# Gboard build (jasonwu1994 Gboard-patches)
source ./src/build/utils.sh

morphe_requirements "jasonwu1994/Gboard-patches"
get_patches_key "gboard-morphe"
near_version="1"
get_apk "com.google.android.inputmethod.latin" "gboard" "bundle" "arm64-v8a" || exit 1
patch "gboard" "gboard" "gboard-arm64-v8a-jasonwu1994"
