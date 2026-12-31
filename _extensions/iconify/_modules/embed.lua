--- MC Iconify Embed - Putting the SVG of an icon in an HTML page
--- @module "embed"
--- @license MIT
--- @copyright 2026 Mickaël Canouil
--- @author Mickaël Canouil
--- @version 1.0.0
---
--- By default, the `iconify-icon` component asks the Iconify API for each icon
--- when a visitor opens the page. This module gets the SVG during the render,
--- through the cache that Typst output uses, and writes it in the page.

local M = {}

local log = require(quarto.utils.resolve_path('_vendor/quarto-lua-modules/logging.lua'):gsub('%.lua$', ''))
local typst = require(quarto.utils.resolve_path('_modules/typst.lua'):gsub('%.lua$', ''))
local svg = require(quarto.utils.resolve_path('_modules/svg.lua'):gsub('%.lua$', ''))

--- Extension name constant
local EXTENSION_NAME = 'iconify'

--- The SVG element of each request, or false after a failure, so that each file
--- is asked for and read once for each render.
--- @type table<string, string|false>
local icons = {}
--- The definitions that the page holds.
--- @type table<string, boolean>
local defined = {}
--- Icons that already have a warning.
--- @type table<string, boolean>
local warned_icons = {}

--- Get the SVG of an icon from the cache or from the Iconify API, and check it.
--- A new file that the check refuses is not written to the cache.
--- @param opts table The fields `set`, `icon`, `query` and `options` of `M.render`
--- @return IconDocument|nil document The checked SVG
--- @return string|nil reason Why there is none, or nil when a warning said it
local function load(opts)
  local document, reason
  --- @param data string
  --- @return boolean
  local function accept(data)
    document, reason = svg.read(data)
    return document ~= nil
  end

  local path, data, limited = typst.ensure_cached(opts.set, opts.icon, opts.query, opts.options, accept)
  if path ~= nil and document == nil and not accept(data) then
    reason = reason .. ' (cached file "' .. path:sub(2) .. '")'
  end
  if limited and reason == nil then
    return nil, nil
  end
  return document, reason or 'the download failed'
end

--- Write the SVG element of an icon, and give its definition to the page.
--- @param document IconDocument
--- @return string
local function write(document)
  local id = 'iconify_' .. pandoc.utils.sha1(document.body):sub(1, 8)
  local icon, definition = svg.write(document, id)
  if definition ~= nil and not defined[id] then
    defined[id] = true
    quarto.doc.include_text(
      'before-body',
      '<svg class="iconify-embed-definition" aria-hidden="true" width="0" height="0"><defs>' ..
      definition .. '</defs></svg>'
    )
  end
  return icon
end

--- Render an icon as an SVG in the page.
--- @param opts table Fields: `set`, `icon`, `query` and `options` as
---   `typst.ensure_cached` takes them, `attributes` (HTML attributes of the
---   element around the SVG), `inline`, and `instead` (what the page shows when
---   there is no SVG, for the warning).
--- @return string|nil html The HTML, or nil when there is no safe SVG
function M.render(opts)
  local request = opts.set .. '/' .. opts.icon .. '?' .. opts.query
  if icons[request] == nil then
    local document, reason = load(opts)
    icons[request] = document and write(document) or false

    local id = opts.set .. ':' .. opts.icon
    if document == nil and reason ~= nil and not warned_icons[id] then
      warned_icons[id] = true
      log.log_warning(
        EXTENSION_NAME,
        'Could not put the SVG of icon "' .. id .. '" in the page: ' .. reason .. '. ' ..
        'The page uses ' .. opts.instead .. ' instead.'
      )
    end
  end

  if not icons[request] then
    return nil
  end
  local class = 'iconify-embed' .. (opts.inline and ' iconify-embed-inline' or '')
  return '<span class="' .. class .. '"' .. opts.attributes .. '>' .. icons[request] .. '</span>'
end

return M
