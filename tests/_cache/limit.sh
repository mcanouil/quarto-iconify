#!/usr/bin/env bash
# Check a render that the Iconify API refuses because of its request limit: the
# render stops asking, gives one warning with the time to wait, and uses the
# icons of the cache.
# The test works in a temporary folder and asks only a server on this computer.
# Run from any directory: bash tests/_cache/limit.sh
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
work=$(mktemp -d)
server=
trap '[ -z "${server}" ] || kill "${server}"; rm -rf "${work}"' EXIT
cp -R "${root}/_extensions" "${work}/_extensions"
mkdir -p "${work}/bin"

# An API that gives the number of icons in `limit`, then answers 429 with the
# headers in `headers`. It has no icon with the name `missing`.
cat >"${work}/api.py" <<'PY'
import http.server
import pathlib
import sys

work = pathlib.Path(sys.argv[1])


class Api(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        left = int((work / "limit").read_text())
        status, body, headers = 200, '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1 1"><path d="M0 0h1v1z"/></svg>\n', ""
        if left == 0:
            status, body, headers = 429, "Too many requests\n", (work / "headers").read_text()
        elif "/missing.svg" in self.path:
            status, body = 404, "404"
        else:
            (work / "limit").write_text(str(left - 1))
        with (work / "requests.log").open("a") as log:
            log.write(f"{status} {self.path}\n")
        self.send_response(status)
        for header in headers.splitlines():
            self.send_header(*header.split(": "))
        self.end_headers()
        self.wfile.write(body.encode())

    def log_message(self, *_):
        pass


server = http.server.HTTPServer(("127.0.0.1", 0), Api)
(work / "port").write_text(str(server.server_port))
server.serve_forever()
PY
python3 -I "${work}/api.py" "${work}" &
server=$!
for _ in $(seq 50); do
	[ -s "${work}/port" ] && break
	sleep 0.1
done

# The real `curl`, with the address of that server in place of the Iconify API,
# and a proxy that refuses every connection, so that Pandoc cannot ask the API.
cat >"${work}/bin/curl" <<STUB
#!/usr/bin/env bash
address=\${*: -1}
exec "$(command -v curl)" --noproxy '*' "\${@:1:\$#-1}" \
	"\${address/https:\/\/api.iconify.design/http://127.0.0.1:$(cat "${work}/port")}"
STUB
chmod +x "${work}/bin/curl"
export PATH="${work}/bin:${PATH}"
export http_proxy=http://127.0.0.1:9 https_proxy=http://127.0.0.1:9
export HTTP_PROXY=http://127.0.0.1:9 HTTPS_PROXY=http://127.0.0.1:9

printf 'project:\n  type: default\n' >"${work}/_quarto.yml"

# page <name> <limit> <headers> <front matter>: render the icons of the input.
page() {
	local name=$1
	printf '%s' "$2" >"${work}/limit"
	printf '%s' "$3" >"${work}/headers"
	: >"${work}/requests.log"
	{
		printf -- '---\n%s\nextensions:\n  iconify:\n    typst-cache: icons\n---\n\n' "$4"
		cat
	} >"${work}/${name}.qmd"
	(cd "${work}" && quarto render "${name}.qmd") >"${work}/${name}.log" 2>&1 || {
		cat "${work}/${name}.log" >&2
		exit 1
	}
	cp "${work}/requests.log" "${work}/${name}.requests"
}

failures=0
check() {
	local label=$1 expected=$2 actual=$3
	if [ "${actual}" = "${expected}" ]; then
		echo "ok   ${label}"
	else
		echo "FAIL ${label}: ${actual}, expected ${expected}" >&2
		failures=$((failures + 1))
	fi
}
count() { grep -cE -- "$1" "$2" || true; }
# Quarto 2 repeats the message of a warning under the source line, so match only
# the first line of each warning.
warnings() { count "^(\(W\)|Warning: \[Q-11-1\]) \[iconify\] .*$1" "${work}/$2.log"; }
drawn() { grep -oE '/icons/test-[a-z]+' "${work}/$1.typ" | sed 's/.*-//' | tr '\n' ' '; }

typst=$'format:\n  typst:\n    keep-typ: true'
page first 2 '' "${typst}" <<'QMD'
{{< iconify test:cached >}}
QMD
icons='{{< iconify test:missing >}} {{< iconify test:a >}} {{< iconify test:b >}} {{< iconify test:c >}}

{{< iconify test:d fallback="none" >}} {{< iconify test:c >}} {{< iconify test:cached >}} {{< iconify test:a >}}'
page refused 2 'Retry-After: 97' "${typst}" <<<"${icons}"
check 'one request for each icon until the refusal, then no more' \
	'404 missing 200 a 200 b 429 c ' \
	"$(sed -E 's|/test/([a-z]+)\.svg|\1|' "${work}/refused.requests" | tr '\n' ' ')"
check 'one warning for the limit, with the time to wait' 1 "$(warnings 'HTTP 429.* 97 seconds' refused)"
check 'a warning for the icon that failed before' 1 "$(warnings 'Could not retrieve icon "test:missing"' refused)"
check 'no other warning' 2 "$(warnings '' refused)"
check 'the output has the icons of the cache' 'a b cached a ' "$(drawn refused)"
check 'the output has the fallback of a refused icon' 1 "$(count '^none' "${work}/refused.typ")"

page again 9 '' "${typst}" <<<"${icons}"
check 'a later render asks only for the other icons' 3 "$(count . "${work}/again.requests")"
check 'a later render has each icon' 'a b c d c cached a ' "$(drawn again)"

for headers in '' 'Retry-After: Thu, 31 Dec 2026 10:00:00 GMT'; do
	page unknown 0 "${headers}" "${typst}" <<<'{{< iconify test:e >}}'
	check "no time in seconds (${headers})" 1 "$(warnings 'HTTP 429.* a few minutes' unknown)"
done

page embed 1 'Retry-After: 97' $'format: html' <<'QMD'
{{< iconify test:cached embed=true >}} {{< iconify test:f embed=true >}} {{< iconify test:g embed=true >}}
{{< iconify test:h embed=true fallback="none" >}} {{< iconify test:g embed=true >}}
QMD
check 'embed: no request after the refusal' 2 "$(count . "${work}/embed.requests")"
check 'embed: one warning' 1 "$(warnings '' embed)"
check 'embed: it names the time to wait' 1 "$(warnings 'HTTP 429.* 97 seconds' embed)"
check 'embed: the page has the icons of the cache' 2 "$(grep -o 'class="iconify-embed ' "${work}/embed.html" | wc -l | tr -d ' ')"
check 'embed: the component draws the other icons' 2 "$(grep -o '<iconify-icon ' "${work}/embed.html" | wc -l | tr -d ' ')"
check 'embed: the page has the fallback' 1 "$(grep -o 'iconify-icon-fallback">none<' "${work}/embed.html" | wc -l | tr -d ' ')"

[ "${failures}" -eq 0 ]
