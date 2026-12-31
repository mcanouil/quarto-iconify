--- Checks which SVG files the `embed` option accepts, and that the `id` values
--- of a file go in one definition.
---
--- Run with the Pandoc that Quarto ships, from the repository root:
---
---     quarto pandoc lua tests/svg-check.lua

local root = (arg and arg[0] or 'tests/svg-check.lua'):match('(.*/)tests/') or './'
local svg = assert(dofile(root .. '_extensions/iconify/_modules/svg.lua'))

local failed, count = 0, 0

--- @param label string
--- @param ok boolean
--- @param detail any
local function check(label, ok, detail)
  count = count + 1
  if not ok then
    io.stdout:write('FAIL ' .. label .. ': ' .. tostring(detail) .. '\n')
    failed = failed + 1
  end
end

--- @param body string
--- @return string
local function file(body)
  return '<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" ' ..
    'width="1em" height="1em" viewBox="0 0 24 24">' .. body .. '</svg>'
end

local ROOT = '<svg width="1em" height="1em" viewBox="0 0 24 24">'

--- @param document IconDocument
--- @return string
local function content(document)
  local icon, definition = svg.write(document, 'P')
  if definition == nil then
    return icon
  end
  if icon ~= ROOT .. '<use href="#P"/></svg>' then
    return icon
  end
  return ROOT .. definition:match('^<g id="P">(.*)</g>$') .. '</svg>'
end

local ACCEPTED = {
  { 'a path', '<path fill="currentColor" d="M10 20v-6h4\nv6"/>',
    '<path fill="currentColor" d="M10 20v-6h4 v6"/>' },
  { 'a class, which has no use without a style sheet', '<g class="a"><path d="M0 0"/></g>',
    '<g><path d="M0 0"/></g>' },
  { 'a gradient', '<defs><linearGradient id="a"><stop stop-color="rgba(1, 2, 3, .5)"/></linearGradient></defs>' ..
    '<path fill="url(#a)"/>',
    '<defs><linearGradient id="P_1"><stop stop-color="rgba(1, 2, 3, .5)"/></linearGradient></defs>' ..
    '<path fill="url(#P_1)"/>' },
  { 'a reference before its id, in quotes', "<path mask='url( \"#m (1)\" )'/><mask id='m (1)' style='mask-type:alpha'/>",
    '<path mask="url(#P_1)"/><mask id="P_1" style="mask-type:alpha"/>' },
  { 'a quote written as an entity', '<path fill="url(&quot;#a&quot;)"/>', '<path fill="url(#P_1)"/>' },
  { 'a local xlink:href', '<path id="a"/><use xlink:href="#a"/><use href="#a"/>',
    '<path id="P_1"/><use href="#P_1"/><use href="#P_1"/>' },
  { 'the times of an animation', '<circle><animate id="a" attributeName="cy" begin="0;b.end+0.25s;-.5s" ' ..
    'values="12;6;12"/><set id="b" attributeName="opacity" begin="a.begin" to="1"/></circle>',
    '<circle><animate id="P_1" attributeName="cy" begin="0;P_2.end+0.25s;-.5s" ' ..
    'values="12;6;12"/><set id="P_2" attributeName="opacity" begin="P_1.begin" to="1"/></circle>' },
  { 'a transform', '<g transform="rotate(90 256 256) scale(-1 1)"/>', '<g transform="rotate(90 256 256) scale(-1 1)"/>' },
}

for _, case in ipairs(ACCEPTED) do
  local document, reason = svg.read(file(case[2]))
  local actual = document and content(document) or reason
  check('accepts ' .. case[1], actual == ROOT .. case[3] .. '</svg>', actual)
end

