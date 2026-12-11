#!/usr/bin/env bash
#
# Documentation Capture
# Renders the samples, then captures their screenshots with shashin.
#
# @license MIT License
# @copyright 2026 Mickaël CANOUIL
# @author Mickaël CANOUIL
#
# Usage: CHROME_PATH=<browser> capture.sh [<shashin-capture-option>...]
#
# Run this script by hand when a sample or a source changes, and commit
# docs/assets/gallery/ with its inputs.sha256. The site render never captures:
# it shows the committed images.
#
# The shashin version below is the one that made the committed images, so a
# change to it changes the digest in docs/assets/gallery/inputs.sha256.
#
# Before a commit that touches the samples, these scripts or the extension, run
# `shashin digest --check docs/shashin.yml`. It exits 1 when the images are
# older than their inputs; run this script again and commit the result.
#

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DOCS_DIR="$(dirname "${SCRIPT_DIR}")"
MANIFEST="${DOCS_DIR}/shashin.yml"

SHASHIN_REVISION="0.2.0"

if ! command -v uvx >/dev/null; then
	printf '[capture] failed: uvx is missing. Install uv from https://docs.astral.sh/uv/ and run again.\n' >&2
	exit 1
fi
shashin() {
	uvx --from "git+https://github.com/mcanouil/shashin@${SHASHIN_REVISION}" shashin "$@"
}
shashin check "${MANIFEST}"

if [[ -x "${SCRIPT_DIR}/sync-extension.sh" ]]; then
	"${SCRIPT_DIR}/sync-extension.sh"
fi
# Tells render-samples.sh that a shot with no image yet is expected.
CAPTURING=1 "${SCRIPT_DIR}/render-samples.sh"
shashin capture "${MANIFEST}" "$@"
