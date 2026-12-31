--- MC Iconify SVG - Checking an icon file before it goes in an HTML page
--- @module "svg"
--- @license MIT
--- @copyright 2026 Mickaël Canouil
--- @author Mickaël Canouil
--- @version 1.0.0
---
--- The file comes from the network, and an SVG in a page can run scripts and
--- load other files. This module reads the file with an allow list, and writes
--- a new SVG from the parts that it knows. It refuses the whole file when one
--- part is not in the list, so no text of the file reaches the page unread.
---
--- The list holds the elements and the attributes that the icons of the
--- `@iconify/json` package use (version 2.2.574). It leaves out the `style`
--- element, because its rules apply to the whole page.
---
--- It depends on nothing, so `tests/svg-check.lua` can load it directly.

local M = {}

--- Stands for the prefix of an `id` until `M.write` gives it. No value that
--- passes the checks can hold this character.
local PREFIX_MARK = '\1'

--- @class IconDocument
--- @field attributes string The attributes of the `svg` element, with no `id`
--- @field body string The content of the `svg` element
--- @field has_ids boolean Whether the content holds an `id` or refers to one

--- @param names string Names, with white space between them
--- @param value any The value for each name
--- @param into table<string, any>
local function add_names(names, value, into)
  for name in names:gmatch('%S+') do
    into[name] = value
  end
end

--- @type table<string, boolean>
local ELEMENTS = {}
add_names([[
  animate animateMotion animateTransform circle clipPath defs ellipse feBlend
  feColorMatrix feComponentTransfer feComposite feDropShadow feFlood feFuncA
  feGaussianBlur feMerge feMergeNode feMorphology feOffset filter g line
  linearGradient marker mask path pattern polygon polyline radialGradient rect
  set stop symbol use
]], true, ELEMENTS)

--- The kind of value that each attribute takes. `READERS` has one function for
--- each kind.
--- @type table<string, string>
local ATTRIBUTES = {
  attributeName = 'target',
  begin = 'times',
  class = 'dropped',
  ['end'] = 'times',
  href = 'link',
  id = 'id',
  ['stop-color'] = 'stop',
  style = 'style',
  ['xlink:href'] = 'link',
  xmlns = 'dropped',
  ['xmlns:xlink'] = 'dropped',
}
add_names('clip-path fill filter marker-mid mask stroke', 'paint', ATTRIBUTES)
add_names([[
  accumulate additive attributeType calcMode clip-rule clipPathUnits color
  color-interpolation color-interpolation-filters cx cy d display dur dx dy
  fill-opacity fill-rule filterUnits flood-color flood-opacity from fx fy
  gradientTransform gradientUnits height in in2 k2 k3 keySplines keyTimes
  markerHeight markerWidth mask-type maskUnits mode offset opacity operator
  paint-order path pathLength patternUnits points r radius repeatCount restart
  result rx ry slope spreadMethod stdDeviation stop-opacity
  stroke-dasharray stroke-dashoffset stroke-linecap stroke-linejoin
  stroke-miterlimit stroke-opacity stroke-width to transform transform-origin
  type values vector-effect viewBox width x x1 x2 y y1 y2
]], 'plain', ATTRIBUTES)

--- The functions that a value can hold. None of them takes an address.
--- @type table<string, boolean>
local FUNCTIONS = {}
add_names('blur matrix rgb rgba rotate scale skewX skewY translate', true, FUNCTIONS)

--- The entities that each XML file can use. Another one stays as it is, and no
--- pattern of this module takes its `&`.
--- @type table<string, string>
local ENTITIES = { amp = '&', apos = "'", gt = '>', lt = '<', quot = '"' }

--- Give a value when it holds only numbers, names, colours and functions of
--- the list. An address needs a character that is not in the pattern.
--- @param value string
--- @return string|nil
local function read_plain(value)
  local rest = value:gsub('%f[%a](%a+)%s*%(([^()]*)%)', function(name, arguments)
    return FUNCTIONS[name] and arguments or nil
  end)
  return rest:match('^[%w%s.,;#%%+_-]*$') and value or nil
end

--- Give one entry of a list of times, such as `0.5s` or `a.end+0.25s`.
--- @param entry string
--- @param mark fun(id: string): string
--- @return string|nil
local function read_time(entry, mark)
  local id, event, delay = entry:match('^([^%s.\\]+)%.(%a+)(.*)$')
  if id == nil then
    return read_plain(entry)
  end
  if (event == 'begin' or event == 'end') and read_plain(delay) then
    return mark(id) .. '.' .. event .. delay
  end
  return nil
end

