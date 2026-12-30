#!/bin/bash

mkdir -p ./release ./download

# Setup pup for parsing APKMirror/APKPure HTML
wget -q -O ./pup.zip https://github.com/ericchiang/pup/releases/download/v0.4.0/pup_v0.4.0_linux_amd64.zip
unzip -o "./pup.zip" -d "./" > /dev/null 2>&1
pup="./pup"

# Setup APKEditor for merging split APKs
wget -q -O ./APKEditor.jar https://github.com/REAndroid/APKEditor/releases/download/V1.4.9/APKEditor-1.4.9.jar
APKEditor="./APKEditor.jar"

# Seed user_agent; replaced at runtime by the UA of invisible-playwright
user_agent=$(wget -qO- --timeout=15 --tries=1 https://www.whatismybrowser.com/guides/the-latest-user-agent/firefox | tr '\n' ' ' | sed 's#</tr>#\n#g' | grep 'Firefox (Standard)' | sed -n 's/.*<span class="code">\([^<]*Android[^<]*\)<\/span>.*/\1/p') \
|| user_agent=
[ -z "$user_agent" ] && {
	user_agent='Mozilla/5.0 (Android 16; Mobile; rv:146.0) Gecko/146.0 Firefox/146.0'
	echo "[-] Can't find latest user-agent"
}

#################################################

# Colored output logs
green_log() {
	echo -e "\e[32m$1\e[0m"
}
red_log() {
	echo -e "\e[31m$1\e[0m"
}
yellow_log() {
	echo -e "\e[33m$1\e[0m"
}

#################################################

# Shared patch release selection for build recipes and scheduled checks
source ./src/etc/patch-release.sh
patch_suffix=""
[[ "${PATCH_CHANNEL:-stable}" == "beta" ]] && patch_suffix="-beta"

dl_patch_release() {
	local channel=${PATCH_CHANNEL:-stable} release assets name url attempt
	if ! release=$(patch_release "$1" "$channel"); then
		red_log "[-] Cannot resolve $channel patch release for $1"
		exit 1
	fi
	if ! assets=$(patch_assets "$channel" <<< "$release"); then
		red_log "[-] Cannot read patch assets for $1 ($channel)"
		exit 1
	fi
	if [[ $(jq 'length' <<< "$assets") == 0 ]]; then
		red_log "[-] No patch bundle in selected $channel release for $1"
		exit 1
	fi
	patch_release_tag=$(jq -er '.tag_name | select(type == "string" and length > 0)' <<< "$release") || exit 1
	green_log "[+] $1 ($channel): $patch_release_tag"
	while IFS=$'\t' read -r name url; do
		if [[ -s "$name" ]]; then
			green_log "[+] Using existing patch bundle $name"
			continue
		fi
		rm -f "$name"
		green_log "[+] Downloading $name from $1"
		for attempt in 1 2 3; do
			if wget -q -O "$name" "$url" && [[ -s "$name" ]]; then
				break
			fi
			rm -f "$name"
			if [[ "$attempt" -eq 3 ]]; then
				red_log "[-] Download failed: $name"
				exit 1
			fi
			yellow_log "[!] Retry $attempt/3 downloading $name"
			sleep "$attempt"
		done
	done < <(jq -r '.[] | [.name, .browser_download_url] | @tsv' <<< "$assets")
}

# Common setup for providers that use the Morphe CLI and channel-aware patch releases
morphe_requirements() {
	dl_gh "morphe-desktop" "MorpheApp" "latest"
	dl_patch_release "$1"
}

# Download GitHub release assets. CLI tools are verified separately from patch bundles.
dl_gh() {
	local repo=$1 owner=$2 tag=${3:-latest} cli_kind="" cli_asset="" release_json endpoint url name attempt jar prerelease_tag
	local -a cli_files=() release_ref=() auth_header=() ua_header=(--header "User-Agent: apk-forge")
	local dl_count=0
	[[ -n "${GITHUB_TOKEN:-}" ]] && auth_header=(--header "Authorization: Bearer $GITHUB_TOKEN")

	case "$owner/$repo" in
		MorpheApp/morphe-desktop)
			cli_kind="morphe"
			cli_asset="morphe-desktop-*-all.jar"
			;;
	esac

	if [[ -n "$cli_kind" ]]; then
		while IFS= read -r jar; do
			[[ -n "$jar" ]] && cli_files+=("$jar")
		done < <(compgen -G 'morphe-desktop-*-all.jar' || true)
		if [[ ${#cli_files[@]} -eq 1 ]] && [[ -s "${cli_files[0]}" ]] && unzip -tq "${cli_files[0]}" >/dev/null 2>&1; then
			green_log "[+] Using existing Morphe CLI ${cli_files[0]}"
			return 0
		fi
		rm -f morphe-desktop-*-all.jar

		if [[ "$tag" == "prerelease" ]]; then
			prerelease_tag=$(gh api "repos/$owner/$repo/releases?per_page=100" --jq '[.[] | select(.draft == false and .prerelease == true)][0].tag_name') || {
				red_log "[-] Cannot resolve the latest prerelease for $owner/$repo"
				exit 1
			}
			if [[ -z "$prerelease_tag" || "$prerelease_tag" == "null" ]]; then
				red_log "[-] No prerelease found for $owner/$repo"
				exit 1
			fi
			release_ref=("$prerelease_tag")
		elif [[ "$tag" != "latest" ]]; then
			release_ref=("$tag")
		fi
		for attempt in 1 2 3; do
			if gh release download "${release_ref[@]}" --repo "$owner/$repo" --pattern "$cli_asset" --clobber; then
				cli_files=()
				while IFS= read -r jar; do
					[[ -n "$jar" ]] && cli_files+=("$jar")
				done < <(compgen -G 'morphe-desktop-*-all.jar' || true)
				if [[ ${#cli_files[@]} -eq 1 ]] && [[ -s "${cli_files[0]}" ]] && unzip -tq "${cli_files[0]}" >/dev/null 2>&1; then
					green_log "[+] Downloaded and verified ${cli_files[0]} from $owner"
					return 0
				fi
				rm -f morphe-desktop-*-all.jar
			fi
			if [[ "$attempt" -lt 3 ]]; then
				yellow_log "[!] $owner/$repo CLI download attempt $attempt/3 failed"
				sleep $((attempt * 5))
			fi
		done
		red_log "[-] Cannot download a valid $owner/$repo CLI"
		exit 1
	fi

	if [[ "$tag" == "prerelease" ]]; then
		release_json=$(wget -qO- "${auth_header[@]}" "${ua_header[@]}" "https://api.github.com/repos/$owner/$repo/releases") || {
			red_log "[-] Cannot retrieve releases for $owner/$repo"
			exit 1
		}
		release_json=$(jq -ce '[.[] | select(.draft == false and .prerelease == true)][0] // empty' <<< "$release_json") || {
			red_log "[-] No prerelease found for $owner/$repo"
			exit 1
		}
	else
		[[ "$tag" == "latest" ]] && endpoint="latest" || endpoint="tags/$tag"
		release_json=$(wget -qO- "${auth_header[@]}" "${ua_header[@]}" "https://api.github.com/repos/$owner/$repo/releases/$endpoint") || {
			red_log "[-] Cannot retrieve $owner/$repo release $tag"
			exit 1
		}
	fi

	if [[ -z "$release_json" || "$release_json" == "null" ]] || jq -e 'has("message")' >/dev/null 2>&1 <<< "$release_json"; then
		red_log "[-] No matching release found for $owner/$repo ($tag)"
		exit 1
	fi

	while IFS=$'\t' read -r url name; do
		[[ -n "$url" && -n "$name" && "$url" != *.asc ]] || continue
		[[ "$tag" != "latest" || "$name" != *dev* ]] || continue

		if [[ "$name" == *.mpp ]]; then
			if [[ -s "$name" ]]; then
				green_log "[+] Using existing patch bundle $name"
				((dl_count++))
				continue
			fi
			rm -f "$name"
		fi

		green_log "[+] Downloading $name from $owner"
		for attempt in 1 2 3; do
			if wget -q -O "$name" "$url" && [[ -s "$name" ]]; then
				((dl_count++))
				break
			fi
			rm -f "$name"
			if [[ "$attempt" -eq 3 ]]; then
				red_log "[-] Download failed: $name"
				exit 1
			fi
			yellow_log "[!] Retry $attempt/3 downloading $name"
			sleep "$attempt"
		done
	done < <(jq -r '.assets[]? | [.browser_download_url, .name] | @tsv' <<< "$release_json")

	if [[ "$dl_count" -eq 0 ]]; then
		red_log "[-] Failed to download any assets for $owner/$repo ($tag)"
		exit 1
	fi
}

dl_gl() {
	local repo=$1 owner=$2 tag=${3:-latest}
	local project_path="${owner}%2F${repo}"
	local api_url="https://gitlab.com/api/v4/projects/${project_path}/releases"

	local releases
	releases=$(wget -qO- "$api_url")

	local release
	if [[ "$tag" == "latest" ]]; then
		release=$(echo "$releases" | jq -r '[.[] | select(.tag_name | test("-dev") | not)][0]')
	elif [[ "$tag" == "prerelease" ]]; then
		release=$(echo "$releases" | jq -r '[.[] | select(.tag_name | test("-dev"))][0]')
	else
		release=$(wget -qO- "$api_url/$tag")
	fi

	if [[ -z "$release" ]] || [[ "$release" == "null" ]]; then
		red_log "[-] No matching release found for $owner/$repo ($tag)"
		return 1
	fi

	echo "$release" | jq -r '.assets.links[] | "\(.direct_asset_url // .url) \(.name)"' | \
		while read -r url name; do
			if [[ -n "$url" ]] && [[ "$url" != "null" ]] && [[ $url != *.asc ]]; then
				green_log "[+] Downloading $name from $owner"
				wget -q -O "$name" "$url"
			fi
		done
}

#################################################

# Get patches list:
get_patches_key() {
	excludePatches=""
	includePatches=""
	keepPrefix=""
	exclusivePatches=""
	excludeLinesFound=false
	includeLinesFound=false

	local patchDir="src/patches/$1"
	local patch_name line1 line2

	[ -f "$patchDir/include-patches" ] && sed -i 's/\r$//' "$patchDir/include-patches"
	[ -f "$patchDir/exclude-patches" ] && sed -i 's/\r$//' "$patchDir/exclude-patches"
	if [ -f "$patchDir/keep-prefix" ]; then
		sed -i 's/\r$//' "$patchDir/keep-prefix"
		keepPrefix=$(grep -m1 -v '^[[:space:]]*$' "$patchDir/keep-prefix" | sed 's/[[:space:]]*$//')
	fi

	if [ -f "$patchDir/exclude-patches" ]; then
		while IFS= read -r line1 || [[ -n "$line1" ]]; do
			[[ -z "$line1" ]] && continue
			excludePatches+=" -d \"$line1\""
			excludeLinesFound=true
		done < "$patchDir/exclude-patches"
	fi

	if [ -f "$patchDir/include-patches" ]; then
		while IFS= read -r line2 || [[ -n "$line2" ]]; do
			[[ -z "$line2" ]] && continue
			patch_name="${line2%%|*}"
			includePatches+=" -e \"$patch_name\""
			includeLinesFound=true
		done < "$patchDir/include-patches"
	fi

	if [ "$excludeLinesFound" = false ]; then
		excludePatches=""
	fi
	if [ "$includeLinesFound" = false ]; then
		includePatches=""
	fi

	if [ -f "$patchDir/exclusive" ]; then
		sed -i 's/\r$//' "$patchDir/exclusive"
		case "$(grep -m1 -v '^[[:space:]]*$' "$patchDir/exclusive" | tr -d '[:space:]')" in
			1|true|yes|on) exclusivePatches=" --exclusive" ;;
		esac
	fi
	if [ -n "$exclusivePatches" ] && [ "$includeLinesFound" = false ]; then
		yellow_log "[!] exclusive is on but include-patches is empty, ignoring: $1"
		exclusivePatches=""
	fi

	export excludePatches
	export includePatches
	export keepPrefix
	export exclusivePatches
}

#################################################

_req() {
	local cookie_args=()
	[[ -n "${FS_COOKIES:-}" ]] && cookie_args=(--header "Cookie: $FS_COOKIES")
	if [ "$2" = "-" ]; then
		wget -nv -O "$2" --header="User-Agent: $user_agent" --header="Content-Type: application/octet-stream" --header="Accept-Language: en-US,en;q=0.9" --header="Connection: keep-alive" --header="Upgrade-Insecure-Requests: 1" --header="Cache-Control: max-age=0" --header="Accept: text/html,application/xhtml+xml,application/xml;q=0.9,image/webp,image/apng,*/*;q=0.8" "${cookie_args[@]}" --keep-session-cookies --timeout=30 "$1" || rm -f "$2"
	else
		wget -nv -O "./download/$2" --header="User-Agent: $user_agent" --header="Content-Type: application/octet-stream" --header="Accept-Language: en-US,en;q=0.9" --header="Connection: keep-alive" --header="Upgrade-Insecure-Requests: 1" --header="Cache-Control: max-age=0" --header="Accept: text/html,application/xhtml+xml,application/xml;q=0.9,image/webp,image/apng,*/*;q=0.8" "${cookie_args[@]}" --keep-session-cookies --timeout=30 "$1" || rm -f "./download/$2"
	fi
}
req() {
	_req "$1" "$2"
}

# List compatible versions for a package from the loaded Morphe patch bundle.
list_versions_morphe() {
	local patch_list
	patch_list=$(java -jar morphe-desktop-*.jar list-patches --with-packages --with-versions --with-options --patches *.mpp) || return 1
	awk -v pkg="$1" '
		BEGIN { found = 0; printing = 0 }
		/^(INFO: )?Index:/ { found = 0; printing = 0 }
		/Package name: / { found = ($3 == pkg); printing = 0 }
		/Compatible versions:/ { if (found) printing = 1; next }
		/Version codes:|Options:/ { printing = 0; next }
		printing && $1 ~ /^[0-9]+(\.|:?$)/ {
			v = $1; sub(/:$/, "", v)
			if ($2 == "build" && $3 ~ /^[0-9]+:?$/) { b = $3; sub(/:$/, "", b); v = v " build " b }
			print v
		}
	' <<< "$patch_list" | sort -u -V
}

detect_version_morphe() {
	detected_versions=()
	if [ -z "$version" ] && [ "${lock_version:-0}" != "1" ]; then
		local morphe_jar="morphe-desktop-"

		if [[ $(ls "${morphe_jar}"*.jar 2>/dev/null) =~ ${morphe_jar}([0-9]+) ]]; then
			local versions v_line
			versions=$(list_versions_morphe "$1") || return 1
			if [[ -n "$versions" ]]; then
				while IFS= read -r v_line; do
					[[ -n "$v_line" ]] && detected_versions+=("$v_line")
				done < <(printf '%s\n' "$versions" | sort -rVu)
				version="${detected_versions[0]}"
			fi
		else
			yellow_log "[!] ${morphe_jar}*.jar not found, cannot detect version from *.mpp"
		fi
	fi
}

patch_format() {
	if [ -n "$(ls ./*.mpp 2> /dev/null | head -n1)" ]; then
		echo "morphe"
	fi
}

detect_version() {
	local patch_type
	patch_type=$(patch_format)
	if [ -z "$patch_type" ]; then
		yellow_log "[!] No .mpp patch file found, skipping version detection [$1]"
	elif [ -n "$version" ] || [ "${lock_version:-0}" == "1" ]; then
		detected_versions=()
		green_log "[+] Using selected version: $version [$1]"
	else
		detect_version_morphe "$1"
	fi
}

_detect_socks5_proxy() {
	timeout 2 bash -c 'echo > /dev/tcp/127.0.0.1/9099' 2> /dev/null || return 1
	echo "socks5://host.docker.internal:9099"
}

_cf_get() {
	_invpw_get "$@"
}

# invisible-playwright render request, used as the Cloudflare bypass
_invpw_get() {
	local url=$1
	cf_last_status=0
	local endpoint="${INVPW_WS:-}"
	[[ -n "$endpoint" ]] || endpoint="$(cat /tmp/invpw-ws-endpoint.txt 2>/dev/null || true)"
	if [[ -z "$endpoint" ]]; then
		yellow_log "[!] invisible-playwright endpoint missing (/tmp/invpw-ws-endpoint.txt)"
		return 1
	fi
	local helper="./src/build/helper/invpw_render.py"
	[[ -f "$helper" ]] || { yellow_log "[!] invisible-playwright helper missing: $helper"; return 1; }
	local python_bin
	python_bin=$(command -v python || command -v python3 || true)
	[[ -n "$python_bin" ]] || { yellow_log "[!] python not found for invisible-playwright helper"; return 1; }
	local invpw_python="/tmp/invpw-venv/bin/python"
	[[ -x "$invpw_python" ]] && python_bin="$invpw_python"
	[[ -x "$python_bin" ]] || { yellow_log "[!] invisible-playwright venv python missing: $python_bin"; return 1; }
	local proxy=""
	local result status rendered_title rendered_html rendered_cookies rendered_ua invpw_err
	invpw_err=$(mktemp)
	result=$("$python_bin" "$helper" "$endpoint" "$url" "$proxy" "${FS_COOKIES:-}" 2>"$invpw_err") || {
		sed 's/^/    /' "$invpw_err" >&2 || true
		rm -f "$invpw_err"
		return 1
	}
	rm -f "$invpw_err"
	status=$(echo "$result" | jq -r '.status // 0' 2>/dev/null)
	cf_last_status="${status:-0}"
	if [[ "$status" =~ ^[0-9]+$ && "$status" -ge 400 ]]; then
		rendered_title=$(echo "$result" | jq -r '.title // empty' 2>/dev/null)
		yellow_log "[!] invisible-playwright HTTP $status${rendered_title:+ (title: $rendered_title)} for $url"
		return 1
	fi
	rendered_html=$(echo "$result" | jq -r '.html // empty' 2>/dev/null)
	if [[ -z "$rendered_html" ]]; then
		yellow_log "[!] invisible-playwright returned empty HTML for $url"
		return 1
	fi
	html="$rendered_html"
	rendered_cookies=$(echo "$result" | jq -r '.cookies // empty' 2>/dev/null)
	if [[ -n "$rendered_cookies" ]]; then
		export FS_COOKIES
		FS_COOKIES="$rendered_cookies"
	fi
	rendered_ua=$(echo "$result" | jq -r '.user_agent // empty' 2>/dev/null)
	[[ -n "$rendered_ua" ]] && user_agent="$rendered_ua"
	return 0
}

_is_archive() {
	local f=$1 magic
	[[ -s "$f" ]] || return 1
	magic=$(head -c 4 "$f" 2>/dev/null | od -An -tx1 | tr -d ' \n')
	[[ "$magic" == "504b0304" || "$magic" == "504b0506" ]]
}

# Verify the actual stock APK, not just the version in the download URL.
verify_stock_apk() {
	local apk=$1 pkg_name=$2 selected_version=$3
	shift 3
	local aapt badging arch
	[[ -n "${ANDROID_HOME:-}" && -d "$ANDROID_HOME/build-tools" ]] || return 1
	aapt=$(find "$ANDROID_HOME/build-tools" -type f -name aapt | sort -V | tail -n1)
	[[ -x "$aapt" && -s "$apk" ]] || return 1
	badging=$("$aapt" dump badging "$apk") || return 1
	grep '^package:' <<< "$badging" | grep -Fq "package: name='$pkg_name' " || return 1
	grep '^package:' <<< "$badging" | grep -Fq " versionName='$selected_version'" || return 1
	for arch in "$@"; do
		[[ -z "$arch" ]] || { grep '^native-code:' <<< "$badging" | grep -Fq "'$arch'" || return 1; }
	done
	green_log "[+] Verified $pkg_name $selected_version $*"
}

# Optional seventh argument: apkmirror (default), apkpure or apkpure-first.
# Optional eighth argument: regex alternation of allowed APKMirror version codes.
get_apk() {
	local pkg_name=$1 apk_name=$2
	local pkg_type=${3:-apk} arch=${4:-} dpi=${5:-} minver=${6:-}
	local source_mode=${7:-apkmirror} allow_near_version=${near_version:-0}
	local version_codes=${8:-}
	unset near_version

	detect_version "$pkg_name" || return 1
	if [[ -n "${prefer_version:-}" ]]; then
		version=$(printf '%s\n' "$version" "$prefer_version" | sort -V | tail -n1)
		unset prefer_version
	fi
	export version

	if [[ "$source_mode" == "apkmirror" ]]; then
		_get_apkmirror "$pkg_name" "$apk_name" "$pkg_type" "$arch" "$dpi" "$minver" "$allow_near_version" "$version_codes"
		return $?
	fi

	local sources=(apkpure)
	case "$source_mode" in
		apkpure) ;;
		apkpure-first) sources+=(apkmirror) ;;
		*) red_log "[-] Unknown APK source mode: $source_mode"; return 1 ;;
	esac
	if [[ -z "$version" || -n "$dpi" || -n "$minver" || "$pkg_type" == "bundle_extract" ]]; then
		red_log "[-] APKPure source mode requires a version and a standalone output without DPI/minimum Android filters"
		return 1
	fi

	local source apk="./download/$apk_name.apk" selected_version="$version"

	for source in "${sources[@]}"; do
		rm -f "$apk" || return 1
		if [[ "$source" == "apkpure" ]]; then
			get_apkpure "$pkg_name" "$apk_name" "$pkg_type" "$selected_version" || continue
		else
			yellow_log "[!] APKPure failed, trying APKMirror for the same version"
			_get_apkmirror "$pkg_name" "$apk_name" "$pkg_type" "$arch" "$dpi" "$minver" 0 || continue
		fi

		if verify_stock_apk "$apk" "$pkg_name" "$selected_version" "$arch"; then
			return 0
		fi
		red_log "[-] Expected $pkg_name version $selected_version ${arch:-} in $apk_name.apk from $source"
	done
	rm -f "$apk"
	return 1
}

# Substitute a release version without dropping integer or build-labelled versions.
_apkmirror_version_href() {
	local href=${1%/} selected=$2 slug_ver target_ver slug
	slug=${href##*/}
	if [[ "$selected" =~ ^[0-9]+$ ]]; then
		slug_ver=$(grep -oP '[0-9]+(?=-release/)' <<< "$slug/" | tail -1)
		target_ver=$selected
	elif [[ "$selected" == *" build "* ]]; then
		slug_ver=$(grep -oP '[0-9]+(-[0-9]+)+-build-[0-9]+' <<< "$slug/" | tail -1)
		target_ver=$(tr '. ' '-' <<< "$selected")
	else
		slug_ver=$(grep -oP '\d+(-\d+)+' <<< "$slug/" | tail -1)
		target_ver=$(tr '.' '-' <<< "$selected" | grep -oP '\d+(-\d+)+')
	fi
	[[ -n "$slug_ver" && -n "$target_ver" ]] || return 1
	# Replace only in the release slug, never in the publisher or app path.
	printf '%s/%s%s%s/\n' "${href%/*}" "${slug%"$slug_ver"*}" "$target_ver" "${slug##*"$slug_ver"}"
}

_apkmirror_rows_json() {
	local primary_json
	primary_json=$(echo "$1" | $pup '#primary h5.appRowTitle a.fontBlack json{}')
	if [[ -n "$primary_json" && "$primary_json" != "[]" ]]; then
		printf '%s\n' "$primary_json"
	else
		echo "$1" | $pup 'h5.appRowTitle a.fontBlack json{}'
	fi
}

_get_apkmirror() {
	local pkg_name=$1 apk_name=$2
	local pkg_type=${3:-apk} arch=${4:-} dpi=${5:-} minver=${6:-}
	local allow_near_version=${7:-0} version_codes=${8:-}
	local base_url="https://www.apkmirror.com"
	local html=""

	local apps_json="./src/build/helper/apps.json"
	local list_url
	local example_urls=()
	list_url=$(jq -r --arg pkg "$pkg_name" '.apkmirror[$pkg].list_url // empty' "$apps_json")
	while IFS= read -r example_url; do
		[[ -n "$example_url" ]] && example_urls+=("$example_url")
	done < <(jq -r --arg pkg "$pkg_name" '
		.apkmirror[$pkg] // {} | to_entries[]
		| select(.key | test("^example_url[0-9]*$")) | .value
	' "$apps_json")

	if [[ -z "$list_url" ]]; then
		red_log "[-] Package $pkg_name not found in apps.json"
		return 1
	fi

	local base_apk
	if [[ "$pkg_type" == "bundle" ]] || [[ "$pkg_type" == "bundle_extract" ]]; then
		base_apk="$apk_name.apkm"
	else
		base_apk="$apk_name.apk"
	fi

	green_log "[+] Detected version: ${version:-latest} [$pkg_name]"
	green_log "[+] Downloading $apk_name (type=$pkg_type arch=${arch:-any} dpi=$dpi)"

	local strip_suffix grouped_ver
	strip_suffix=$(jq -r --arg pkg "$pkg_name" '.apkmirror[$pkg].strip_version_suffix // false' "$apps_json")
	grouped_ver=$(jq -r --arg pkg "$pkg_name" '.apkmirror[$pkg].grouped_version // false' "$apps_json")

	local lookup_version="$version"
	[[ "$strip_suffix" == "true" ]] && lookup_version="${version%%-*}"
	local variant_version=""
	if [[ "$grouped_ver" == "true" && "$lookup_version" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
		variant_version="$lookup_version"
		lookup_version="${lookup_version%.*}"
	fi

	local is_beta_pkg=0
	[[ "$pkg_name" == *"beta"* ]] && is_beta_pkg=1

	local version_candidates=()
	if [[ ${#detected_versions[@]} -gt 0 ]]; then
		version_candidates=("${detected_versions[@]}")
	elif [[ -n "$version" ]]; then
		version_candidates=("$version")
	fi

	local version_href=""
	local first_candidate_href="" first_candidate_html="" first_candidate_ver=""

	if [[ ${#example_urls[@]} -gt 0 && ${#version_candidates[@]} -gt 0 ]]; then
		local cand_ver cand_lookup example_url test_href
		for cand_ver in "${version_candidates[@]}"; do
			cand_lookup="$cand_ver"
			[[ "$strip_suffix" == "true" ]] && cand_lookup="${cand_ver%%-*}"
			if [[ "$grouped_ver" == "true" && "$cand_lookup" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
				cand_lookup="${cand_lookup%.*}"
			fi
			for example_url in "${example_urls[@]}"; do
				test_href=$(_apkmirror_version_href "${example_url#$base_url}" "$cand_lookup") || continue

				echo "$base_url$test_href"
				if _cf_get "$base_url$test_href" && [[ "$html" != *"Page Not Found"* && "$html" != *"404 Whoops"* && ( "$html" == *"variants-table"* || "$html" == *"downloadButton"* ) ]]; then
					local is_page_beta=0
					grep -qiP '<title>[^<]*\b(beta|alpha)\b' <<< "$html" && is_page_beta=1

					if [[ -z "$first_candidate_href" ]]; then
						first_candidate_href="$test_href"
						first_candidate_html="$html"
						first_candidate_ver="$cand_ver"
					fi

					if [[ "$is_beta_pkg" -eq 1 || "$is_page_beta" -eq 0 ]]; then
						version_href="$test_href"
						version="$cand_ver"
						export version
						break 2
					else
						yellow_log "[!] Version $cand_ver is a beta on APKMirror. Checking previous compatible version..."
						break
					fi
				fi
				test_href=""
			done
		done

		if [[ -z "$version_href" && -n "$first_candidate_href" ]]; then
			yellow_log "[!] No stable compatible version found; falling back to beta $first_candidate_ver"
			version_href="$first_candidate_href"
			html="$first_candidate_html"
			version="$first_candidate_ver"
			export version
		fi
	fi

	if [[ -z "$version_href" ]]; then
		_cf_get "$list_url" || return 1

		local rows_json
		rows_json=$(_apkmirror_rows_json "$html")
		if [[ "$is_beta_pkg" -eq 1 ]]; then
			version_href=$(jq -r 'first(.[] | select(.text | test("(?i)alpha") | not) | .href) // empty' <<< "$rows_json")
		else
			version_href=$(jq -r 'first(.[] | select(.text | test("(?i)beta|alpha") | not) | .href) // empty' <<< "$rows_json")
		fi
		[[ -z "$version_href" ]] && \
			version_href=$(jq -r 'first(.[].href) // empty' <<< "$rows_json")

		if [[ -z "$version_href" ]]; then
			red_log "[-] Could not find release on APKMirror"
			return 1
		fi

		if [[ -n "$version" ]]; then
			version_href=$(_apkmirror_version_href "$version_href" "$lookup_version") || version_href=""
		fi

		if [[ -n "$version_href" ]]; then
			echo "$base_url$version_href"
			_cf_get "$base_url$version_href" || version_href=""
		fi
	fi

	if [[ -z "$version_href" || "$html" == *"Page Not Found"* || "$html" == *"404 Whoops"* ]]; then
		yellow_log "[!] Version page not found, searching uploads pages..."
		local target_ver_dot="$lookup_version"
		local near_version_href="" near_version_value=""
		version_href=""
		for page_num in $(seq 1 10); do
			local page_url="$list_url"
			if [[ $page_num -gt 1 ]]; then
				local list_path="${list_url%%\?*}"
				page_url="${list_path%/}/page/$page_num/?${list_url#*\?}"
			fi
			if ! _cf_get "$page_url"; then
				if [[ $page_num -gt 1 && "${cf_last_status:-0}" == "404" ]]; then
					break
				fi
				return 1
			fi
			local page_rows_json
			page_rows_json=$(_apkmirror_rows_json "$html")
			if [[ -z "$page_rows_json" || "$page_rows_json" == "[]" ]]; then
				[[ $page_num -gt 1 ]] && break
			fi
			if [[ -n "$target_ver_dot" ]]; then
				version_href=$(jq -r --arg v "$target_ver_dot" '
					first(.[] | select(.text | split($v) as $parts |
						any(range(0; ($parts | length) - 1); . as $i |
							($parts[$i] | test("[0-9.]$") | not) and
							($parts[$i + 1] | test("^[0-9.]") | not))) | .href) // empty' <<< "$page_rows_json")
				if [[ -z "$version_href" && "$allow_near_version" == "1" ]]; then
					local release_text release_href release_version
					while IFS=$'\t' read -r release_text release_href; do
						release_version=$(echo "$release_text" | grep -oP '\d+(\.\d+)+' | tail -1)
						[[ -z "$release_version" ]] && continue
						if [[ "$(printf '%s\n' "$release_version" "$target_ver_dot" | sort -V | tail -n1)" == "$target_ver_dot" && "$release_version" != "$target_ver_dot" ]]; then
							if [[ -z "$near_version_value" || "$(printf '%s\n' "$near_version_value" "$release_version" | sort -V | tail -n1)" == "$release_version" ]]; then
								near_version_value="$release_version"
								near_version_href="$release_href"
							fi
						fi
					done < <(jq -r '.[] | select(.text | test("(?i)beta|alpha") | not) | [.text, .href] | @tsv' <<< "$page_rows_json")
				fi
			else
				version_href=$(jq -r 'first(.[] | select(.text | test("(?i)beta|alpha") | not) | .href) // empty' <<< "$page_rows_json")
			fi
			[[ -n "$version_href" ]] && break
		done
		if [[ -z "$version_href" && -n "$near_version_href" ]]; then
			version_href="$near_version_href"
			version="$near_version_value"
			export version
			yellow_log "[!] Exact version $target_ver_dot unavailable; using nearest lower version $version"
		fi
		if [[ -z "$version_href" ]]; then
			red_log "[-] Could not find APKMirror release for $pkg_name (selected version: ${version:-latest})"
			return 1
		fi
		echo "$base_url$version_href"
		_cf_get "$base_url$version_href" || return 1
	fi

	local type_badge="APK"
	[[ "$pkg_type" == "bundle" || "$pkg_type" == "bundle_extract" ]] && type_badge="BUNDLE"

	local vtable_html rows variant_href=""
	vtable_html=$(echo "$html" | $pup 'div.variants-table')
	rows=$(echo "$vtable_html" | tr '\n' ' ' | sed 's/<div class="table-row/\n<div class="table-row/g')

	local dpi_fallback=("120-640dpi" "120-480dpi" "480-640dpi" "480dpi")
	local type_attempts=("$type_badge")
	if [[ "$type_badge" == "BUNDLE" ]]; then
		type_attempts+=("APK")
	else
		type_attempts+=("BUNDLE")
	fi

	local matched_type=""
	local variant_page_loaded=false
	for try_type in "${type_attempts[@]}"; do
		local filtered_rows
		filtered_rows=$(echo "$rows" | grep -iP "apkm-badge[^>]*>\s*$try_type\s*<")
		[[ -n "$variant_version" ]] && filtered_rows=$(grep -F -- "-${variant_version//./-}-" <<< "$filtered_rows")
		[[ -n "$minver" ]] && filtered_rows=$(echo "$filtered_rows" | grep -i "$minver")

		if [[ -n "$arch" ]]; then
			local arch_filtered
			arch_filtered=$(echo "$filtered_rows" | grep -i "$arch")
			if [[ -z "$arch_filtered" && -z "$version_codes" ]]; then
				if [[ "$arch" == "arm64-v8a" ]]; then
					arch_filtered=$(echo "$filtered_rows" | grep -i "universal")
					[[ -n "$arch_filtered" ]] && yellow_log "[!] Arch fallback: arm64-v8a not found, using universal"
				elif [[ "$arch" == "universal" ]]; then
					arch_filtered=$(echo "$filtered_rows" | grep -i "arm64-v8a")
					[[ -n "$arch_filtered" ]] && yellow_log "[!] Arch fallback: universal not found, using arm64-v8a"
				fi
			fi
			filtered_rows="$arch_filtered"
		fi

		# Match a complete version code in the variant row, not a partial number.
		if [[ -n "$version_codes" ]]; then
			filtered_rows=$(grep -E "(^|[^0-9])($version_codes)([^0-9]|$)" <<< "$filtered_rows")
		fi

		if [[ -n "$dpi" ]]; then
			local dpi_filtered
			dpi_filtered=$(echo "$filtered_rows" | grep -i "$dpi")
			if [[ -z "$dpi_filtered" ]]; then
				for fb_dpi in "${dpi_fallback[@]}"; do
					dpi_filtered=$(echo "$filtered_rows" | grep -i "$fb_dpi")
					[[ -n "$dpi_filtered" ]] && { yellow_log "[!] DPI fallback: $dpi -> $fb_dpi"; break; }
				done
			fi
			filtered_rows="$dpi_filtered"
		fi

		variant_href=$(echo "$filtered_rows" | grep -oP 'accent_color[^>]*href="\K[^"]+' | head -1)
		if [[ -n "$variant_href" ]]; then
			matched_type="$try_type"
			[[ "$try_type" != "$type_badge" ]] && yellow_log "[!] Type fallback: $type_badge -> $try_type"
			break
		fi
	done

	if [[ -z "$variant_href" ]]; then
		local direct_apk_href
		direct_apk_href=$(echo "$html" | $pup 'a.downloadButton attr{href}' | grep 'forcebaseapk' | head -1)
		if [[ -n "$direct_apk_href" && -z "$arch" && -z "$dpi" && -z "$minver" && -z "$variant_version" && -z "$version_codes" ]]; then
			matched_type="APK"
			variant_page_loaded=true
			[[ "$type_badge" != "APK" ]] && yellow_log "[!] Type fallback: $type_badge -> APK"
			yellow_log "[!] APKMirror redirected directly to the APK download page"
		else
			red_log "[-] Could not find variant (type=$type_badge arch=${arch:-any} dpi=$dpi)"
			return 1
		fi
	fi
	if [[ "$variant_page_loaded" == false ]]; then
		variant_href=$(echo "$variant_href" | sed 's/&amp;/\&/g')
		echo "$base_url$variant_href"
	fi

	if [[ "$matched_type" == "BUNDLE" ]]; then
		base_apk="$apk_name.apkm"
	else
		base_apk="$apk_name.apk"
	fi

	if [[ "$variant_page_loaded" == false ]]; then
		_cf_get "$base_url$variant_href" || return 1
	fi

	local dl_btn_href
	local all_dl_btns
	all_dl_btns=$(echo "$html" | $pup 'a.downloadButton attr{href}')
	if [[ "$matched_type" == "BUNDLE" ]]; then
		dl_btn_href=$(echo "$all_dl_btns" | grep -v 'forcebaseapk' | head -1)
		[[ -z "$dl_btn_href" ]] && dl_btn_href=$(echo "$all_dl_btns" | head -1)
	else
		dl_btn_href=$(echo "$all_dl_btns" | grep 'forcebaseapk' | head -1)
		[[ -z "$dl_btn_href" ]] && dl_btn_href=$(echo "$all_dl_btns" | head -1)
	fi

	if [[ -z "$dl_btn_href" ]]; then
		red_log "[-] Could not find download button"
		return 1
	fi
	dl_btn_href=$(echo "$dl_btn_href" | sed 's/&amp;/\&/g')

	_cf_get "$base_url$dl_btn_href" || return 1

	local final_href dl_url
	final_href=$(echo "$html" | $pup 'a#download-link attr{href}' | head -1)
	[[ -z "$final_href" ]] && \
		final_href=$(echo "$html" | grep -oP 'id="download-link"[^>]*href="\K[^"]+' | head -1)

	if [[ -z "$final_href" ]]; then
		red_log "[-] Could not find final download link"
		return 1
	fi
	final_href=$(echo "$final_href" | sed 's/&amp;/\&/g')
	[[ "$final_href" == http* ]] && dl_url="$final_href" || dl_url="$base_url$final_href"
	echo "$dl_url"

	local dl_ok=0 attempt
	for attempt in 1 2 3; do
		local cookie_args=()
		[[ -n "${FS_COOKIES:-}" ]] && cookie_args=(--header "Cookie: $FS_COOKIES")
		rm -f "./download/$base_apk"
		wget -nv -O "./download/$base_apk" \
			--header="User-Agent: $user_agent" \
			--header="Accept: */*" \
			--referer="$base_url$dl_btn_href" \
			"${cookie_args[@]}" \
			--timeout=120 \
			"$dl_url"

		if _is_archive "./download/$base_apk"; then
			dl_ok=1
			break
		fi

		yellow_log "[!] Download attempt $attempt/3 returned invalid content (Cloudflare), refreshing session"
		rm -f "./download/$base_apk"
		_cf_get "$base_url$dl_btn_href" || return 1
		final_href=$(echo "$html" | $pup 'a#download-link attr{href}' | head -1)
		[[ -z "$final_href" ]] && \
			final_href=$(echo "$html" | grep -oP 'id="download-link"[^>]*href="\K[^"]+' | head -1)
		if [[ -z "$final_href" ]]; then
			red_log "[-] Could not find final download link"
			return 1
		fi
		final_href=$(echo "$final_href" | sed 's/&amp;/\&/g')
		[[ "$final_href" == http* ]] && dl_url="$final_href" || dl_url="$base_url$final_href"
	done

	if [[ "$dl_ok" -eq 1 ]]; then
		green_log "[+] Successfully downloaded $apk_name"
	else
		red_log "[-] Failed to download $apk_name"
		return 1
	fi

	if [[ "$matched_type" == "BUNDLE" ]]; then
		if [[ "$pkg_type" == "bundle_extract" && "$type_badge" == "BUNDLE" ]]; then
			unzip "./download/$base_apk" -d "./download/$(basename "$base_apk" .apkm)" > /dev/null 2>&1
		else
			green_log "[+] Merge splits apk to standalone apk"
			java -jar $APKEditor m -i "./download/$apk_name.apkm" -o "./download/$apk_name.apk" > /dev/null 2>&1
		fi
	fi
}

# The optional fourth argument is the version already selected by get_apk.
get_apkpure() {
	local pkg_name=$1 apk_name=$2 pkg_type=${3:-apk}
	local html=""

	local apps_json="./src/build/helper/apps.json"
	local base_download_url
	base_download_url=$(jq -r --arg pkg "$pkg_name" '.apkpure[$pkg].download_url // empty' "$apps_json")

	if [[ -z "$base_download_url" ]]; then
		red_log "[-] Package $pkg_name not found in apps.json (apkpure)"
		return 1
	fi

	if [[ $# -ge 4 ]]; then
		version=$4
	else
		detect_version "$pkg_name"
		if [[ -n "${prefer_version:-}" ]]; then
			version=$(printf '%s\n' "$version" "$prefer_version" | sort -V | tail -n1)
			unset prefer_version
		fi
	fi
	export version

	if [[ "$pkg_type" == "bundle" ]] || [[ "$pkg_type" == "bundle_extract" ]]; then
		local base_apk="$apk_name.xapk"
	else
		local base_apk="$apk_name.apk"
	fi

	local dl_page_url
	if [[ -n "$version" ]]; then
		dl_page_url="${base_download_url%/}/$version"
	else
		dl_page_url="$base_download_url"
	fi

	green_log "[+] Downloading $apk_name from APKPure (type=$pkg_type)"
	echo "$dl_page_url"

	_cf_get "$dl_page_url" || return 1

	if [[ -z "$version" ]]; then
		version=$(echo "$html" | $pup 'h2 text{}' | grep -oP '\d+(\.\d+)+' | head -1)
	fi
	green_log "[+] Version: $version"

	local download_url
	download_url=$(echo "$html" | $pup 'a#download_link attr{href}' | head -1)
	[[ -z "$download_url" ]] && \
		download_url=$(echo "$html" | grep -oP '<a[^>]+id="download_link"[^>]+href="\Khttps://[^"]+' | head -1)

	if [[ -z "$download_url" ]]; then
		red_log "[-] Could not find download link on APKPure"
		return 1
	fi
	echo "$download_url"

	local dl_ok=0 attempt
	for attempt in 1 2 3; do
		local cookie_args=()
		[[ -n "${FS_COOKIES:-}" ]] && cookie_args=(--header "Cookie: $FS_COOKIES")
		rm -f "./download/$base_apk"
		wget -nv -O "./download/$base_apk" \
			--header="User-Agent: $user_agent" \
			--header="Accept: */*" \
			--referer="$dl_page_url" \
			"${cookie_args[@]}" \
			--timeout=120 \
			"$download_url"

		if _is_archive "./download/$base_apk"; then
			dl_ok=1
			break
		fi

		yellow_log "[!] Download attempt $attempt/3 returned invalid content (Cloudflare), refreshing session"
		rm -f "./download/$base_apk"
		_cf_get "$dl_page_url" || return 1
		download_url=$(echo "$html" | $pup 'a#download_link attr{href}' | head -1)
		[[ -z "$download_url" ]] && \
			download_url=$(echo "$html" | grep -oP '<a[^>]+id="download_link"[^>]+href="\Khttps://[^"]+' | head -1)
		if [[ -z "$download_url" ]]; then
			red_log "[-] Could not find download link on APKPure"
			return 1
		fi
	done

	if [[ "$dl_ok" -eq 1 ]]; then
		green_log "[+] Successfully downloaded $apk_name"
	else
		red_log "[-] Failed to download $apk_name"
		return 1
	fi
	if [[ "$pkg_type" == "bundle" ]]; then
		if unzip -l "./download/$base_apk" 2>/dev/null | grep -q '\.apk$'; then
			green_log "[+] Merge splits apk to standalone apk"
			if ! java -jar $APKEditor m -i "./download/$apk_name.xapk" -o "./download/$apk_name.apk" > /dev/null 2>&1; then
				red_log "[-] Failed to merge $apk_name.xapk to standalone apk"
				return 1
			fi
		elif unzip -l "./download/$base_apk" 2>/dev/null | grep -q 'AndroidManifest.xml'; then
			green_log "[+] File is already a standalone APK, renaming"
			mv "./download/$base_apk" "./download/$apk_name.apk"
		else
			red_log "[-] Unknown file format for $base_apk"
			return 1
		fi
	elif [[ "$pkg_type" == "bundle_extract" ]]; then
		unzip "./download/$base_apk" -d "./download/$(basename "$base_apk" .xapk)" > /dev/null 2>&1
	fi
}

# Download APK from Google Play Store via AuroraStore anonymous auth
get_apk_chplay() {
	local pkg_name=$1 apk_name=$2
	local pkg_type=${3:-apk} dispenser_url=${4:-}

	local helper_script="./src/build/helper/ggplay_dl/ggplay_dl.py"

	green_log "[+] Downloading $apk_name from Google Play (Ch Play) [$pkg_name]"

	local dispenser_arg=""
	[[ -n "$dispenser_url" ]] && dispenser_arg="--dispenser $dispenser_url"

	local result
	result=$(python "$helper_script" "$pkg_name" "./download/$apk_name.apk" $dispenser_arg 2>&1)
	local exit_code=$?

	local logs
	logs=$(echo "$result" | grep -v '^{' | grep -v '^}')
	local json_result
	json_result=$(echo "$result" | grep '^{')

	if [[ $exit_code -ne 0 ]]; then
		red_log "[-] Failed to download $apk_name from Google Play"
		[[ -n "$logs" ]] && echo "$logs" >&2
		return 1
	fi

	local success
	success=$(echo "$json_result" | jq -r '.success // false' 2>/dev/null)
	if [[ "$success" != "true" ]]; then
		local error_msg
		error_msg=$(echo "$json_result" | jq -r '.error // "Unknown error"' 2>/dev/null)
		red_log "[-] Download failed: $error_msg"
		return 1
	fi

	local dl_size
	dl_size=$(echo "$json_result" | jq -r '.size // 0' 2>/dev/null)
	local is_split
	is_split=$(echo "$json_result" | jq -r '.isSplit // false' 2>/dev/null)

	green_log "[+] Successfully downloaded $apk_name (${dl_size} bytes)"

	if [[ "$is_split" == "true" ]]; then
		if [[ "$pkg_type" == "bundle_extract" ]]; then
			green_log "[+] Extracting split APKs"
			unzip "./download/$apk_name.apk" -d "./download/$apk_name" > /dev/null 2>&1
		else
			green_log "[+] Merging split APKs to standalone apk"
			java -jar $APKEditor m -i "./download/$apk_name.apk" -o "./download/$apk_name.apk.merged" > /dev/null 2>&1
			if [[ -f "./download/$apk_name.apk.merged" ]]; then
				mv "./download/$apk_name.apk.merged" "./download/$apk_name.apk"
			fi
		fi
	fi
}

# Download files from Telegram channel/group
telegram_dl() {
	local chat_id="$1" num_posts="$2" file_pattern="$3" out_name="$4"

	if [[ ! -f "./tdl" ]]; then
		green_log "[+] Downloading tdl from iyear"
		local auth_header=()
		[[ -n "${GITHUB_TOKEN:-}" ]] && auth_header=(--header "Authorization: Bearer $GITHUB_TOKEN")
		local tdl_url
		tdl_url=$(wget -qO- "${auth_header[@]}" --header "User-Agent: apk-forge" "https://api.github.com/repos/iyear/tdl/releases/latest" \
			| jq -r '.assets[] | select(.name | test("Linux_64bit\\.tar\\.gz$")) | .browser_download_url')
		wget -q -O ./tdl.tar.gz "$tdl_url"
		if [[ ! -f "./tdl.tar.gz" ]]; then
			red_log "[-] Failed to download tdl"
			return 1
		fi
		tar -xzf ./tdl.tar.gz tdl
		rm -f ./tdl.tar.gz
		chmod +x ./tdl
	fi

	echo "$TDL_BACKUP" | base64 -d > ./backup.tdl
	./tdl recover --file ./backup.tdl > /dev/null 2>&1
	rm -f ./backup.tdl

	local ext="${file_pattern##*.}"
	local filter="Media.Name endsWith '.$ext'"

	green_log "[+] Downloading from Telegram chat $chat_id last $num_posts posts matching '$file_pattern'"

	./tdl chat export -c "$chat_id" -T last -i "$num_posts" -f "$filter" -o ./tg_export.json > /dev/null 2>&1
	if [[ ! -f "./tg_export.json" ]]; then
		red_log "[-] Failed to export messages from Telegram"
		return 1
	fi

	jq '.messages = [.messages[0]]' ./tg_export.json > ./tg_export_one.json
	mv ./tg_export_one.json ./tg_export.json

	local tmp_dir="./tg_tmp_$$"
	mkdir -p "$tmp_dir"
	./tdl dl -f ./tg_export.json -d "$tmp_dir" > /dev/null 2>&1

	local dl_file
	dl_file=$(find "$tmp_dir" -type f | head -1)
	if [[ -n "$dl_file" ]]; then
		green_log "[+] Downloaded: $(basename "$dl_file")"
		mv "$dl_file" "./download/$out_name"
		rm -rf "$tmp_dir" ./tg_export.json
	else
		red_log "[-] Telegram download failed"
		rm -rf "$tmp_dir" ./tg_export.json
		return 1
	fi
}

#################################################

morphe_auto_exclude() {
	local prefix="$1"
	shift
	local bundles=("$@")
	local key="$prefix|${bundles[*]}"
	local name pkgs p bundle catalog records family_pkgs=" "

	if [ "${_MORPHE_AUTO_KEY:-}" != "$key" ]; then
		local list_args=()
		for bundle in "${bundles[@]}"; do
			list_args+=("--patches=$bundle")
		done
		catalog=$(java -jar morphe-desktop-*.jar list-patches --with-packages "${list_args[@]}" 2> /dev/null)
		if [ -z "$catalog" ]; then
			red_log "[-] Cannot read the Morphe patch list" >&2
			return 1
		fi
		records=$(printf '%s\n' "$catalog" | awk '
			function flush() { if (name != "") print name "\t" pkgs; name = ""; pkgs = "" }
			/^(INFO: )?Index: / { flush(); next }
			/^(INFO: )?Name: / { sub(/^(INFO: )?Name: /, ""); name = $0; next }
			/^[[:space:]]*Package name: / {
				p = $0
				sub(/^[[:space:]]*Package name: /, "", p)
				sub(/[[:space:]]+$/, "", p)
				pkgs = (pkgs == "" ? p : pkgs "," p)
				next
			}
			END { flush() }
		')
		local -a pkgs_list
		while IFS=$'\t' read -r name pkgs; do
			[ -z "$name" ] && continue
			case "$name" in "$prefix"*) ;; *) continue ;; esac
			IFS=',' read -r -a pkgs_list <<< "$pkgs"
			for p in "${pkgs_list[@]}"; do
				case "$family_pkgs" in
					*" $p "*) ;;
					*) family_pkgs+="$p " ;;
				esac
			done
		done <<< "$records"
		_MORPHE_AUTO_ARGS=""
		while IFS=$'\t' read -r name pkgs; do
			[ -z "$name" ] && continue
			case "$name" in "$prefix"*) continue ;; esac
			[[ "$pkgs" == *,* ]] && continue
			case "$family_pkgs" in
				*" $pkgs "*) _MORPHE_AUTO_ARGS+=" -d \"$name\"" ;;
			esac
		done <<< "$records"
		_MORPHE_AUTO_KEY="$key"
	fi
	printf '%s' "$_MORPHE_AUTO_ARGS"
}

morphe_patch() {
	local app="$1" options_key="$2" mode="$3" abi="${4:-}" out_name="${5:-}"
	local mpp_args="" mpp_file out
	local split_args="" force_flag=" --force" continue_flag=" --continue-on-error" auto_args=""
	local bundles=() log_tmp rc

	[[ "${MORPHE_STRICT:-0}" == "1" ]] && continue_flag=""
	[[ "${no_force:-0}" == "1" ]] && force_flag=""

	if [ -n "$abi" ]; then
		split_args=" --striplibs $abi"
		out="./release/${out_name:-$app-$abi$patch_suffix-$options_key}.apk"
		continue_flag=""
	else
		out="./release/${out_name:-$app$patch_suffix-$options_key}.apk"
	fi

	if [ "$mode" = "multi" ]; then
		for mpp_file in *.mpp; do
			[ -f "$mpp_file" ] || continue
			mpp_args+=" -p \"$mpp_file\""
			bundles+=("$mpp_file")
		done
	else
		mpp_file=$(ls ./*.mpp 2> /dev/null | head -n1)
		if [ -n "$mpp_file" ] && [ -f "$mpp_file" ]; then
			mpp_args=" -p \"$mpp_file\""
			bundles+=("$mpp_file")
		fi
	fi

	if [ -z "$mpp_args" ]; then
		red_log "[-] Error: No patch file (*.mpp) found in workspace!"
		return 1
	fi
	if ! ls morphe-desktop-*.jar 1>/dev/null 2>&1; then
		red_log "[-] Error: Morphe CLI jar (morphe-desktop-*.jar) not found in workspace!"
		return 1
	fi

	if [ -n "${keepPrefix:-}" ]; then
		auto_args=$(morphe_auto_exclude "$keepPrefix" "${bundles[@]}") || return 1
	fi

	log_tmp=$(mktemp)
	set -o pipefail
	eval java "-Xmx${MORPHE_HEAP:-4g}" -jar morphe-desktop-*.jar patch$mpp_args$excludePatches$includePatches$exclusivePatches$auto_args --options-file ./src/options/$options_key.json$split_args --keystore=./src/keystore/morphe.keystore$force_flag$continue_flag --out="$out" ./download/$app.apk 2>&1 | tee "$log_tmp"
	rc=$?
	set +o pipefail

	if grep -q "Applying 0 patches" "$log_tmp"; then
		red_log "[-] Error: Morphe applied 0 patches to $app! The input APK might be incompatible."
		rm -f "$log_tmp" "$out"
		return 1
	fi
	rm -f "$log_tmp"

	if [ "$rc" -ne 0 ] || [ ! -s "$out" ]; then
		rm -f "$out"
		return 1
	fi
	return 0
}

patch_with_mode() {
	local in_apk=$1 opt_name=$2 mode=$3 out_name=${4:-}
	green_log "[+] Patching $in_apk -> ${out_name:-$in_apk$patch_suffix-$opt_name}.apk:"
	if [ ! -f "./download/$in_apk.apk" ]; then
		red_log "[-] Not found $in_apk.apk"
		exit 1
	fi

	local patch_type
	patch_type=$(patch_format)
	if [ -z "$patch_type" ]; then
		red_log "[-] No patch bundle found (*.mpp)"
		exit 1
	fi

	echo "Patching with $patch_type"
	unset CI GITHUB_ACTION GITHUB_ACTIONS GITHUB_ACTOR GITHUB_ENV GITHUB_EVENT_NAME GITHUB_EVENT_PATH GITHUB_HEAD_REF GITHUB_JOB GITHUB_REF GITHUB_REPOSITORY GITHUB_RUN_ID GITHUB_RUN_NUMBER GITHUB_SHA GITHUB_WORKFLOW GITHUB_WORKSPACE RUN_ID RUN_NUMBER
	morphe_patch "$in_apk" "$opt_name" "$mode" "" "$out_name" || { red_log "[-] Morphe patch failed: $in_apk"; exit 1; }
	unset version
	unset lock_version
	unset no_force
	unset excludePatches
	unset includePatches
	unset keepPrefix
	unset exclusivePatches
	detected_versions=()
}

patch() {
	patch_with_mode "$1" "$2" single "${3:-}"
}

patch_multi() {
	patch_with_mode "$1" "$2" multi "${3:-}"
}

lspatch() {
	local in_apk=$1
	local mod_input=$2
	local out_name=$3
	local extra_flags=${4:-}
	green_log "[+] Patching $in_apk -> $out_name.apk:"
	if [ -f "./download/$in_apk.apk" ]; then
		local module
		if [[ "$mod_input" == *.apk ]]; then
			local -a matches=($mod_input)
			module="${matches[0]}"
		else
			module="$mod_input.apk"
		fi
		if [[ ! -f "$module" ]]; then
			red_log "[-] Module not found: $mod_input"
			return 1
		fi
		java -jar lspatch-*-release.jar ./download/$in_apk.apk -k ./src/keystore/lspatch-signing.p12 "morphe" "fiorenmas" "morphe" $extra_flags -m "$module" -o ./release/ || exit 1
		mv ./release/$in_apk-*-lspatched.apk ./release/$out_name.apk
		unset version
		unset lock_version
		detected_versions=()
	else
		red_log "[-] Not found $in_apk.apk"
		exit 1
	fi
}

npatch() {
	green_log "[+] Patching $1:"
	if [ -f "./download/$1.apk" ]; then
		local module
		if [[ "$2" == *.apk ]]; then
			local -a matches=($2)
			module="${matches[0]}"
		else
			module="$2.apk"
		fi
		if [[ ! -f "$module" ]]; then
			red_log "[-] Module not found: $2"
			return 1
		fi
		java -jar jar*.jar ./download/$1.apk -k ./src/keystore/fiorenmas.ks "fiorenmas" "morphe" "fiorenmas" ${4:-} -m "$module" -o ./release/ || exit 1
		mv ./release/$1-*-npatched.apk ./release/$1-$3.apk
		unset version
		unset lock_version
		detected_versions=()
	else
		red_log "[-] Not found $1.apk"
		exit 1
	fi
}

#################################################

split_editor() {
	if [[ -z "${3:-}" || -z "${4:-}" ]]; then
		green_log "[+] Merge splits apk to standalone apk"
		java -jar $APKEditor m -i "./download/$1" -o "./download/$1.apk" > /dev/null 2>&1
		return 0
	fi
	IFS=' ' read -r -a include_files <<< "$4"
	mkdir -p "./download/$2"
	for file in "./download/$1"/*.apk; do
		filename=$(basename "$file")
		basename_no_ext="${filename%.apk}"
		if [[ "$filename" == "base.apk" ]]; then
			cp -f "$file" "./download/$2/" > /dev/null 2>&1
			continue
		fi
		if [[ "$3" == "include" ]]; then
			if [[ " ${include_files[*]} " =~ " ${basename_no_ext} " ]]; then
				cp -f "$file" "./download/$2/" > /dev/null 2>&1
			fi
		elif [[ "$3" == "exclude" ]]; then
			if [[ ! " ${include_files[*]} " =~ " ${basename_no_ext} " ]]; then
				cp -f "$file" "./download/$2/" > /dev/null 2>&1
			fi
		fi
	done

	green_log "[+] Merge splits apk to standalone apk"
	java -jar $APKEditor m -i ./download/$2 -o ./download/$2.apk > /dev/null 2>&1
}

#################################################

archs=("arm64-v8a" "armeabi-v7a")
libs=("armeabi-v7a" "arm64-v8a")

# Remove unused architectures directly
apk_editor() {
	local apk="$1" keep="$2"; shift 2
	local dir="./download/$apk"
	rm -rf "$dir" && unzip -q "./download/$apk.apk" -d "$dir" || return 1
	for r in "$@"; do rm -rf "$dir/lib/$r"; done
	(cd "$dir" && zip -qr "../$apk-$keep.apk" .)
}

# Split architectures using Morphe CLI
split_arch() {
	if [ ! -f "./download/$1.apk" ]; then
		red_log "[-] Not found $1.apk"
		exit 1
	fi
	green_log "[+] Splitting $1 to ${archs[i]}:"
	morphe_patch "$1" "$2" single "${archs[i]}" || { red_log "[-] Morphe split failed: $1"; exit 1; }
}

#################################################
