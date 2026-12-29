-- RadialComms - single-button gesture (spec 001-Botones)
--
-- Tells a LONG press (opens/closes the wheel) from a SHORT one (clicks what is highlighted) on one button.
-- PURE module: uses neither DCS nor its own clock; time (in seconds) always comes in as a parameter,
-- so it can be tested outside the game.
--
--   local g = Gesture.new({ longSec = 1.0 })
--   g.down(t)                 -- the button is pressed
--   g.tick(t)                 -- every frame; returns "toggle" when the threshold is reached (without releasing)
--   g.up(t, wheelOpen)        -- the button is released; returns "click", "toggle" or nil
--   g.reset()                 -- discards the press in progress (mission/aircraft change)

local G = {}

local DEFAULT_LONG = 1.0 -- default long press threshold (s)
local DEFAULT_MIN = 0.05 -- anything below this is discarded as button noise (s)

-- positive finite number, or the default value
local function positive(v, default)
    if type(v) == "number" and v > 0 and v == v and v < math.huge then
        return v
    end
    return default
end

function G.new(opts)
    opts = type(opts) == "table" and opts or {}
    local longSec = positive(opts.longSec, DEFAULT_LONG)
    local minSec = positive(opts.minSec, DEFAULT_MIN)

    local self = {}
    local downT = nil   -- moment it was pressed, or nil if no press is in progress
    local fired = false -- the long press has already fired

    function self.down(t)
        -- a new press replaces a lost one (e.g. if the 'release' never arrived)
        downT = t
        fired = false
    end

    function self.tick(t)
        if downT and not fired and t - downT >= longSec then
            fired = true
            return "toggle"
        end
        return nil
    end

    function self.up(t, wheelOpen)
        if not downT then
            return nil
        end
        local dur = t - downT
        local wasFired = fired
        downT, fired = nil, false

        if wasFired then
            return nil          -- the long press already acted: releasing does not click
        end
        if dur >= longSec then
            return "toggle"     -- released right at the threshold, with no tick before: counts as long
        end
        if dur < minSec then
            return nil          -- button noise
        end
        if wheelOpen then
            return "click"
        end
        return nil
    end

    function self.reset()
        downT, fired = nil, false
    end

    return self
end

return G