local REFUSED = {
  { 'a script', '<script>alert(1)</script>' },
  { 'an empty script', '<script/>' },
  { 'a script in upper case', '<SCRIPT>alert(1)</SCRIPT>' },
  { 'a script with a prefix', '<svg:script>alert(1)</svg:script>' },
  { 'a script as entities', '&#60;script&#62;alert(1)&#60;/script&#62;' },
  { 'an event attribute', '<path onload="alert(1)"/>' },
  { 'an event attribute in upper case', '<path ONLOAD ="alert(1)"/>' },
  { 'an event attribute after a slash', '<path/onload="alert(1)"/>' },
  { 'an event attribute with no quotes', '<path onload=alert(1) />' },
  { 'an event attribute with an entity in its name', '<path &#111;nload="alert(1)"/>' },
  { 'a foreignObject', '<foreignObject><body/></foreignObject>' },
  { 'an empty foreignObject', '<foreignObject/>' },
  { 'an HTML element', '<img src="x"/>' },
  { 'an iframe', '<iframe src="https://host.invalid/"/>' },
  { 'a link', '<a href="#a"><path d="M0 0"/></a>' },
  { 'an empty link', '<a/>' },
  { 'an empty image', '<image/>' },
  { 'an image', '<image href="https://host.invalid/a.png"/>' },
  { 'an feImage', '<filter id="a"><feImage href="#a"/></filter>' },
  { 'a nested svg', '<svg/>' },
  { 'a style element', '<style>@import "https://host.invalid/a.css";</style>' },
  { 'an empty style element', '<style/>' },
  { 'a style element with entities', '<style>&#64;import "https://host.invalid/a.css";</style>' },
  { 'a script address', '<use href="javascript:alert(1)"/>' },
  { 'a script address as entities', '<use href="&#106;avascript:alert(1)"/>' },
  { 'an address on another host', '<use xlink:href="https://host.invalid/a.svg#a"/>' },
  { 'an address on another host as entities', '<use xlink:href="https&#58;//host.invalid/a.svg#a"/>' },
  { 'an address with no scheme', '<use href="//host.invalid/a.svg#a"/>' },
  { 'an address on the same host', '<use href="/a.svg#a"/>' },
  { 'a data address', '<use href="data:image/svg+xml,a#a"/>' },
  { 'an empty reference', '<use href="#"/>' },
  { 'an href with a space', '<use href=" #a"/>' },
  { 'an external url', '<path fill="url(https://host.invalid/a#b)"/>' },
  { 'an external url in upper case', '<path fill="URL(//host.invalid/a#b)"/>' },
  { 'an external url as entities', '<path fill="&#117;rl(https://host.invalid/a#b)"/>' },
  { 'an external url as a CSS escape', '<path fill="\\75rl(https://host.invalid/a#b)"/>' },
  { 'an external url after a local one', '<path fill="url(#a) url(https://host.invalid/a#b)"/>' },
  { 'an external url inside a local one', '<path fill="url(#a),url(//host.invalid/a#b)"/>' },
  { 'an external url after a colour', '<path fill="red url(https://host.invalid/a)"/>' },
  { 'an external url in a style', '<path style="fill:url(https://host.invalid/a#b)"/>' },
  { 'an external url in a style as entities', '<path style="fill:&#x75;rl(https://host.invalid/a#b)"/>' },
  { 'an external url in a plain attribute', '<path d="url(https://host.invalid/a)"/>' },
  { 'an image-set', '<path style="background:image-set(\'https://host.invalid/a\' 1x)"/>' },
  { 'a style that covers the page', '<path style="position:fixed;inset:0"/>' },
  { 'a gradient in the colour of the text', '<linearGradient><stop stop-color="currentColor"/></linearGradient>' },
  { 'an animation of an href', '<use href="#a"><animate attributeName="href" to="#b"/></use>' },
  { 'an animation of an xlink:href', '<use href="#a"><set attributeName="xlink:href" to="#b"/></use>' },
  { 'an animation of an href as entities', '<use href="#a"><set attributeName="hre&#102;" to="#b"/></use>' },
  { 'an animation of an event attribute', '<path><set attributeName="onclick" to="alert"/></path>' },
  { 'an animation of a style', '<path><set attributeName="style" to="a"/></path>' },
  { 'an animation to an external url', '<path><set attributeName="fill" to="url(https://host.invalid/a#b)"/></path>' },
  { 'an animation through values', '<path><animate attributeName="fill" values="red;url(//host.invalid/a#b)"/></path>' },
  { 'an animation that waits for a click', '<path><set attributeName="opacity" begin="a.click" to="0"/></path>' },
  { 'an animation that waits for a key', '<path><set attributeName="opacity" begin="accessKey(a)" to="0"/></path>' },
  { 'a title', '<title id="a">a</title><path aria-labelledby="a"/>' },
  { 'an aria-labelledby', '<path id="a" aria-labelledby="a"/>' },
  { 'text', 'text' },
  { 'an unknown entity', '<path fill="&a;"/>' },
  { 'a comment', '<!-- --><path/>' },
  { 'a comment that hides markup', '<!--><script>alert(1)</script>-->' },
  { 'a CDATA section', '<![CDATA[<script>alert(1)</script>]]>' },
  { 'a processing instruction', '<?xml-stylesheet href="https://host.invalid/a.css"?>' },
  { 'a control character', '<path d="M0\0010"/>' },
  { 'a quote in a value', '<path d=\'M0"onload="alert(1)\'/>' },
  { 'a less-than sign in a value', '<path d="<script>"/>' },
  { 'crossed elements', '<g><path></g></path>' },
}

for _, case in ipairs(REFUSED) do
  local document, reason = svg.read(file(case[2]))
  check('refuses ' .. case[1], document == nil and type(reason) == 'string',
    document and content(document) or 'no reason')
end

local plain = file('<path d="M0 0"/>')
local FILES = {
  { 'an empty file', '' },
  { 'white space', ' \n' },
  { 'an HTML error page', '<!DOCTYPE html><html><body>Bad gateway</body></html>' },
  { 'an HTML error page with no doctype', '<html><body>Bad gateway</body></html>' },
  { 'a plain text error', 'Not found' },
  { 'a doctype with entities', '<!DOCTYPE svg [<!ENTITY a "<script>alert(1)</script>">]>' .. file('&a;') },
  { 'an event attribute on the root', '<svg onload="alert(1)"></svg>' },
  { 'an id on the root', '<svg id="a"><use href="#a"/></svg>' },
  { 'a reference on the root', '<svg fill="url(#a)"><linearGradient id="a"/></svg>' },
  { 'another name that starts like the root', '<svgx></svgx>' },
  { 'markup after the root', plain .. '<script>alert(1)</script>' },
  { 'text after the root', plain .. 'text' },
  { 'two roots', plain .. plain },
}
for cut = 1, #plain - 1 do
  FILES[#FILES + 1] = { 'a file cut after ' .. cut .. ' characters', plain:sub(1, cut) }
end

for _, case in ipairs(FILES) do
  local document, reason = svg.read(case[2])
  check('refuses ' .. case[1], document == nil and type(reason) == 'string', reason)
end

check('accepts white space around the root', svg.read('\n' .. plain .. '\n') ~= nil, 'refused')

local empty = assert(svg.read('<svg width="1em"/>'))
check('accepts an empty root', svg.write(empty, 'P') == '<svg width="1em"></svg>', svg.write(empty, 'P'))

local _, definition = svg.write(assert(svg.read(plain)), 'P')
check('gives no definition for a file with no id', definition == nil, definition)

io.stdout:write(failed > 0 and (failed .. ' of ' .. count .. ' checks failed\n')
  or ('OK: ' .. count .. ' checks passed\n'))
io.stdout:flush()
os.exit(failed == 0 and 0 or 1, true)
