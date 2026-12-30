#!/usr/bin/env bash
# Check the preload script of the iconify filter: the page holds the text of each
# file as data for `JSON.parse`, no file can end the script element, and a file
# that is not JSON is left out with a warning. The script also gives the data to a
# component that is already loaded, as Quarto puts the component first.
# The test works in a temporary folder and uses no network.
# Run from any directory: bash tests/_preload/run.sh
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "${work}"' EXIT
cp -R "${root}/_extensions" "${work}/_extensions"

printf 'project:\n  type: default\n' >"${work}/_quarto.yml"
# Markup that ends a script element, an empty object, `null`, and a number with
# more digits than Lua keeps.
cat >"${work}/hostile.json" <<'JSON'
{"prefix":"hostile","info":{},"note":null,"lastModified":12345678901234567890,
 "icons":{"a":{"body":"<!--<script></script><script>window.pwned=1</script> & \u003c"}}}
JSON
printf '{"prefix":"plain","icons":{"b":{"body":"<path d=\\"M0 0h1v1z\\"/>"}}}\n' >"${work}/plain.json"
printf '{"prefix":"other"}\n' >"${work}/other.json"
printf '{};window.pwned=2;({})\n' >"${work}/code.json"
printf '{"prefix":"cut","icons":{\n' >"${work}/cut.json"
printf '{"prefix":"comma","icons":{},}\n' >"${work}/comma.json"

cat >"${work}/index.qmd" <<'QMD'
---
format: html
filters:
  - iconify
extensions:
  iconify:
    preload:
      - hostile.json
      - code.json
      - cut.json
      - plain.json
      - comma.json
      - other.json
---

{{< iconify hostile:a >}}
QMD

(cd "${work}" && quarto render index.qmd) >"${work}/render.log" 2>&1 || {
	cat "${work}/render.log" >&2
	exit 1
}

python3 -I - "${work}" <<'PY'
import json
import pathlib
import re
import sys

work = pathlib.Path(sys.argv[1])
page = (work / "index.html").read_text(encoding="utf-8")
log = (work / "render.log").read_text(encoding="utf-8")
failures = 0


def check(label, ok):
    global failures
    print(("ok   " if ok else "FAIL ") + label)
    failures += not ok


scripts = re.findall(r"<script>window\.IconifyPreload=(.*?)</script>", page, re.S)
check("one preload script", len(scripts) == 1)
script = scripts[0] if scripts else ""
check("no element from a file", "<script>window.pwned" not in page)
literals = re.findall(r'JSON\.parse\(("(?:[^"\\]|\\.)*")\)', script)
check("no markup in the data", not re.search(r"[<>&]", "".join(literals)))
data = "[" + ",".join(f"JSON.parse({item})" for item in literals) + "];"
check("the data is only JSON.parse calls", script.startswith(data))
check("a loaded component gets the data", "addCollection" in script[len(data):])
expected = [(work / f"{name}.json").read_text().strip() for name in ("hostile", "plain", "other")]
check("each JSON file gives its own text", [json.loads(item) for item in literals] == expected)
for name in ("code", "cut", "comma"):
    # Quarto 2 repeats the message of a warning under the source line.
    lines = re.findall(rf'^(?:\(W\)|Warning).*"{name}\.json" is not valid JSON', log, re.M)
    check(f"one warning for {name}.json", len(lines) == 1)

sys.exit(1 if failures else 0)
PY
