#!/bin/bash

# Check github connection stable or not:
check_connection() {
	local auth_header=()
	[[ -n "$GITHUB_TOKEN" ]] && auth_header=(-H "Authorization: Bearer $GITHUB_TOKEN")
	if curl -fsSL "${auth_header[@]}" -H "User-Agent: apk-forge" "https://api.github.com/zen" > /dev/null 2>&1; then
		echo "internet_error=0" >> $GITHUB_OUTPUT
		echo -e "\e[32mGithub connection OK\e[0m"
	else
		echo "internet_error=1" >> $GITHUB_OUTPUT
		echo -e "\e[31mGithub connection not stable!\e[0m"
	fi
}
check_connection
