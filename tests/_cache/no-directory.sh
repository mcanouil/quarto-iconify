#!/usr/bin/env bash
# Check a Typst render with no cache directory: the render warns and writes the page.
# The schema gives the default directory, so a copy without it is the only way to reach this.
# Run from any directory: bash tests/_cache/no-directory.sh
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "${work}"' EXIT
cp -R "${root}/_extensions" "${work}/_extensions"
grep -v 'default: ".quarto/iconify-svg"' "${root}/_extensions/iconify/_schema.yml" >"${work}/_extensions/iconify/_schema.yml"

printf -- '---\ntitle: "No cache directory"\nformat: typst\nkeep-typ: true\n---\n\nbefore {{< iconify octicon:check >}} after\n' >"${work}/page.qmd"
if ! log=$(cd "${work}" && "${QUARTO:-quarto}" render page.qmd 2>&1); then
  echo "FAIL the render stopped" >&2
  echo "${log}" >&2
  exit 1
fi
if ! grep -qE '(\(W\)|Warning).*No Typst cache directory is available' <<<"${log}" || [ ! -f "${work}/page.pdf" ]; then
  echo "FAIL no warning, or no page" >&2
  echo "${log}" >&2
  exit 1
fi
echo "ok   no cache directory: a warning, and the page is written"
