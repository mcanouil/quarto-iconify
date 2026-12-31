--- MC Iconify Typst - Iconify SVG retrieval, on-disk caching and Typst emission
--- @module "typst"
--- @license MIT
--- @copyright 2026 Mickaël Canouil
--- @author Mickaël Canouil
--- @version 1.0.0
---
--- HTML output uses the retrieval and the cache of this module for the icons
--- that `embed` puts in the page.
---
--- Typst cannot natively reach the Iconify icon library. This module fetches
--- the SVG for a requested icon from the public Iconify API, caches it on disk
--- under the Quarto project cache, and emits a Typst `#image(...)` referencing
--- the cached file. The cache is bounded (age- and count-based) and the
--- cleanup is lock-free yet concurrency-safe: it only ever removes entries
--- whose `.used` stamp is older than the threshold, and every in-flight render
--- re-stamps the icons it uses so a concurrent sweep never selects them.
---
--- The cache directory can also hold files of the author. A file without a
--- stamp is not ours: it is never stamped, counted or removed. The stamp is
--- written before the entry, so each entry that this module writes has one.

local M = {}

local str = require(quarto.utils.resolve_path('_vendor/quarto-lua-modules/string.lua'):gsub('%.lua$', ''))
local log = require(quarto.utils.resolve_path('_vendor/quarto-lua-modules/logging.lua'):gsub('%.lua$', ''))
local icon_name = require(quarto.utils.resolve_path('_modules/name.lua'):gsub('%.lua$', ''))

--- Extension name constant
local EXTENSION_NAME = 'iconify'
--- Base URL of the public Iconify SVG API.
local API_BASE = 'https://api.iconify.design/'
--- Grace window (seconds) during which a recently-used entry is never evicted
--- by the count cap, protecting icons an in-flight render is relying on.
local GRACE_SECONDS = 300
--- Time limit (seconds) of one `curl` download.
local CURL_MAX_SECONDS = 5

--- Addresses that could not be downloaded, so that each one is tried once for
--- each render.
--- @type table<string, boolean>
local failed_urls = {}
--- Whether the API refused a request of this render because of its limit.
--- @type boolean
local limit_reached = false
--- Icons that already have a warning.
--- @type table<string, boolean>
local warned_icons = {}

--- Units that Typst's `image` height/width accept. CSS units such as `px`,
--- `rem`, `ex` and the viewport units are intentionally excluded.
--- @type table<string, boolean>
local TYPST_UNITS = {
  pt = true, mm = true, cm = true, ['in'] = true, em = true, ['%'] = true
}

-- ============================================================================
-- PATH / NAMING HELPERS
-- ============================================================================

--- Resolve the Quarto project root. Falls back to the working directory when
--- Quarto gives no project directory.
--- `quarto.project.directory` gives the same value in Quarto 1 and Quarto 2,
--- which does not set `QUARTO_PROJECT_DIR`.
--- @return string
local function project_base()
  local base = quarto.project and quarto.project.directory
  if base == nil or base == '' then
    return '.'
  end
  return base
end

