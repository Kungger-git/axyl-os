-- Steam Deck / SteamOS overrides. Loaded last from hyprland.lua via pcall so a
-- normal Axyl install never requires this file.

-- LCD Deck is 1280x800@60; OLED is 1280x800@90. The panel reports native
-- 800x1280 portrait, so transform 3 rotates it into landscape, and scale 1
-- keeps the full 1280x800 logical resolution.
hl.monitor({
  output    = "eDP-1",
  mode      = "preferred",
  position  = "0x0",
  scale     = 1,
  transform = 3,
})
hl.monitor({ output = "", mode = "preferred", position = "auto", scale = 1 })

hl.config({
  input = {
    kb_layout    = "us",
    follow_mouse = 1,
    sensitivity  = 0.0,
    accel_profile = "adaptive",
    touchpad = {
      natural_scroll     = true,
      tap_to_click       = true,
      clickfinger_behavior = true,
      scroll_factor      = 0.8,
    },

    -- The digitizer reports the panel's native portrait frame (0x0-800x1280),
    -- so without this Hyprland stretches it over the rotated 1280x800 output
    -- and every tap lands far from where it was made. The global option also
    -- covers OLED Decks, whose touch controller has a different name.
    touchdevice = {
      transform = 3,
    },
  },
})

-- Four-finger horizontal swipe switches workspaces (three fingers is left to
-- the applications).
hl.gesture({ fingers = 4, direction = "horizontal", action = "workspace" })

-- The touchscreen needs no per-device entry: its transform is the input-wide
-- `touchdevice` option above, which follows the panel rotation set here.

-- Touch gestures -------------------------------------------------------------
-- The state lives in two files so the Deck app and this config cannot drift:
-- `gestures` (on/off) and `gesture-sensitivity` (1-10). Both are written by
-- `axyl-deck-gesture`; a missing file keeps the defaults below.
local home = os.getenv("HOME") or ""
local gesture_state = home .. "/.local/state/axyl-deck"
local plugin_dir = home .. "/.local/share/axyl-deck/plugins"

local function read_setting(name, fallback)
  local handle = io.open(gesture_state .. "/" .. name, "r")
  if not handle then return fallback end
  local value = handle:read("l") or fallback
  handle:close()
  value = value:gsub("^%s+", ""):gsub("%s+$", "")
  if value == "" then return fallback end
  return value
end

local function plugin_built(name)
  local handle = io.open(plugin_dir .. "/" .. name .. ".so", "r")
  if not handle then return false end
  handle:close()
  return true
end

-- The helpers live in ~/.local/bin, which axyl-hyprland-session adds to PATH;
-- the explicit path keeps them working if the session is started another way.
local function local_bin(name)
  local path = home .. "/.local/bin/" .. name
  local handle = io.open(path, "r")
  if not handle then return name end
  handle:close()
  return '"' .. path .. '"'
end

local gestures_on = read_setting("gestures", "on") ~= "off"
local gesture_sensitivity = tonumber(read_setting("gesture-sensitivity", "5")) or 5
gesture_sensitivity = math.max(1, math.min(10, gesture_sensitivity))

local function state_file_exists(name)
  local handle = io.open(gesture_state .. "/" .. name, "r")
  if not handle then return false end
  handle:close()
  return true
end

-- A fullscreen game or video keeps the screen to itself: hyprgrass still sees
-- the touches, so every bound action checks this before it does anything.
-- pw is guarded because the query API is newer than the earliest supported
-- Hyprland.
local function fullscreen_focused()
  local ok, win = pcall(hl.get_active_window)
  if not ok or type(win) ~= "table" then return false end
  local mode = win.fullscreen
  return type(mode) == "number" and mode >= 2
end

local function gesture_allowed()
  return gestures_on and not fullscreen_focused()
end

-- hyprgrass claims a touch as soon as a bind matches, so over a fullscreen
-- window the binds must not exist at all, or the game would lose its touches.
-- The watcher daemon writes this marker and reloads the config when the focus
-- enters or leaves fullscreen; the actions still re-check the live window.
local gestures_active = gestures_on and not state_file_exists("fullscreen")

