-- RadialComms - configuration
-- Copy to: Saved Games\DCS\Config\
-- After editing it, restart DCS (or reload the UI in a mission).

return {
    -- Open/close the wheel. Valid key names: DCS World\dxgui\bind\KeyNames.txt
    -- Joystick button (experimental): Tools > "Assign joystick button".
    -- Set it to false to disable it. (Alternative: assign a key to the button with the joystick's
    -- own software and put that key here, e.g. hotkey = "f13"; f1..f15 are valid.)
    joystickButton = true,

    -- With the joystick button: a LONG press opens or closes the wheel and a SHORT one clicks
    -- the highlighted wedge. Seconds it must be held to count as long
    -- (a number greater than 0; if it is not valid, 1 is used).
    longPressSeconds = 1.0,

    hotkey = "Ctrl+Shift+q",

    -- Close the wheel automatically after running an action
    closeAfterAction = true,

    -- DIAGNOSTICS (off by default). Set it to true only if something fails and needs investigating:
    -- writes to the log (Logs\RadialComms.log) which parts of the native radio menu are accessible.
    runProbe = false,

    -- DIAGNOSTICS (off by default). Head probe: while the wheel is open, it records in the log
    -- the camera orientation relative to the one it had on opening. Useful for checking
    -- whether head movement reaches the mod. It does not change how the wheel behaves.
    headProbe = false,
    headProbeInterval = 0.5, -- seconds between samples
    headProbeSamples = 60,   -- maximum samples per opening (60 x 0.5 s = 30 s)

    -- Highlight wedges with your head (VR/TrackIR): when the wheel opens, your gaze is taken as the center.
    -- Turn your head toward a wedge to highlight it and press the button (short press) to choose it;
    -- looking at a wedge never runs it by itself. In a submenu, look at the center and press to go back.
    -- Set it to false to use only the mouse cursor.
    headSelect = true,
    headDeadzone = 7,   -- degrees you must turn your head before highlighting (greater than 0; otherwise 7)

    -- Gaze mark: a white dot on the wheel marks where your head is pointing and, on
    -- leaving the dead zone, a line joins it to the center. The mouse has no mark.
    -- Needs headSelect = true. Set it to false to hide the dot and the line.
    headMark = true,
    headMarkScale = 15, -- degrees of turn at which the dot reaches the edge (greater than 0; otherwise 15)

    -- Hide stations the radio cannot reach ("[N/A]") from the radio lists.
    hideUnavailable = true,

    -- Remove "Ground crew" from the COM1/COM2 lists (it is already in GROUND CREW).
    hideGroundCrewInRadios = true,
}
