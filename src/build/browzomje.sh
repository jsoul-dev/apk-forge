#!/bin/bash
# Pinterest build (browzomje patches)
source ./src/build/utils.sh

browzomje_dl() {
	dl_gh "morphe-desktop" "MorpheApp" "latest" || return 1
	dl_gh "browzomje-patches" "browzomje" "latest" || return 1
}

1() {
	browzomje_dl || exit 1
	get_patches_key "pinterest-browzomje"
	get_apk "com.pinterest" "pinterest" "apk" || exit 1
	patch "pinterest" "browzomje" "pinterest-universal-browzomje"
}

1
