-- RadialComms v0.1 - Startup hook
-- Copy to: Saved Games\DCS\Scripts\Hooks\
-- This file only loads the main module and registers the DCS callbacks.
-- If something fails, the error is left in dcs.log with the prefix [RadialComms].

local function loadRadialComms()
    local lfs = require("lfs")
    local path = lfs.writedir() .. "Scripts/RadialComms/RadialComms.lua"

    local chunk, err = loadfile(path)
    if not chunk then
        error("could not read " .. path .. ": " .. tostring(err))
    end

    local mod = chunk()
    mod.start()

    local handler = {}

    function handler.onSimulationFrame()
        mod.onFrame()
    end

    function handler.onMissionLoadEnd()
        mod.onMissionLoadEnd()
    end

    function handler.onSimulationStop()
        mod.onSimulationStop()
    end

    DCS.setUserCallbacks(handler)
    net.log("[RadialComms] Hook loaded (v0.1)")
end

local ok, err = pcall(loadRadialComms)
if not ok then
    net.log("[RadialComms] Error while loading: " .. tostring(err))
end
