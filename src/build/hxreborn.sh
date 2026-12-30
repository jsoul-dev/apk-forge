#!/bin/bash
# Hxreborn Patches build (Duolingo, Proton Mail, Proton VPN)
source ./src/build/utils.sh

hxreborn_dl() {
	morphe_requirements "hxreborn/morphe-patches"
}

# Download official Proton Mail universal APK directly from ProtonMail/android-mail releases
dl_protonmail_apk() {
	local out_name=$1
	local saved_version="${version:-}"
	local auth_header=()
	[[ -n "${GITHUB_TOKEN:-}" ]] && auth_header=(--header "Authorization: Bearer $GITHUB_TOKEN")

	_restore_protonmail_ver() {
		if [[ -n "$saved_version" ]]; then
			version="$saved_version"
		else
			unset version
		fi
		detected_versions=()
	}

	detect_version "ch.protonmail.android" || {
		_restore_protonmail_ver
		return 1
	}

	local version_candidates=()
	if [[ ${#detected_versions[@]} -gt 0 ]]; then
		version_candidates=("${detected_versions[@]}")
	elif [[ -n "${version:-}" ]]; then
		version_candidates=("$version")
	fi
	if [[ ${#version_candidates[@]} -eq 0 ]]; then
		_restore_protonmail_ver
		return 1
	fi

	green_log "[+] Checking ProtonMail/android-mail GitHub releases for compatible version (${version_candidates[*]})..."
	local rels_json
	if ! rels_json=$(wget -qO- "${auth_header[@]}" --header "User-Agent: apk-forge" "https://api.github.com/repos/ProtonMail/android-mail/releases?per_page=20") \
		|| ! jq -e 'type == "array"' >/dev/null 2>&1 <<< "$rels_json"; then
		yellow_log "[!] Could not query ProtonMail/android-mail releases, will fallback to APKMirror"
		_restore_protonmail_ver
		return 1
	fi

	local cand_ver match_tsv tag="" asset_name="" download_url=""
	for cand_ver in "${version_candidates[@]}"; do
		match_tsv=$(jq -r --arg ver "$cand_ver" '
			first(
				.[]
				| select(.draft == false and .prerelease == false)
				| select((.tag_name | startswith($ver + "(")) or .tag_name == $ver or .tag_name == ("v" + $ver))
				| . as $rel
				| (
					([ $rel.assets[]? | select(.name | test("^ProtonMail-.*\\.apk$")) ][0]
					 // [ $rel.assets[]? | select(.name | test("\\.apk$")) ][0])
					| select(. != null)
				)
				| [$rel.tag_name, .name, .browser_download_url]
				| @tsv
			) // empty
		' <<< "$rels_json")
		if [[ -n "$match_tsv" ]]; then
			IFS=$'\t' read -r tag asset_name download_url <<< "$match_tsv"
			version="$cand_ver"
			export version
			break
		fi
	done

	if [[ -z "$download_url" ]]; then
		yellow_log "[!] No matching compatible release (${version_candidates[*]}) found on ProtonMail/android-mail, will fallback to APKMirror"
		_restore_protonmail_ver
		return 1
	fi

	mkdir -p "./download"
	green_log "[+] Downloading Proton Mail $tag ($asset_name) from ProtonMail/android-mail"
	local attempt
	for attempt in 1 2 3; do
		rm -f "./download/$out_name.apk"
		if wget -q -O "./download/$out_name.apk" "$download_url" && _is_archive "./download/$out_name.apk"; then
			green_log "[+] Successfully downloaded $out_name.apk"
			return 0
		fi
		rm -f "./download/$out_name.apk"
		if [[ "$attempt" -lt 3 ]]; then
			yellow_log "[!] Retry $attempt/3 downloading $asset_name"
			sleep "$attempt"
		fi
	done

	red_log "[-] Failed to download valid $out_name.apk from ProtonMail/android-mail"
	_restore_protonmail_ver
	return 1
}

# 1: Duolingo (Universal / All-Architecture)
1() {
	hxreborn_dl
	get_patches_key "duolingo-morphe"
	near_version="1"
	get_apk "com.duolingo" "duolingo" "bundle" "universal" "120-640dpi" || exit 1
	patch "duolingo" "hxreborn" "duolingo-universal-hxreborn"
}

# 2: Proton Mail (Universal / All-Architecture)
2() {
	hxreborn_dl
	get_patches_key "protonmail-morphe"
	if ! dl_protonmail_apk "protonmail"; then
		near_version="1"
		get_apk "ch.protonmail.android" "protonmail" "apk" || exit 1
	fi
	patch "protonmail" "hxreborn" "protonmail-universal-hxreborn"
}

# 3: Proton VPN (Universal / All-Architecture)
3() {
	hxreborn_dl
	get_patches_key "protonvpn-morphe"
	near_version="1"
	get_apk "ch.protonvpn.android" "protonvpn" "bundle" "universal" || exit 1
	patch "protonvpn" "hxreborn" "protonvpn-universal-hxreborn"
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
	*)
		1
		2
		3
		;;
esac
