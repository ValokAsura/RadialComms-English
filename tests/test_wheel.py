import shutil, tempfile
from lupa.lua51 import LuaRuntime

import os
src_root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

test = r'''
local WD, HEAD_ON, MARK_ON, MARK_SCALE = ...
local statics = {}
local hotkeys, buttons, window = {}, {}, nil
local calls = {}
local mouse = { lock = 0, unlock = 0 }
local executed = {}

package.preload["lfs"] = function()
  return { writedir = function() return WD end, currentdir = function() return "/nonexistent" end,
           attributes = function() return nil end, dir = function() return function() return nil end end }
end
local function widget(kind)
  local w = { kind = kind, visible = true, text = "", bounds = {}, cbs = {} }
  function w:setText(t) self.text = t end
  function w:setVisible(v) self.visible = v end
  function w:setBounds(x,y,ww,hh) self.bounds = {x,y,ww,hh} end
  function w:insertWidget() end
  function w:addMouseUpCallback(f) self.cbs.up = f end
  function w:addMouseMoveCallback(f) self.cbs.move = f end
  function w:addMouseLeaveCallback(f) self.cbs.leave = f end
  function w:setOpacity(o) self.opacity = o end
  function w:setTitleHeight(h) self.titleH = h end
  function w:getSkin() return "default-skin" end
  function w:setSkin(s) self.skin = s end
  function w:setHasCursor(v) self.cursor = v end
  function w:addHotKeyCallback(k, f) hotkeys[k] = f end
  return w
end
package.preload["Window"] = function() return { new = function() window = widget("window"); return window end } end
package.preload["Panel"]  = function() return { new = function() return widget("panel") end } end
package.preload["Static"] = function() return { new = function(t) local b = widget("static"); b.text = t or ""; table.insert(statics, b); return b end } end
package.preload["Button"] = function() return { new = function(t) local b = widget("button"); b.text = t; table.insert(buttons, b); return b end } end
package.preload["Skin"]   = function() return { windowSkinChatMin = function() return "hidden-skin" end, getSkin = function(n) return { skinData = { params = {}, states = { released = { [1] = {} }, disabled = { [1] = {} } } } } end } end
package.preload["dxgui"]  = function() return { GetScreenSize = function() return 1920, 1080 end } end


-- ===== Simulated Input API (like the controls panel's) =====
local layers, stack, pending = {}, {}, {}
local layerUp = {}
Input = {
  createLayer = function(n) layers[n] = {} end,
  deleteLayer = function(n) layers[n] = nil; for i=#stack,1,-1 do if stack[i]==n then table.remove(stack,i) end end end,
  addKeyCombo = function(l, ev, dev, ref, down, pressed, up)
    layers[l][ev] = down
    layerUp[l] = layerUp[l] or {}; layerUp[l][ev] = up
  end,
  setTopLayer = function(n) table.insert(stack, n) end,
  getLayerStack = function() return stack end,
  getInputActions = function() local r = pending; pending = {}; return r end,
  getDevices = function() return { "My Stick {123}", "Keyboard" } end,
  getDeviceId = function(n) return n == "Keyboard" and 1 or 7 end,
  getJoystickDeviceTypeName = function() return "joystick" end,
}
package.preload["Input.Utils"] = function() return {
  getDeviceTypeName = function(d) return d == "Keyboard" and "keyboard" or "joystick" end,
  getDeviceEventsToSkip = function() return {} end,
  getDeviceKeys = function(d) return { {event=100,name="JOY_BTN1"}, {event=101,name="JOY_BTN2"} } end,
  getInputEvent = function(n) return ({JOY_BTN1=100, JOY_BTN2=101})[n] end,
} end
local function press(ev) table.insert(pending, { action = ev + 10000, deviceId = 7 }) end
local handler
local simT = 0   -- simulated clock (seconds)
DCS = { getPlayerUnitType = function() return "F-16C_50" end,
        setUserCallbacks = function(h) handler = h end, getRealTime = function() return simT end }
net = { log = function() end }

-- ===== Simulated radio panel (same semantics as Scripts/UI/RadioCommandDialogPanel) =====
local bases = { items = {} }
for i = 1, 10 do
  bases.items[i] = { name = (i == 3 and "[N/A] " or "") .. "Base" .. i .. " (4." .. i .. " Mhz)", submenu = { items = {
    [3] = { name = "Request startup of the engines", command = "startup" .. i } } } }
end
local tree = { items = {
  [5] = { name = "ATC", submenu = bases },
  [8] = { name = "Personal de tierra", submenu = { items = {
    [1] = { name = "Rearm and refuel", command = "rearm" },
    [4] = { name = "Chocks", submenu = { items = { [1] = { name = "Place", command = "chocks" } } } } } } },
} }
local dialogDef = { items = {
  [1] = { name = "Request taxi",     command = "dlg_taxi" },
  [3] = { name = "Aborting takeoff", command = "dlg_abort" },
} }

local P = { shown = false }
local function makeElement(def, isDialog)
  local E = { stack = {}, isDialog = isDialog }
  local function current() return E.stack[#E.stack] or def end
  local function texts()
    local t = {}
    for k, it in pairs(current().items) do t[k] = "F" .. k .. ". " .. it.name .. (it.submenu and "..." or "") end
    if isDialog then t[11] = "F11. Main menu" elseif #E.stack > 0 then t[11] = "F11. Previous Menu" end
    t[12] = "F12. Exit"
    return t
  end
  E.commandMenu = { getItem = function(self, k)
    local tx = texts()[k] or ""
    return { getText = function() return tx end }
  end }
  function E:setMainMenu() E.stack = {} end
  function E.select(n)
    if n == 12 then P.setShowMenu(false); return end
    if n == 11 then
      if isDialog then P.curDialogIt = { element_ = P.common } else table.remove(E.stack) end
      return
    end
    local it = current().items[n]
    if not it then return end
    if it.submenu then table.insert(E.stack, it.submenu)
    elseif it.command then table.insert(executed, it.command .. "@" .. tostring(P.comm)); E.stack = {} end
  end
  return E
end
P.common = makeElement(tree, false)
P.dialog = makeElement(dialogDef, true)
function P.useDialog() P.curDialogIt = { element_ = P.dialog }; P.common.stack = {} end
P.useDialog()
function P.setCommunicatorId(id) P.comm = id end
function P.getCommunicatorId() return P.comm end
function P.switchToMainMenu() P.curDialogIt = { element_ = P.common } end
function P.isVisible() return P.shown end
function P.setShowMenu(on)
  if on and not P.shown then mouse.lock = mouse.lock + 1; P.curDialogIt.element_:setMainMenu() end
  if (not on) and P.shown then mouse.unlock = mouse.unlock + 1 end
  P.shown = on
end
local function realSelect(n) P.curDialogIt.element_.select(n) end
P.selectMenuItem = realSelect

-- ===== Simulated DCS Lua states =====
local function mkenv()
  return { type = type, pcall = pcall, ipairs = ipairs, pairs = pairs, tostring = tostring,
           string = string, table = table, error = error, tonumber = tonumber,
           GetDevice = function(i) if i == 5 then return { set_communicator = function(self, id) P.tx = id end, make_setup_for_communicator = function() return true end } end if i == 38 or i == 39 then return { get_frequency = function() return 251000000 end, is_frequency_in_range = function(self, f) return true end } end end }
end
local envs = { gui = mkenv(), mission = mkenv(), export = mkenv(), config = mkenv(), server = mkenv() }
local function installPanel(state)
  for _, e in pairs(envs) do e.RadioCommandDialogsPanel = nil end
  _G.RadioCommandDialogsPanel = nil
  if state == "local" then _G.RadioCommandDialogsPanel = P
  elseif state then envs[state].RadioCommandDialogsPanel = P end
end
net.dostring_in = function(state, code)
  table.insert(calls, state)
  local env = envs[state]
  if not env then return "unknown state", false end
  local f, err = loadstring(code)
  if not f then return "[syntax] " .. tostring(err), false end
  setfenv(f, env)
  local ok, res = pcall(f)
  if not ok then return tostring(res), false end
  return res == nil and "" or tostring(res), true
end

local function readLog()
  local f = assert(io.open(WD .. "Logs\\RadialComms.log", "r")); local s = f:read("*a"); f:close(); return s
end
local function open() hotkeys["Ctrl+Shift+q"]() end
local function fresh() if window.cursor then open() end; open() end   -- wheel closed and reopened at the root

local function balanced(msg)
  assert(mouse.lock == mouse.unlock, (msg or "") .. " mouse locked: lock=" .. mouse.lock .. " unlock=" .. mouse.unlock)
  assert(P.shown == false, (msg or "") .. " the native menu was left open")
end
local function fresh() if window.cursor then open() end; open() end
local hit = function() return statics[#statics] end
local function markKind(st)   -- "dot", "seg" or nil
  local ok, f = pcall(function() return st.skin.skinData.states.released[1].picture.file end)
  if not ok or type(f) ~= "string" then return nil end
  if f:find("gaze_dot", 1, true) then return "dot" end
  if f:find("gaze_seg", 1, true) then return "seg" end
  return nil
end
local function nmark() local n = 0; for _, st in ipairs(statics) do if markKind(st) then n = n + 1 end end; return n end
local function lab(i) return statics[18 + nmark() + i].text end
local function sel(i)
  local a = math.rad(-90 + (i - 1) * 45)
  hit().cbs.up(hit(), 960 + 150 * math.cos(a), 551 + 150 * math.sin(a), 1)
end
local function center() hit().cbs.up(hit(), 965, 556, 1) end
local function hover(i)   -- cursor over wedge i (0 = center)
  if i == 0 then hit().cbs.move(hit(), 965, 556); return end
  local a = math.rad(-90 + (i - 1) * 45)
  hit().cbs.move(hit(), 960 + 150 * math.cos(a), 551 + 150 * math.sin(a))
end
local function unhover() hit().cbs.leave(hit()) end
local function findtxt(prefix) for _, st in ipairs(statics) do if st.text:sub(1, #prefix) == prefix then return st end end end

installPanel("gui")
assert(loadfile(WD .. "Scripts/Hooks/RadialComms-hook.lua"))()
handler.onSimulationFrame()
handler.onMissionLoadEnd()
assert(#buttons == 0, "there must be no classic buttons")
open()
assert(window.skin == "hidden-skin" or window.skin == "hidden-skin", "window without frame")
assert(lab(1):find("COM1") and lab(2):find("COM2") and lab(3):find("GROUND CREW") and lab(4):find("Tools"), "root")
assert(lab(5) == "", "empty sector")

-- COM1: must not show "Personal de tierra" (ground crew, as DCS names it in Spanish)
sel(1)
assert(lab(1):find("ATC", 1, true), "COM1: " .. lab(1))
for i = 1, 8 do assert(not lab(i):find("Personal de tierra", 1, true), "ground crew leaked into COM1: " .. lab(i)) end
assert(P.comm == 38 and P.tx == 38)
assert(findtxt("< COM1"), "center with the radio")
balanced("c1")
sel(1)   -- ATC
assert(lab(1):find("Base1 4.1",1,true) and lab(3):find("Base4 4.4",1,true), "labels: " .. lab(1) .. "|" .. lab(3))
assert(lab(7):find("Base8 4.8",1,true) and lab(8):find("More", 1, true), "paging: " .. lab(7))
sel(8)
assert(lab(1):find("Base9 4.9",1,true) and lab(2):find("Base10 4.10",1,true) and lab(3) == "", "page 2")
sel(2)
assert(window.text:find("CAUTION: radio on 251.000, station on 4.100", 1, true), "notice: " .. window.text)
assert(lab(1):find("startup of the", 1, true))
sel(1)
assert(executed[#executed] == "startup10@38", "ran: " .. tostring(executed[#executed]))
assert(window.cursor == false)
balanced("c1b")

fresh(); sel(2)
assert(P.comm == 39 and P.tx == 39, "COM2")
for i = 1, 8 do assert(not lab(i):find("Personal de tierra", 1, true), "ground crew in COM2") end
balanced("c2")

-- GROUND CREW still sees everything
fresh(); P.comm = nil; sel(3)
assert(lab(1):find("Rearm", 1, true) and lab(2):find("Chocks", 1, true), "ground: " .. lab(1))
assert(P.comm == nil)
sel(2); sel(1)
assert(executed[#executed] == "chocks@nil", "chocks")
balanced("g")

-- center = back
fresh(); sel(1); sel(1); center()
assert(lab(1):find("ATC", 1, true), "back: " .. lab(1))
center(); assert(lab(1):find("COM1"), "back to the root")
fresh()
balanced("back")

-- nonexistent radio
fresh()
local oldGD = envs.gui.GetDevice
envs.gui.GetDevice = function() return nil end
sel(1)
assert(window.text:find("cannot find radio", 1, true), "no radio: " .. window.text)
envs.gui.GetDevice = oldGD
balanced("noradio")

-- Tools has no "Style"
fresh(); sel(4)
for i = 1, 8 do assert(not lab(i):find("Style"), "Style must not exist") end
-- colors and center
fresh()
sel(2)
assert(findtxt("< COM2"))
assert(statics[1].skin.skinData.states.released[1].picture.file:find("wedge_green_1.png", 1, true), "COM2 green")
local sub; for _, st in ipairs(statics) do if st.text == "251.000" then sub = st end end
assert(sub, "frequency in the center")
center()
assert(findtxt("Close"))
assert(statics[1].skin.skinData.states.released[1].picture.file:find("wedge_blue_1.png", 1, true))

-- === Joystick button ===
fresh(); sel(4)
local function labidx(prefix) for i=1,8 do if lab(i):find(prefix,1,true) then return i end end end
local li = labidx("Assign joystick")
assert(li, "Assign joystick button is missing")
sel(li)
assert(window.text:find("Press a joystick button now", 1, true), "learn notice: " .. window.text)
assert(layers["RadialComms"] and layers["RadialComms"][100] == 10100 and layers["RadialComms"][101] == 10101)
press(101); handler.onSimulationFrame()
assert(window.text:find("Button assigned: JOY_BTN2", 1, true), "assigned: " .. window.text)
local lay = layers["RadialComms"]; assert(lay[101] == 10101 and lay[100] == nil, "layer with a single button")
local fh = io.open(WD .. "Config/RadialCommsJoystick.lua"); local saved = fh:read("*a"); fh:close()
assert(saved:find("JOY_BTN2") and saved:find("My Stick"), saved)
-- === Single-button gesture (spec 001, T5) ===
local function up(ev) table.insert(pending, { action = ev + 20000, deviceId = 7 }) end
local function frame(dt) simT = simT + (dt or 0); handler.onSimulationFrame() end
local function shortClick() press(101); frame(0); up(101); frame(0.3) end   -- short press (0.3 s)
if window.cursor then open() end
assert(window.cursor == false)
-- RF-1: long press with the wheel closed opens it when the threshold is reached, without releasing
frame(1); press(101); frame(0)
assert(window.cursor == false, "just pressing does not open")
frame(0.5); assert(window.cursor == false, "halfway to the threshold does not open")
frame(0.6); assert(window.cursor == true, "the long press opens the wheel without releasing")
frame(2);   assert(window.cursor == true, "keeping it pressed does not close it (only once)")
-- RF-6: releasing after the long press does not click (even if the cursor is over COM1)
hover(1); up(101); frame(0.1)
assert(window.cursor == true and lab(1):find("COM1", 1, true) and not findtxt("< COM1"), "releasing after the long press does not click")
-- RF-3: short press with the wheel open = click on the highlighted wedge (4 = Tools)
hover(4); shortClick()
assert(labidx("Assign joystick"), "the short press entered Tools")
-- RF-3: short press on the center = back
hover(0); shortClick()
assert(lab(1):find("COM1", 1, true), "the short press on the center goes back")
-- RF-5: short press on a wedge without an option, or with nothing highlighted = does nothing
hover(5); shortClick()
assert(window.cursor == true and lab(1):find("COM1", 1, true), "empty wedge: nothing")
unhover(); shortClick()
assert(window.cursor == true and lab(1):find("COM1", 1, true), "nothing highlighted: nothing")
-- RF-18: a 30 ms press is discarded
hover(4); press(101); frame(0); up(101); frame(0.03)
assert(lab(1):find("COM1", 1, true), "30 ms does not click")
-- the center in the main menu closes the wheel
hover(0); shortClick()
assert(window.cursor == false, "the short press on the center of the main menu closes it")
-- RF-4: short press with the wheel closed = nothing
shortClick()
assert(window.cursor == false, "short press with the wheel closed does nothing")
-- RF-2 / RF-17: opened with the keyboard shortcut, the long press closes it
open(); assert(window.cursor == true)
press(101); frame(0); frame(1); assert(window.cursor == false, "the long press closes the wheel opened with the keyboard")
up(101); frame(0.1)
-- nothing stays highlighted from the previous opening: a short press right after opening does nothing
open(); hover(4); open(); open()
assert(window.cursor == true); shortClick()
assert(window.cursor == true and lab(1):find("COM1", 1, true), "nothing stays highlighted on reopening")
open()
-- other buttons and other controllers do nothing
press(100); frame(0); frame(2); assert(window.cursor == false, "other buttons do nothing")
table.insert(pending, { action = 10101, deviceId = 8 }); frame(0); frame(2)
assert(window.cursor == false, "the same button on another controller does nothing")
-- mission change: the press in progress is discarded (does not open afterwards)
press(101); frame(0); frame(0.5); handler.onMissionLoadEnd(); frame(2)
assert(window.cursor == false, "mission loaded: the press in progress is discarded")
up(101); frame(0.1)
-- stopping the simulation too
press(101); frame(0); frame(0.5); handler.onSimulationStop(); frame(2)
assert(window.cursor == false, "simulation stopped: the press in progress is discarded")
up(101); frame(0.1); handler.onMissionLoadEnd()
print("BUTTON GESTURE OK")

-- === Cursor -> Pointer -> highlight (spec 001, T6) ===
local function hv(i) return statics[8 + i].visible end        -- highlight of wedge i
local function hvc() return statics[18].visible end            -- highlight of the center
local function onlyHover(n)   -- only wedge n (or none) is highlighted; the center is not
  for i = 1, 8 do assert((hv(i) == true) == (i == n), "highlight of wedge " .. i .. " with the cursor on " .. tostring(n)) end
  assert(hvc() == false, "the center must not be highlighted")
end
fresh(); onlyHover(nil)
hover(2); onlyHover(2)
hover(3); onlyHover(3)
hover(5); onlyHover(nil)           -- wedge without an option: not highlighted
hover(4); onlyHover(4)
unhover(); onlyHover(nil)          -- the cursor leaves the wheel
hover(0); assert(hvc() == true, "center highlighted with the cursor on the center")
for i = 1, 8 do assert(hv(i) == false) end
-- level change: the highlight follows what the cursor points at in the new menu
hover(4); shortClick()
assert(labidx("Assign joystick"), "entered Tools")
onlyHover(nil)                     -- the cursor is still on 4, which is empty in Tools
hover(1); onlyHover(1)
hover(0); assert(hvc() == true); shortClick()
assert(lab(1):find("COM1", 1, true), "returned to the main menu")
assert(hvc() == true, "after going back the cursor is still on the center and the center is still highlighted")
-- nothing stays highlighted on reopening the wheel
open(); open()
onlyHover(nil)
hover(2); open(); open()
onlyHover(nil)
-- the mouse click still runs the same wedge (RF-16)
fresh(); sel(4); assert(labidx("Assign joystick"), "mouse click on Tools")
center(); assert(lab(1):find("COM1", 1, true), "mouse click on the center goes back")
fresh()
print("CURSOR POINTER OK")

-- === Gaze -> Pointer (spec 001, T7) ===
local cam = { yaw = 90, pitch = 0, hdg = 90, apitch = 0 }   -- simulated camera and aircraft (degrees)
Export = {
  LoGetCameraPosition = function()
    local y, p = math.rad(cam.yaw), math.rad(cam.pitch)   -- x = north, z = east, y = up
    return { x = { x = math.cos(p) * math.cos(y), y = math.sin(p), z = math.cos(p) * math.sin(y) }, p = { x = 0, y = 0, z = 0 } }
  end,
  LoGetSelfData = function() return { Heading = math.rad(cam.hdg), Pitch = math.rad(cam.apitch) } end,
  LoIsOwnshipExportAllowed = function() return true end,
}
local function look(yaw, pitch) cam.yaw, cam.pitch = 90 + yaw, pitch end        -- head turn relative to the aircraft
local function frames(n) for _ = 1, n do frame(0.1) end end
local function openAt0() look(0, 0); cam.hdg, cam.apitch = 90, 0; fresh(); frames(3) end   -- opens and takes the reference

local mod = assert(io.open(WD .. "Scripts/RadialComms/RadialComms.lua", "r")); local modsrc = mod:read("*a"); mod:close()
assert(not modsrc:find("headDwell", 1, true), "choosing by gaze time no longer exists")

if HEAD_ON then
  -- without moving the head nothing is highlighted (the reference is where you were looking on opening)
  openAt0(); onlyHover(nil)
  -- RF-8: turning 15 degrees right highlights wedge 3
  look(15, 0); frames(15); onlyHover(3)
  -- RF-9: holding the gaze runs nothing (not even after a long time)
  frames(60)
  assert(window.cursor == true and lab(1):find("COM1", 1, true) and not findtxt("< "), "holding the gaze does not run any wedge")
  -- up 15 degrees: wedge 1
  look(0, 15); frames(15); onlyHover(1)
  -- RF-21: returning to the dead zone after looking at a wedge with an option highlights the center
  look(0, 0); frames(15); assert(hvc() == true, "center highlighted on returning after looking at a wedge")
  for i = 1, 8 do assert(hv(i) == false) end
  -- RF-22: on opening, the dead zone does not highlight the center
  openAt0(); frames(10); onlyHover(nil)
  -- inside the dead zone (5 degrees) nothing is highlighted
  look(5, 0); frames(15); onlyHover(nil)
  -- RNF-2: maneuvering the aircraft does not move the gaze (heading +30 and pitch +20 with the head still)
  look(0, 0); cam.hdg, cam.apitch = 120, 20; cam.yaw, cam.pitch = 120, 20; frames(15)
  onlyHover(nil)
  -- RF-7: whichever changed last wins (cursor/gaze)
  openAt0(); look(15, 0); frames(15); onlyHover(3)
  hover(2); onlyHover(2)
  look(0, 15); frames(15); onlyHover(1)
  -- RF-3 with the gaze: a short press clicks the wedge highlighted by the head (4 = Tools)
  openAt0(); unhover(); look(15, -15); frames(15); onlyHover(4)
  shortClick()
  assert(labidx("Assign joystick"), "the short press clicks the wedge looked at")
  -- level change: still looking at the chosen wedge does not arm the center
  frames(15); assert(hvc() == false, "on entering the submenu, looking at the same wedge does not highlight the center")
  -- looking at another wedge (1 = Assign...) and returning to the center arms it; the short press goes back
  look(0, 15); frames(15); onlyHover(1)
  look(0, 0); frames(15); assert(hvc() == true, "center armed in the submenu")
  shortClick()
  assert(lab(1):find("COM1", 1, true), "go back by looking at the center")
else
  -- RF-15: with the gaze disabled only the cursor counts
  openAt0(); look(15, 0); frames(15); onlyHover(nil)
  hover(2); onlyHover(2)
  unhover(); onlyHover(nil)
end
-- === Full integration (spec 001, T9) ===
local function longPress() press(101); frame(0); frame(1.0) end          -- holds the button for 1 s (the long press acts on reaching it)
local function release() up(101); frame(0.1) end
if window.cursor then open() end
look(0, 0); cam.hdg, cam.apitch = 90, 0; unhover()
assert(window.cursor == false)
if HEAD_ON then
  -- Scenario A: head and one button only. Open (long) -> enter a submenu by looking and pressing (short)
  -- -> go back by looking at the center and pressing (short) -> close (long).
  longPress(); assert(window.cursor == true, "A: the long press opens the wheel")
  release();   assert(window.cursor == true and lab(1):find("COM1", 1, true), "A: releasing after the long press does not click")
  frames(3)                                            -- the gaze reference is taken on opening
  look(15, -15); frames(15); onlyHover(4)              -- looks at Tools (lower right)
  shortClick(); assert(labidx("Assign joystick"), "A: the short press enters Tools")
  look(0, 15); frames(15); onlyHover(1)                -- looks at another wedge of the submenu...
  look(0, 0);  frames(15); assert(hvc() == true, "A: ...and on returning to the center it is highlighted")
  shortClick(); assert(lab(1):find("COM1", 1, true), "A: the short press goes back")
  look(0, 0); frames(5); assert(hvc() == false, "A: at the root, just returned, the center does not stay highlighted (it is disarmed on level change)")
  longPress(); assert(window.cursor == false, "A: the long press closes the wheel")
  release();   assert(window.cursor == false, "A: releasing after closing does not reopen it")

  -- Scenario B: cursor and gaze disagree; the last one to change wins and the short press clicks that one
  look(0, 0); longPress(); release(); frames(3)
  assert(window.cursor == true)
  look(15, 0); frames(15); onlyHover(3)                -- the gaze points at GROUND CREW
  hover(4);    onlyHover(4)                            -- the cursor changes afterwards: the cursor wins
  shortClick(); assert(labidx("Assign joystick"), "B: the short press clicks what the cursor points at (Tools), not the gaze")
  look(15, 15); frames(15); onlyHover(2)               -- now the gaze changes (wedge 2 of the submenu): the gaze wins
  hover(1);    onlyHover(1)                            -- and then the cursor
  hover(0); shortClick(); assert(lab(1):find("COM1", 1, true), "B: goes back with the cursor")
  longPress(); assert(window.cursor == false, "B: the long press closes the wheel"); release()
else
  -- Scenario A with cursor only (gaze disabled): same route
  longPress(); assert(window.cursor == true, "A: the long press opens the wheel")
  release();   assert(window.cursor == true and lab(1):find("COM1", 1, true), "A: releasing after the long press does not click")
  hover(4); shortClick(); assert(labidx("Assign joystick"), "A: the short press enters Tools")
  hover(0); shortClick(); assert(lab(1):find("COM1", 1, true), "A: the short press goes back")
  longPress(); assert(window.cursor == false, "A: the long press closes the wheel")
  release();   assert(window.cursor == false)
end
print("INTEGRATION OK")

-- === Gaze mark: dot + line (spec 002, T4-T8) ===
local R_OUT = 204                                   -- edge of the wheel (px)
local dotW, segW = nil, {}
for idx, st in ipairs(statics) do
  local k = markKind(st)
  if k == "dot" then assert(not dotW, "only one dot"); dotW = st; dotW.idx = idx
  elseif k == "seg" then segW[#segW + 1] = st; st.idx = idx end
end
assert(dotW, "the dot widget exists")
assert(#segW >= 40, "the small dots of the line exist: " .. #segW)
-- RF-9: above wedges, highlights and center (1-18) and below the texts
for _, st in ipairs(segW) do assert(st.idx > 18 and st.idx <= 18 + nmark(), "small dot between the center and the texts") end
assert(dotW.idx > 18 and dotW.idx <= 18 + nmark(), "dot between the center and the texts")
for _, st in ipairs(segW) do assert(dotW.idx > st.idx, "the dot is above the line") end
assert(lab(1) ~= nil, "the texts can still be located")
local function pos(st) return st.bounds[1] + st.bounds[3] / 2 - 220, st.bounds[2] + st.bounds[4] / 2 - 242 end
local function segsOn() local t = {}; for _, st in ipairs(segW) do if st.visible then t[#t + 1] = st end end; return t end
local function noMark(msg) assert(dotW.visible == false and #segsOn() == 0, msg) end
local function dotAt(x, y, tol, msg)
  assert(dotW.visible == true, msg .. ": dot visible")
  local px, py = pos(dotW)
  assert(math.abs(px - x) <= tol and math.abs(py - y) <= tol, msg .. string.format(": dot at (%.1f, %.1f), expected (%.1f, %.1f)", px, py, x, y))
end
local full = math.min(15, MARK_SCALE) / MARK_SCALE * R_OUT       -- distance of the dot when looking 15 degrees
-- with the wheel closed, everything hidden (RF-12)
if window.cursor then open() end
noMark("wheel closed")

if HEAD_ON and MARK_ON then
  -- RF-7: on opening, dot in the center and no line
  openAt0(); dotAt(0, 0, 1, "on opening"); assert(#segsOn() == 0, "on opening there is no line")
  -- RF-1..RF-5: look 15 degrees right
  look(15, 0); frames(15); dotAt(full, 0, 1, "15 degrees right")
  local on = segsOn(); assert(#on > 0, "outside the dead zone there is a line")
  for _, st in ipairs(on) do
    local x, y = pos(st)
    assert(x > 0 and x <= full + 1 and math.abs(y) <= 1, "small dot between the center and the dot")
  end
  -- up and diagonal: correct direction (up = negative y)
  look(0, 15); frames(15); dotAt(0, -full, 1, "15 degrees up")
  look(-15, -15); frames(15); local dx, dy = pos(dotW); assert(dx < -10 and dy > 10, "diagonal down-left")
  -- RF-6: inside the dead zone, dot yes and line no
  look(5, 0); frames(15); dotAt(5 / MARK_SCALE * R_OUT, 0, 1, "5 degrees"); assert(#segsOn() == 0, "in the dead zone there is no line")
  look(0, 0); frames(15); dotAt(0, 0, 1, "back to the center"); assert(#segsOn() == 0)
  -- RF-14: the cursor neither moves nor hides the mark
  hover(2); dotAt(0, 0, 1, "the cursor does not move the dot"); assert(#segsOn() == 0, "the cursor does not draw a line")
  -- RF-10: with the cursor controlling the highlighted wedge, the mark follows the head
  look(0, 15); frames(15); onlyHover(1)
  hover(3); onlyHover(3); dotAt(0, -full, 1, "the cursor wins, the mark follows the head"); assert(#segsOn() > 0)
  unhover()
  -- RF-13: on level change the mark keeps following the head
  openAt0(); look(15, -15); frames(15); onlyHover(4); shortClick()
  assert(labidx("Assign joystick"), "entered Tools")
  frames(2); dx, dy = pos(dotW); assert(dotW.visible and dx > 10 and dy > 10 and #segsOn() > 0, "in the submenu the mark stays where the head is looking")
  look(0, 15); frames(15); look(0, 0); frames(15); shortClick()
  assert(lab(1):find("COM1", 1, true), "went back"); frames(2); dotAt(0, 0, 1, "after going back")
  -- RF-11 (T6): no sampling limit, and smoothing based on time, not on frames
  openAt0(); look(10, 0); frame(0.01)
  dx = pos(dotW); assert(dx > 0, "the dot already moves on the first frame (without waiting 0.05 s)")
  openAt0(); look(10, 0); for _ = 1, 30 do frame(0.01) end; local x1 = pos(dotW)
  openAt0(); look(10, 0); for _ = 1, 3 do frame(0.1) end;   local x2 = pos(dotW)
  local target = 10 / MARK_SCALE * R_OUT
  assert(math.abs(x1 - x2) <= 1.5, string.format("same progress in 0.3 s with frames of 0.01 and 0.1 s: %.1f / %.1f", x1, x2))
  assert(x1 > target * 0.5 and x1 < target - 2, "at 0.3 s the smoothing has not finished yet: " .. x1)
  -- RF-12 (T7): closing hides everything (keyboard, long press and center)
  openAt0(); look(15, 0); frames(15); assert(dotW.visible and #segsOn() > 0)
  open(); noMark("close with the keyboard")
  openAt0(); look(15, 0); frames(15); press(101); frame(0); frame(1.0); up(101); frame(0.1)
  assert(window.cursor == false); noMark("close with the long press")
  openAt0(); look(15, 0); frames(15); center(); assert(window.cursor == false); noMark("close with the center")
  -- on reopening, the earlier line is gone
  look(0, 0); fresh(); assert(#segsOn() == 0, "no line left on reopening"); frames(3); dotAt(0, 0, 1, "on reopening")
else
  -- RF-19 / gaze disabled: there is never a mark; the rest is the same
  openAt0(); noMark("on opening, no mark")
  look(15, 0); frames(15); noMark("looking, no mark")
  hover(2); onlyHover(2); noMark("with the cursor, no mark")
  unhover()
  if HEAD_ON then look(0, 0); frames(15); look(15, 0); frames(15); onlyHover(3) end   -- the gaze still highlights
  open(); noMark("closed, no mark")
end
-- RF-15: the mouse click and the short press run the same as before
look(0, 0); fresh(); sel(4); assert(labidx("Assign joystick"), "mouse click same as before")
hover(0); shortClick(); assert(lab(1):find("COM1", 1, true), "short press same as before")
print("GAZE MARK OK")

-- === Center = back in submenus (spec 001, T11 / RF-23) ===
if HEAD_ON then
  -- with the head: enter Tools and go back by looking straight at the center
  openAt0(); unhover(); look(15, -15); frames(15); onlyHover(4); shortClick()
  assert(labidx("Assign joystick"), "entered Tools")
  look(0, 0); frames(15); assert(hvc() == true, "submenu: looking at the center highlights it without looking at another wedge first")
  shortClick(); assert(lab(1):find("COM1", 1, true), "the short press on the center goes back")
  -- in the main menu, just returned, the center does not stay highlighted and another short press does not close the wheel
  frames(5); assert(hvc() == false, "main: the center does not stay highlighted")
  shortClick(); assert(window.cursor == true and lab(1):find("COM1", 1, true), "a second short press in a row does not close the wheel")
  -- enter with the mouse while looking at the center: the center is highlighted and the short press goes back
  openAt0(); frames(5); sel(4); assert(labidx("Assign joystick")); frames(2)
  assert(hvc() == true, "submenu opened with the mouse: the center is highlighted by the gaze")
  shortClick(); assert(lab(1):find("COM1", 1, true), "and the short press goes back")
  -- two levels (COM1 > ATC): looking at the center and pressing goes back one at a time
  openAt0(); look(0, 15); frames(15); onlyHover(1); shortClick(); assert(findtxt("< COM1"), "entered COM1")
  frames(15); shortClick(); assert(lab(1):find("Base", 1, true), "entered ATC (still looking at wedge 1)")
  look(0, 0); frames(15); assert(hvc() == true); shortClick(); assert(lab(1):find("ATC", 1, true), "returns to COM1")
  frames(5); assert(hvc() == true, "still in a submenu: the center is still highlighted"); shortClick()
  assert(lab(1):find("COM1", 1, true) and not findtxt("< COM1"), "returns to the main menu")
  frames(5); assert(hvc() == false and window.cursor == true)
  balanced("center-back")
end
fresh()
print("CENTER BACK OK")
fresh(); Export = nil
print("GAZE POINTER OK")
-- DCS rebuilds the stack: it is put back
stack = {}; layers = {}
simT = simT + 10
handler.onSimulationFrame()
assert(layers["RadialComms"] and layers["RadialComms"][101], "layer put back")
-- clear
fresh(); sel(4); sel(labidx("Clear joystick"))
assert(layers["RadialComms"] == nil, "layer deleted")
print("JOY OK")

-- ===== JoyButton (spec 001, T4): reports press AND release =====
do
  local J = dofile(WD .. "Scripts/RadialComms/JoyButton.lua")
  local savePath = WD .. "Config/RadialCommsJoystick_t4.lua"
  local fh = io.open(savePath, "w"); fh:write('return { device = "My Stick {123}", button = "JOY_BTN2" }\n'); fh:close()
  local logs = {}
  local j = J.new({ log = function(m) logs[#logs + 1] = m end, savePath = savePath })
  j.load(); j.reassert()
  -- the layer registers press (down) AND release (up), with different codes
  assert(layers["RadialComms"] and layers["RadialComms"][101] == 10101, "press action")
  assert(layerUp["RadialComms"][101] == 20101, "release action registered")
  assert(layerUp["RadialComms"][101] ~= layers["RadialComms"][101], "press and release are different actions")

  local downs, ups = {}, {}
  local function onPress(t) downs[#downs + 1] = t end
  local function onUp(t) ups[#ups + 1] = t end
  local function poll(t) j.poll(t, onPress, function() end, function() end, onUp) end
  local function act(code, dev) table.insert(pending, { action = code, deviceId = dev or 7 }) end

  act(10101); poll(5.0)
  assert(#downs == 1 and downs[1] == 5.0 and #ups == 0, "press reports the time")
  act(20101); poll(5.4)
  assert(#downs == 1 and #ups == 1 and ups[1] == 5.4, "release reports the time")
  -- press and release in the same frame: the order is kept
  act(10101); act(20101); poll(6.0)
  assert(#downs == 2 and #ups == 2, "press and release in the same frame")
  -- RNF-1: the same button on ANOTHER controller does nothing (neither press nor release)
  act(10101, 8); act(20101, 8); poll(7.0)
  assert(#downs == 2 and #ups == 2, "another controller with the same button number: nothing")
  -- another button on the same controller: nothing
  act(10100); act(20100); poll(7.5)
  assert(#downs == 2 and #ups == 2, "another button: nothing")
  -- without onUp (old usage) it does not fail
  act(20101); j.poll(8.0, onPress, function() end, function() end)
  -- first release action: recorded in the log (risk R1: check that DCS delivers it)
  local sawUp = false; for _, m in ipairs(logs) do if m:find("release", 1, true) then sawUp = true end end
  assert(sawUp, "the log is written on receiving the first 'release'")

  -- learn mode still works and the new layer also has 'release'
  local learned
  j.startLearn(9.0, 12)
  assert(layers["RadialComms"][100] == 10100 and layers["RadialComms"][101] == 10101, "learn: monitors the buttons")
  act(10100); j.poll(9.5, onPress, function(d, b) learned = b end, function() end, onUp)
  assert(learned == "JOY_BTN1", "learn: assigns the pressed button")
  assert(layerUp["RadialComms"][100] == 20100, "after learning, the new layer registers 'release'")
  j.clear()
  os.remove(savePath)
end
print("JOY RELEASE OK")

-- ===== Gesture (spec 001, T1): long press / short press / bounce =====
local Gesture = dofile(WD .. "Scripts/RadialComms/Gesture.lua")
do
  local g = Gesture.new({ longSec = 1.0 })
  -- RF-1: long press with the wheel closed -> "toggle" when the threshold is reached, without waiting for release
  g.down(10.0)
  assert(g.tick(10.5) == nil, "before the threshold nothing happens")
  assert(g.tick(11.0) == "toggle", "on reaching the threshold it opens/closes")
  assert(g.tick(11.5) == nil, "the long press fires only once even if it stays pressed")
  assert(g.tick(30.0) == nil, "held for a long time: still only once")
  -- RF-6: releasing after the long press does not click (with the wheel open or closed)
  assert(g.up(31.0, true) == nil, "release after the long press: no click")
  g.down(40.0); assert(g.tick(41.0) == "toggle"); assert(g.up(41.2, false) == nil)

  -- RF-3: short press with the wheel open -> click
  g.down(50.0); assert(g.up(50.3, true) == "click", "short press with wheel open = click")
  -- RF-4: short press with the wheel closed -> nothing
  g.down(60.0); assert(g.up(60.3, false) == nil, "short press with wheel closed = nothing")

  -- RF-18: bounce (less than 50 ms is discarded, 60 ms is valid)
  g.down(70.0); assert(g.up(70.03, true) == nil, "30 ms is discarded")
  g.down(80.0); assert(g.up(80.06, true) == "click", "60 ms is a valid press")

  -- released right at the threshold (with no tick before) counts as long
  g.down(90.0); assert(g.up(91.0, true) == "toggle", "released at the threshold = long")
  assert(g.tick(92.0) == nil, "after releasing nothing is left pending")

  -- release without having pressed
  assert(g.up(100.0, true) == nil, "up without down does nothing")

  -- a new press replaces a lost one (the 'release' was lost)
  g.down(110.0); g.down(115.0)
  assert(g.tick(115.5) == nil, "the new press restarts the time")
  assert(g.tick(116.0) == "toggle")

  -- reset discards the press in progress (mission/aircraft change)
  g.down(120.0); g.reset()
  assert(g.tick(125.0) == nil and g.up(125.1, true) == nil, "reset discards the press")

  -- RF-12: configurable threshold
  local g2 = Gesture.new({ longSec = 0.5 })
  g2.down(0); assert(g2.tick(0.4) == nil and g2.tick(0.5) == "toggle", "threshold 0.5 s")

  -- RF-13: invalid threshold -> 1 s
  for _, bad in ipairs({ 0, -1, "x", false }) do
    local gb = Gesture.new({ longSec = bad })
    gb.down(0); assert(gb.tick(0.9) == nil and gb.tick(1.0) == "toggle", "invalid threshold (" .. tostring(bad) .. ") uses 1 s")
  end
  local gn = Gesture.new({}); gn.down(0); assert(gn.tick(0.9) == nil and gn.tick(1.0) == "toggle", "without a threshold uses 1 s")
  local gz = Gesture.new(); gz.down(0); assert(gz.tick(1.0) == "toggle", "without options uses 1 s")
end
print("GESTURE OK")

-- ===== Pointer (spec 001, T2): gaze sectors and cursor/gaze arbiter =====
local Pointer = dofile(WD .. "Scripts/RadialComms/Pointer.lua")
do
  local S = Pointer.sectorFromDelta
  -- RF-8 / RF-10 / RF-19: dead zone of 7 degrees
  assert(S(0, 0, 7) == nil and S(0, 6.99, 7) == nil and S(4, 4, 7) == nil, "inside the dead zone: nil")
  assert(S(0, 7, 7) == 1, "right at the edge of the dead zone already counts")
  -- 1 = up, clockwise (positive yaw = right, positive pitch = up)
  assert(S(0, 10, 7) == 1,  "up")
  assert(S(10, 10, 7) == 2, "up-right")
  assert(S(10, 0, 7) == 3,  "right")
  assert(S(10, -10, 7) == 4, "down-right")
  assert(S(0, -10, 7) == 5, "down")
  assert(S(-10, -10, 7) == 6, "down-left")
  assert(S(-10, 0, 7) == 7, "left")
  assert(S(-10, 10, 7) == 8, "up-left")
  -- limits between sectors (22.5 degrees)
  local function pol(deg, r) local a = math.rad(deg); return r * math.sin(a), r * math.cos(a) end
  local x, y = pol(22, 10);  assert(S(x, y, 7) == 1, "22 degrees is still in sector 1")
  x, y = pol(23, 10);        assert(S(x, y, 7) == 2, "23 degrees is already sector 2")
  x, y = pol(-22, 10);       assert(S(x, y, 7) == 1, "-22 degrees is still in sector 1")
  x, y = pol(-23, 10);       assert(S(x, y, 7) == 8, "-23 degrees is sector 8")

  -- the pointer uses 7 degrees by default (RF-19) and the configured ones if they are valid
  local p = Pointer.new({})
  p.gaze(0, 6); assert(p.current() == nil, "6 degrees: inside the default dead zone")
  p.gaze(0, 8); assert(p.current() == 1, "8 degrees: sector 1 with the default dead zone")
  local p10 = Pointer.new({ deadzone = 10 })
  p10.gaze(0, 8); assert(p10.current() == nil, "dead zone of 10 degrees configured")
  p10.gaze(0, 11); assert(p10.current() == 1)
  -- RF-20: invalid dead zone -> 7
  for _, bad in ipairs({ 0, -3, "x", false }) do
    local pb = Pointer.new({ deadzone = bad })
    pb.gaze(0, 6); assert(pb.current() == nil, "invalid dead zone (" .. tostring(bad) .. ") uses 7: 6 degrees inside")
    pb.gaze(0, 8); assert(pb.current() == 1, "invalid dead zone (" .. tostring(bad) .. ") uses 7: 8 degrees outside")
  end
  assert(Pointer.new().current() == nil, "no options and no sources: nothing highlighted")

  -- RF-7: the source that changed last wins
  local a = Pointer.new({})
  a.mouse(3); assert(a.current() == 3, "cursor only")
  a.gaze(0, 10); assert(a.current() == 1, "the gaze changed afterwards: the gaze wins")
  a.mouse(5); assert(a.current() == 5, "the cursor changed afterwards: the cursor wins")
  a.gaze(0, 0); a.gaze(0, 10)
  assert(a.current() == 1, "the gaze changed last")
  a.mouse(5)  -- the cursor was already on 5: repeating the value does not count as a change
  assert(a.current() == 1, "repeating the same value does not count as a change: the gaze still wins")
  a.mouse(0); assert(a.current() == 0, "the cursor on the center highlights the center")
  -- if the most recent source points at nothing, the other one is used
  -- (pointer without wedges with an option: the center is not armed, the dead zone points at nothing; see T3)
  local f = Pointer.new({ hasItem = function() return false end })
  f.mouse(2); f.gaze(0, 10)
  f.gaze(0, 0); assert(f.current() == 2, "the gaze returns to the dead zone: the cursor counts")
  f.mouse(nil); assert(f.current() == nil, "no source points at anything")
  f.mouse(4); f.mouse(nil); f.gaze(10, 0); assert(f.current() == 3)
  f.mouse(nil); f.gaze(0, 0); assert(f.current() == nil)

  -- RF-15: without calling gaze (gaze disabled) only the cursor counts
  local c = Pointer.new({})
  c.mouse(6); assert(c.current() == 6); c.mouse(nil); assert(c.current() == nil, "no gaze: cursor only")
end
print("POINTER OK")

-- ===== Pointer (spec 001, T3): "armed" center and reset per menu level =====
do
  local items = { [1] = true, [2] = true, [3] = true, [4] = true }          -- wedges with an option
  local function has(s) return items[s] == true end
  local function new() return Pointer.new({ hasItem = has }) end

  -- RF-22: on opening, the gaze in the dead zone does not highlight the center
  local p = new()
  p.gaze(0, 0); assert(p.current() == nil, "on opening, the center is not highlighted by the gaze")
  p.gaze(1, 2);  assert(p.current() == nil, "inside the dead zone it is still not highlighted")

  -- RF-21: after looking at a wedge with an option and returning to the dead zone, the center is highlighted
  p.gaze(0, 10); assert(p.current() == 1)
  p.gaze(0, 0);  assert(p.current() == 0, "after looking at a wedge, the dead zone highlights the center")
  p.gaze(10, 0); assert(p.current() == 3, "looking at another wedge highlights it")
  p.gaze(0, 0);  assert(p.current() == 0, "and returning to the center highlights it again")

  -- the gaze center also follows "the last one to change"
  p.mouse(2); assert(p.current() == 2, "the cursor changed afterwards")
  p.gaze(0, 0); assert(p.current() == 2, "the gaze is still on the center without changing: the cursor wins")
  p.mouse(nil); assert(p.current() == 0, "without a cursor the gaze center counts")

  -- without hasItem, every wedge has an option
  local q = Pointer.new({}); q.gaze(0, 10); q.gaze(0, 0)
  assert(q.current() == 0, "without hasItem every wedge is assumed to have an option")

  -- looking at a wedge WITHOUT an option does not arm the center
  local r = new()
  r.gaze(-10, -10); assert(r.current() == 6, "the pointer points at wedge 6 even though it has no option")
  r.gaze(0, 0);     assert(r.current() == nil, "a wedge without an option does not arm the center")

  -- reset: disarms
  local s = new()
  s.gaze(0, 10); s.gaze(0, 0); assert(s.current() == 0)
  s.reset(); assert(s.current() == nil, "after reset the center is no longer highlighted")
  s.gaze(0, 0); assert(s.current() == nil, "and it is not highlighted again until a wedge is looked at")
  s.gaze(0, 10); s.gaze(0, 0); assert(s.current() == 0, "looking at a wedge arms it again")

  -- edge case: entering a submenu with the gaze still on the chosen wedge
  local t = new()
  t.gaze(0, 10); assert(t.current() == 1)
  t.reset()                                   -- the submenu is entered; the gaze is still on wedge 1
  assert(t.current() == 1, "the gaze still points at wedge 1 of the new submenu")
  t.gaze(0, 10); t.gaze(0, 10)
  t.gaze(0, 0); assert(t.current() == nil, "the same wedge as before does not arm the center")
  t.gaze(0, 10); t.gaze(0, 0); assert(t.current() == nil, "returning to the same wedge does not either")
  t.gaze(10, 0); assert(t.current() == 3)
  t.gaze(0, 0);  assert(t.current() == 0, "looking at ANOTHER wedge does arm the center")

  -- reset does not touch the cursor
  local u = new(); u.mouse(4); u.reset()
  assert(u.current() == 4, "reset does not change the cursor")

  -- RF-9: the pointer has no operation that chooses a wedge by time
  local api = {}
  for k in pairs(p) do api[#api + 1] = k end
  table.sort(api)
  assert(table.concat(api, ",") == "current,gaze,mouse,reset", "pointer API: " .. table.concat(api, ","))
end

-- ===== Pointer (spec 001, T11 / RF-23): in a submenu the center is always highlighted =====
do
  local inSub = false
  local function new() return Pointer.new({ hasItem = function(s) return s <= 4 end, centerAlways = function() return inSub end }) end
  -- main menu: as before (a wedge must be looked at first)
  local p = new()
  p.gaze(0, 0); assert(p.current() == nil, "main: the center is not highlighted on opening")
  -- submenu: the dead zone highlights the center without arming
  inSub = true
  local q = new()
  q.gaze(0, 0); assert(q.current() == 0, "submenu: the dead zone highlights the center")
  q.gaze(0, 10); assert(q.current() == 1); q.gaze(0, 0); assert(q.current() == 0)
  -- enter a submenu looking at the chosen wedge and return to the center: it is highlighted
  inSub = false
  local r = new()
  r.gaze(0, 10); assert(r.current() == 1)
  inSub = true; r.reset()
  assert(r.current() == 1, "still looking at the wedge")
  r.gaze(0, 0); assert(r.current() == 0, "submenu: on returning to the dead zone the center is highlighted without looking at another wedge")
  -- change to a submenu with the gaze already in the dead zone: the center is highlighted after the reset
  inSub = false
  local t = new()
  t.gaze(0, 0); assert(t.current() == nil)
  inSub = true; t.reset(); assert(t.current() == 0, "submenu: after a level change while looking at the center, it is highlighted")
  -- return to the main menu looking at the center: it is disarmed
  inSub = false; t.reset(); assert(t.current() == nil, "main: just returned, the center does not stay highlighted")
  t.gaze(0, 0); assert(t.current() == nil)
  -- without gaze data, the reset in a submenu does not make up the center
  inSub = true
  local u = new(); u.mouse(2); u.reset(); assert(u.current() == 2)
  u.mouse(nil); assert(u.current() == nil, "without gaze there is no center even in a submenu")
  -- the cursor still wins if it changed last
  local v = new(); v.gaze(0, 0); v.mouse(3); assert(v.current() == 3); v.mouse(nil); assert(v.current() == 0)
end
print("POINTER SUBMENU OK")
print("POINTER CENTER OK")

-- ===== GazeMark (spec 002, T1): position of the dot and whether there is a line =====
local GazeMark = dofile(WD .. "Scripts/RadialComms/GazeMark.lua")
do
  local function near(a, b) return math.abs(a - b) < 1e-6 end
  local m = GazeMark.new({ scale = 15, deadzone = 7, radius = 220 })
  -- turn 0: dot in the center, no line
  local x, y, line = m.compute(0, 0)
  assert(x == 0 and y == 0 and line == false, "turn 0: center and no line")
  -- directions (on screen, up = negative y)
  x, y = m.compute(0, 7.5);   assert(near(x, 0) and near(y, -110), "up, half the radius")
  x, y = m.compute(7.5, 0);   assert(near(x, 110) and near(y, 0), "right, half the radius")
  x, y = m.compute(0, -7.5);  assert(near(x, 0) and near(y, 110), "down")
  x, y = m.compute(-7.5, 0);  assert(near(x, -110) and near(y, 0), "left")
  x, y = m.compute(3, 4);     assert(near(x, 3 / 15 * 220) and near(y, -4 / 15 * 220), "proportional diagonal (turn 5)")
  x, y = m.compute(-3, -4);   assert(x < 0 and y > 0, "diagonal down-left")
  -- RF-3: on reaching the scale, at the edge
  x, y = m.compute(15, 0);    assert(near(x, 220) and near(y, 0), "15 degrees: at the edge")
  -- RF-4: beyond the scale it does not go past the edge
  x, y = m.compute(40, 0);    assert(near(x, 220) and near(y, 0), "40 degrees: still at the edge")
  x, y = m.compute(30, 40);   assert(near(math.sqrt(x * x + y * y), 220), "large diagonal: at the edge")
  assert(near(x, 220 * 0.6) and near(y, -220 * 0.8), "large diagonal: keeps the direction")
  -- RF-5 / RF-6: line only with turn >= dead zone
  local _, _, l1 = m.compute(0, 6.9); assert(l1 == false, "6.9 degrees: no line")
  local _, _, l2 = m.compute(0, 7);   assert(l2 == true, "7 degrees: with line")
  local _, _, l3 = m.compute(5, 5);   assert(l3 == true, "diagonal of 7.07 degrees: with line")
  local _, _, l4 = m.compute(4, 4);   assert(l4 == false, "diagonal of 5.66 degrees: no line")
  -- RF-18: invalid scale -> 15; invalid dead zone -> 7
  for _, bad in ipairs({ 0, -5, "x", false }) do
    local mb = GazeMark.new({ scale = bad, deadzone = bad, radius = 220 })
    local bx = mb.compute(7.5, 0); assert(near(bx, 110), "invalid scale (" .. tostring(bad) .. ") uses 15")
    local _, _, a = mb.compute(0, 6.9); local _, _, b = mb.compute(0, 7)
    assert(a == false and b == true, "invalid dead zone (" .. tostring(bad) .. ") uses 7")
  end
  local md = GazeMark.new({ radius = 100 })
  x = md.compute(15, 0); assert(near(x, 100), "without a scale uses 15; configurable radius")
  -- configurable scale
  local m30 = GazeMark.new({ scale = 30, radius = 220 })
  x = m30.compute(15, 0); assert(near(x, 110), "scale 30: 15 degrees is half the radius")
end
print("GAZEMARK OK")

-- ===== GazeMark (spec 002, T2): small dots of the line =====
do
  local function near(a, b) return math.abs(a - b) < 1e-6 end
  -- dot in the center: no small dots
  assert(#GazeMark.segments(0, 0, 50, 4) == 0, "dot in the center: empty list")
  -- to the right, dot at 100 px: small dots every 4 px in a straight line, without passing the dot
  local seg = GazeMark.segments(100, 0, 50, 4)
  assert(#seg > 0 and #seg <= 50, "there are small dots and no more than n")
  for i, q in ipairs(seg) do
    assert(near(q.y, 0) and near(q.x, 4 * i), "small dot " .. i .. " a " .. (4 * i) .. " px on the line")
    assert(q.x <= 100, "no small dot farther than the dot")
  end
  assert(seg[#seg].x > 100 - 8, "the line reaches close to the dot")
  -- diagonally: all on the line and inside
  seg = GazeMark.segments(-60, 80, 50, 4)          -- distance 100
  for i, q in ipairs(seg) do
    local d = math.sqrt(q.x * q.x + q.y * q.y)
    assert(near(d, 4 * i) and d <= 100, "diagonal: distance of small dot " .. i)
    assert(near(q.x / d, -0.6) and near(q.y / d, 0.8), "diagonal: same direction as the dot")
  end
  -- never more than n
  seg = GazeMark.segments(204, 0, 10, 4)
  assert(#seg == 10, "limit of n small dots")
  -- dot very close to the center: none
  assert(#GazeMark.segments(3, 0, 50, 4) == 0, "dot at 3 px: no small dot fits")
end
print("GAZEMARK LINE OK")
print("WEDGE ONLY DYNAMIC TEST OK")
'''
import re