--- Normalise a directory so it stays inside the project root: leading and
--- trailing slashes are trimmed, and any `..` or `.` segment is dropped, so
--- the value cannot escape the project and the Typst root-relative `#image`
--- path stays valid.
--- @param rel string A directory, relative to the project root
--- @return string|nil The normalised directory, or nil when nothing is left
local function normalise_reldir(rel)
  --- @type table<integer, string>
  local segments = {}
  for segment in rel:gmatch('[^/\\]+') do
    if segment ~= '..' and segment ~= '.' then
      segments[#segments + 1] = segment
    end
  end
  if #segments == 0 then
    return nil
  end
  return table.concat(segments, '/')
end

--- Resolve the cache directory relative to the project root.
--- The value and its fallback both come from `_schema.yml`, resolved by the
--- caller, so no default is written here.
--- @param options table Cache options: `cache_dir` and `cache_fallback`
--- @return string|nil A normalised, project-root-relative directory
local function resolve_reldir(options)
  options = options or {}

  --- @type string|nil
  local resolved = nil
  if not str.is_empty(options.cache_dir) then
    resolved = normalise_reldir(options.cache_dir)
    if resolved == nil then
      log.log_warning(
        EXTENSION_NAME,
        'The typst-cache directory "' .. options.cache_dir .. '" leaves nothing ' ..
        'inside the project root. Using the default instead.'
      )
    end
  end

  if resolved == nil and not str.is_empty(options.cache_fallback) then
    resolved = normalise_reldir(options.cache_fallback)
  end

  if resolved == nil then
    log.log_warning(
      EXTENSION_NAME,
      'No Typst cache directory is available, so no icon can be cached. ' ..
      'This needs a readable _schema.yml declaring a typst-cache default.'
    )
  end

  return resolved
end

--- URL-encode a query parameter value (RFC 3986 unreserved set kept verbatim).
--- @param value string
--- @return string
local function urlencode(value)
  return (value:gsub('[^%w%-_%.~]', function(c)
    return string.format('%%%02X', string.byte(c))
  end))
end

--- Build a deterministic, sorted query string from a parameter table.
--- Keys are sorted so the resulting string (and its hash) is stable.
--- @param params table<string, string>
--- @return string The query string without a leading `?` (empty if no params)
function M.build_query(params)
  --- @type table<integer, string>
  local keys = {}
  for k, v in pairs(params) do
    if not str.is_empty(v) then
      keys[#keys + 1] = k
    end
  end
  table.sort(keys)
  --- @type table<integer, string>
  local parts = {}
  for _, k in ipairs(keys) do
    parts[#parts + 1] = k .. '=' .. urlencode(params[k])
  end
  return table.concat(parts, '&')
end

--- Assemble the Iconify SVG API URL for an icon and query.
--- @param set string Icon set (prefix)
--- @param icon string Icon name
--- @param query string Pre-built query string (may be empty)
--- @return string
function M.build_api_url(set, icon, query)
  local url = API_BASE .. set .. '/' .. icon .. '.svg'
  if query ~= '' then
    url = url .. '?' .. query
  end
  return url
end

--- Deterministic cache file name for an icon variant.
--- @param set string
--- @param icon string
--- @param query string
--- @return string
local function entry_name(set, icon, query)
  local hash = pandoc.utils.sha1(set .. '/' .. icon .. '?' .. query):sub(1, 8)
  return set .. '-' .. icon .. '-' .. hash .. '.svg'
end

-- ============================================================================
-- FILESYSTEM HELPERS
-- ============================================================================

--- Ensure a directory exists (creating parents). Failure is non-fatal.
--- @param dir string
--- @return nil
local function ensure_dir(dir)
  pcall(function() pandoc.system.make_directory(dir, true) end)
end

--- Write content to a path atomically: write to a unique temp file then
--- rename into place so a concurrent reader never sees a partial file.
--- @param path string Destination path
--- @param content string
--- @return boolean True on success
local function write_atomic(path, content)
  local tmp = path .. '.tmp.' .. tostring(os.time()) .. '.' ..
      tostring(math.random(0, 1000000)) .. tostring(os.clock())
  local handle = io.open(tmp, 'wb')
  if not handle then
    return false
  end
  handle:write(content)
  handle:close()
  if os.rename(tmp, path) then
    return true
  end
  -- Windows rename fails if the destination exists; replace then retry.
  os.remove(path)
  if os.rename(tmp, path) then
    return true
  end
  os.remove(tmp)
  return false
end

--- Path of the sidecar last-used stamp for a cache entry.
--- @param fspath string
--- @return string
local function stamp_path(fspath)
  return fspath .. '.used'
end

--- Record the current time as the last-used stamp for a cache entry.
--- The stamp is written in place: a replacement by rename removes the old file
--- first on Windows, and an interrupted render would leave no stamp.
--- @param fspath string
--- @return boolean True on success
local function touch(fspath)
  local handle = io.open(stamp_path(fspath), 'wb')
  if not handle then
    return false
  end
  handle:write(tostring(os.time()))
  handle:close()
  return true
end

--- Check whether a cache entry has a stamp.
--- @param fspath string
--- @return boolean
local function has_stamp(fspath)
  local handle = io.open(stamp_path(fspath), 'rb')
  if not handle then
    return false
  end
  handle:close()
  return true
end

--- Check that a file name has the form that `entry_name` gives.
--- An earlier version stamped each SVG file of the cache directory, so a stamp
--- alone does not show that the extension wrote the file.
--- @param fname string
--- @return boolean
local function is_entry_name(fname)
  return fname:match('^.+%-.+%-%x%x%x%x%x%x%x%x%.svg$') ~= nil
end

--- Read the last-used epoch from a cache entry's stamp.
--- @param fspath string
--- @return integer|nil
local function read_stamp(fspath)
  local handle = io.open(stamp_path(fspath), 'rb')
  if not handle then
    return nil
  end
  local content = handle:read('*a')
  handle:close()
  if content == nil then
    return nil
  end
  return tonumber(content:match('%d+'))
end

-- ============================================================================
-- FETCHING
-- ============================================================================

--- Check that a payload looks like an SVG document.
--- @param data string|nil
--- @return boolean
local function valid_svg(data)
  if str.is_empty(data) then
    return false
  end
  --- @cast data string
  local head = data:gsub('^%s+', ''):sub(1, 5):lower()
  return head:sub(1, 4) == '<svg' or head == '<?xml'
end

--- Stop the downloads of this render, and give one warning for all the icons.
--- @param retry_after string The `Retry-After` header of the answer
--- @return nil
local function stop_downloads(retry_after)
  limit_reached = true
  local wait = retry_after:match('^%d+$') and retry_after .. ' seconds' or 'a few minutes'
  log.log_warning(
    EXTENSION_NAME,
    'The Iconify API refused a request, because it got too many in a short time (HTTP 429). ' ..
    'This render does not ask for more icons, and the output has no SVG for the icons that are not in the cache. ' ..
    'Wait ' .. wait .. ', then render again: the icons that are in the cache need no new request.'
  )
end

--- Fetch an SVG, preferring Pandoc's mediabag and falling back to curl.
--- `curl` runs with an argument list, so no shell reads the address. It writes
--- the HTTP status and the `Retry-After` header on a last line.
--- @param url string
--- @param accept? fun(data: string): boolean A further check of the SVG
--- @return string|nil The SVG content, or nil on failure
local function fetch_svg(url, accept)
  if limit_reached or failed_urls[url] then
    return nil
  end

  --- @param data string|nil
  --- @return boolean
  local function usable(data)
    return valid_svg(data) and (accept == nil or accept(data))
  end

  local ok, _, data = pcall(function()
    return pandoc.mediabag.fetch(url)
  end)
  if ok and usable(data) then
    return data
  end

  local piped, out = pcall(pandoc.pipe, 'curl', {
    '-sL', '--globoff', '--write-out', '\\n%{http_code} %header{retry-after}',
    '--max-time', tostring(CURL_MAX_SECONDS), '--', url
  }, '')
  if piped then
    local body, status, retry_after = out:match('^(.*)\n(%d+) ([^\n]*)$')
    if status == '429' then
      stop_downloads(retry_after)
      return nil
    end
    if status == '200' and usable(body) then
      return body
    end
  end

  failed_urls[url] = true
  return nil
end

-- ============================================================================
-- PUBLIC API
-- ============================================================================

--- Ensure an icon SVG is cached on disk, fetching it if needed.
--- Writes the stamp of a new entry, and refreshes a stamp that exists.
---
--- The set and the icon name reach both the API path and the cache file name,
--- so each one has to be a single path segment. `resolve_reldir` keeps the
--- cache directory inside the project, and this keeps the file name inside
--- that directory.
---
--- @param set string
--- @param icon string
--- @param query string Pre-built query string (may be empty)
--- @param options table Cache options resolved from `_schema.yml`
--- @param accept? fun(data: string): boolean A check of a new file. A file that
---   it refuses counts as a failed download, and is not written.
--- @return string|nil path Typst project-root-relative image path, or nil on failure
--- @return string|nil data The content of the file
--- @return boolean|nil limited Whether the API refuses the downloads of this
---   render, which has its own warning
function M.ensure_cached(set, icon, query, options, accept)
  if not icon_name.is_valid(set) or not icon_name.is_valid(icon) then
    return nil
  end

  local reldir = resolve_reldir(options)
  if reldir == nil then
    return nil
  end
  local dir = project_base() .. '/' .. reldir
  local name = entry_name(set, icon, query)
  local fspath = dir .. '/' .. name
  --- Leading slash makes the path relative to the Typst project root.
  local typst_path = '/' .. reldir .. '/' .. name

  local existing = io.open(fspath, 'rb')
  if existing then
    local content = existing:read('*a')
    existing:close()
    if has_stamp(fspath) then
      touch(fspath)
    end
    return typst_path, content
  end

  local data = fetch_svg(M.build_api_url(set, icon, query), accept)
  if data == nil then
    return nil, nil, limit_reached
  end

  ensure_dir(dir)
  if not touch(fspath) or not write_atomic(fspath, data) then
    return nil
  end
  return typst_path, data
end

--- Render an icon as a Typst `#image`, fetching/caching as needed.
--- @param opts table Fields: set, icon, query, size_value, inline, alt,
---   fallback, options, follow_text (draw `currentColor` in the text fill).
--- @return any Pandoc RawInline (Typst), Str (fallback), or an empty table
function M.render(opts)
  local typst_path, _, limited = M.ensure_cached(opts.set, opts.icon, opts.query, opts.options)
  if typst_path == nil then
    local id = opts.set .. ':' .. opts.icon
    if not limited and not warned_icons[id] then
      warned_icons[id] = true
      log.log_warning(
        EXTENSION_NAME,
        'Could not retrieve icon "' .. id .. '" for Typst output' ..
        (str.is_empty(opts.fallback) and '.' or '; using fallback.')
      )
    end
    if not str.is_empty(opts.fallback) then
      return pandoc.Str(opts.fallback)
    end
    return {}
  end

  --- @type string
  local height = opts.size_value
  if str.is_empty(height) then
    height = '1em'
  end

  --- @type string
  local alt_arg = ''
  if not str.is_empty(opts.alt) then
    alt_arg = ', alt: "' .. str.escape_typst_string(opts.alt) .. '"'
  end

  --- @type string
  local source = '"' .. str.escape_typst_string(typst_path) .. '"'
  --- @type string
  local draw = 'image'
  if opts.follow_text then
    -- The SVG paints with `currentColor`, which Typst draws black. Read the
    -- file and swap in the text fill, so the icon takes the colour of the text
    -- around it (body, link or heading). `text.fill` needs a `context`, and
    -- only a plain colour has a hex value; a gradient or a tiling falls back
    -- to black, as the unmodified SVG would.
    local svg = 'read(' .. source .. ').replace("currentColor", ' ..
        'if type(text.fill) == color { text.fill.to-hex() } else { "#000000" })'
    if quarto.version < '1.7' then
      -- `image` takes the content of a file only from Typst 0.13, in Quarto 1.7.
      draw = 'image.decode'
    else
      svg = 'bytes(' .. svg .. ')'
    end
    source = svg .. ', format: "svg"'
  end

  --- @type string
  local image = draw .. '(' .. source .. ', height: ' .. height .. alt_arg .. ')'
  if opts.inline then
    image = 'box(baseline: 0.125em, ' .. image .. ')'
  end
  --- @type string
  local code = (opts.follow_text and '#context ' or '#') .. image
  return pandoc.RawInline('typst', code)
end

--- Validate that a length value uses a Typst-supported unit.
--- @param value string|nil
--- @return string|nil The value if Typst-compatible, otherwise nil
function M.typst_length(value)
  if str.is_empty(value) then
    return nil
  end
  --- @cast value string
  local number_part, unit = value:match('^([-+]?%d*%.?%d+)(.*)$')
  if not number_part or unit == '' then
    return nil
  end
  if TYPST_UNITS[unit] then
    return value
  end
  return nil
end

--- Evict cache entries to keep the cache bounded. An entry is a file that has
--- a stamp and an entry name. Age pass first, then a least-recently-used count
--- cap. Lock-free and idempotent; safe to run
--- concurrently across independent renders: the age pass only removes entries
--- unused for `max-age` days (which no live render references, since every use
--- re-stamps), and the count cap never evicts entries used within a short
--- grace window (so an in-flight render's freshly-cached icons are protected).
--- @param options table Cache options resolved from `_schema.yml`:
---   `cache_dir`, `cache_fallback`, `max_age_days` and `max_entries`.
--- @return nil
function M.cleanup(options)
  local reldir = resolve_reldir(options)
  if reldir == nil then
    return
  end
  local dir = project_base() .. '/' .. reldir

  --- @type table<integer, string>|nil
  local listing
  local ok = pcall(function() listing = pandoc.system.list_directory(dir) end)
  if not ok or listing == nil then
    -- Cache directory does not exist yet (nothing rendered): nothing to do.
    return
  end

  --- Both caps come from `_schema.yml`, which declares their defaults. A
  --- document may still write something that is not a number, so the parse
  --- can fail; treat that as no cap rather than as a reason to stop.
  --- @type number
  local max_age_days = tonumber(options.max_age_days) or 0
  --- @type number
  local max_entries = tonumber(options.max_entries) or 0
  --- @type integer
  local now = os.time()

  --- @type table<integer, table>
  local entries = {}
  for _, fname in ipairs(listing) do
    local fspath = dir .. '/' .. fname
    if is_entry_name(fname) and has_stamp(fspath) then
      local used = read_stamp(fspath)
      if used == nil then
        -- Garbled stamp: treat as in use, re-stamp, never evict now.
        touch(fspath)
        used = now
      end
      entries[#entries + 1] = { path = fspath, used = used }
    end
  end

  --- @param entry table
  --- @return nil
  local function remove_entry(entry)
    os.remove(entry.path)
    os.remove(stamp_path(entry.path))
  end

  --- @type table<integer, table>
  local survivors = {}
  if max_age_days > 0 then
    local cutoff = now - math.floor(max_age_days * 86400)
    for _, entry in ipairs(entries) do
      if entry.used < cutoff then
        remove_entry(entry)
      else
        survivors[#survivors + 1] = entry
      end
    end
  else
    survivors = entries
  end

  if max_entries > 0 and #survivors > max_entries then
    -- Oldest first; never evict entries used within the grace window, as a
    -- concurrent render may be relying on them right now.
    local grace = now - GRACE_SECONDS
    table.sort(survivors, function(a, b) return a.used < b.used end)
    local count = #survivors
    for i = 1, #survivors do
      if count <= max_entries then break end
      if survivors[i].used >= grace then break end
      remove_entry(survivors[i])
      count = count - 1
    end
  end
end

-- ============================================================================
-- MODULE EXPORT
-- ============================================================================

return M
