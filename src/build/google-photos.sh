#!/bin/bash
# Google Photos build (k4z3x0r kazexor-patches)
source ./src/build/utils.sh

photos_dl() {
	dl_gh "morphe-desktop" "MorpheApp" "latest"
	dl_gh "kazexor-patches" "k4z3x0r" "latest"
}

1() {
	photos_dl
	get_patches_key "google-photos-morphe"
	near_version="1"
	get_apk "com.google.android.apps.photos" "google-photos-arm64-v8a" "bundle" "arm64-v8a"
	patch "google-photos-arm64-v8a" "google-photos" "google-photos-arm64-v8a-kazexor"
}

1
