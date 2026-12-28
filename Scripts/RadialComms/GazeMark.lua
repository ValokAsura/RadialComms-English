-- RadialComms - gaze mark: dot + line (spec 002-Linea-puntero)
--
-- Calculates WHERE to draw the dot that marks where the head is pointing, and whether there is a line
-- from the center to it. Geometry only: it does not decide which wedge is chosen (that is Pointer.lua).
-- PURE module: uses neither DCS nor dxgui; it is tested outside the game.
--
--   local m = GazeMark.new({ scale = 15, deadzone = 7, radius = 220 })
--   local x, y, line = m.compute(dYaw, dPitch)
--       x, y : position of the dot in pixels relative to the center of the wheel
--              (positive x = right; positive y = DOWN, as on screen)
--       line : true if the line must be drawn (turn outside the dead zone)

local M = {}

local DEFAULT_SCALE = 15   -- degrees of turn at which the dot reaches the edge
local DEFAULT_DEADZONE = 7 -- degrees; the same dead zone that Pointer.lua uses

-- positive finite number, or the default value
local function positive(v, default)
    if type(v) == "number" and v > 0 and v == v and v < math.huge then
        return v
    end
    return default
end

-- Positions {x, y} of the small dots that form the line: one every `step` pixels from the center
-- toward the point (x, y), at most `n`, and none farther from the center than the point.
function M.segments(x, y, n, step)
    local out = {}
    local dist = math.sqrt(x * x + y * y)
    if dist == 0 then
        return out
    end
    local ux, uy = x / dist, y / dist
    for i = 1, n do
        local d = step * i
        if d > dist then
            break
        end
        out[i] = { x = ux * d, y = uy * d }
    end
    return out
end

function M.new(opts)
    opts = type(opts) == "table" and opts or {}
    local scale = positive(opts.scale, DEFAULT_SCALE)
    local deadzone = positive(opts.deadzone, DEFAULT_DEADZONE)
    local radius = positive(opts.radius, 1)

    local self = {}

    function self.compute(dYaw, dPitch)
        local turn = math.sqrt(dYaw * dYaw + dPitch * dPitch)
        if turn == 0 then
            return 0, 0, false
        end
        -- proportional to the turn, capped at the edge of the wheel
        local k = math.min(turn, scale) / scale * radius / turn
        return dYaw * k, -dPitch * k, turn >= deadzone
    end

    return self
end

return M