-- `hl.plugin.load` only registers the path; Hyprland loads it after the config
-- pass and then reloads once, which is when the binds below register.
-- Plugin loads are allowed by default, but a user who turned on
-- ecosystem:enforce_permissions would otherwise get a prompt on start. The
-- rule is a regex over the path Hyprland checks, and it is only imported on
-- the first launch, so it stays in place across config reloads.
pcall(hl.permission, { binary = ".*/axyl-deck/plugins/.*", type = "plugin", mode = "allow" })
if hl.plugin and hl.plugin.load then
  if plugin_built("hyprgrass") then
    hl.plugin.load(plugin_dir .. "/hyprgrass.so")
  end
  if plugin_built("hymission") then
    hl.plugin.load(plugin_dir .. "/hymission.so")
  end
end

-- Native touch workspace swipe: it is the only swipe Hyprland animates 1:1
-- under the finger, and it only starts from the left/right screen edge.
-- Native options are not reset between Lua config passes, so the inactive
-- state has to switch the swipe off explicitly.
hl.config({
  gestures = {
    workspace_swipe_touch        = gestures_active,
    workspace_swipe_touch_invert = false,
    workspace_swipe_cancel_ratio = 0.15,
  },
})

local hyprgrass = hl.plugin and hl.plugin.hyprgrass
if hyprgrass then
  hl.config({
    plugin = {
      hyprgrass = {
        -- 1-10 from the Deck app; hyprgrass treats this as swipe distance.
        sensitivity = gesture_sensitivity * 0.5,
        long_press_delay = 400,
        -- In pixels. The panel is 1280x800, so the stock 10 px band is under
        -- 2 mm and a fingertip rarely starts inside it.
        edge_margin = 48,
        resize_on_border_long_press = false,
      },
    },
  })
end

if gestures_active and hyprgrass then
  local cli = local_bin("axyl-deck-gesture")
  local function run(action)
    if not gesture_allowed() then return end
    hl.exec_cmd(cli .. " " .. action)
  end

  -- One finger up from the bottom edge: overview. Hyprland 0.56's hyprgrass
  -- edge gestures take no finger count, so the second finger of an edge swipe
  -- cannot be told apart from the first; the keyboard uses a two-finger tap.
  hyprgrass.bind({
    pattern = { kind = "edge", origin = "down", direction = "up" },
    action = function() run("overview") end,
  })

  -- Two finger tap: on-screen keyboard.
  hyprgrass.bind({
    pattern = { kind = "tap", fingers = 2 },
    action = function() run("osk") end,
  })

  -- Three fingers down: close the window under the gesture.
  hyprgrass.bind({
    pattern = { kind = "swipe", fingers = 3, direction = "down" },
    action = function() run("close") end,
  })

  -- Three fingers sideways: the Rofi window list.
  hyprgrass.bind({
    pattern = { kind = "swipe", fingers = 3, direction = "left" },
    action = function() run("switcher") end,
  })
  hyprgrass.bind({
    pattern = { kind = "swipe", fingers = 3, direction = "right" },
    action = function() run("switcher") end,
  })

  -- Three finger tap: region screenshot.
  hyprgrass.bind({
    pattern = { kind = "tap", fingers = 3 },
    action = function() run("screenshot") end,
  })

  -- Two finger hold: grab the window. hyprgrass calls this action on press and
  -- on release and warps the pointer to the fingers; the watcher daemon follows
  -- that pointer. Hyprland's own window drag is not used: it picks its target
  -- from the pointer, which on a touchscreen is wherever the last touch left
  -- it. The marker is written and removed right here instead of through
  -- `axyl-deck-gesture drag` so the release lands before hyprgrass warps the
  -- pointer back, which the watcher would otherwise read as a finger move.
  local drag_marker = gesture_state .. "/drag"
  hyprgrass.bind({
    pattern = { kind = "longpress", fingers = 2 },
    mouse = true,
    action = function()
      if state_file_exists("drag") then
        os.remove(drag_marker)
        return
      end
      if not gesture_allowed() then return end
      local handle = io.open(drag_marker, "w")
      if handle then
        handle:write(string.format("%d\n", os.time()))
        handle:close()
      end
    end,
  })
end

