#!/bin/bash
# Twitter / X build (Piko NewX)
source ./src/build/utils.sh

morphe_requirements "crimera/piko"
get_patches_key "twitter-piko"
get_apk "com.twitter.android" "twitter" "bundle" || exit 1
patch "twitter" "piko-newx" "twitter-universal-piko-newx"
