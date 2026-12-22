#!/bin/bash

mkdir ./release ./download

#Setup pup for download apk files
wget -q -O ./pup.zip https://github.com/ericchiang/pup/releases/download/v0.4.0/pup_v0.4.0_linux_amd64.zip
unzip "./pup.zip" -d "./" > /dev/null 2>&1
pup="./pup"
#Setup APKEditor for install combine split apks
wget -q -O ./APKEditor.jar https://github.com/REAndroid/APKEditor/releases/download/V1.4.9/APKEditor-1.4.9.jar
APKEditor="./APKEditor.jar"
#Find lastest user_agent
user_agent=$(wget -qO- https://www.whatismybrowser.com/guides/the-latest-user-agent/firefox | tr '\n' ' ' | sed 's#</tr>#\n#g' | grep 'Firefox (Standard)' | sed -n 's/.*<span class="code">\([^<]*Android[^<]*\)<\/span>.*/\1/p') \
|| user_agent=
[ -z "$user_agent" ] && {
  user_agent='Mozilla/5.0 (Android 16; Mobile; rv:146.0) Gecko/146.0 Firefox/146.0'
  echo "[-] Can't found lastest user-agent"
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

# Download Github assets requirement:
dl_gh() {
  local repo=$1
  local owner=$2
  local tag=${3:-latest}
  local auth_header=()
  [[ -n "$GITHUB_TOKEN" ]] && auth_header=(--header "Authorization: Bearer $GITHUB_TOKEN")
  local ua_header=(--header "User-Agent: apk-forge")
  local dl_count=0

  if [ "$tag" == "prerelease" ]; then
    local releases api_url
    api_url="https://api.github.com/repos/$owner/$repo/releases"
    releases=$(wget -qO- "${auth_header[@]}" "${ua_header[@]}" "$api_url")
    if [[ -z "$releases" ]] || echo "$releases" | jq -e 'has("message")' >/dev/null 2>&1; then
      local err_msg
      err_msg=$(echo "$releases" | jq -r '.message // "Empty response"' 2>/dev/null)
      red_log "[-] GitHub API error for $owner/$repo ($tag): $err_msg"
      return 1
    fi

    local target_release
    target_release=$(echo "$releases" | jq -r '[.[] | select(.prerelease == true)][0]')
    [[ "$target_release" == "null" || -z "$target_release" ]] && target_release=$(echo "$releases" | jq -r '.[0]')

    while read -r url names; do
      [[ -z "$url" || "$url" == "null" ]] && continue
      if [[ $url != *.asc ]]; then
        green_log "[+] Downloading $names from $owner"
        if wget -nv -O "$names" "$url" && [ -s "$names" ]; then
          ((dl_count++))
        else
          rm -f "$names"
        fi
      fi
    done < <(echo "$target_release" | jq -r '.assets[]? | "\(.browser_download_url) \(.name)"')
  else
    local tag_path
    if [[ "$tag" == "latest" ]]; then
      tag_path="latest"
    else
      tag_path="tags/$tag"
    fi
    local api_url="https://api.github.com/repos/$owner/$repo/releases/$tag_path"
    local release_json
    release_json=$(wget -qO- "${auth_header[@]}" "${ua_header[@]}" "$api_url")
    if [[ -z "$release_json" ]] || echo "$release_json" | jq -e 'has("message")' >/dev/null 2>&1; then
      local err_msg
      err_msg=$(echo "$release_json" | jq -r '.message // "Empty response"' 2>/dev/null)
      red_log "[-] GitHub API error for $owner/$repo ($tag): $err_msg"
      return 1
    fi

    while read -r url names; do
      [[ -z "$url" || "$url" == "null" ]] && continue
      if [[ $url != *.asc ]]; then
        if [[ "$tag" == "latest" && "$names" == *dev* ]]; then
          continue
        fi
        green_log "[+] Downloading $names from $owner"
        if wget -nv -O "$names" "$url" && [ -s "$names" ]; then
          ((dl_count++))
        else
          rm -f "$names"
        fi
      fi
    done < <(echo "$release_json" | jq -r '.assets[]? | "\(.browser_download_url) \(.name)"')
  fi

  if [[ $dl_count -eq 0 ]]; then
    red_log "[-] Failed to download any assets for $owner/$repo ($tag)"
    return 1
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

  local tag_name
  tag_name=$(echo "$release" | jq -r '.tag_name')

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
	excludeLinesFound=false
	includeLinesFound=false

	local patchDir="src/patches/$1"
	local patch_name line1 line2

	sed -i 's/\r$//' "$patchDir/include-patches"
	sed -i 's/\r$//' "$patchDir/exclude-patches"

	while IFS= read -r line1 || [[ -n "$line1" ]]; do
		[[ -z "$line1" ]] && continue
		excludePatches+=" -d \"$line1\""
		excludeLinesFound=true
	done < "$patchDir/exclude-patches"

	while IFS= read -r line2 || [[ -n "$line2" ]]; do
		[[ -z "$line2" ]] && continue
		patch_name="${line2%%|*}"
		includePatches+=" -e \"$patch_name\""
		includeLinesFound=true
	done < "$patchDir/include-patches"

	if [ "$excludeLinesFound" = false ]; then
		excludePatches=""
	fi
	if [ "$includeLinesFound" = false ]; then
		includePatches=""
	fi

	export excludePatches
	export includePatches
}

#################################################

_req() {
    local cookie_args=()
    [[ -n "$FS_COOKIES" ]] && cookie_args=(--header "Cookie: $FS_COOKIES")
    if [ "$2" = "-" ]; then
        wget -nv -O "$2" --header="User-Agent: $user_agent" --header="Content-Type: application/octet-stream" --header="Accept-Language: en-US,en;q=0.9" --header="Connection: keep-alive" --header="Upgrade-Insecure-Requests: 1" --header="Cache-Control: max-age=0" --header="Accept: text/html,application/xhtml+xml,application/xml;q=0.9,image/webp,image/apng,*/*;q=0.8" "${cookie_args[@]}" --keep-session-cookies --timeout=30 "$1" || rm -f "$2"
    else
        wget -nv -O "./download/$2" --header="User-Agent: $user_agent" --header="Content-Type: application/octet-stream" --header="Accept-Language: en-US,en;q=0.9" --header="Connection: keep-alive" --header="Upgrade-Insecure-Requests: 1" --header="Cache-Control: max-age=0" --header="Accept: text/html,application/xhtml+xml,application/xml;q=0.9,image/webp,image/apng,*/*;q=0.8" "${cookie_args[@]}" --keep-session-cookies --timeout=30 "$1" || rm -f "./download/$2"
    fi
}
req() {
    _req "$1" "$2"
}

detect_version() {
	if [ -z "$version" ] && [ "$lock_version" != "1" ]; then
	  local jar_prefix="morphe-desktop-" patch_glob="*.mpp"

	  if [[ $(ls "${jar_prefix}"*.jar 2>/dev/null) =~ ${jar_prefix}([0-9]+) ]]; then
	    list_patches_flags="list-patches --with-packages --with-versions --with-options --patches"
	    local all_compat
	    all_compat=$(java -jar "${jar_prefix}"*.jar $list_patches_flags $patch_glob 2>/dev/null | awk -v pkg="$1" '
		  BEGIN { found = 0; printing = 0 }
		  /^(INFO: )?Index:/ { found = 0; printing = 0 }
		  /Package name: / { found = ($3 == pkg); printing = 0 }
		  /Compatible versions:/ { if (found) printing = 1; next }
		  /Version codes:|Options:/ { printing = 0; next }
		  printing && $1 ~ /^[0-9]+\./ {
		    sub(/:$/, "", $1)
		    print $1
		  }
		' | sort -u -V -r)
	    if [[ -n "$all_compat" ]]; then
	      detected_versions=()
	      while IFS= read -r v_line; do
	        [[ -n "$v_line" ]] && detected_versions+=("$v_line")
	      done <<< "$all_compat"
	      version="${detected_versions[0]}"
	    fi
	  fi
	fi
}

_fs_get() {
	local url=$1
	local max_retries=3
	local attempt
	local payload
	payload=$(jq -nc --arg url "$url" '{"cmd":"request.get","url":$url,"maxTimeout":60000}')
	local conn_failures=0
	for attempt in $(seq 1 $max_retries); do
		local response curl_rc=0
		response=$(curl -s --max-time 90 -X POST 'http://localhost:8191/v1' \
			-H 'Content-Type: application/json' \
			-d "$payload") || curl_rc=$?
		if [[ $curl_rc -ne 0 || -z "$response" ]]; then
			((conn_failures++))
			yellow_log "[!] FlareSolverr attempt $attempt/$max_retries connection error (rc=$curl_rc): $url"
			sleep 5
			continue
		fi
		local status
		status=$(echo "$response" | jq -r '.status // empty' 2>/dev/null)
		if [[ "$status" == "ok" ]]; then
			html=$(echo "$response" | jq -r '.solution.response // empty')
			export FS_COOKIES
			FS_COOKIES=$(echo "$response" | jq -r '[.solution.cookies[] | .name + "=" + .value] | join("; ")')
			user_agent=$(echo "$response" | jq -r '.solution.userAgent // empty')
			return 0
		fi
		local err_msg
		err_msg=$(echo "$response" | jq -r '.message // "unknown error"' 2>/dev/null)
		yellow_log "[!] FlareSolverr attempt $attempt/$max_retries failed ($err_msg): $url"
		sleep 5
	done
	red_log "[-] FlareSolverr failed after $max_retries attempts: $url"
	[[ $conn_failures -eq $max_retries ]] && return 2
	return 1
}

_cfb_get() {
	local url=$1
	local max_retries=3
	local attempt

	for attempt in $(seq 1 $max_retries); do
		local response_file
		rm -f /tmp/cfb_response_headers.txt
		response_file=$(mktemp)
		local http_code
		http_code=$(curl -s -o "$response_file" -w '%{http_code}' \
			-D /tmp/cfb_response_headers.txt \
			-G --data-urlencode "url=$url" \
			--max-time 120 \
			"http://localhost:8000/html")
		if [[ "$http_code" == "200" ]]; then
			html=$(cat "$response_file")
			if [[ -n "$html" ]]; then
				export FS_COOKIES
				FS_COOKIES=$(grep -i '^x-cf-bypasser-cookies:' /tmp/cfb_response_headers.txt 2>/dev/null | cut -d':' -f2- | xargs)
				local cfb_ua
				cfb_ua=$(grep -i '^x-cf-bypasser-user-agent:' /tmp/cfb_response_headers.txt 2>/dev/null | cut -d':' -f2- | xargs)
				[[ -n "$cfb_ua" ]] && user_agent="$cfb_ua"
				rm -f "$response_file" /tmp/cfb_response_headers.txt
				return 0
			fi
		else
			yellow_log "[!] CFB attempt $attempt/$max_retries: HTTP $http_code: $url"
		fi
		rm -f "$response_file" /tmp/cfb_response_headers.txt
		[[ $attempt -lt $max_retries ]] && sleep 3
	done
	return 1
}

_FFS_FAILED=0

_cf_get() {
	if [[ "$_FFS_FAILED" -eq 0 ]]; then
		local fs_rc=0
		_fs_get "$@" && return 0 || fs_rc=$?
		if [[ $fs_rc -eq 2 ]]; then
			yellow_log "[!] FlareSolverr unreachable, switching to CFB for remaining requests"
			_FFS_FAILED=1
		else
			yellow_log "[!] FlareSolverr failed for this request, falling back to CFB"
		fi
	fi
	_cfb_get "$@"
}

get_apk() {
	local pkg_name=$1 apk_name=$2
	local pkg_type=${3:-apk} arch=${4:-} dpi=${5:-} minver=${6:-}
	local allow_near_version=${near_version:-0}
	unset near_version
	local base_url="https://www.apkmirror.com"
	local html=""

	local apps_json="./src/build/helper/apps.json"
	local list_url
	local example_urls=()
	list_url=$(jq -r --arg pkg "$pkg_name" '.apkmirror[$pkg].list_url // empty' "$apps_json")
	while IFS= read -r example_url; do
		[[ -n "$example_url" && "$example_url" != "null" ]] && example_urls+=("$example_url")
	done < <(jq -r --arg pkg "$pkg_name" '.apkmirror[$pkg] | [.example_url, .example_url2, .example_url3] | map(select(. != null and . != "")) | .[]' "$apps_json")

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

	detect_version "$pkg_name"
	version=$(printf '%s\n' "$version" "$prefer_version" | sort -V | tail -n1)
	unset prefer_version
	export version

	green_log "[+] Detected version: ${version:-latest} [$pkg_name]"
	green_log "[+] Downloading $apk_name (type=$pkg_type arch=${arch:-any} dpi=$dpi)"

	local is_beta_pkg=0
	[[ "$pkg_name" == *"beta"* ]] && is_beta_pkg=1

	local version_candidates=()
	if [[ ${#detected_versions[@]} -gt 0 ]]; then
		version_candidates=("${detected_versions[@]}")
	elif [[ -n "$version" ]]; then
		version_candidates=("$version")
	fi

	local version_href=""
	local first_candidate_href=""
	local first_candidate_html=""
	local first_candidate_ver=""

	if [[ ${#example_urls[@]} -gt 0 && ${#version_candidates[@]} -gt 0 ]]; then
		local cand_ver example_url test_href slug_ver target_ver
		for cand_ver in "${version_candidates[@]}"; do
			for example_url in "${example_urls[@]}"; do
				test_href="${example_url#$base_url}"
				slug_ver=$(echo "$test_href" | grep -oP '\d+(-\d+)+' | tail -1)
				target_ver=$(echo "$cand_ver" | tr '.' '-' | grep -oP '\d+(-\d+)+')
				if [[ -n "$slug_ver" ]]; then
					test_href="${test_href/$slug_ver/$target_ver}"
				fi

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
						green_log "[+] Selected stable version: $cand_ver"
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

		if [[ "$pkg_name" == *"beta"* ]]; then
			version_href=$(echo "$html" | $pup '#primary h5.appRowTitle a.fontBlack json{}' | \
				jq -r '.[] | select(.text | test("(?i)alpha") | not) | .href' | head -1)
		else
			version_href=$(echo "$html" | $pup '#primary h5.appRowTitle a.fontBlack json{}' | \
				jq -r '.[] | select(.text | test("(?i)beta|alpha") | not) | .href' | head -1)
		fi
		[[ -z "$version_href" ]] && \
			version_href=$(echo "$html" | $pup '#primary h5.appRowTitle a.fontBlack attr{href}' | head -1)

		if [[ -z "$version_href" ]]; then
			red_log "[-] Could not find release on APKMirror"
			return 1
		fi

		if [[ -n "$version" ]]; then
			local slug_ver
			slug_ver=$(echo "$version_href" | grep -oP '\d+(-\d+)+' | tail -1)
			local target_ver
			target_ver=$(echo "$version" | tr '.' '-' | grep -oP '\d+(-\d+)+')
			if [[ -n "$slug_ver" ]]; then
				version_href="${version_href/$slug_ver/$target_ver}"
			fi
		fi

		echo "$base_url$version_href"

		_cf_get "$base_url$version_href" || return 1
	fi

	if [[ "$html" == *"Page Not Found"* ]] || [[ "$html" == *"404 Whoops"* ]]; then
		yellow_log "[!] Version page not found, searching uploads pages..."
		local target_ver_dot="$version"
		local near_version_href="" near_version_value=""
		version_href=""
		for page_num in $(seq 1 10); do
			local page_url="$list_url"
			if [[ $page_num -gt 1 ]]; then
				page_url="${list_url%%\?*}/page/$page_num/?${list_url#*\?}"
			fi
			_cf_get "$page_url" || return 1
			if [[ -n "$target_ver_dot" ]]; then
				version_href=$(echo "$html" | $pup '#primary h5.appRowTitle a.fontBlack json{}' | \
					jq -r --arg v "$target_ver_dot" '.[] | select(.text | contains($v)) | .href' | head -1)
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
					done < <(echo "$html" | $pup '#primary h5.appRowTitle a.fontBlack json{}' | \
						jq -r '.[] | select(.text | test("(?i)beta|alpha") | not) | [.text, .href] | @tsv')
				fi
			else
				version_href=$(echo "$html" | $pup '#primary h5.appRowTitle a.fontBlack json{}' | \
					jq -r '.[] | select(.text | test("(?i)beta|alpha") | not) | .href' | head -1)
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
			red_log "[-] Could not find version on APKMirror"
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
		[[ -n "$minver" ]] && filtered_rows=$(echo "$filtered_rows" | grep -i "$minver")

		if [[ -n "$arch" ]]; then
			local arch_filtered
			arch_filtered=$(echo "$filtered_rows" | grep -i "$arch")
			if [[ -z "$arch_filtered" ]]; then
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
		if [[ -n "$direct_apk_href" && -z "$arch" && -z "$dpi" && -z "$minver" ]]; then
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

	local dl_url=""
	local dl_success=false

	for dl_attempt in 1 2 3; do
		if [[ $dl_attempt -gt 1 ]]; then
			yellow_log "[!] Download attempt $dl_attempt/3: Refreshing download token..."
			sleep 3
		fi

		_cf_get "$base_url$dl_btn_href" || continue

		local final_href
		final_href=$(echo "$html" | $pup 'a#download-link attr{href}' | head -1)
		[[ -z "$final_href" ]] && \
			final_href=$(echo "$html" | grep -oP 'id="download-link"[^>]*href="\K[^"]+' | head -1)

		if [[ -z "$final_href" ]]; then
			yellow_log "[-] Could not find final download link on attempt $dl_attempt"
			continue
		fi
		final_href=$(echo "$final_href" | sed 's/&amp;/\&/g')

		if [[ "$final_href" == http* ]]; then
			dl_url="$final_href"
		else
			dl_url="$base_url$final_href"
		fi

		echo "$dl_url"
		local cookie_args=()
		[[ -n "$FS_COOKIES" ]] && cookie_args=(--header "Cookie: $FS_COOKIES")

		# Attempt 1: curl with complete browser headers
		curl -fsSL \
			-A "$user_agent" \
			-e "$base_url$dl_btn_href" \
			"${cookie_args[@]}" \
			-H "Accept: text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,image/webp,*/*;q=0.8" \
			-H "Accept-Language: en-US,en;q=0.9" \
			-H "Sec-Fetch-Dest: document" \
			-H "Sec-Fetch-Mode: navigate" \
			-H "Sec-Fetch-Site: same-origin" \
			-H "Upgrade-Insecure-Requests: 1" \
			--connect-timeout 30 \
			--max-time 300 \
			-o "./download/$base_apk" \
			"$dl_url" || rm -f "./download/$base_apk"

		# Attempt 2: fallback to wget if curl failed or produced empty file
		if [[ ! -s "./download/$base_apk" ]]; then
			rm -f "./download/$base_apk"
			wget -nv -O "./download/$base_apk" \
				--header="User-Agent: $user_agent" \
				--referer="$base_url$dl_btn_href" \
				"${cookie_args[@]}" \
				--timeout=120 \
				"$dl_url" || rm -f "./download/$base_apk"
		fi

		if [[ -s "./download/$base_apk" ]]; then
			dl_success=true
			break
		fi
	done

	if [[ "$dl_success" == true ]]; then
		green_log "[+] Successfully downloaded $apk_name"
	else
		rm -f "./download/$base_apk"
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

	detect_version "$pkg_name"
	version=$(printf '%s\n' "$version" "$prefer_version" | sort -V | tail -n1)
	unset prefer_version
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

	local cookie_args=()
	[[ -n "$FS_COOKIES" ]] && cookie_args=(--header "Cookie: $FS_COOKIES")
	wget -nv -O "./download/$base_apk" \
		--header="User-Agent: $user_agent" \
		--referer="$dl_page_url" \
		"${cookie_args[@]}" \
		--timeout=120 \
		"$download_url"

	if [[ -f "./download/$base_apk" ]]; then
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
# Required secret in github setting TDL_BACKUP base64 backup file from https://docs.iyear.me/tdl/more/cli/tdl_backup/
# You must login your telegram (recommend use clone account) before backup https://docs.iyear.me/tdl/getting-started/quick-start/#login
telegram_dl() {
	local chat_id="$1" num_posts="$2" file_pattern="$3" out_name="$4"

	if [[ ! -f "./tdl" ]]; then
		green_log "[+] Downloading tdl from iyear"
		local auth_header=()
		[[ -n "$GITHUB_TOKEN" ]] && auth_header=(--header "Authorization: Bearer $GITHUB_TOKEN")
		local tdl_url
		tdl_url=$(wget -qO- "${auth_header[@]}" --header "User-Agent: apk-forge" "https://api.github.com/repos/iyear/tdl/releases/latest" \
			| jq -r '.assets[] | select(.name | test("Linux_64bit\\.tar\\.gz$")) | .browser_download_url')
		wget -nv -O ./tdl.tar.gz "$tdl_url"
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

# Patching apps with CLI:
patch() {
	local in_apk=$1
	local opt_name=$2
	local out_name=${3:-"$1-$2"}
	green_log "[+] Patching $in_apk -> $out_name.apk:"
	if [ -f "./download/$in_apk.apk" ]; then
		echo "Patching with Morphe"
		unset CI GITHUB_ACTION GITHUB_ACTIONS GITHUB_ACTOR GITHUB_ENV GITHUB_EVENT_NAME GITHUB_EVENT_PATH GITHUB_HEAD_REF GITHUB_JOB GITHUB_REF GITHUB_REPOSITORY GITHUB_RUN_ID GITHUB_RUN_NUMBER GITHUB_SHA GITHUB_WORKFLOW GITHUB_WORKSPACE RUN_ID RUN_NUMBER
		local mpp_args=""
		for mpp_file in *.mpp; do
			[ -f "$mpp_file" ] || continue
			mpp_args="$mpp_args -p \"$mpp_file\""
		done
		if [ -z "$mpp_args" ]; then
			red_log "[-] Error: No patch file (*.mpp) found in workspace!"
			exit 1
		fi
		if ! ls morphe-desktop-*.jar 1>/dev/null 2>&1; then
			red_log "[-] Error: Morphe CLI jar (morphe-desktop-*.jar) not found in workspace!"
			exit 1
		fi
		local force_flag="--force"
		[[ "$no_force" == "1" ]] && force_flag=""
		local log_tmp
		log_tmp=$(mktemp)
		eval java -Xmx4g -jar morphe-desktop-*.jar patch $mpp_args --options-file ./src/options/$opt_name.json --out=./release/$out_name.apk$excludePatches$includePatches --keystore=./src/keystore/morphe.keystore $force_flag --continue-on-error ./download/$in_apk.apk 2>&1 | tee "$log_tmp"
		if grep -q "Applying 0 patches" "$log_tmp"; then
			red_log "[-] Error: Morphe applied 0 patches to $in_apk! The input APK might be the wrong package or incompatible."
			rm -f "$log_tmp" "./release/$out_name.apk"
			exit 1
		fi
		rm -f "$log_tmp"
		unset version
		unset lock_version
		unset no_force
		unset excludePatches
		unset includePatches
		if [ ! -s "./release/$out_name.apk" ]; then
			red_log "[-] Failed to patch $out_name.apk"
			exit 1
		fi
	else
		red_log "[-] Not found $in_apk.apk"
		exit 1
	fi
}

patch_multi() {
	local in_apk=$1
	local opt_name=$2
	local out_name=${3:-"$1-$2"}
	green_log "[+] Patching $in_apk -> $out_name.apk:"
	if [ -f "./download/$in_apk.apk" ]; then
		echo "Patching with Morphe"
		local mpp_args=""
		for mpp_file in *.mpp; do
			[ -f "$mpp_file" ] || continue
			mpp_args="$mpp_args -p \"$mpp_file\"$excludePatches$includePatches"
		done
		local log_tmp
		log_tmp=$(mktemp)
		eval java -Xmx4g -jar morphe-desktop-*.jar patch $mpp_args --options-file ./src/options/$opt_name.json --out=./release/$out_name.apk --keystore=./src/keystore/morphe.keystore --force --continue-on-error ./download/$in_apk.apk 2>&1 | tee "$log_tmp"
		if grep -q "Applying 0 patches" "$log_tmp"; then
			red_log "[-] Error: Morphe applied 0 patches to $in_apk! The input APK might be the wrong package or incompatible."
			rm -f "$log_tmp" "./release/$out_name.apk"
			exit 1
		fi
		rm -f "$log_tmp"
  		unset version
		unset lock_version
		unset excludePatches
		unset includePatches
		if [ ! -s "./release/$out_name.apk" ]; then
			red_log "[-] Failed to patch $out_name.apk"
			exit 1
		fi
	else
		red_log "[-] Not found $in_apk.apk"
		exit 1
	fi
}


lspatch() {
	local in_apk=$1
	local mod_input=$2
	local out_name=$3
	local extra_flags=$4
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
		java -jar lspatch-*-release.jar ./download/$in_apk.apk -k ./src/keystore/lspatch-signing.p12 "morphe" "fiorenmas" "morphe" $extra_flags -m "$module" -o ./release/
		mv ./release/$in_apk-*-lspatched.apk ./release/$out_name.apk
		unset version
		unset lock_version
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
		java -jar jar*.jar ./download/$1.apk -k ./src/keystore/fiorenmas.ks "fiorenmas" "morphe" "fiorenmas" $4 -m "$module" -o ./release/
		mv ./release/$1-*-npatched.apk ./release/$1-$3.apk
		unset version
		unset lock_version
	else
		red_log "[-] Not found $1.apk"
		exit 1
	fi
}
#################################################

split_editor() {
    if [[ -z "$3" || -z "$4" ]]; then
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

# Split architectures using Morphe cli
split_arch() {
	green_log "[+] Splitting $1 to ${archs[i]}:"
	if [ -f "./download/$1.apk" ]; then
		eval java -Xmx4g -jar morphe-desktop-*.jar patch \
		-p *.mpp $excludePatches$includePatches --options-file ./src/options/$2.json \
		--striplibs ${archs[i]} \
		--keystore=./src/keystore/morphe.keystore --force \
		--out=./release/$1-${archs[i]}-$2.apk \
		./download/$1.apk
	else
		red_log "[-] Not found $1.apk"
		exit 1
	fi
}

#################################################
