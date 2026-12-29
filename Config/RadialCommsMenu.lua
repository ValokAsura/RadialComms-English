-- RadialComms - menu tree
-- Copy to: Saved Games\DCS\Config\
--
-- Each menu has up to 8 items (placed clockwise starting at the top).
-- An item can be:
--   * a submenu:    { label = "...", items = { ... } }
--   * an action:    { label = "...", action = { type = "...", ... } }
--
-- Action types:
--   mission_lua : runs Lua code in the mission environment
--                 { type = "mission_lua", code = 'trigger.action.outText("hello", 5)' }
--
--   radio_item  : walks the NATIVE DCS radio menu (F1-F12) following a path and presses the
--                 last step. Each step is a NAME (as DCS shows it, without "F5." or "...";
--                 not case sensitive; part of the text is enough, e.g. "Gudauta") or a
--                 key NUMBER (1-10).
--                 { type = "radio_item", path = { "ATC", "Gudauta", "Request Startup" } }
--
--   radio_scan  : writes the whole submenu tree to Logs\RadialComms.log (RADIO-SCAN block).
--   radio_info  : lists the aircraft's radios and their current frequency in the log (RADIO-INFO).
--   radio_tune  : tunes a radio and selects it (for easy communication OFF).
--                 { type = "radio_tune", device = 38, freq = 129.0 }   -- device comes from radio_info
--   color       : (on any item) wedge color: blue, green, amber, teal, purple, red or grey.
--                 Children inherit the parent's color. No color = blue.
--   joy_learn   : waits for a joystick button press and assigns it to open the wheel.
--   joy_clear   : clears the assigned button.
--   radio_dump  : writes the texts of a single menu (RADIO-DUMP).
--
-- Optional: start = "main" (default, root) or "dialog" (active menu, e.g. a conversation with ATC):
--   { type = "radio_item", start = "dialog", path = { "Request Taxi" } }
--
--   radio       : (instead of items/action) DYNAMIC node: the wheel reads the native DCS menu live
--                 and draws it (with paging if there are more than 8 options). Works with easy
--                 communication OFF: what appears depends on the frequency you have tuned.
--                 { label = "COM1", radio = { device = "auto1" } }   -- 1st radio of the aircraft
--                 { label = "COM2", radio = { device = "auto2" } }   -- 2nd radio
--                 device can also be the device number (see "Aircraft radio info").
--                 { label = "GROUND CREW", color = "amber", radio = { path = { { "Personal de tierra", "Ground crew" } } } }
--                 (a step can be a list of alternative names depending on the language)
--
-- Names taken from the real scan (F/A-18C, Caucasus, DCS in Spanish). The airfields depend on
-- the mission: change "Gudauta" to yours.

return {
    title = "Communications",
    items = {
        { label = "COM1",        color = "blue",  radio = { device = "auto1" } },
        { label = "COM2",        color = "green", radio = { device = "auto2" } },
        { label = "GROUND CREW", color = "amber", radio = { path = { { "Personal de tierra", "Ground crew" } } } },
        {
            label = "Tools",
            color = "grey",
            items = {
                { label = "Assign joystick button", action = { type = "joy_learn" } },
                { label = "Clear joystick button",  action = { type = "joy_clear" } },
            },
        },
    },
}
