--- MC Logging - Formatted log output for Quarto Lua filters and shortcodes
--- @module "logging"
--- @license MIT
--- @copyright 2026 Mickaël Canouil
--- @author Mickaël Canouil

local M = {}

-- ============================================================================
-- LOGGING UTILITIES
-- ============================================================================

--- Log an error with the extension prefix, then end the render with exit status 1.
--- Use it when the extension cannot go on. A message that lets the render
--- continue is a warning, so use `log_warning` for it.
--- Format: [extension-name] Message with details.
---
--- In a shortcode, Quarto 2 still writes the page, and ends with exit status 1.
---
--- Engine status: undecided (Quarto 1).
--- Reason: Quarto 1 logs an error raised in a filter and still renders the document, so the function calls `os.exit`.
--- Upstream: not filed
--- Remove when: an error raised in a filter ends the render in Quarto 1.
---
--- @param extension_name string The name of the extension (e.g., "external", "lua-env")
--- @param message string The error message to display
--- @usage M.fail("external", "Could not open file 'example.md'.")
function M.fail(extension_name, message)
  local text = '[' .. extension_name .. '] ' .. message
  quarto.log.error(text)
  -- Engine status: undecided (q2).
  -- Reason: q2 drops the log messages of a filter that calls `os.exit`.
  -- Upstream: not filed
  -- Remove when: q2 shows the messages logged before `os.exit`.
  if not pcall(os.exit, 1) then
    error(text, 0)
  end
end

--- Format and log a warning message with extension prefix.
--- Provides standardised warning messages with consistent formatting across extensions.
--- Format: [extension-name] Message with details.
---
--- @param extension_name string The name of the extension (e.g., "external", "lua-env")
--- @param message string The warning message to display
--- @usage M.log_warning("lua-env", "No variable name provided.")
function M.log_warning(extension_name, message)
  quarto.log.warning('[' .. extension_name .. '] ' .. message)
end

--- Format and log an output message with extension prefix.
--- Provides standardised informational messages with consistent formatting across extensions.
--- Format: [extension-name] Message with details.
---
--- @param extension_name string The name of the extension (e.g., "lua-env")
--- @param message string The informational message to display
--- @usage M.log_output("lua-env", "Exported metadata to: output.json")
function M.log_output(extension_name, message)
  quarto.log.output('[' .. extension_name .. '] ' .. message)
end

--- Format and log a debug message with extension prefix.
--- Provides standardised debug messages with consistent formatting across extensions.
--- Format: [extension-name] Message with details.
---
--- @param extension_name string The name of the extension (e.g., "lua-env")
--- @param message string The debug message to display
--- @usage M.log_debug("lua-env", "Variable 'x' has value: 42")
function M.log_debug(extension_name, message)
  quarto.log.debug('[' .. extension_name .. '] ' .. message)
end

-- ============================================================================
-- MODULE EXPORT
-- ============================================================================

return M
