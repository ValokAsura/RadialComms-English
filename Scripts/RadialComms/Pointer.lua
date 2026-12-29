-- RadialComms - wheel pointer: cursor + gaze (spec 001-Botones)
--
-- Decides WHICH wedge is highlighted from two sources: the mouse cursor and the gaze
-- (head orientation). The source that changed last wins; if that source points at
-- nothing, the other one is used.
-- PURE module: uses neither DCS nor a clock; it is tested outside the game.
--
--   local p = Pointer.new({ deadzone = 7 })
--   p.mouse(sector)           -- sector under the cursor: nil (outside), 0 (center) or 1-8
--   p.gaze(dYaw, dPitch)      -- head deviation in degrees from the reference
--   p.current()               -- nil, 0 (center) or 1-8: what must be highlighted
--
-- Sectors: 1 = top, numbered clockwise (positive yaw = right, positive pitch = up).

local P = {}

local DEFAULT_DEADZONE = 7 -- degrees

-- positive finite number, or the default value
local function positive(v, default)
    if type(v) == "number" and v > 0 and v == v and v < math.huge then
        return v
    end
    return default
end

-- Sector 1-8 from the deviation in degrees; nil inside the dead zone.
function P.sectorFromDelta(dYaw, dPitch, deadzone)
    if math.sqrt(dYaw * dYaw + dPitch * dPitch) < deadzone then
        return nil
    end
    local deg = math.deg(math.atan2(dYaw, dPitch)) -- 0 = up, positive = right
    if deg < 0 then
        deg = deg + 360
    end
    return math.floor((deg + 22.5) / 45) % 8 + 1
end

function P.new(opts)
    opts = type(opts) == "table" and opts or {}
    local deadzone = positive(opts.deadzone, DEFAULT_DEADZONE)

    -- hasItem(sec): the wedge has an option in the current menu (by default, they all do)
    local hasItem = type(opts.hasItem) == "function" and opts.hasItem or function() return true end

    -- centerAlways(): true if the center must be highlighted whenever the gaze is in the dead zone
    -- (in a submenu, where the center is "back"). Not by default: it must be "armed" (see below).
    local centerAlways = type(opts.centerAlways) == "function" and opts.centerAlways or function() return false end

    local self = {}
    local mouseSec, gazeSec = nil, nil
    local gazeSeen = false -- some gaze data has already arrived
    local last = nil -- "mouse" or "gaze": the source that changed last

    -- "Armed" center (main menu): the gaze only highlights the center (0) on returning to the dead zone
    -- AFTER having looked at a wedge with an option. That way, right after opening the wheel or returning to
    -- the main menu, a short press does not close the wheel by accident. In a submenu (centerAlways)
    -- it does not need arming: looking at the center always highlights it, to go back.
    local armed = false
    local gazeRaw = nil -- sector the head is pointing at now (1-8), or nil in the dead zone
    local skipSec = nil -- wedge already being looked at when the level changed: does not arm the center

    function self.mouse(sec)
        if sec ~= mouseSec then
            mouseSec = sec
            last = "mouse"
        end
    end

    function self.gaze(dYaw, dPitch)
        local raw = P.sectorFromDelta(dYaw, dPitch, deadzone)
        if raw and raw ~= skipSec and hasItem(raw) then
            armed = true
        end
        gazeRaw = raw
        gazeSeen = true
        local sec = raw
        if sec == nil and (armed or centerAlways()) then
            sec = 0
        end
        if sec ~= gazeSec then
            gazeSec = sec
            last = "gaze"
        end
    end

    -- Opening the wheel creates a new pointer; reset() is for each change of menu level.
    -- It does not touch the cursor.
    function self.reset()
        armed = false
        skipSec = gazeRaw
        gazeSec = gazeRaw
        if gazeSec == nil and gazeSeen and centerAlways() then
            gazeSec = 0
        end
    end

    function self.current()
        local first, second
        if last == "gaze" then
            first, second = gazeSec, mouseSec
        else
            first, second = mouseSec, gazeSec
        end
        if first ~= nil then
            return first
        end
        return second
    end

    return self
end

return P
