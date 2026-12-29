-- RadialComms v0.1 - Main module
-- Radial communications wheel that works on top of any DCS module.
--
-- STATUS: v0.1 is a skeleton. The wheel and the diagnostic probe are
-- written following the dxgui API used by other mods (dcs-scratchpad),
-- but it has NOT been possible to test them inside DCS. Check Logs\RadialComms.log
-- after the first test: everything that happened is recorded there.

local M = {}

function M.start()
    package.path = package.path .. ";.\\Scripts\\?.lua;.\\Scripts\\UI\\?.lua;"

    local lfs = require("lfs")
    local Window = require("Window")
    local Panel = require("Panel")
    local Button = require("Button")
    local Static = require("Static")
    local Skin = require("Skin")
    local dxgui = require("dxgui")

    ----------------------------------------------------------------------
    -- Own log
    ----------------------------------------------------------------------
    local logFile = io.open(lfs.writedir() .. [[Logs\RadialComms.log]], "w")

    local function log(str)
        if logFile and str then
            logFile:write("[" .. os.date("%H:%M:%S") .. "] " .. tostring(str) .. "\r\n")
            logFile:flush()
        end
    end

    ----------------------------------------------------------------------
    -- Configuration (with default values if the file does not exist)
    ----------------------------------------------------------------------
    local defaultConfig = {
        hotkey = "Ctrl+Shift+q", -- open/close the wheel (key names: dxgui\bind\KeyNames.txt)
        closeAfterAction = true, -- close the wheel after running an action
        runProbe = false,        -- (diagnostics) write to the log which parts of the native menu are accessible
        headProbe = false,       -- (diagnostics) record the camera/head orientation while the wheel is open
        longPressSeconds = 1.0,  -- seconds holding the joystick button to open/close the wheel
        headProbeInterval = 0.5, -- seconds between samples
        headProbeSamples = 60,   -- maximum samples per opening (60 x 0.5 s = 30 s)
        headSelect = true,       -- highlight wedges with the head (VR / TrackIR); the button chooses
        headDeadzone = 7,        -- degrees of turn from the initial position before a sector is highlighted
        headMark = true,         -- draw the dot and line that mark where the head is pointing
        headMarkScale = 15,      -- degrees of turn at which the dot reaches the edge of the wheel
    }

    local defaultMenu = {
        title = "Communications",
        items = {
            {
                label = "Test message",
                action = {
                    type = "mission_lua",
                    code = 'trigger.action.outText("RadialComms: the wheel works", 6)',
                },
            },
            {
                label = "ATC",
                items = {
                    { label = "Request startup", action = { type = "radio_item", path = { "ATC", "Request Startup" } } },
                    { label = "Request taxi", action = { type = "radio_item", path = { "ATC", "Request Taxi" } } },
                },
            },
            {
                label = "Scan radio menu",
                action = { type = "radio_scan" },
            },
            {
                label = "Dump active dialog",
                action = { type = "radio_dump", start = "dialog" },
            },
        },
    }

    -- Loads a Lua file that returns a table, in an empty environment (no access to functions).
    local function loadTable(path)
        local chunk, err = loadfile(path)
        if not chunk then
            return nil, err
        end
        setfenv(chunk, {})
        local ok, res = pcall(chunk)
        if ok and type(res) == "table" then
            return res
        end
        return nil, tostring(res)
    end

    local config = {}
    for k, v in pairs(defaultConfig) do
        config[k] = v
    end

    do
        local userCfg, err = loadTable(lfs.writedir() .. "Config/RadialCommsConfig.lua")
        if userCfg then
            for k, v in pairs(userCfg) do
                config[k] = v
            end
            log("Config loaded from Config/RadialCommsConfig.lua")
        else
            log("Default config (" .. tostring(err) .. ")")
        end
    end

    local menuRoot
    do
        local userMenu, err = loadTable(lfs.writedir() .. "Config/RadialCommsMenu.lua")
        if userMenu then
            menuRoot = userMenu
            log("Menu loaded from Config/RadialCommsMenu.lua")
        else
            menuRoot = defaultMenu
            log("Default menu (" .. tostring(err) .. ")")
        end
    end

    ----------------------------------------------------------------------
    -- State
    ----------------------------------------------------------------------
    local window = nil
    local windowDefaultSkin = nil
    local windowSkinHidden = Skin.windowSkinChatMin()
    local panel = nil

    local isHidden = true
    local inMission = false
    local stack = { menuRoot } -- menu stack (the last one is the current one)
    local probeDone = false
    local statusMsg = nil   -- short notice shown in the wheel's title bar
    local joy = nil         -- joystick button (JoyButton.lua)
    local gesture = nil     -- long/short press of that button (Gesture.lua)
    local PointerMod = nil  -- Pointer.lua module (cursor + gaze)
    local pointer = nil     -- pointer of the open wheel: decides which wedge is highlighted
    local GazeMarkMod = nil -- GazeMark.lua module (geometry of the gaze dot and line)
    local gazeMark = nil    -- nil if the gaze mark is disabled
    local toggleWheel       -- opens/closes the wheel (defined below)
    local render, setStatus -- defined below (declared here so that runAction can see them)
    local wedge = nil       -- widgets of the wedge style (nil if they could not be created)
    local radioState = nil  -- Lua state where the native radio menu lives ("local", "gui", ...)
    local detectRadioState  -- defined below (the diagnostic probe uses it too)

    local TITLE_H = 20 -- height of the window's title bar
    local winW, winH = 440, 440 + 22
    local WEDGE_S, WEDGE_STRIP = 440, 22     -- side of the wheel image and title strip
    local WEDGE_R_IN, WEDGE_R_LABEL = 64, 134 -- radius of the central circle / radius of the labels
    local WEDGE_R_OUT = 204                   -- outer edge of the wedges
    -- gaze mark: 16 px dot and a line made of small 6 px dots, one every 4 px
    local MARK_DOT, MARK_SEG, MARK_STEP = 16, 6, 4
    local MARK_SEGS = math.floor(WEDGE_R_OUT / MARK_STEP)
    -- Available wedge colors (each has its own images in img\\); "color" in the menu picks one
    local THEMES = { "blue", "green", "amber", "teal", "purple", "red", "grey" }
    local THEME_OK = {}
    for _, t in ipairs(THEMES) do THEME_OK[t] = true end

    ----------------------------------------------------------------------
    -- Diagnostic probe: which parts of the native radio menu are accessible
    -- from a Hook. It does not import (require) anything from the native UI, to
    -- avoid causing side effects; it only inspects and lists.
    ----------------------------------------------------------------------
    local function matchesRadio(name)
        local n = string.lower(tostring(name))
        return string.find(n, "radio", 1, true)
            or string.find(n, "command", 1, true)
            or string.find(n, "dialog", 1, true)
            or string.find(n, "menu", 1, true)
    end

    local function runProbe()
        log("===== DIAGNOSTIC PROBE =====")

        local okUnit, unit = pcall(function() return DCS.getPlayerUnitType() end)
        log("Player unit: " .. tostring(okUnit and unit or "n/d"))

        local count = 0
        for name, _ in pairs(package.loaded) do
            if matchesRadio(name) then
                log("package.loaded: " .. tostring(name))
                count = count + 1
            end
        end
        log("Loaded modules with a related name: " .. count)

        count = 0
        for k, v in pairs(_G) do
            if type(k) == "string" and matchesRadio(k) then
                log("_G." .. k .. " (" .. type(v) .. ")")
                count = count + 1
            end
        end
        log("Globals with a related name: " .. count)

        local dir = lfs.currentdir() .. "/Scripts/UI/RadioCommandDialogPanel"
        local mode = lfs.attributes(dir, "mode")
        log("Native menu folder: " .. dir .. " -> " .. tostring(mode))
        if mode == "directory" then
            for name in lfs.dir(dir) do
                if name ~= "." and name ~= ".." then
                    log("  " .. name)
                end
            end
        end

        log("net.dostring_in available: " .. tostring(type(net.dostring_in) == "function"))
        if inMission then
            local ok, res = pcall(net.dostring_in, "mission", 'return "ok-mission"')
            log("'mission' environment test: ok=" .. tostring(ok) .. " res=" .. tostring(res))
        else
            log("'mission' environment test skipped (no mission loaded)")
        end

        if inMission then
            log("State where the native radio menu lives: " .. tostring(detectRadioState()))
        end

        log("===== END OF PROBE =====")
    end

    ----------------------------------------------------------------------
    -- Head probe (VR): records the camera orientation while
    -- the wheel is open, to check whether head movement
    -- reaches the Hook and with which sign. It is the prototype of gaze
    -- selection: the reference is taken on the first sample after opening the
    -- wheel, and the deviation from it decides the sector.
    ----------------------------------------------------------------------
    local headRef = nil
    local headLastT = nil
    local headSamples = 0
    local headStructLogged = false
    -- Head selection: ref = orientation when the wheel opened (relative to the aircraft)
    local headSel = { ref = nil, dy = 0, dp = 0, lastT = 0 }

    local function nowSeconds()
        local ok, t = pcall(function() return DCS.getRealTime() end)
        if ok and type(t) == "number" then
            return t
        end
        return os.clock()
    end

    local function wrap180(a)
        while a > 180 do a = a - 360 end
        while a < -180 do a = a + 360 end
        return a
    end

    -- Sector 1-8 (1 top, clockwise) from the deviation in degrees; nil inside the dead
    -- zone. The logic is in Pointer.lua (here only the head probe uses it).
    local function sectorFromDelta(dYaw, dPitch, deadzone)
        return PointerMod and PointerMod.sectorFromDelta(dYaw, dPitch, deadzone) or nil
    end

    local function sampleHead()
        if headSamples >= config.headProbeSamples then
            return
        end

        local t = nowSeconds()
        if headLastT and (t - headLastT) < config.headProbeInterval then
            return
        end
        headLastT = t

        if type(Export) ~= "table" or type(Export.LoGetCameraPosition) ~= "function" then
            log("HEAD: Export.LoGetCameraPosition not available in this environment")
            headSamples = config.headProbeSamples -- do not keep trying
            return
        end

        local ok, cam = pcall(Export.LoGetCameraPosition)
        if not ok or type(cam) ~= "table" or type(cam.x) ~= "table" or type(cam.p) ~= "table" then
            log("HEAD: LoGetCameraPosition without valid data: ok=" .. tostring(ok) .. " res=" .. tostring(cam))
            headSamples = headSamples + 1
            return
        end

        if not headStructLogged then
            headStructLogged = true
            local okA, allowed = pcall(Export.LoIsOwnshipExportAllowed)
            log("HEAD: LoIsOwnshipExportAllowed=" .. tostring(okA and allowed or "n/d"))
            local keys = {}
            for k, _ in pairs(cam) do
                keys[#keys + 1] = tostring(k)
            end
            table.sort(keys)
            log("HEAD: camera fields: " .. table.concat(keys, ","))
        end

        -- cam.x = the camera's "forward" vector in world coordinates
        local fx, fy, fz = cam.x.x, cam.x.y, cam.x.z
        local yaw = math.deg(math.atan2(fz, fx))
        local pitch = math.deg(math.asin(math.max(-1, math.min(1, fy))))

        if not headRef then
            headRef = { yaw = yaw, pitch = pitch }
            log(string.format("HEAD: reference yaw=%.1f pitch=%.1f", yaw, pitch))
        end

        local dYaw = wrap180(yaw - headRef.yaw)
        local dPitch = pitch - headRef.pitch
        local sector = sectorFromDelta(dYaw, dPitch, 8)

        -- Aircraft attitude (if export is allowed): shows whether
        -- maneuvers move the camera relative to the reference (v0.2 should compensate for it).
        local acInfo = ""
        if type(Export.LoGetSelfData) == "function" then
            local okS, sd = pcall(Export.LoGetSelfData)
            if okS and type(sd) == "table" and sd.Heading then
                acInfo = string.format(" ac=(hdg %.0f, pit %.0f, bank %.0f)",
                    math.deg(sd.Heading), math.deg(sd.Pitch or 0), math.deg(sd.Bank or 0))
            end
        end

        headSamples = headSamples + 1
        log(string.format("HEAD #%d yaw=%.1f pitch=%.1f dYaw=%.1f dPitch=%.1f sector=%s pos=(%.1f,%.1f,%.1f)%s",
            headSamples, yaw, pitch, dYaw, dPitch, sector and tostring(sector) or "-",
            cam.p.x, cam.p.y, cam.p.z, acInfo))
    end

    ----------------------------------------------------------------------
    -- Actions
    ----------------------------------------------------------------------
    local function stateFailed(ok, res, success)
        return (not ok)
            or success == false
            or (type(res) == "string" and string.find(res, "attempt to", 1, true) ~= nil)
    end

    -- Runs Lua in the REAL mission scripting environment (where trigger, world, env... exist).
    -- From a Hook, the "mission" state does NOT have those APIs: the v0.1.1 log showed
    --   dostring_in("mission", 'trigger.action...')  ->  attempt to index global 'trigger' (a nil value)
    -- The route documented by the community is to call a_do_script() from the "mission" state.
    -- If it fails, the "server" state is tried as an alternative. Returns true, or false + reason.
    local function runMission(code)
        if not inMission then
            return false, "no mission loaded"
        end

        local wrapped = "return a_do_script(" .. string.format("%q", code) .. ")"
        local ok, res, success = pcall(net.dostring_in, "mission", wrapped)
        log("runMission[mission/a_do_script] ok=" .. tostring(ok) .. " success=" .. tostring(success)
            .. " res=" .. tostring(res))
        if not stateFailed(ok, res, success) then
            return true
        end

        local ok2, res2, success2 = pcall(net.dostring_in, "server", code)
        log("runMission[server] ok=" .. tostring(ok2) .. " success=" .. tostring(success2)
            .. " res=" .. tostring(res2))
        if not stateFailed(ok2, res2, success2) then
            return true
        end

        return false, tostring(res2 or res)
    end

    ----------------------------------------------------------------------
    -- Native DCS radio menu
    --
    -- What is known from reading Scripts/UI/RadioCommandDialogPanel (read only):
    --  * The panel is the RadioCommandDialogsPanel module, with setShowMenu(on), isVisible(),
    --    selectMenuItem(n) (1-10 = F1..F10, 11 = previous menu, 12 = exit) and toPrevMenu().
    --  * The menu shown is read from curDialogIt.element_.commandMenu:getItem(k):getText(),
    --    with texts like "F5. ATC..." (submenus end in "...").
    --  * setShowMenu(true) locks the mouse (DCS.lockAllMouseInput); setShowMenu(false) releases it.
    --    That is why the injected code ALWAYS ends with setShowMenu(false).
    --  * The module is removed from the Hook's globals, so it is searched for in the DCS Lua
    --    states with net.dostring_in. It has NOT been possible to check which one it lives in: it is
    --    detected on first use and written to the log ("radio-state-probe" lines).
    ----------------------------------------------------------------------
    local RADIO_RUNNER = [==[
local path, mode, start, devSpec = __PATH__, "__MODE__", "__START__", __DEV__
local p = RadioCommandDialogsPanel
if type(p) ~= 'table' then return 'ERR|no radio panel in this state' end

local function slots()
  local res = {}
  local ok, cm = pcall(function() return p.curDialogIt.element_.commandMenu end)
  if not ok or not cm then return res, 'no commandMenu: ' .. tostring(cm) end
  for k = 1, 12 do
    local ok2, txt = pcall(function() local it = cm:getItem(k); return it and it:getText() or '' end)
    if ok2 and txt and txt ~= '' then res[k] = txt end
  end
  return res
end

local function dumpSlots(s)
  local t = {}
  for k = 1, 12 do if s[k] then t[#t + 1] = k .. '=' .. s[k] end end
  return table.concat(t, ' ; ')
end

-- "F5. ATC...>>" -> "ATC"
local function label(txt)
  txt = (string.gsub(txt, '^F%d+%.%s*', ''))
  txt = (string.gsub(txt, '>+$', ''))
  txt = (string.gsub(txt, '%.%.%.$', ''))
  txt = (string.gsub(txt, '^%s+', ''))
  txt = (string.gsub(txt, '%s+$', ''))
  return txt
end

local function norm(txt) return string.lower(label(txt)) end

-- DCS adds "..." to entries that open a submenu (and ">>" if they also have an open dialog)
local function isSub(txt) return string.find(txt, '%.%.%.>*$') ~= nil end

-- Entries that can be entered (submenu "..." or open conversation ">>")
local function isEnter(txt) return isSub(txt) or string.find(txt, '>>$') ~= nil end

-- Always close the native menu on exit: releases the mouse lock set by setShowMenu(true)
local function finish(msg)
  pcall(p.setShowMenu, false)
  return msg
end

-- Selection of the physical radio (easy communication off): devSpec = device number
-- or "autoN" (the aircraft's Nth radio that accepts VHF/UHF frequencies).
local devInfo = ''
if devSpec ~= nil then
  local id = devSpec
  if type(devSpec) == 'string' then
    local n = tonumber(string.match(devSpec, '^auto(%d+)$')) or 1
    local found = {}
    for i = 0, 100 do
      local okd, d = pcall(GetDevice, i)
      if okd and d then
        local okf, f = pcall(function() return d:get_frequency() end)
        if okf and type(f) == 'number' then
          local okr, inr = pcall(function() return d:is_frequency_in_range(130000000) or d:is_frequency_in_range(250000000) end)
          if okr and inr then found[#found + 1] = i end
        end
      end
    end
    devInfo = 'candidates=' .. table.concat(found, ',')
    id = found[n]
    if not id then return 'ERR|cannot find radio ' .. devSpec .. ' (' .. devInfo .. ')' end
  end
  local oks, err = pcall(p.setCommunicatorId, id)
  devInfo = devInfo .. ' dev=' .. tostring(id) .. ' sel=' .. tostring(oks) .. (oks and '' or (':' .. tostring(err)))
  -- The radio that TRANSMITS is chosen on the cockpit intercom (just as DCS does when tuning
  -- with easy communication): standalone radios -> set_as_current_radio; the rest -> intercom.
  local txInfo = ''
  local okc, commDev = pcall(GetDevice, id)
  if okc and commDev then
    local oka, standalone = pcall(function()
      return commDev.get_is_standalone ~= nil and commDev:get_is_standalone() == true
    end)
    if oka and standalone then
      local ok3, e3 = pcall(function() commDev:set_as_current_radio() end)
      txInfo = 'standalone set_as_current_radio=' .. tostring(ok3) .. (ok3 and '' or (':' .. tostring(e3)))
    else
      local iid, idev = nil, nil
      for i = 0, 100 do
        local okd, d = pcall(GetDevice, i)
        if okd and d then
          local okm, fn = pcall(function() return d.set_communicator end)
          if okm and fn ~= nil then iid, idev = i, d; break end
        end
      end
      if idev then
        pcall(function() idev:make_setup_for_communicator(id) end)
        local ok2, e2 = pcall(function() idev:set_communicator(id) end)
        txInfo = 'intercom=' .. iid .. ' set_communicator=' .. tostring(ok2) .. (ok2 and '' or (':' .. tostring(e2)))
      else
        txInfo = 'no intercom'
      end
    end
  end
  devInfo = devInfo .. ' tx[' .. txInfo .. ']'
  local okq, fq = pcall(function() return GetDevice(id):get_frequency() end)
  if okq and type(fq) == 'number' then devInfo = devInfo .. ' freqHz=' .. string.format('%d', fq) end
end

pcall(p.setShowMenu, true)
if start ~= 'dialog' then
  -- If a conversation is in progress (e.g. with ATC), DCS shows its menu instead of the main one:
  -- return to the main menu and its root. With start = "dialog" the active menu is kept.
  pcall(p.switchToMainMenu)
  pcall(function() p.curDialogIt.element_:setMainMenu() end)
end
local s, serr = slots()
if serr then return finish('ERR|' .. serr) end

local last = #path
local trail = {}
for i, step in ipairs(path) do
  local idx = nil
  if type(step) == 'number' then
    idx = step
  else
    -- a step can be a name or a list of alternative names (languages)
    local names = type(step) == 'table' and step or { step }
    for _, nm in ipairs(names) do
      local want = string.lower(nm)
      for k = 1, 12 do
        if not idx and s[k] and norm(s[k]) == want then idx = k end
      end
      if not idx then
        -- partial match (e.g. "gudauta" inside "[N/A] Gudauta (4.2 / 130 ... Mhz)")
        for k = 1, 10 do
          if not idx and s[k] and string.find(norm(s[k]), want, 1, true) then idx = k end
        end
      end
      if idx then break end
    end
    if not idx then
      return finish('ERR|cannot find "' .. (type(step) == 'table' and table.concat(step, '/') or step) .. '" in: ' .. dumpSlots(s))
    end
  end
  -- In dump/scan/list mode only submenus are entered: a command is never run
  local canEnter = s[idx] and ((mode == 'list' and isEnter(s[idx])) or isSub(s[idx]))
  if mode ~= 'run' and not canEnter then
    return finish('ERR|"' .. tostring(step) .. '" is not a submenu (in mode ' .. mode .. ' commands are not run)')
  end
  trail[#trail + 1] = s[idx] and label(s[idx]) or tostring(idx)
  local ok, err = pcall(p.selectMenuItem, idx)
  if not ok then return finish('ERR|selectMenuItem(' .. idx .. '): ' .. tostring(err)) end
  if i < last or mode ~= 'run' then
    s, serr = slots()
    if serr then return finish('ERR|' .. serr) end
  end
end

if mode == 'dump' then return finish('OK|' .. dumpSlots(s)) end

if mode == 'list' then
  local out = {}
  for k = 1, 10 do if s[k] then out[#out + 1] = k .. '\t' .. s[k] end end
  return finish('OK|' .. devInfo .. '|' .. table.concat(out, '\n'))
end

if mode == 'scan' then
  -- Walks all the submenus in depth (entries ending in "...") and goes back with
  -- F11 after each one. It does not press commands. Limits: depth 4 and 80 submenus.
  local lines, count, aborted = {}, 0, nil
  local function scan(prefix, depth)
    local cur, e = slots()
    if e then lines[#lines + 1] = prefix .. ' !! ' .. e; return end
    lines[#lines + 1] = prefix .. ' => ' .. dumpSlots(cur)
    if depth >= 4 then return end
    for k = 1, 10 do
      if aborted then return end
      if cur[k] and isSub(cur[k]) then
        count = count + 1
        if count > 80 then aborted = 'limit of 80 submenus'; return end
        local ok, err = pcall(p.selectMenuItem, k)
        if not ok then aborted = 'selectMenuItem(' .. k .. '): ' .. tostring(err); return end
        scan(prefix .. '/' .. label(cur[k]), depth + 1)
        if aborted then return end
        pcall(p.selectMenuItem, 11)
        local back = slots()
        if dumpSlots(back) ~= dumpSlots(cur) then
          aborted = 'could not go back from ' .. label(cur[k])
          return
        end
      end
    end
  end
  scan(#trail > 0 and table.concat(trail, '/') or '(root)', 0)
  if aborted then lines[#lines + 1] = 'ABORTED: ' .. aborted end
  return finish('OK|' .. table.concat(lines, ' || '))
end

return finish('OK')
]==]

    local function luaLiteral(v)
        if type(v) == "number" then
            return tostring(v)
        elseif type(v) == "table" then
            local t = {}
            for _, x in ipairs(v) do t[#t + 1] = luaLiteral(x) end
            return "{" .. table.concat(t, ",") .. "}"
        end
        return string.format("%q", tostring(v))
    end

    local function pathText(path)
        local t = {}
        for _, v in ipairs(path or {}) do
            t[#t + 1] = type(v) == "table" and table.concat(v, "/") or tostring(v)
        end
        return table.concat(t, " > ")
    end

    local function pathLiteral(path)
        local t = {}
        for _, v in ipairs(path or {}) do
            t[#t + 1] = luaLiteral(v)
        end
        return "{" .. table.concat(t, ",") .. "}"
    end

    -- Finds the Lua state where RadioCommandDialogsPanel exists. Only caches hits
    -- (the panel does not exist until there is a mission with a player unit).
    detectRadioState = function()
        if radioState then
            return radioState
        end

        if type(RadioCommandDialogsPanel) == "table" then
            radioState = "local"
            log("radio-state-probe: the panel is in the Hook environment")
            return radioState
        end

        local probe = "return type(RadioCommandDialogsPanel)"
        for _, st in ipairs({ "gui", "mission", "export", "config", "server" }) do
            local ok, res, success = pcall(net.dostring_in, st, probe)
            log("radio-state-probe[" .. st .. "] ok=" .. tostring(ok) .. " success=" .. tostring(success)
                .. " res=" .. tostring(res))
            if ok and res == "table" and not radioState then
                radioState = st
            end
        end

        if radioState then
            log("radio-state-probe: chosen '" .. radioState .. "'")
        end
        return radioState
    end

    -- mode: "run" (follow the path and press the command), "dump" (read the texts of the menu the
    -- path leads to) or "scan" (read the whole submenu tree from there). start: "main" (default,
    -- main menu) or "dialog" (the active menu, e.g. a conversation with ATC).
    -- Returns true + detail, or false + reason.
    local function runRadio(mode, path, start, device)
        if not inMission then
            return false, "no mission loaded"
        end

        local st = detectRadioState()
        if not st then
            return false, "radio menu not accessible (see log)"
        end

        local body = RADIO_RUNNER
        -- The path (user text) is substituted last, so that it cannot alter the other markers
        body = (string.gsub(body, "__MODE__", function() return mode end))
        body = (string.gsub(body, "__START__", function() return start == "dialog" and "dialog" or "main" end))
        body = (string.gsub(body, "__DEV__", function() return device ~= nil and luaLiteral(device) or "nil" end))
        body = (string.gsub(body, "__PATH__", function() return pathLiteral(path) end))

        local res, success
        if st == "local" then
            local f, err = loadstring(body)
            if not f then
                return false, "internal error: " .. tostring(err)
            end
            local ok, r = pcall(f)
            res, success = r, ok
        else
            local ok, r, s2 = pcall(net.dostring_in, st, body)
            res, success = r, (ok and s2 ~= false)
        end
        log("runRadio[" .. st .. "/" .. mode .. "] success=" .. tostring(success) .. " res=" .. tostring(res))

        res = tostring(res or "")
        if success and string.sub(res, 1, 3) == "OK|" then
            return true, string.sub(res, 4)
        elseif success and res == "OK" then
            return true, ""
        end
        if string.sub(res, 1, 4) == "ERR|" then
            return false, string.sub(res, 5)
        end
        return false, res
    end

    -- Physical radios of the aircraft (for working with easy communication OFF).
    -- info: lists the devices with a frequency. tune: tunes a device and selects it.
    local RADIO_DEV = [==[
local mode, devId, freqHz = "__MODE__", __DEV__, __FREQ__
local p = RadioCommandDialogsPanel
if mode == 'info' then
  local out = {}
  for i = 0, 100 do
    local okd, d = pcall(GetDevice, i)
    if okd and d then
      local okf, f = pcall(function() return d:get_frequency() end)
      if okf and type(f) == 'number' then
        local lo, hi = '', ''
        pcall(function() lo = tostring(d:is_frequency_in_range(30000000)) .. '/' .. tostring(d:is_frequency_in_range(130000000)) .. '/' .. tostring(d:is_frequency_in_range(250000000)) end)
        out[#out + 1] = 'dev ' .. i .. ' freq=' .. f .. ' in_range(30/130/250MHz)=' .. lo
      end
    end
  end
  local okc, cur = pcall(p.getCommunicatorId)
  return 'OK|current_communicator=' .. tostring(okc and cur or 'n/d') .. ' || ' .. table.concat(out, ' || ')
end
local okd, d = pcall(GetDevice, devId)
if not okd or not d then return 'ERR|device does not exist: ' .. tostring(devId) end
if not d:is_frequency_in_range(freqHz) then return 'ERR|frequency out of range for device ' .. devId end
d:set_frequency(freqHz)
local oks, err = pcall(p.setCommunicatorId, devId)
return 'OK|tuned ' .. devId .. ' a ' .. freqHz .. ' (selection=' .. tostring(oks) .. ')'
]==]

    local function runRadioDev(mode, dev, freqHz)
        if not inMission then return false, "no mission loaded" end
        local st = detectRadioState()
        if not st then return false, "radio menu not accessible (see log)" end
        local body = RADIO_DEV
        body = (string.gsub(body, "__MODE__", function() return mode end))
        body = (string.gsub(body, "__DEV__", function() return tostring(tonumber(dev) or -1) end))
        body = (string.gsub(body, "__FREQ__", function() return string.format("%d", tonumber(freqHz) or 0) end))
        local res, success
        if st == "local" then
            local f, err = loadstring(body)
            if not f then return false, "internal error: " .. tostring(err) end
            local ok, r = pcall(f)
            res, success = r, ok
        else
            local ok, r, s2 = pcall(net.dostring_in, st, body)
            res, success = r, (ok and s2 ~= false)
        end
        log("runRadioDev[" .. st .. "/" .. mode .. "] success=" .. tostring(success) .. " res=" .. tostring(res))
        res = tostring(res or "")
        if success and string.sub(res, 1, 3) == "OK|" then return true, string.sub(res, 4) end
        if string.sub(res, 1, 4) == "ERR|" then return false, string.sub(res, 5) end
        return false, res
    end

    -- Returns true if the action completed (and the wheel can close). If it does not complete,
    -- the wheel stays open and the title bar explains why.
    local function runAction(a, item)
        if a.type == "joy_learn" then
            if not joy then setStatus("Joystick button not available (see log)"); return false end
            local ok, err = joy.startLearn(DCS.getRealTime(), 12)
            if ok then
                setStatus("Press a joystick button now (12 s)")
            else
                setStatus("Joystick: " .. tostring(err))
            end
            return false
        end
        if a.type == "joy_clear" then
            if joy then joy.clear() end
            setStatus("Joystick button cleared")
            return false
        end
        if a.type == "radio_info" or a.type == "radio_tune" then
            local ok, detail
            if a.type == "radio_info" then
                ok, detail = runRadioDev("info", -1, 0)
                log("RADIO-INFO: ok=" .. tostring(ok) .. "\r\n" .. (string.gsub(tostring(detail), " || ", "\r\n")))
            else
                ok, detail = runRadioDev("tune", a.device, (tonumber(a.freq) or 0) * 1000000)
                log("radio_tune [" .. tostring(a.device) .. " @ " .. tostring(a.freq) .. "] ok=" .. tostring(ok) .. " detail=" .. tostring(detail))
            end
            if ok then
                setStatus(a.type == "radio_info" and "Radio info is in the log" or nil)
                return a.type == "radio_tune"
            end
            setStatus("Radio: " .. string.sub(string.gsub(tostring(detail), "%s+", " "), 1, 70))
            return false
        end
        if a.type == "mission_lua" then
            local ok, detail = runMission(a.code)
            if ok then
                setStatus(nil)
                return true
            end
            log("mission_lua FAILED: " .. tostring(detail))
            local short = string.sub(string.gsub(tostring(detail), "%s+", " "), 1, 70)
            setStatus("Error: " .. short)
            return false
        elseif a.type == "radio_item" or a.type == "radio_dump" or a.type == "radio_scan" then
            local mode = (a.type == "radio_dump" and "dump") or (a.type == "radio_scan" and "scan") or "run"
            local ok, detail = runRadio(mode, a.path, a.start, a.device)
            if mode == "scan" then
                log("RADIO-SCAN: ok=" .. tostring(ok) .. "\r\n" .. (string.gsub(tostring(detail), " || ", "\r\n")))
            elseif mode == "dump" then
                log("RADIO-DUMP: " .. tostring(detail))
            else
                log("radio_item [" .. pathText(a.path) .. "] ok=" .. tostring(ok)
                    .. " detail=" .. tostring(detail))
            end

            if ok then
                if mode ~= "run" then
                    setStatus(mode == "scan" and "Scan is in the log" or "Dump is in the log")
                    return false -- the wheel stays open so the notice can be seen
                end
                setStatus(nil)
                return true
            end

            local short = string.sub(string.gsub(tostring(detail), "%s+", " "), 1, 70)
            setStatus("Radio: " .. short)
            return false
        end

        log("Unknown action type: " .. tostring(a.type))
        setStatus("Unknown action")
        return false
    end

    ----------------------------------------------------------------------
    -- Navigation and drawing
    ----------------------------------------------------------------------
    local function currentNode()
        return stack[#stack]
    end

    local hide

    local hoverSector = nil -- sector under the mouse in the wedge style (0 = center)

    -- Gaze mark (spec 002): a dot that marks where the head is pointing and, outside the
    -- dead zone, a line from the center to the dot. dxgui does not draw lines: it is a row of small dots.
    -- It is only drawing: it does not decide which wedge is highlighted or clicked (that is the pointer).
    local function hideMark()
        local mk = wedge and wedge.mark
        if not mk then return end
        mk.dot:setVisible(false)
        for i = 1, mk.shown do mk.seg[i]:setVisible(false) end
        mk.shown = 0
    end

    local function updateMark(dYaw, dPitch)
        local mk = wedge and wedge.mark
        if not (mk and gazeMark) then return end
        local cx, cy = WEDGE_S / 2, WEDGE_STRIP + WEDGE_S / 2
        local x, y, line = gazeMark.compute(dYaw, dPitch)
        mk.dot:setBounds(math.floor(cx + x - MARK_DOT / 2 + 0.5), math.floor(cy + y - MARK_DOT / 2 + 0.5), MARK_DOT, MARK_DOT)
        mk.dot:setVisible(true)
        local pts = line and GazeMarkMod.segments(x, y, #mk.seg, MARK_STEP) or {}
        for i = 1, #pts do
            mk.seg[i]:setBounds(math.floor(cx + pts[i].x - MARK_SEG / 2 + 0.5), math.floor(cy + pts[i].y - MARK_SEG / 2 + 0.5), MARK_SEG, MARK_SEG)
            mk.seg[i]:setVisible(true)
        end
        for i = #pts + 1, mk.shown do mk.seg[i]:setVisible(false) end
        mk.shown = #pts
    end

    local function updateHover(sec)
        hoverSector = sec
        if not wedge then return end
        local node = currentNode()
        for i = 1, 8 do
            local on = (sec == i) and node.items and node.items[i] ~= nil
            wedge.hover[i]:setVisible(on and true or false)
        end
        wedge.centerHover:setVisible(sec == 0)
    end

    render = function()
        local node = currentNode()
        local title = "Radial Comms - " .. tostring(node.title or node.label or "")
        if statusMsg then
            title = title .. "  |  " .. statusMsg
        end
        window:setText(title)

        if wedge then
            wedge.title:setText(title)
            -- color: the sector's own, or that of the last node in the stack with a color
            local base = "blue"
            for _, n in ipairs(stack) do
                if n.color and THEME_OK[n.color] then base = n.color end
            end
            for i = 1, 8 do
                local item = node.items and node.items[i]
                local theme = (item and item.color and THEME_OK[item.color]) and item.color or base
                if wedge.cur[i] ~= theme then
                    wedge.normal[i]:setSkin(wedge.skin[theme][i])
                    wedge.cur[i] = theme
                end
                local text = ""
                if item then
                    text = tostring(item.label)
                    if item.items or item.radio then text = text .. " \194\187" end -- indicates a submenu
                end
                wedge.label[i]:setText(text)
                wedge.normal[i]:setOpacity(item and 1 or 0.3)
            end
            if wedge.curCenter ~= base then
                wedge.centerNormal:setSkin(wedge.skin[base].center)
                wedge.curCenter = base
            end
            -- center: active radio + tuned frequency; otherwise, back / close
            local cx0, cy0 = math.floor(WEDGE_S / 2 - 46), WEDGE_STRIP + WEDGE_S / 2
            local badge = node.badge
            if badge then
                wedge.centerLabel:setText("< " .. tostring(badge.name))
                wedge.centerLabel:setBounds(cx0, math.floor(cy0 - 21), 92, 22)
                local freq = badge.hz and string.format("%.3f", badge.hz / 1000000) or ""
                wedge.centerSub:setText(freq)
                local want = badge.warn and "warn" or "ok"
                if wedge.subCur ~= want then
                    wedge.centerSub:setSkin(want == "warn" and wedge.subWarn or wedge.subOk)
                    wedge.subCur = want
                end
            else
                wedge.centerLabel:setText(#stack > 1 and "< Back" or "Close")
                wedge.centerLabel:setBounds(cx0, math.floor(cy0 - 14), 92, 28)
                wedge.centerSub:setText("")
            end
            updateHover(pointer and pointer.current() or nil)
            return
        end
    end

    setStatus = function(msg)
        statusMsg = msg
        if window then
            render()
        end
    end

    ----------------------------------------------------------------------
    -- Dynamic nodes: mirror a radio's native menu on the wheel
    ----------------------------------------------------------------------
    local function cleanLabel(txt)
        txt = string.gsub(txt, "^F%d+%.%s*", "")
        txt = string.gsub(txt, ">+$", "")
        txt = string.gsub(txt, "%.%.%.$", "")
        txt = string.gsub(txt, "^%s+", "")
        txt = string.gsub(txt, "%s+$", "")
        return txt
    end

    local function shortLabel(txt, max)
        if string.len(txt) > max then
            return string.sub(txt, 1, max - 1) .. "~"
        end
        return txt
    end

    -- "[N/A] Gudauta (130 Mhz AM)>>" -> "Gudauta 130"  (short name + frequency)
    local function displayLabel(text)
        local clean = cleanLabel(text)
        clean = string.gsub(clean, "^%[N/A%]%s*", "")
        local name, paren = string.match(clean, "^(.-)%s*%((.-)%)$")
        if name and name ~= "" then
            local f = string.match(paren, "([%d%.]+)%s*[Mm][Hh][Zz]")
            if f then
                return shortLabel(name, 24 - string.len(f) - 1) .. " " .. f
            end
        end
        return shortLabel(clean, 24)
    end

    local function copyPath(path, extra)
        local t = {}
        for _, v in ipairs(path or {}) do t[#t + 1] = v end
        if extra ~= nil then t[#t + 1] = extra end
        return t
    end

    -- entries = { {idx=, text=}, ... } -> wheel items (at most 8 per page; "More..." links to the next one)
    local function buildPage(entries, from, device, basePath, badgeName)
        local items = {}
        local remaining = #entries - from + 1
        local perPage = remaining > 8 and 7 or 8
        for n = from, math.min(#entries, from + perPage - 1) do
            local e = entries[n]
            local text = e.text
            local enter = string.find(text, "%.%.%.>*$") ~= nil or string.find(text, ">>$") ~= nil
            local label = displayLabel(text)
            if enter then
                local mhz = tonumber(string.match(text, "([%d%.]+)%s*[Mm][Hh][Zz]"))
                items[#items + 1] = { label = label, radio = { device = device, path = copyPath(basePath, e.idx), freq = mhz, badgeName = badgeName } }
            else
                items[#items + 1] = { label = label, action = { type = "radio_item", device = device, path = copyPath(basePath, e.idx) } }
            end
        end
        if remaining > 8 then
            items[#items + 1] = { label = "More...", items = buildPage(entries, from + 7, device, basePath, badgeName) }
        end
        return items
    end

    local function openDynamic(item)
        local r = item.radio
        local ok, detail = runRadio("list", r.path or {}, "main", r.device)
        if not ok then
            log("radio list [" .. tostring(item.label) .. "] FAILED: " .. tostring(detail))
            setStatus("Radio: " .. string.sub(string.gsub(tostring(detail), "%s+", " "), 1, 70))
            return
        end
        local info, body = string.match(tostring(detail), "^([^|]*)|(.*)$")
        info = info or ""
        body = body or tostring(detail)
        local entries = {}
        for line in string.gmatch(body, "[^\n]+") do
            local k, text = string.match(line, "^(%d+)\t(.*)$")
            if k then entries[#entries + 1] = { idx = tonumber(k), text = text } end
        end
        log("RADIO LIST [" .. tostring(item.label) .. "] " .. info .. " entries=" .. #entries)
        -- Stations this radio cannot reach ("[N/A]"): hidden unless hideUnavailable = false
        local hidden = 0
        if config.hideUnavailable ~= false then
            local kept = {}
            for _, e in ipairs(entries) do
                if string.find(e.text, "%[N/A%]") then
                    hidden = hidden + 1
                else
                    kept[#kept + 1] = e
                end
            end
            entries = kept
        end
        if hidden > 0 then
            log("RADIO LIST [" .. tostring(item.label) .. "] hid " .. hidden .. " [N/A] stations")
        end
        -- COM1/COM2: "Ground crew" lives in GROUND CREW, it is not repeated here
        if r.device ~= nil and #(r.path or {}) == 0 and config.hideGroundCrewInRadios ~= false then
            local kept, gc = {}, 0
            for _, e in ipairs(entries) do
                local t = string.lower(e.text)
                if string.find(t, "personal de tierra", 1, true) or string.find(t, "ground crew", 1, true) then
                    gc = gc + 1
                else
                    kept[#kept + 1] = e
                end
            end
            entries = kept
            if gc > 0 then log("RADIO LIST [" .. tostring(item.label) .. "] hid ground crew: " .. gc) end
        end
        if #entries == 0 then
            setStatus(hidden > 0 and "No station reachable with this radio"
                or "No options available")
            return
        end
        local badgeName = r.badgeName or (r.device ~= nil and cleanLabel(item.label) or nil)
        local node = { label = item.label, color = item.color, items = buildPage(entries, 1, r.device, r.path or {}, badgeName) }
        local tunedHz0 = tonumber(string.match(info, "freqHz=(%d+)"))
        if badgeName then
            node.badge = { name = badgeName, hz = tunedHz0 }
        end
        table.insert(stack, node)
        if pointer then pointer.reset() end
        statusMsg = nil
        -- Notice: with easy communication off, the message goes out on the TUNED frequency
        local tunedHz = tonumber(string.match(info, "freqHz=(%d+)"))
        if r.freq and tunedHz then
            local tunedMhz = tunedHz / 1000000
            log(string.format("FREQUENCY radio dev=%s tuned=%.3f station=%.3f", tostring(r.device), tunedMhz, r.freq))
            if math.abs(tunedMhz - r.freq) > 0.006 then
                statusMsg = string.format("CAUTION: radio on %.3f, station on %.3f", tunedMhz, r.freq)
                if node.badge then node.badge.warn = true end
            end
        end
        render()
    end

    local function onSelect(i)
        local item = currentNode().items and currentNode().items[i]
        if not item then
            return
        end
        log("CLICK sector " .. i .. ": " .. tostring(item.label))

        if item.items then
            table.insert(stack, item)
            if pointer then pointer.reset() end
            statusMsg = nil
            render()
        elseif item.radio then
            openDynamic(item)
        elseif item.action then
            local done = runAction(item.action, item)
            if done and config.closeAfterAction then
                hide()
            end
        end
    end

    local function onCenter()
        log("CLICK center (" .. (#stack > 1 and "back" or "close") .. ")")
        if #stack > 1 then
            table.remove(stack)
            if pointer then pointer.reset() end
            statusMsg = nil
            render()
        else
            hide()
        end
    end

    ----------------------------------------------------------------------
    -- Wedge style: images (img\\*.png) + sector detection by angle
    ----------------------------------------------------------------------
    local function deepCopy(t)
        if type(t) ~= "table" then return t end
        local c = {}
        for k, v in pairs(t) do c[k] = deepCopy(v) end
        return c
    end

    -- Static skin: starts from the default DCS skin and adds an image and/or text style
    local function staticSkin(file, textColor, fontSize, wrap)
        local base
        local okb, sk = pcall(function() return Skin.getSkin("staticSkin") end)
        if okb and type(sk) == "table" and sk.skinData then
            base = deepCopy(sk)
        else
            base = { skinData = { params = {}, states = { released = { [1] = {} }, disabled = { [1] = {} } }, type = "Static" }, version = 1 }
        end
        local sd = base.skinData
        sd.params = sd.params or {}
        sd.params.textWrapping = wrap and true or false
        sd.states = sd.states or {}
        for _, st in ipairs({ "released", "disabled" }) do
            sd.states[st] = sd.states[st] or {}
            local e = sd.states[st][1] or {}
            sd.states[st][1] = e
            e.text = {
                blur = 0, color = textColor or "0xffffffff",
                font = "DejaVuLGCSansCondensed-Bold.ttf", fontSize = fontSize or 13,
                horzAlign = { type = "middle" }, vertAlign = { offset = 0, type = "middle" },
                shadowOffset = { horz = 1, vert = 1 },
            }
            if file then
                e.picture = { color = "0xffffffff", file = file,
                              horzAlign = { type = "middle" }, vertAlign = { offset = 0, type = "middle" } }
            end
        end
        return base
    end

    -- Sector (1-8, 0 = center, nil = outside) under the point (x, y) in window coordinates
    local winX, winY = 0, 0 -- position of the window on screen (set by centerWindow)

    local function sectorAt(x, y)
        -- DCS delivers the mouse in SCREEN coordinates; if they are already local (x,y inside the
        -- window) they are used as they are.
        if x > winW or y > winH then
            x, y = x - winX, y - winY
        end
        local cx, cy = WEDGE_S / 2, WEDGE_STRIP + WEDGE_S / 2
        local dx, dy = x - cx, y - cy
        local r = math.sqrt(dx * dx + dy * dy)
        if r <= WEDGE_R_IN - 4 then return 0 end
        if r > WEDGE_S / 2 then return nil end
        local deg = math.deg(math.atan2(dx, -dy)) -- 0 = up, clockwise
        deg = (deg + 22.5) % 360
        return math.floor(deg / 45) + 1
    end

    -- The cursor changed sector: tells the pointer (which decides what is highlighted) and redraws.
    local function setMouseSector(sec)
        if pointer then
            pointer.mouse(sec)
            local cur = pointer.current()
            if cur ~= hoverSector then updateHover(cur) end
        elseif sec ~= hoverSector then
            updateHover(sec)
        end
    end

    local function buildWedges(parent)
        local dir = lfs.writedir() .. "Scripts\\RadialComms\\img\\"
        local w = { normal = {}, hover = {}, label = {}, cur = {}, curCenter = "blue" }
        w.skin = {}
        for _, t in ipairs(THEMES) do
            w.skin[t] = {}
            for i = 1, 8 do w.skin[t][i] = staticSkin(dir .. "wedge_" .. t .. "_" .. i .. ".png") end
            w.skin[t].center = staticSkin(dir .. "center_" .. t .. ".png")
        end
        local function mk(skin, x, y, ww, hh)
            local st = Static.new("")
            st:setSkin(skin)
            st:setBounds(x, y, ww, hh)
            parent:insertWidget(st)
            return st
        end
        for i = 1, 8 do
            w.normal[i] = mk(w.skin.blue[i], 0, WEDGE_STRIP, WEDGE_S, WEDGE_S)
            w.cur[i] = "blue"
        end
        for i = 1, 8 do
            w.hover[i] = mk(staticSkin(dir .. "wedge_h_" .. i .. ".png"), 0, WEDGE_STRIP, WEDGE_S, WEDGE_S)
            w.hover[i]:setVisible(false)
        end
        w.centerNormal = mk(w.skin.blue.center, 0, WEDGE_STRIP, WEDGE_S, WEDGE_S)
        w.centerHover = mk(staticSkin(dir .. "center_h.png"), 0, WEDGE_STRIP, WEDGE_S, WEDGE_S)
        w.centerHover:setVisible(false)
        -- gaze mark: above the wedges and the center, below the texts (which are created later).
        -- First the small dots of the line and, on top, the dot.
        w.mark = { seg = {}, shown = 0 }
        local segSkin = staticSkin(dir .. "gaze_seg.png")
        for i = 1, MARK_SEGS do
            w.mark.seg[i] = mk(segSkin, 0, 0, MARK_SEG, MARK_SEG)
            w.mark.seg[i]:setVisible(false)
        end
        w.mark.dot = mk(staticSkin(dir .. "gaze_dot.png"), 0, 0, MARK_DOT, MARK_DOT)
        w.mark.dot:setVisible(false)
        local lw, lh = 110, 44
        for i = 1, 8 do
            local a = math.rad(-90 + (i - 1) * 45)
            local x = WEDGE_S / 2 + WEDGE_R_LABEL * math.cos(a)
            local y = WEDGE_STRIP + WEDGE_S / 2 + WEDGE_R_LABEL * math.sin(a)
            w.label[i] = mk(staticSkin(nil, "0xffffffff", 13, true), math.floor(x - lw / 2), math.floor(y - lh / 2), lw, lh)
        end
        w.centerLabel = mk(staticSkin(nil, "0xffffffff", 14, false),
            math.floor(WEDGE_S / 2 - 46), math.floor(WEDGE_STRIP + WEDGE_S / 2 - 14), 92, 28)
        w.subOk = staticSkin(nil, "0xaecbe8ff", 12, false)
        w.subWarn = staticSkin(nil, "0xffb347ff", 12, false)
        w.centerSub = mk(w.subOk, math.floor(WEDGE_S / 2 - 46), math.floor(WEDGE_STRIP + WEDGE_S / 2 + 2), 92, 18)
        w.subCur = "ok"
        w.title = mk(staticSkin(nil, "0xe8eef7ff", 12, false), 0, 0, WEDGE_S, WEDGE_STRIP)

        -- transparent layer on top of everything: receives the mouse and works out the sector
        local hit = mk(staticSkin(nil), 0, 0, WEDGE_S, WEDGE_S + WEDGE_STRIP)
        local logged = 0
        hit:addMouseMoveCallback(function(self, x, y)
            if logged < 4 then
                logged = logged + 1
                log(string.format("WEDGE mouse move x=%s y=%s -> sector %s", tostring(x), tostring(y), tostring(sectorAt(x, y))))
            end
            setMouseSector(sectorAt(x, y))
        end)
        hit:addMouseLeaveCallback(function() setMouseSector(nil) end)
        hit:addMouseUpCallback(function(self, x, y)
            local sec = sectorAt(x, y)
            log(string.format("WEDGE mouse up x=%s y=%s -> sector %s", tostring(x), tostring(y), tostring(sec)))
            if sec == 0 then
                onCenter()
            elseif sec then
                onSelect(sec)
            end
        end)
        w.hit = hit
        return w
    end

    local function currentSize()
        return WEDGE_S, WEDGE_S + WEDGE_STRIP
    end

    local function centerWindow()
        local sw, sh = dxgui.GetScreenSize()
        winW, winH = currentSize()
        winX, winY = math.floor((sw - winW) / 2), math.floor((sh - winH) / 2)
        window:setBounds(
            math.floor((sw - winW) / 2),
            math.floor((sh - winH) / 2),
            winW,
            winH
        )
    end

    -- Adjusts size, window skin and wheel widgets
    local function applyStyle()
        if not window or not wedge then return end
        for i = 1, 8 do
            wedge.normal[i]:setVisible(true)
            wedge.label[i]:setVisible(true)
            wedge.hover[i]:setVisible(false)
        end
        wedge.centerNormal:setVisible(true)
        wedge.centerHover:setVisible(false)
        wedge.centerLabel:setVisible(true)
        wedge.centerSub:setVisible(true)
        wedge.title:setVisible(true)
        wedge.hit:setVisible(true)
        winW, winH = currentSize()
        centerWindow()
        pcall(function() window:setTitleHeight(0) end)
        window:setSkin(windowSkinHidden) -- window without frame or background: only the wedges are visible
        panel:setBounds(0, 0, winW, winH)
        render()
    end

    local function show()
        stack = { menuRoot }
        headRef = nil
        headLastT = nil
        headSamples = 0
        headSel = { ref = nil, dy = 0, dp = 0, lastT = 0 }
        statusMsg = nil
        if not wedge then
            log("Cannot open: the wheel was not created (see ERROR above)")
            return
        end
        window:setVisible(true)
        panel:setVisible(true)
        window:setHasCursor(true)
        -- new pointer on every opening: nothing stays highlighted from the last one (a short press would click it)
        pointer = PointerMod and PointerMod.new({
            deadzone = config.headDeadzone,
            centerAlways = function() return #stack > 1 end, -- in a submenu, looking at the center = back
            hasItem = function(sec)
                local items = currentNode().items
                return items ~= nil and items[sec] ~= nil
            end,
        }) or nil
        applyStyle()
        updateHover(nil)
        hideMark() -- the dot appears with the first head sample
        isHidden = false

        if config.runProbe and not probeDone then
            probeDone = true
            local ok, err = pcall(runProbe)
            if not ok then
                log("Error in the probe: " .. tostring(err))
            end
        end
    end

    hide = function()
        -- The window cannot be hidden without destroying it (same as in dcs-scratchpad),
        -- so it is switched to an invisible skin and the cursor is removed.
        window:setSkin(windowSkinHidden)
        panel:setVisible(false)
        hideMark()
        window:setHasCursor(false)
        isHidden = true
    end

    -- Gaze: the camera orientation (relative to the aircraft, so that maneuvers do not count) is
    -- compared with the one it had when the wheel opened and passed to the pointer, which highlights the wedge (or the
    -- center). The gaze ONLY highlights: the wedge is run with the button (or the mouse), never by time.
    local function headAngles()
        if type(Export) ~= "table" or type(Export.LoGetCameraPosition) ~= "function" then return nil end
        local ok, cam = pcall(Export.LoGetCameraPosition)
        if not ok or type(cam) ~= "table" or type(cam.x) ~= "table" then return nil end
        local yaw = math.deg(math.atan2(cam.x.z, cam.x.x))
        local pitch = math.deg(math.asin(math.max(-1, math.min(1, cam.x.y))))
        if type(Export.LoGetSelfData) == "function" then
            local okS, sd = pcall(Export.LoGetSelfData)
            if okS and type(sd) == "table" and sd.Heading then
                yaw = yaw - math.deg(sd.Heading)
                pitch = pitch - math.deg(sd.Pitch or 0)
            end
        end
        return wrap180(yaw), pitch
    end

    local HEAD_TAU = 0.12 -- s: smoothing time constant (the head shakes by a few degrees)

    -- Called every frame while the wheel is open. The smoothing depends on the time elapsed,
    -- not on the number of frames, so that it behaves the same at any FPS.
    local function headTick()
        local t = nowSeconds()
        local yaw, pitch = headAngles()
        if not yaw then return end
        if not headSel.ref then
            headSel.ref = { yaw = yaw, pitch = pitch }
            headSel.lastT = t
            log(string.format("HEADSEL: reference yaw=%.1f pitch=%.1f", yaw, pitch))
            updateMark(0, 0)
            return
        end

        local dt = t - headSel.lastT
        headSel.lastT = t
        if dt > 0 then
            local k = 1 - math.exp(-dt / HEAD_TAU)
            headSel.dy = headSel.dy + k * (wrap180(yaw - headSel.ref.yaw) - headSel.dy)
            headSel.dp = headSel.dp + k * ((pitch - headSel.ref.pitch) - headSel.dp)
        end

        updateMark(headSel.dy, headSel.dp)

        if not pointer then return end
        pointer.gaze(headSel.dy, headSel.dp)
        local cur = pointer.current()
        if cur ~= hoverSector then updateHover(cur) end
    end

    local function createWindow()
        if window ~= nil then
            return
        end

        window = Window.new(0, 0, winW, winH, "RadialComms.Window")
        windowDefaultSkin = window:getSkin()

        panel = Panel.new()
        panel:setBounds(0, 0, winW, winH)
        window:insertWidget(panel)

        local okw, wres = pcall(buildWedges, panel)
        if okw then
            wedge = wres
            log("Wedge wheel ready")
        else
            log("ERROR creating the wedge wheel: " .. tostring(wres))
            wedge = nil
        end

        toggleWheel = function()
            if isHidden then show() else hide() end
        end
        window:addHotKeyCallback(config.hotkey, toggleWheel)

        local okp, PM = pcall(function()
            return dofile(lfs.writedir() .. "Scripts/RadialComms/Pointer.lua")
        end)
        if okp and PM then
            PointerMod = PM
        else
            log("Could not load Pointer.lua (the cursor will highlight without a pointer): " .. tostring(PM))
        end

        if config.headMark ~= false then
            local okm, GM = pcall(function()
                return dofile(lfs.writedir() .. "Scripts/RadialComms/GazeMark.lua")
            end)
            if okm and GM then
                GazeMarkMod = GM
                gazeMark = GM.new({ scale = config.headMarkScale, deadzone = config.headDeadzone, radius = WEDGE_R_OUT })
            else
                log("Could not load GazeMark.lua (no gaze dot or line): " .. tostring(GM))
            end
        end

        if config.joystickButton ~= false then
            local okj, J = pcall(function()
                return dofile(lfs.writedir() .. "Scripts/RadialComms/JoyButton.lua")
            end)
            if okj and J then
                joy = J.new({ log = log, savePath = lfs.writedir() .. "Config/RadialCommsJoystick.lua" })
                joy.load()
            else
                log("JOY: could not load JoyButton.lua: " .. tostring(J))
            end

            local okg, G = pcall(function()
                return dofile(lfs.writedir() .. "Scripts/RadialComms/Gesture.lua")
            end)
            if okg and G then
                gesture = G.new({ longSec = config.longPressSeconds })
            else
                log("JOY: could not load Gesture.lua (the button will only open/close): " .. tostring(G))
            end
        end

        centerWindow()
        window:setVisible(true)
        hide()
        log("Window created. Hotkey: " .. tostring(config.hotkey))
    end

    -- Result of the button gesture: "toggle" opens/closes the wheel (the same function as the keyboard
    -- shortcut) and "click" runs what is highlighted (0 = center: back or close; 1-8 = wedge; nothing = does nothing).
    local function handleGesture(act)
        if act == "toggle" then
            if toggleWheel then toggleWheel() end
        elseif act == "click" then
            local sec = pointer and pointer.current() or hoverSector
            if sec == 0 then
                onCenter()
            elseif sec then
                onSelect(sec)
            end
        end
    end

    ----------------------------------------------------------------------
    -- Callbacks exposed to the Hook
    ----------------------------------------------------------------------
    function M.onFrame()
        if window == nil then
            local ok, err = pcall(createWindow)
            if not ok then
                log("ERROR creating the window: " .. tostring(err))
                net.log("[RadialComms] Error creating the window: " .. tostring(err))
                -- avoids retrying every frame
                window = false
            end
        end

        if joy then
            local now = DCS.getRealTime()
            local okp, errp = pcall(function()
                joy.poll(now,
                    function(t) -- button pressed
                        if gesture then gesture.down(t) elseif toggleWheel then toggleWheel() end
                    end,
                    function(dev, btn)
                        log("JOY: assigned " .. dev .. " / " .. btn)
                        setStatus("Button assigned: " .. btn)
                    end,
                    function() setStatus("No press: no button was assigned") end,
                    function(t) -- button released
                        if gesture then handleGesture(gesture.up(t, not isHidden)) end
                    end)
                if gesture then handleGesture(gesture.tick(now)) end
            end)
            if not okp then
                log("JOY: error in poll (disabled): " .. tostring(errp))
                joy = nil
            end
        end

        if window and not isHidden and config.headSelect then
            local ok, err = pcall(headTick)
            if not ok then
                log("Error in head selection (disabled): " .. tostring(err))
                config.headSelect = false
            end
        end

        if window and not isHidden and config.headProbe then
            local ok, err = pcall(sampleHead)
            if not ok then
                log("Error in the head probe (disabled): " .. tostring(err))
                config.headProbe = false
            end
        end
    end

    function M.onMissionLoadEnd()
        inMission = true
        radioState = nil -- the radio panel is recreated with each mission: detect it again
        if joy then pcall(joy.reassert) end
        if gesture then gesture.reset() end
        log("Mission loaded")
    end

    function M.onSimulationStop()
        inMission = false
        radioState = nil
        if gesture then gesture.reset() end
        if window then
            hide()
        end
        log("Simulation stopped")
    end

    log("RadialComms v0.11.1 started")
end

-- If DCS calls before start(), the callbacks do nothing.
function M.onFrame() end
function M.onMissionLoadEnd() end
function M.onSimulationStop() end

return M
