#!/usr/bin/env bash
#
# Documentation Sample Render
# Renders the sample project and checks it against docs/shashin.yml.
#
# @license MIT License
# @copyright 2026 Mickaël CANOUIL
# @author Mickaël CANOUIL
#
# _samples/ is a Quarto project of its own, with only the extension under test
# in its _extensions/. capture.sh runs this script, then captures the shots
# that docs/shashin.yml lists. The site render never runs it.
#
# The checks fail with the file or the shot named:
# - every `source` of docs/shashin.yml exists after the render;
# - no rendered sample HTML contains "atelier", the site theme;
# - every shot named *-dark has a sibling *-light, and its sample sets a dark
#   theme, so the two shots differ;
# - every page shows only known shots, and every shot is shown by a page.
#

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DOCS_DIR="$(dirname "${SCRIPT_DIR}")"
SAMPLES_DIR="${DOCS_DIR}/_samples"
MANIFEST="${DOCS_DIR}/shashin.yml"
GALLERY_DIR="${DOCS_DIR}/assets/gallery"
# The theme of the website, which no sample may pick up.
SITE_THEME="${SITE_THEME:-atelier}"

log() {
	printf '[render-samples] %s\n' "$*" >&2
}

if [[ -x "${SCRIPT_DIR}/sync-extension.sh" ]] &&
	! compgen -G "${SAMPLES_DIR}/_extensions/local/*/_extension.yml" >/dev/null; then
	log "No extension copy under docs/_samples/_extensions/local/; run docs/_scripts/sync-extension.sh first."
	exit 1
fi

rm -rf "${SAMPLES_DIR}/_output"
quarto render "${SAMPLES_DIR}"

errors=0

# One line per shot: name, source, kind.
shots="$(awk '
	function flush() { if (name != "") printf "%s\t%s\t%s\n", name, source, kind }
	/^ *- name: / { flush(); name = $3; source = ""; kind = ""; next }
	/^ *source: / { source = $2 }
	/^ *kind: / { kind = $2 }
	END { flush() }
' "${MANIFEST}")"

while IFS=$'\t' read -r name source kind; do
	if [[ ! -f "${SAMPLES_DIR}/${source}" ]]; then
		log "${name}: the render has no ${kind} file ${source}; add the format to the sample or correct docs/shashin.yml."
		errors=1
	fi
done <<<"${shots}"

while IFS= read -r html; do
	[[ -z "${html}" ]] && continue
	log "${html#"${DOCS_DIR}"/}: the sample picked up ${SITE_THEME}; keep the samples project free of the site configuration."
	errors=1
done < <(grep -rlis --include='*.html' "${SITE_THEME}" "${SAMPLES_DIR}/_output" || true)

shot_names="$(cut -f1 <<<"${shots}" | sort)"

while IFS=$'\t' read -r name source _; do
	[[ "${name}" == *-dark ]] || continue
	if ! grep -qxF "${name%-dark}-light" <<<"${shot_names}"; then
		log "${name}: no shot named ${name%-dark}-light to pair with it."
		errors=1
	fi
	if [[ -f "${SAMPLES_DIR}/${source}" ]] && ! grep -q 'quarto-color-alternate' "${SAMPLES_DIR}/${source}"; then
		log "${name}: ${source} has no dark theme, so the dark shot equals the light one; set theme: {light: cosmo, dark: darkly} in the sample."
		errors=1
	fi
done <<<"${shots}"

references="$(
	cd "${DOCS_DIR}" || exit 1
	{ grep -rHo --include='*.qmd' --exclude-dir='_samples' --exclude-dir='_extensions' \
		'assets/gallery/[A-Za-z0-9_-]*\.png' . || true; } |
		sed 's|^\./||; s|assets/gallery/||; s|\.png$||' | sort -u
)"
while IFS=: read -r page name; do
	[[ -z "${name}" ]] && continue
	if ! grep -qxF "${name}" <<<"${shot_names}"; then
		log "${page}: no shot named ${name} in docs/shashin.yml."
		errors=1
	fi
done <<<"${references}"
referenced_names="$(cut -d: -f2 <<<"${references}" | sort -u)"
while read -r name; do
	if ! grep -qxF "${name}" <<<"${referenced_names}"; then
		log "shot ${name} is shown by no page."
		errors=1
	fi
	# capture.sh sets CAPTURING, because it renders to make the missing images.
	if [[ -z "${CAPTURING:-}" && ! -s "${GALLERY_DIR}/${name}.png" ]]; then
		log "shot ${name} has no image in docs/assets/gallery/; run docs/_scripts/capture.sh and commit the result."
		errors=1
	fi
done <<<"${shot_names}"

if ((errors)); then
	log "Fix the samples, the pages or docs/shashin.yml, and run again."
	exit 1
fi
log "The samples render and match docs/shashin.yml."