--- Each function gives the value to write, or nil when it refuses the value.
--- `mark` gives the text that stands for an `id` of the file.
--- @type table<string, fun(value: string, mark: fun(id: string): string): string|nil>
local READERS = {
  plain = read_plain,
  id = function(value, mark)
    return mark(value)
  end,
  link = function(value, mark)
    local id = value:match('^#(.+)$')
    return id and '#' .. mark(id)
  end,
  paint = function(value, mark)
    local id = value:match('^%s*url%(%s*#([^%s"\'()\\]+)%s*%)%s*$')
      or value:match('^%s*url%(%s*"#([^"\\]+)"%s*%)%s*$')
      or value:match("^%s*url%(%s*'#([^'\\]+)'%s*%)%s*$")
    return id and 'url(#' .. mark(id) .. ')' or read_plain(value)
  end,
  -- `M.write` moves a gradient away from the icon, where `currentColor` is not
  -- the colour of the icon in Chromium and WebKit.
  stop = function(value)
    return value:lower() ~= 'currentcolor' and read_plain(value) or nil
  end,
  style = function(value)
    return value:match('^%s*mask%-type%s*:%s*%a+%s*;?%s*$')
  end,
  target = function(value)
    local kind = ATTRIBUTES[value]
    return (kind == 'plain' or kind == 'paint') and value or nil
  end,
  times = function(value, mark)
    local entries = {}
    for entry in (value .. ';'):gmatch('%s*([^;]*);') do
      local time = read_time(entry, mark)
      if time == nil then
        return nil
      end
      entries[#entries + 1] = time
    end
    return table.concat(entries, ';')
  end,
}

--- Read the attributes of one element.
--- @param text string
--- @param position integer The position after the name of the element
--- @param mark fun(id: string): string
--- @return string|nil attributes The attributes to write, or nil on a refusal
--- @return integer|string next The position after them, or the reason
local function read_attributes(text, position, mark)
  local written = {}
  while true do
    local name, value, after = text:match('^%s+([%w:_-]+)%s*=%s*"([^"<]*)"()', position)
    if name == nil then
      name, value, after = text:match("^%s+([%w:_-]+)%s*=%s*'([^'<]*)'()", position)
    end
    if name == nil then
      return table.concat(written), position
    end

    local kind = ATTRIBUTES[name]
    if kind == nil then
      return nil, 'it holds the attribute "' .. name .. '"'
    end
    if kind ~= 'dropped' then
      local safe = READERS[kind](value:gsub('&(%a+);', ENTITIES), mark)
      if not safe then
        return nil, 'its attribute "' .. name .. '" holds a value that is not allowed'
      end
      written[#written + 1] = ' ' .. name:gsub('^xlink:', '') .. '="' .. safe:gsub('%s', ' ') .. '"'
    end
    position = after
  end
end

--- Check an SVG file and give its content in a form that is safe in a page.
--- @param text string The content of the file
--- @return IconDocument|nil document The input of `M.write`, or nil on a refusal
--- @return string|nil reason Why the file is refused
function M.read(text)
  if not text:match('^%s*<svg[%s/>]') then
    return nil, 'it is not an SVG file'
  end

  local marks, mark_count = {}, 0
  --- @param id string
  --- @return string
  local function mark(id)
    if marks[id] == nil then
      mark_count = mark_count + 1
      marks[id] = PREFIX_MARK .. mark_count
    end
    return marks[id]
  end

  local root_attributes = ''
  local written, open_elements = {}, {}
  local position = 1
  repeat
    local start = text:match('^%s*()<', position)
    if start == nil then
      return nil, 'it is cut, or it holds text'
    end

    local closed, after_closed = text:match('^</(%a+)%s*>()', start)
    if closed then
      if table.remove(open_elements) ~= closed then
        return nil, 'its elements are not closed in order'
      end
      written[#written + 1] = '</' .. closed .. '>'
      position = after_closed
    else
      local name, after_name = text:match('^<([%w:_-]+)()', start)
      if name == nil then
        return nil, 'it holds markup that is not an element'
      end
      if not ELEMENTS[name] and not (name == 'svg' and #written == 0) then
        return nil, 'it holds the element "' .. name .. '"'
      end
      local attributes, next_position = read_attributes(text, after_name, mark)
      if attributes == nil then
        return nil, next_position --[[@as string]]
      end
      if #written == 0 then
        if mark_count > 0 then
          return nil, 'its root element holds an "id" or refers to one'
        end
        root_attributes = attributes
      end
      local slash, after = text:match('^%s*(/?)>()', next_position --[[@as integer]])
      if slash == nil then
        return nil, 'its element "' .. name .. '" is not valid'
      end
      written[#written + 1] = '<' .. name .. attributes .. slash .. '>'
      if slash == '' then
        open_elements[#open_elements + 1] = name
      end
      position = after
    end
  until #open_elements == 0

  if text:match('%S', position) then
    return nil, 'it holds more than one element at its top level'
  end
  return {
    attributes = root_attributes,
    body = table.concat(written, '', 2, #written - 1),
    has_ids = mark_count > 0,
  }
end

--- Write the SVG of an icon.
---
--- When an icon has `id` values, its content goes in a definition that the page
--- holds once, and each use of the icon refers to it. Pandoc and Quarto copy a
--- heading or a title to other places, such as the table of contents. With an
--- `id` in each copy, a browser would use the first one, and an icon would lose
--- its gradients and masks when that first copy is hidden.
--- @param document IconDocument
--- @param id string The `id` of the definition: letters, digits and underscores
---   only, because a full stop or a hyphen has a meaning in an animation
--- @return string svg The `svg` element for each use of the icon
--- @return string|nil definition The element for the definitions of the page
function M.write(document, id)
  local open = '<svg' .. document.attributes .. '>'
  if not document.has_ids then
    return open .. document.body .. '</svg>'
  end
  return open .. '<use href="#' .. id .. '"/></svg>',
    '<g id="' .. id .. '">' .. document.body:gsub(PREFIX_MARK, id .. '_') .. '</g>'
end

return M
