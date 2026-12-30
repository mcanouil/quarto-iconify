--- Stops the write of a cache entry at the rename that puts it in place, and
--- checks that the stamp is already there.
--- Run by `cleanup.sh`, which gives the repository root and a temporary folder.

local root, work = arg[1], arg[2]

quarto = {
  project = { directory = work },
  utils = {
    resolve_path = function(path) return root .. '/_extensions/iconify/' .. path end
  }
}
-- Plain Lua reads a dot in a path as a folder separator, so load the modules
-- by their path.
require = function(path) return dofile(path .. '.lua') end
pandoc.mediabag.fetch = function() return 'image/svg+xml', '<svg></svg>' end

local rename = os.rename
local stamped = nil
os.rename = function(from, to)
  if to:sub(-4) == '.svg' then
    local stamp = io.open(to .. '.used', 'rb')
    stamped = stamp ~= nil
    if stamp then stamp:close() end
    error('interrupted')
  end
  return rename(from, to)
end

local typst = dofile(root .. '/_extensions/iconify/_modules/typst.lua')
pcall(typst.ensure_cached, 'mdi', 'home', '', { cache_dir = 'icons' })
os.exit(stamped == true and 0 or 1)
