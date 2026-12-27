#!/bin/bash
# Google & Gemini build (ryuya0124 gemini-microg-patches)
source ./src/build/utils.sh

gemini_dl() {
	morphe_requirements "ryuya0124/gemini-microg-patches"
}

# Extract supported ARM64_V8A version codes for a package from the loaded .mpp bundle.
gemini_arm64_codes() {
	local pkg=$1 patch_list
	patch_list=$(java -jar morphe-desktop-*.jar list-patches --with-packages --with-versions --with-options --patches *.mpp) || return 1
	awk -v pkg="$pkg" '
		BEGIN { found = 0; in_codes = 0 }
		/^(INFO: )?Index:/ { found = 0; in_codes = 0 }
		/Package name: / { found = ($3 == pkg); in_codes = 0 }
		/Version codes:/ { if (found) in_codes = 1; next }
		/Compatible versions:|Options:|Package name:/ { in_codes = 0; next }
		in_codes && match($0, /ARM64_V8A=[0-9]+/) {
			print substr($0, RSTART + 10, RLENGTH - 10)
		}
	' <<< "$patch_list" | sort -u | paste -sd '|'
}

# Select the newest Gemini version by numeric versionCode (versionName reset from 1.0.1029085851 to 1.0.411.*).
gemini_latest_version() {
	local pkg=$1 patch_list
	patch_list=$(java -jar morphe-desktop-*.jar list-patches --with-packages --with-versions --with-options --patches *.mpp) || return 1
	awk -v pkg="$pkg" '
		BEGIN { found = 0; in_codes = 0 }
		/^(INFO: )?Index:/ { found = 0; in_codes = 0 }
		/Package name: / { found = ($3 == pkg); in_codes = 0 }
		/Version codes:/ { if (found) in_codes = 1; next }
		/Compatible versions:|Options:|Package name:/ { in_codes = 0; next }
		in_codes && match($0, /ARM64_V8A=[0-9]+/) {
			v = $1; sub(/:$/, "", v)
			print substr($0, RSTART + 10, RLENGTH - 10), v
		}
	' <<< "$patch_list" | sort -u | sort -rn | head -n1
}

# 1: Patch Google app (standalone arm64 nodpi APK required for Gemini)
1() {
	gemini_dl
	get_patches_key "google-app-gemini-morphe"
	local codes
	codes=$(gemini_arm64_codes "com.google.android.googlequicksearchbox") || exit 1
	[[ -n "$codes" ]] || { red_log "[-] Could not detect supported Google app version codes from *.mpp"; exit 1; }
	get_apk "com.google.android.googlequicksearchbox" "google-app-arm64-v8a" "apk" "arm64-v8a" "nodpi" "Android 11+" "apkmirror" "$codes" || exit 1
	MORPHE_HEAP=6g MORPHE_STRICT=1 patch "google-app-arm64-v8a" "gemini" "google-app-arm64-v8a-ryuya0124"
}

# 2: Patch Gemini launcher (arm64-v8a; prefer Android 9+/10+ variant for Android 11/12 compatibility)
2() {
	gemini_dl
	get_patches_key "gemini-morphe"
	local gemini_code gemini_version
	read -r gemini_code gemini_version < <(gemini_latest_version "com.google.android.apps.bard")
	[[ -n "$gemini_code" && -n "$gemini_version" ]] || { red_log "[-] Could not detect supported Gemini version from *.mpp"; exit 1; }
	version="$gemini_version"
	if ! get_apk "com.google.android.apps.bard" "gemini-arm64-v8a" "bundle" "arm64-v8a" "" "Android 9.0+" "apkmirror" "$gemini_code"; then
		version="$gemini_version"
		if ! get_apk "com.google.android.apps.bard" "gemini-arm64-v8a" "bundle" "arm64-v8a" "" "Android 10+" "apkmirror" "$gemini_code"; then
			version="$gemini_version"
			get_apk "com.google.android.apps.bard" "gemini-arm64-v8a" "bundle" "arm64-v8a" "" "" "apkmirror" "$gemini_code" || exit 1
		fi
	fi
	MORPHE_STRICT=1 patch "gemini-arm64-v8a" "gemini" "gemini-arm64-v8a-ryuya0124"
}

case "$1" in
	1)
		1
		;;
	2)
		2
		;;
	*)
		1
		2
		;;
esac
