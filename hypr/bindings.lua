-- Keep only your personal keybinding overrides here. Add new bindings with
-- o.bind or replace defaults with o.rebind.

-- See current bindings and descriptions:
--   omarchy menu keybindings --print

-- To disable every Omarchy default binding, set this in
-- ~/.config/hypr/hyprland.lua before require("default.hypr.omarchy"), then add
-- only the bindings you want below:
--   omarchy_default_bindings = false

-- To disable only the preinstalled app/webapp bindings, set this in the same
-- place in ~/.config/hypr/hyprland.lua:
--   omarchy_preinstalled_bindings = false

-- Add a new binding. xdg-terminal-exec opens the default terminal.
-- o.bind("SUPER + SHIFT + R", "SSH", "xdg-terminal-exec -e ssh your-server")

-- Change an existing binding. o.rebind takes the same arguments as o.bind.
-- This example replaces the default file manager with Flea.
-- o.rebind("SUPER + SHIFT + F", "File manager", { launch = "flea" })

-- Disable a default binding without replacing it.
-- hl.unbind("SUPER + SHIFT + B")

-- Logitech MX Keys examples:
-- o.bind("SUPER + H", nil, "voxtype record toggle")
-- o.bind("SUPER + PERIOD", nil, { panel = "omarchy.emojis" })

-- Emojis (replaces: background switcher, still on SUPER + CTRL + W).
-- Vicinae sets its own shortcut, in its settings.
o.rebind("SUPER + CTRL + SPACE", "Emojis", { panel = "omarchy.emojis" })

-- Path picker (replaces: toggle locking on idle, still in the Toggle menu).
o.rebind("SUPER + CTRL + I", "Insert path", { panel = "vieitesss.paths" })

-- brex is a terminal, so universal copy and paste (and the path picker) must
-- press Ctrl+Shift+C/V in it. The tag also adds transparency; keep brex opaque.
o.window("brex", { tag = "+terminal", opacity = "1 1" })

-- Recado agent panel (replaces: Audio, moved to SUPER + ALT + A).
o.rebind("SUPER + CTRL + A", "Recado", { panel = "vieitesss.recado" })

-- Audio (moved from SUPER + CTRL + A for Recado).
o.rebind("SUPER + ALT + A", "Audio", { panel = "omarchy.audio" })

-- Vim-style focus.
o.bind("SUPER + SHIFT + H", "Focus on left window", hl.dsp.focus({ direction = "l" }))
o.bind("SUPER + SHIFT + J", "Focus on below window", hl.dsp.focus({ direction = "d" }))
o.bind("SUPER + SHIFT + K", "Focus on above window", hl.dsp.focus({ direction = "u" }))
o.bind("SUPER + SHIFT + L", "Focus on right window", hl.dsp.focus({ direction = "r" }))

-- Float the focused window at 2/3 of the screen, centered (as in Hammerspoon).
-- SUPER + T tiles it again.
o.bind("ALT + SHIFT + C", "Center window at 2/3", function()
  local window = hl.get_active_window()
  local monitor = window and window.monitor
  if not monitor then return end
  local width, height = monitor.width / monitor.scale, monitor.height / monitor.scale
  if monitor.transform % 2 == 1 then width, height = height, width end
  hl.dispatch(hl.dsp.window.float({ window = window, action = "on" }))
  hl.dispatch(hl.dsp.window.resize({ window = window, x = math.floor(width * 2 / 3), y = math.floor(height * 2 / 3) }))
  hl.dispatch(hl.dsp.window.center({ window = window }))
end)

-- Bitwarden vault in Vicinae, through rbw (replaces 1Password on the same key).
o.rebind("SUPER + SHIFT + " .. require("default.hypr.keyboard").key("SLASH"), "Passwords", "vicinae cmd launch @bl4zee1g/store.vicinae.bitwarden:browse-vault")

-- AltGr + h/j/k/l are arrows (keyd), so AltGr no longer starts dictation when
-- held. ALT + SPACE still toggles it.
hl.unbind("ISO_Level3_Shift")

-- Screenshot (replaces: Google Maps web app, still in the app launcher).
o.rebind("SUPER + SHIFT + S", "Screenshot", "omarchy-capture-screenshot")

-- HEY mail is removed (replaces: Email and New email).
hl.unbind("SUPER + SHIFT + E")
hl.unbind("SUPER + SHIFT + ALT + E")
