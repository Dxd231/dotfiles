-- Scroll wheel seeks through subtitle lines, rate-limited so a fast spin
-- doesn't skip a pile of lines.
local mp = require 'mp'

local COOLDOWN = 0.18
local last = 0

local function step(dir)
    return function()
        local now = mp.get_time()
        if now - last < COOLDOWN then return end
        last = now
        mp.commandv("sub-seek", dir)
    end
end

mp.add_forced_key_binding("WHEEL_DOWN", "wheel-prev", step("-1"))
mp.add_forced_key_binding("WHEEL_UP", "wheel-next", step("1"))
