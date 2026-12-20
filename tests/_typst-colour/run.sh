#!/usr/bin/env bash
# Render the fixtures to Typst PDF on a dark page and check the colour of the
# icon pixels: an icon follows the text colour (`text.fill`) in body text,
# headings and links, and an explicit `color` option wins.
# Run from any directory: bash tests/_typst-colour/run.sh
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")"
rsync -a --delete ../../_extensions/ _extensions/
QUARTO_SCHEMA_STRICT=1 quarto render . --quiet

failures=0
# count <name> <fx test>: pixels of the top of the first page that pass the
# test, which leaves out the page number. Channels run from 0 to 1.
count() {
	pdftoppm -r 100 -png -singlefile "_site/$1.pdf" "_site/$1"
	magick "_site/$1.png" -crop 100%x70%+0+0 +repage \
		-fx "($2) ? 1 : 0" -format '%[fx:mean*w*h]' info:
}
check() {
	local name=$1 test=$2 n
	n=$(count "${name}" "${test}")
	n=${n%.*}
	if [ "${n}" -lt 200 ]; then
		echo "FAIL ${name}: only ${n} pixel(s) that match ${test}; the icon does not follow the text colour" >&2
		failures=$((failures + 1))
	else
		echo "ok   ${name} (${n} pixels that match ${test})"
	fi
}

check body 'r>0.7&&g>0.5&&b<0.3'
check heading 'r>0.7&&g>0.5&&b<0.3'
check link 'r>0.7&&g>0.5&&b<0.3'
check explicit 'r>0.7&&g<0.3&&b<0.3'

if [ "${failures}" -gt 0 ]; then
	exit 1
fi