# --- the real config file has the new options (spec 001, T8)
real_cfg = open(f"{src_root}/Config/RadialCommsConfig.lua", encoding="utf-8").read()
for key, val in (("longPressSeconds", "1.0"), ("headDeadzone", "7"), ("headSelect", "true"), ("headMark", "true"), ("headMarkScale", "15")):
    assert re.search(key + r"\s*=\s*" + re.escape(val) + r"\b", real_cfg), "missing " + key + " = " + val + " in Config/RadialCommsConfig.lua"
assert "headDwell" not in real_cfg, "Config/RadialCommsConfig.lua must not contain headDwell"
NEW_KEYS = ("longPressSeconds", "headDeadzone", "headSelect", "headMark", "headMarkScale")


def setkey(cfg, key, val):
    # changes the value of a config key, or adds it if it is missing
    pat = r"(?m)^([ \t]*)" + key + r"[ \t]*=[ \t]*[^,\n]*"
    if re.search(pat, cfg):
        return re.sub(pat, lambda m: m.group(1) + key + " = " + val, cfg)
    return cfg.replace("return {", "return {\n    " + key + " = " + val + ",", 1)


def run(head_on, old_config=False, mark=True, scale=15):
    # temporary write folder with the test's config (gaze and mark enabled or not).
    # old_config=True: config from an earlier version (without the new keys and with headDwell): the module's
    # default values must apply.
    wd = tempfile.mkdtemp(prefix="dcs_writedir_") + "/"
    shutil.copytree(f"{src_root}/Config", wd + "Config")
    shutil.copytree(f"{src_root}/Scripts", wd + "Scripts")
    cfgp = wd + "Config/RadialCommsConfig.lua"
    cfg = open(cfgp, encoding="utf-8").read()
    if old_config:
        for key in NEW_KEYS:
            cfg = re.sub(r"(?m)^[ \t]*" + key + r"[ \t]*=.*$", "", cfg)
        cfg = cfg.replace("return {", "return {\n    headDwell = 1.0,", 1)
    else:
        cfg = setkey(cfg, "headSelect", "true" if head_on else "false")
        cfg = setkey(cfg, "headMark", "true" if mark else "false")
        cfg = setkey(cfg, "headMarkScale", str(scale))
    open(cfgp, "w", encoding="utf-8").write(cfg)
    lua = LuaRuntime()
    lua.eval("function(src, wd, headOn, markOn, scale) return assert(loadstring(src))(wd, headOn, markOn, scale) end")(test, wd, head_on, mark, scale)
    shutil.rmtree(wd.rstrip("/"), ignore_errors=True)


for mode in (True, False):
    print("--- gaze " + ("enabled" if mode else "disabled") + " ---")
    run(mode)
print("--- old config (default values: gaze and mark enabled) ---")
run(True, old_config=True)
print("--- gaze mark disabled (headMark = false) ---")
run(True, mark=False)
print("--- mark scale 30 degrees ---")
run(True, scale=30)
