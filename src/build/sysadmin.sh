#!/bin/bash
# SysAdminDoc Suite build (Facebook, Messenger, Instagram, TikTok)
source ./src/build/utils.sh

# 1: Facebook (Hushfacebook)
1() {
	rm -f *.mpp
	morphe_requirements "SysAdminDoc/Hushfacebook"
	get_patches_key "facebook-hushfacebook"
	local readme sixtyfour codes dpi
	readme=$(gh api -H 'Accept: application/vnd.github.raw+json' \
		"repos/SysAdminDoc/Hushfacebook/contents/README.md?ref=$patch_release_tag") || exit 1
	sixtyfour=$(awk -F '|' '/^[[:space:]]*\|[[:space:]]*64-bit phones[[:space:]]*\|/ {print $3}' <<< "$readme")
	codes=$(grep -oE '`[0-9]+`' <<< "$sixtyfour" | tr -d '`' | paste -sd '|')
	dpi=$(grep -oE '\([0-9]+(-[0-9]+)?dpi\)' <<< "$sixtyfour" | head -1 | tr -d '()')
	[[ -n "$codes" && -n "$dpi" ]] || { red_log "[-] Could not find 64-bit build info in Hushfacebook README"; exit 1; }
	get_apk "com.facebook.katana" "facebook-arm64-v8a" "bundle" "arm64-v8a" "$dpi" "Android 11+" "apkmirror" "$codes" || exit 1
	patch "facebook-arm64-v8a" "hushfacebook" "facebook-arm64-v8a-hushfacebook"
}

# 2: Messenger (HushMessenger)
2() {
	rm -f *.mpp
	morphe_requirements "SysAdminDoc/HushMessenger"
	get_patches_key "messenger-hushmessenger"
	local readme codes
	readme=$(gh api -H 'Accept: application/vnd.github.raw+json' \
		"repos/SysAdminDoc/HushMessenger/contents/README.md?ref=$patch_release_tag") || exit 1
	codes=$(awk -F '|' '/^[[:space:]]*\|[[:space:]]*Icons for every screen density \(nodpi\)[[:space:]]*\|/ {print $3}' <<< "$readme" |
		sed 's/and armeabi-v7a.*//' | grep -oE '`[0-9]+`' | tr -d '`' | paste -sd '|')
	[[ -n "$codes" ]] || { red_log "[-] Could not find nodpi version codes in HushMessenger README"; exit 1; }
	get_apk "com.facebook.orca" "messenger-arm64-v8a" "apk" "arm64-v8a" "nodpi" "" "apkmirror" "$codes" || exit 1
	MORPHE_STRICT=1 patch "messenger-arm64-v8a" "hushmessenger" "messenger-arm64-v8a-hushmessenger"
}

# 3: Instagram (HushGram)
3() {
	rm -f *.mpp
	morphe_requirements "SysAdminDoc/HushGram"
	get_patches_key "instagram-hushgram"
	get_apk "com.instagram.android" "instagram-arm64-v8a" "bundle" "arm64-v8a" "120-640dpi" "Android 9.0+" || exit 1
	patch "instagram-arm64-v8a" "hushgram" "instagram-arm64-v8a-hushgram"
}

# 4: TikTok (hushfeed)
4() {
	rm -f *.mpp
	morphe_requirements "SysAdminDoc/hushfeed"
	get_patches_key "tiktok-hushfeed"
	get_apk "com.zhiliaoapp.musically" "tiktok" "apk" "arm64-v8a + armeabi-v7a" "nodpi" || exit 1
	patch "tiktok" "hushfeed" "tiktok-dual-arch-hushfeed"
}

case "$1" in
	1)
		1
		;;
	2)
		2
		;;
	3)
		3
		;;
	4)
		4
		;;
	*)
		1
		2
		3
		4
		;;
esac
