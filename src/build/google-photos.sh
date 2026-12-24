#!/bin/bash
# Google Photos build (k4z3x0r kazexor-patches)
source ./src/build/utils.sh

morphe_requirements "k4z3x0r/kazexor-patches"
get_patches_key "google-photos-morphe"
near_version="1"
get_apk "com.google.android.apps.photos" "google-photos-arm64-v8a" "bundle" "arm64-v8a" || exit 1
patch "google-photos-arm64-v8a" "google-photos" "google-photos-arm64-v8a-kazexor"
