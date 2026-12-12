-- Shared values. Use in other modules with:  local v = require("conf.variables")

-- A platform can override the browser with AXYL_BROWSER; the Raspberry Pi
-- image ships chromium because brave-bin is x86_64-only. os.getenv is wrapped
-- because a sandboxed Lua runtime may not expose the os table.
local function env(name, fallback)
  local ok, value = pcall(function() return os.getenv(name) end)
  if ok and type(value) == "string" and value ~= "" then
    return value
  end
  return fallback
end

return {
  mainMod     = "SUPER",

  terminal    = "foot",
  fileManager = "dolphin",
  menu        = "rofi -show drun -theme ~/.config/rofi/style.rasi",
  browser     = env("AXYL_BROWSER", "brave-wayland"),
  reload      = "hyprctl reload",
}