-- The stock Super+W browser bind points at Brave, which the Deck may not have.
-- hl.bind appends, so the original binds must be removed first.
pcall(hl.unbind, "SUPER + W")
pcall(hl.unbind, "SUPER + L")
hl.bind("SUPER + W",         hl.dsp.exec_cmd("axyl-switch steam"), { description = "Steam Big Picture" })
hl.bind("SUPER + SHIFT + W", hl.dsp.exec_cmd("axyl-switch steam"), { description = "Steam Big Picture" })
hl.bind("SUPER + SHIFT + K", hl.dsp.exec_cmd("axyl-osk toggle"),   { description = "On-screen keyboard" })
hl.bind("SUPER + CTRL + K",  hl.dsp.exec_cmd("axyl-osk toggle"),   { description = "On-screen keyboard (alt)" })
hl.bind("SUPER + SHIFT + Escape", hl.dsp.exec_cmd("axyl-switch game --yes"), { description = "Return to Steam Game Mode" })

-- Desktop targets for the controller bridge in steamdeck/CONTROLS.md: Y opens
-- the Axyl app, L1/R1 step through workspaces and Quick Access opens the Deck
-- hardware controls.
hl.bind("SUPER + SHIFT + Z", hl.dsp.exec_cmd("axyl-switch gui"), { description = "Axyl Deck app" })
hl.bind("SUPER + SHIFT + O", hl.dsp.exec_cmd("axyl-switch controls"), { description = "Deck Controls" })
hl.bind("SUPER + Page_Up",   hl.dsp.focus({ workspace = "e-1" }), { description = "Previous workspace" })
hl.bind("SUPER + Page_Down", hl.dsp.focus({ workspace = "e+1" }), { description = "Next workspace" })

-- Accelerometer auto-rotation. The panel is portrait-native, so the landscape
-- baseline is transform 3 (the monitor rule above) and the daemon derives the
-- other three from it, writing the same value to input:touchdevice:transform.
-- Locking holds whatever is on screen; the state lives in $XDG_RUNTIME_DIR.
hl.bind("SUPER + ALT + R", hl.dsp.exec_cmd("~/.config/hypr/scripts/auto-rotate toggle"),
  { description = "Toggle auto-rotate" })

-- hyprlock is a fullscreen window, so the on-screen keyboard (a layer surface)
-- cannot be drawn above it. Locking on a Deck with no hardware keyboard would
-- be a lockout, so the bind explains the situation instead.
hl.bind("SUPER + L", hl.dsp.exec_cmd(
  "notify-send -a Axyl -t 4000 'Locking is disabled' 'The Deck has no hardware keyboard, so the lock screen cannot be unlocked. Use the power button to sleep, or attach a keyboard and run hyprlock.'"
), { description = "Lock (unavailable without a keyboard)" })

-- The session app is a dialog, not a tiled window.
hl.window_rule({
  name  = "axyl-switch-float",
  match = { class = "^(axyl-switch)$" },
  float = true,
  size  = "760 680",
  center = true,
})

-- The power key is handled only while this session runs: a short press opens
-- the Deck power menu, a long hold is left to the EC force-off. axyl-deck-input
-- reads the controller's HID reports and injects real uinput keyboard/mouse
-- events, because Steam Input injects through XTest, which never reaches native
-- Wayland windows. Steam stays in the background for Big Picture.
--
-- The gesture watcher pauses the touch workspace swipe over fullscreen windows
-- and turns a window drag that reaches a screen edge into a workspace move. It
-- reads the gesture state itself, so it also works when gestures are switched
-- on later from the Deck app (which reloads this config).
hl.on("hyprland.start", function()
  hl.exec_cmd("axyl-powerd")
  hl.exec_cmd("axyl-deck-input")
  hl.exec_cmd(local_bin("axyl-deck-gesture-watch"))
  hl.exec_cmd("~/.config/hypr/scripts/auto-rotate daemon")
  hl.exec_cmd("steam -silent")
end)

-- Super + Tab is the keyboard path to the same overview as the bottom edge
-- swipe; grouping is still on Super + Shift + Tab and Super + Ctrl + Tab.
pcall(hl.unbind, "SUPER + TAB")
hl.bind("SUPER + TAB", hl.dsp.exec_cmd(local_bin("axyl-deck-gesture") .. " overview"),
  { description = "Window overview" })
