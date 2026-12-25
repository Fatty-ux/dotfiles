-- CachyOS Hyprland Configuration

require("config.animations")
require("config.autostart")
require("config.colors")
require("config.decorations")
require("config.variables")
require("config.environment")
require("config.inputs")
require("config.binds")
require("config.misc")
require("config.monitors")
require("config.windowrules")
require("config.workspaces")
hl.env("QT_QPA_PLATFORMTHEME", "qt6ct")

-- RecompLauncher: tile it like a normal window instead of floating
hl.window_rule({
    name = "recomplauncher-tile",
    match = { class = "^recomplauncher$" },
    tile = true,
})

-- RecompLauncher: tile it like a normal window instead of floating
hl.window_rule({
    name = "recomplauncher-tile",
    match = { class = "^recomplauncher$" },
    tile = true,
})

-- (the Monitors menu does this now) hl.on("hyprland.start", function() hl.exec_cmd("sh -c \"sleep 3; xrandr --output DP-2 --primary\"") end)
hl.window_rule({ match = { fullscreen = true }, confine_pointer = true })
