#!/usr/bin/env bash
# Render the fixtures and check the `enabled` switch of the iconify shortcodes.
# Run from any directory: bash tests/_enabled/run.sh
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")"
rsync -a --delete ../../_extensions/ _extensions/
QUARTO_SCHEMA_STRICT=1 quarto render . --quiet

failures=0
check() {
	local file=$1 expected=$2 count
	count=$({ grep -o '<iconify-icon' "_site/${file}.html" || true; } | wc -l | tr -d ' ')
	if [ "${count}" != "${expected}" ]; then
		echo "FAIL ${file}: expected ${expected} icon(s), found ${count}" >&2
		failures=$((failures + 1))
	else
		echo "ok   ${file}"
	fi
}

check enabled-block 2
check enabled-inline 2
check disabled-block 0
check disabled-inline 0

# A disabled call leaves no placeholder and no empty paragraph.
for file in disabled-block disabled-inline; do
	if grep -q '?iconify\|?quarto' "_site/${file}.html"; then
		echo "FAIL ${file}: shortcode placeholder left behind" >&2
		failures=$((failures + 1))
	fi
	if grep -q '<p></p>' "_site/${file}.html"; then
		echo "FAIL ${file}: empty paragraph left behind" >&2
		failures=$((failures + 1))
	fi
done

exit "${failures}"
