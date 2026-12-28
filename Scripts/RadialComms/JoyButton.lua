-- RadialComms - joystick button WITHOUT external software (experimental)
--
-- Uses the same input API as the DCS controls panel (Scripts\Input\*.lua):
--   Input.createLayer / Input.addKeyCombo / Input.setTopLayer / Input.getInputActions
-- It creates its own input layer with ONE button only (the assigned one). The other buttons and axes
-- are not in the layer, so they still reach the aircraft.
-- Actions are numbered outside the simulator's command range (>= 10000 + event).

local J = {}

local LAYER = "RadialComms"
local BASE = 10000 -- same as maxCommandValue in AddComboDialog.lua
local BASE_UP = 20000 -- action on RELEASING the button (different from the press one)

function J.new(opts)
    local log = opts.log
    local savePath = opts.savePath
    local self = {
        assigned = nil,   -- { device = "name", button = "JOY_BTN5", event = n }
        learning = nil,   -- { untilT = t, events = { [action] = {device,name} } }
        layerOn = false,
        lastCheck = 0,
        seen = 0,
        InputUtils = nil,
    }

    local function utils()
        if not self.InputUtils then
            local ok, m = pcall(require, "Input.Utils")
            if ok then self.InputUtils = m else log("JOY: cannot load Input.Utils: " .. tostring(m)) end
        end
        return self.InputUtils
    end

    local I = nil
    local diagDone = false
    local function available()
        if I then return true end
        local cand = nil
        if type(_G.Input) == "table" then cand = _G.Input end
        if not cand then
            local ok, m = pcall(require, "Input")
            if ok and type(m) == "table" then cand = m end
            if not diagDone then log("JOY: require('Input') -> " .. tostring(ok) .. " " .. tostring(m)) end
        end
        if not diagDone then
            diagDone = true
            local names = {}
            if cand then for k in pairs(cand) do names[#names + 1] = tostring(k) end end
            table.sort(names)
            log("JOY: global Input=" .. type(_G.Input) .. "; API functions: " .. table.concat(names, ","))
        end
        if cand and cand.createLayer and cand.addKeyCombo and cand.getInputActions then
            I = cand
            return true
        end
        return false
    end

    ------------------------------------------------------------------
    -- Saving / loading the assignment
    ------------------------------------------------------------------
    function self.load()
        local f = loadfile(savePath)
        if not f then return end
        local ok, t = pcall(f)
        if ok and type(t) == "table" and t.device and t.button then
            self.assigned = { device = t.device, button = t.button }
            log("JOY: saved button = " .. t.device .. " / " .. t.button)
        end
    end

    local function save()
        local fh = io.open(savePath, "w")
        if not fh then log("JOY: cannot write " .. savePath); return end
        if self.assigned then
            fh:write(string.format("return { device = %q, button = %q }\n", self.assigned.device, self.assigned.button))
        else
            fh:write("return {}\n")
        end
        fh:close()
    end

    ------------------------------------------------------------------
    -- Input layer
    ------------------------------------------------------------------
    local function dropLayer()
        if available() and I.deleteLayer then pcall(I.deleteLayer, LAYER) end
        self.layerOn = false
    end

    local function inStack()
        if not I.getLayerStack then return nil end
        local ok, st = pcall(I.getLayerStack)
        if not ok or type(st) ~= "table" then return nil end
        for _, v in pairs(st) do
            if v == LAYER or (type(v) == "table" and (v.name == LAYER)) then return true end
        end
        return false
    end

    -- layer with only the assigned button
    local function buildAssigned()
        local U = utils()
        if not (available() and U and self.assigned) then return false, "API not available" end
        dropLayer()
        local ok, err = pcall(function()
            I.createLayer(LAYER)
            local ev = U.getInputEvent(self.assigned.button)
            if not ev then error("unknown event " .. tostring(self.assigned.button)) end
            local id = I.getDeviceId(self.assigned.device)
            self.assigned.event = ev
            self.assigned.deviceId = id
            -- addKeyCombo(layer, event, controller, reformers, down, pressed, up): press and release
            I.addKeyCombo(LAYER, ev, id, nil, ev + BASE, nil, ev + BASE_UP)
            I.setTopLayer(LAYER)
        end)
        if not ok then log("JOY: error creating the layer: " .. tostring(err)); return false, err end
        self.layerOn = true
        log("JOY: layer ready for " .. self.assigned.device .. " / " .. self.assigned.button .. " (press and release)")
        return true
    end

    -- layer with ALL the joystick buttons (learn mode)
    local function buildLearn()
        local U = utils()
        if not (available() and U) then return false, "Input API not available" end
        dropLayer()
        local map, count = {}, 0
        local ok, err = pcall(function()
            I.createLayer(LAYER)
            local jt = I.getJoystickDeviceTypeName()
            for _, dev in ipairs(I.getDevices()) do
                if U.getDeviceTypeName(dev) == jt then
                    local id = I.getDeviceId(dev)
                    local skip = U.getDeviceEventsToSkip(dev)
                    for _, k in ipairs(U.getDeviceKeys(dev)) do
                        if not skip[k.event] then
                            I.addKeyCombo(LAYER, k.event, id, nil, k.event + BASE, nil, nil)
                            -- action+device key: the same button on two controllers has the same action
                            map[(k.event + BASE) .. ":" .. tostring(id)] = { device = dev, button = k.name }
                            count = count + 1
                        end
                    end
                end
            end
            I.setTopLayer(LAYER)
        end)
        if not ok then log("JOY: error in learn mode: " .. tostring(err)); dropLayer(); return false, err end
        self.layerOn = true
        log("JOY: learn mode, " .. count .. " buttons monitored")
        return true, map, count
    end

    ------------------------------------------------------------------
    -- Public API
    ------------------------------------------------------------------
    function self.startLearn(now, seconds)
        local ok, map, count = buildLearn()
        if not ok then return false, tostring(map) end
        if count == 0 then dropLayer(); return false, "no joysticks found" end
        self.learning = { untilT = now + (seconds or 10), map = map }
        return true
    end

    function self.clear()
        self.assigned = nil
        self.learning = nil
        dropLayer()
        save()
        log("JOY: button cleared")
    end

    function self.status()
        if self.learning then return "waiting for button" end
        if self.assigned then return self.assigned.device .. " " .. self.assigned.button end
        return nil
    end

    -- Called every frame. onPress(now) is invoked when the assigned button is pressed and onUp(now)
    -- (optional) when it is released; only the controller it was assigned on counts.
    -- onLearned(device, button) / onTimeout() during learn mode.
    function self.poll(now, onPress, onLearned, onTimeout, onUp)
        if not available() then return end
        if not (self.learning or self.assigned) then return end

        local ok, actions = pcall(I.getInputActions)
        if not ok then
            log("JOY: getInputActions failed: " .. tostring(actions))
            self.assigned, self.learning = nil, nil
            return
        end
        if type(actions) == "table" then
            for _, a in ipairs(actions) do
                if self.seen < 12 then
                    self.seen = self.seen + 1
                    log(string.format("JOY: action=%s dev=%s", tostring(a.action), tostring(a.deviceId)))
                end
                if self.learning then
                    local hit = self.learning.map[tostring(a.action) .. ":" .. tostring(a.deviceId)]
                    if hit then
                        self.learning = nil
                        self.assigned = { device = hit.device, button = hit.button }
                        save()
                        buildAssigned()
                        onLearned(hit.device, hit.button)
                    end
                elseif self.assigned and self.assigned.event
                    and tostring(a.deviceId) == tostring(self.assigned.deviceId) then
                    if a.action == self.assigned.event + BASE then
                        onPress(now)
                    elseif a.action == self.assigned.event + BASE_UP then
                        if not self.upSeen then
                            self.upSeen = true
                            log("JOY: DCS delivers the button release action")
                        end
                        if onUp then onUp(now) end
                    end
                end
            end
        end

        if self.learning and now > self.learning.untilT then
            self.learning = nil
            if self.assigned then buildAssigned() else dropLayer() end
            onTimeout()
        end

        -- DCS rebuilds the layer stack when the aircraft/mission changes: put ours back
        if self.assigned and not self.learning and now - self.lastCheck > 2 then
            self.lastCheck = now
            if inStack() == false then
                log("JOY: the layer is no longer in the stack, putting it back")
                buildAssigned()
            end
        end
    end

    -- after loading a mission
    function self.reassert()
        if self.assigned and not self.learning then buildAssigned() end
    end

    return self
end

return J
