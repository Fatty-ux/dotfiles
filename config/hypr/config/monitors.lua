-- Written by the Monitors tab in JoeOS. Change your screens there, not here.

-- any screen that isn't listed below: its best resolution at its fastest refresh rate
hl.monitor({ output = "", mode = "highres", position = "auto", scale = "auto" })

-- older settings, for screens that weren't plugged in
hl.monitor({ output = "HDMI-A-1", mode = "1920x1080@60", position = "auto", scale = 1 })
hl.monitor({ output = "DP-2", mode = "1920x1080@165", position = "auto", scale = 1 })

-- your screens
-- C27G4Z (on DP-3)
hl.monitor({ output = "desc:AOC C27G4Z 1O0R7WB009302", mode = "1920x1080@280.00", position = "0x0", scale = "1", transform = 0, vrr = 0, bitdepth = 8, cm = "srgb", sdrbrightness = 1.0, mirror = "", disabled = false })

-- games open on your main screen
hl.on("hyprland.start", function() hl.exec_cmd("sh -c 'sleep 4; python3 \"$HOME/.config/quickshell/scripts/monitors.py\" primary'") end)
