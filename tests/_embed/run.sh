#!/usr/bin/env bash
# Check the `embed` option of the iconify shortcodes: the page holds the SVG of
# each icon and not the component, each `id` is on the page once, and a file that
# is not safe counts as a failed download.
# The test works in a temporary folder and uses no network.
# Run from any directory: bash tests/_embed/run.sh
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "${work}"' EXIT
cp -R "${root}/_extensions" "${work}/_extensions"
mkdir -p "${work}/bin" "${work}/api/test" "${work}/icons"

# A `curl` that gives the files of `api`, and a proxy that refuses every
# connection, so that Pandoc cannot fetch an icon before `curl` does.
cat >"${work}/bin/curl" <<'STUB'
#!/bin/sh
for url; do :; done
echo "${url}" >>"${CURL_LOG}"
path=${url#https://api.iconify.design/}
cat "${API}/${path%%\?*}" 2>/dev/null && printf '\n200 ' || printf '\n404 '
STUB
chmod +x "${work}/bin/curl"
export PATH="${work}/bin:${PATH}" API="${work}/api" CURL_LOG="${work}/curl.log"
export http_proxy=http://127.0.0.1:9 https_proxy=http://127.0.0.1:9
export HTTP_PROXY=http://127.0.0.1:9 HTTPS_PROXY=http://127.0.0.1:9
: >"${CURL_LOG}"

icon() {
	printf '<svg xmlns="http://www.w3.org/2000/svg" width="1em" height="1em" viewBox="0 0 24 24">%s</svg>\n' "$2" \
		>"${work}/api/test/$1.svg"
}
gradient='<defs><linearGradient id="a"><stop stop-color="%s"/></linearGradient></defs><path fill="url(#a)" d="M0 0h24v24z"/>'
icon plain '<path fill="currentColor" d="M0 0h24v24z"/>'
# shellcheck disable=SC2059
icon red "$(printf "${gradient}" red)"
# shellcheck disable=SC2059
icon blue "$(printf "${gradient}" blue)"
icon timed '<circle r="3"><animate id="b" attributeName="cy" begin="0;c.end+1s" values="1;2"/><set id="c" attributeName="r" begin="b.end" to="1"/></circle><use href="#b"/>'
icon script '<script>window.pwned=1</script>'
icon event '<path onload="window.pwned=1"/>'
icon remote '<path fill="url(https://pwned.invalid/a#b)"/>'
printf '<svg width="1em"><path d="pwned' >"${work}/api/test/cut.svg"
printf '<!DOCTYPE html><html><body>pwned</body></html>\n' >"${work}/api/test/page.svg"
# A file that is already in the cache of the project.
stale="${work}/icons/test-stale-$(printf 'test/stale?' | shasum | cut -c1-8).svg"
printf '<svg><script>window.pwned=1</script></svg>\n' >"${stale}"

printf 'project:\n  type: default\n' >"${work}/_quarto.yml"

page() {
	local name=$1 options=$2
	{
		printf -- '---\nformat:\n  html:\n    toc: true\nextensions:\n  iconify:\n    typst-cache: icons\n%s---\n\n' "${options}"
		cat
	} >"${work}/${name}.qmd"
	(cd "${work}" && quarto render "${name}.qmd") >"${work}/${name}.log" 2>&1 || {
		cat "${work}/${name}.log" >&2
		exit 1
	}
}

names=$(
	cat <<'QMD'
{{< iconify test:plain >}}

{{< iconify test:plain label="A \"b\" <c>" title="T" size="2x" style="color: red" inline=false >}}

{{< iconify test:plain aria-hidden="true" width="24" flip=horizontal rotate="90deg" >}}

{{< iconify test:plain size="2x" width="24" >}}
QMD
)
page off '' <<<"${names}"
page on $'    embed: true\n' <<<"${names}"
page ids $'    embed: true\n' <<'QMD'
## Heading {{< iconify test:red >}}

{{< iconify test:red >}} {{< iconify test:blue >}} {{< iconify test:red >}} {{< iconify test:timed >}} {{< iconify test:timed >}}
QMD
page mixed '' <<'QMD'
{{< iconify test:plain embed=true >}} {{< iconify test:plain >}}
QMD
page failed $'    embed: true\n' <<'QMD'
{{< iconify test:script >}} {{< iconify test:script >}} {{< iconify test:script rotate="90deg" >}}
{{< iconify test:event fallback="<none>" >}} {{< iconify test:remote fallback="none" aria-hidden="true" >}}
{{< iconify test:cut fallback="none" >}} {{< iconify test:page fallback="none" >}}
{{< iconify test:missing fallback="none" >}} {{< iconify test:stale fallback="none" >}}
QMD
printf '{"prefix":"test","icons":{}}\n' >"${work}/icons.json"
page unused $'    embed: true\n    mode: mask\n    preload: [icons.json]\n' <<'QMD'
{{< iconify test:plain >}} {{< iconify test:red mode=bg >}}
QMD
page partly $'    mode: mask\n    preload: [icons.json]\n' <<'QMD'
{{< iconify test:plain embed=true >}} {{< iconify test:red >}}
QMD

python3 -I - "${work}" "${stale}" <<'PY'
import pathlib
import re
import sys
from html.parser import HTMLParser

work = pathlib.Path(sys.argv[1])
stale = pathlib.Path(sys.argv[2])
failures = 0


def check(label, ok, detail=""):
    global failures
    print(("ok   " if ok else "FAIL ") + label + ("" if ok else f": {detail}"))
    failures += not ok


class Page(HTMLParser):
    """The icons of a page, and the scripts that it loads."""

    def __init__(self, name):
        super().__init__()
        self.text = (work / f"{name}.html").read_text(encoding="utf-8")
        self.log = (work / f"{name}.log").read_text(encoding="utf-8")
        self.hosts, self.svgs, self.component = [], [], False
        self.feed(self.text)

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if tag == "script" and "iconify-icon" in (attrs.get("src") or ""):
            self.component = True
        if tag == "iconify-icon" or "iconify-embed" in (attrs.get("class") or "").split():
            self.hosts.append({"tag": tag, **attrs})
        if tag == "svg" and "aria-hidden" not in attrs and "role" not in attrs:
            self.svgs.append(attrs)

    def warnings(self, pattern):
        # Quarto 2 repeats the message of a warning under the source line.
        return len(re.findall(rf"^(?:\(W\)|Warning).*\[iconify\] .*{pattern}", self.log, re.M))


off, on = Page("off"), Page("on")
check("off: the component draws each icon", [h["tag"] for h in off.hosts] == ["iconify-icon"] * 4)
check("off: the page loads the component", off.component and "iconify-embed" not in off.text)
check("on: the page holds each icon", [h["tag"] for h in on.hosts] == ["span"] * 4 and len(on.svgs) == 4)
check("on: the page does not load the component", not on.component and "<iconify-icon" not in on.text)
check("on: the page loads the stylesheet", "iconify-embed.css" in on.text)
shared = ("role", "aria-hidden", "aria-label", "title", "style")
named = [[{k: h.get(k) for k in shared} for h in page.hosts] for page in (off, on)]
check("on: the name, the role and the style are the same", named[0] == named[1], named)
check(
    "on: `inline` sets the class",
    ["iconify-embed-inline" in h["class"] for h in on.hosts] == [True, False, True, True],
)

calls = (work / "curl.log").read_text().split()
plain = [c.partition("?")[2] for c in calls if "/test/plain.svg" in c]
check(
    "one download for each variant, and none for a size",
    plain == ["", "flip=horizontal&rotate=90deg&width=24"],
    plain,
)

ids = Page("ids")
defined = re.findall(r'\sid="(iconify_[^"]+)"', ids.text)
check("ids: each `id` is on the page once", len(defined) == len(set(defined)) == 7, defined)
targets = re.findall(r'(?:url\(#|href="#|[";])(iconify_\w+)', ids.text)
check("ids: each reference has its `id`", set(targets) == set(defined), (targets, defined))
drawn = [h for h in re.findall(r'<svg[^>]*><use href="#(\w+)"', ids.text)]
check(
    "ids: the copies of an icon share one definition, also in the table of contents",
    len(drawn) == 7 and len(set(drawn)) == 3 and drawn.count(drawn[0]) == 4,
    drawn,
)
for colour in ("red", "blue"):
    definition = re.search(
        rf'<g id="(\w+)"><defs><linearGradient id="(\w+)"><stop stop-color="{colour}".*?url\(#(\w+)\)', ids.text,
        re.I,
    )
    check(f"ids: the {colour} icon uses its own gradient", definition and definition[2] == definition[3], definition)

mixed = Page("mixed")
check("mixed: one icon of each kind", [h["tag"] for h in mixed.hosts] == ["span", "iconify-icon"])
check("mixed: the page loads the component", mixed.component)

failed = Page("failed")
check("failed: nothing of a refused file is in the page", "pwned" not in failed.text)
check("failed: the component draws an icon with no fallback", len(failed.hosts) == 3 and failed.component)
texts = re.findall(r'<span class="iconify-icon-fallback"[^>]*>[^<]*</span>', failed.text)
check("failed: the fallback text shows", len(texts) == 6 and "&lt;none&gt;" in texts[0], texts)
check("failed: a decorative fallback is hidden", [' aria-hidden="true"' in t for t in texts] == [
    False, True, False, False, False, False,
], texts)
for name, reason in {
    "script": 'the element "script"',
    "event": 'the attribute "onload"',
    "remote": 'attribute "fill"',
    "cut": "",
    "page": "",
    "missing": "the download failed",
    "stale": r'cached file "icons/test-stale-',
}.items():
    count = failed.warnings(f'icon "test:{name}" .*{reason}')
    check(f"failed: one warning for {name}", count == 1, failed.log)
cached = sorted(p.name.split("-")[1] for p in (work / "icons").glob("*.svg"))
check("failed: a refused file is not cached", not {"script", "event", "remote", "cut", "page"} & set(cached), cached)
check("failed: a file in the cache stays", stale.exists())
check("failed: a refused file is asked for once", sum("/test/script.svg" in c and "?" not in c for c in calls) == 1)

unused, partly = Page("unused"), Page("partly")
warning = 'Ignoring "mode" and "preload" for the icons'
check("unused: one warning for both options", unused.warnings(warning) == unused.warnings("Ignoring") == 1, unused.log)
check("partly: no warning for the options of the component", partly.warnings("Ignoring") == 0, partly.log)

sys.exit(1 if failures else 0)
PY
