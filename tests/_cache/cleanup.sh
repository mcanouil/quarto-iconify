#!/usr/bin/env bash
# Check that the Typst SVG cache cleanup removes only the files that the
# extension wrote, and that each such file has a `.used` stamp.
# The test works in a temporary folder and uses no network.
# Run from any directory: bash tests/_cache/cleanup.sh
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "${work}"' EXIT
cp -R "${root}/_extensions" "${work}/_extensions"
mkdir -p "${work}/bin" "${work}/icons"

# A `curl` that always gives one SVG, and a proxy that refuses every
# connection, so that Pandoc cannot fetch the icon before `curl` does.
cat >"${work}/bin/curl" <<'STUB'
#!/bin/sh
echo '<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16"></svg>'
printf '\n200 '
STUB
chmod +x "${work}/bin/curl"
export PATH="${work}/bin:${PATH}"
export http_proxy=http://127.0.0.1:9 https_proxy=http://127.0.0.1:9
export HTTP_PROXY=http://127.0.0.1:9 HTTPS_PROXY=http://127.0.0.1:9

printf 'project:\n  type: default\n' >"${work}/_quarto.yml"
cat >"${work}/index.qmd" <<'QMD'
---
format: typst
extensions:
  iconify:
    typst-cache: icons
    typst-cache-max-entries: 1
---

{{< iconify mdi:home >}}
QMD

svg='<svg xmlns="http://www.w3.org/2000/svg"/>'
# Files of the author: no stamp.
echo "${svg}" >"${work}/icons/logo.svg"
echo "${svg}" >"${work}/icons/logo-0123abcd.svg"
# A file of the author that an earlier version stamped.
echo "${svg}" >"${work}/icons/banner.svg"
echo 1000 >"${work}/icons/banner.svg.used"
# An entry that nothing used for longer than the age limit.
echo "${svg}" >"${work}/icons/mdi-old-0123abcd.svg"
echo 1000 >"${work}/icons/mdi-old-0123abcd.svg.used"

render() { (cd "${work}" && quarto render index.qmd --quiet); }

failures=0
check() {
	local label=$1
	shift
	if "$@"; then
		echo "ok   ${label}"
	else
		echo "FAIL ${label}" >&2
		failures=$((failures + 1))
	fi
}
absent() { [ ! -e "$1" ]; }

render
# The second render uses the cached icon.
render

check 'keeps a file of the author' test -e "${work}/icons/logo.svg"
check 'does not stamp a file of the author' absent "${work}/icons/logo.svg.used"
check 'keeps a file of the author named like an entry' test -e "${work}/icons/logo-0123abcd.svg"
check 'does not stamp it' absent "${work}/icons/logo-0123abcd.svg.used"
check 'keeps a file of the author stamped earlier' test -e "${work}/icons/banner.svg"
check 'removes an old entry' absent "${work}/icons/mdi-old-0123abcd.svg"
check 'removes the stamp of an old entry' absent "${work}/icons/mdi-old-0123abcd.svg.used"
entry=$(find "${work}/icons" -name 'mdi-home-*.svg')
check 'writes the entry, not counting the files of the author' test -n "${entry}"
check 'stamps the entry' test -e "${entry}.used"

# A committed entry comes with no stamp: it is used, and not stamped.
rm -f "${entry}.used"
render
check 'does not stamp an entry that has no stamp' absent "${entry}.used"

# An interrupted render must not leave an entry without its stamp.
check 'stamps an entry before it writes it' \
	quarto pandoc lua "${root}/tests/_cache/interrupted.lua" "${root}" "${work}/lua"

[ "${failures}" -eq 0 ]
