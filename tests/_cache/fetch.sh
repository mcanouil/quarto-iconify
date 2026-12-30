#!/usr/bin/env bash
# Check the download of an icon for Typst output: a failed download is tried
# once for each render and gives one warning, and `curl` gets a time limit and
# the address as one argument.
# The test works in a temporary folder and uses no network.
# Run from any directory: bash tests/_cache/fetch.sh
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "${work}"' EXIT
cp -R "${root}/_extensions" "${work}/_extensions"
mkdir -p "${work}/bin"

# A `curl` that records its arguments and fails, and a proxy that refuses every
# connection, so that Pandoc cannot fetch the icon either.
cat >"${work}/bin/curl" <<'STUB'
#!/bin/sh
echo "$*" >>"${CURL_LOG}"
exit 28
STUB
chmod +x "${work}/bin/curl"
export PATH="${work}/bin:${PATH}"
export CURL_LOG="${work}/curl.log"
export http_proxy=http://127.0.0.1:9 https_proxy=http://127.0.0.1:9
export HTTP_PROXY=http://127.0.0.1:9 HTTPS_PROXY=http://127.0.0.1:9
: >"${CURL_LOG}"

printf 'project:\n  type: default\n' >"${work}/_quarto.yml"
{
	printf -- '---\nformat: typst\n---\n\n'
	for _ in $(seq 50); do
		printf '{{< iconify mdi:home fallback="none" >}}\n\n'
	done
	printf '{{< iconify mdi:account >}}\n'
} >"${work}/index.qmd"

(cd "${work}" && quarto render index.qmd) >"${work}/render.log" 2>&1 || {
	cat "${work}/render.log" >&2
	exit 1
}

failures=0
check() {
	local label=$1 expected=$2 actual=$3
	if [ "${actual}" -eq "${expected}" ]; then
		echo "ok   ${label}"
	else
		echo "FAIL ${label}: ${actual}, expected ${expected}" >&2
		failures=$((failures + 1))
	fi
}
count() { grep -cE -- "$1" "$2" || true; }
# Quarto 2 repeats the message of a warning under the source line, so match only
# the first line of each warning.
warning='^(\(W\)|Warning: \[Q-11-1\]) \[iconify\] Could not retrieve icon'

check 'one curl call for 50 uses of one icon' 1 "$(count '/mdi/home\.svg' "${CURL_LOG}")"
check 'one warning for that icon' 1 "$(count "${warning} \"mdi:home\"" "${work}/render.log")"
check 'one curl call for the other icon' 1 "$(count '/mdi/account\.svg' "${CURL_LOG}")"
check 'one warning for the other icon' 1 "$(count "${warning} \"mdi:account\"" "${work}/render.log")"
check 'a time limit, then the address alone' 2 \
	"$(count '--max-time [0-9]* -- https://api\.iconify\.design/mdi/[a-z]*\.svg$' "${CURL_LOG}")"

[ "${failures}" -eq 0 ]
