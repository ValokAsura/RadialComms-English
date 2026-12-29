# RadialComms

> English translation of [xavisocies/RadialComms](https://github.com/xavisocies/RadialComms). Changes made: the text was translated from Spanish to English.

Radial communications wheel for DCS World (all modules, with easy communication off).
Menus: COM1, COM2, GROUND CREW and Tools.

## Installing with OvGME

1. Download the zip `RadialComms-vX.Y.Z-OvGME.zip` of the latest version from Releases and unzip it into the OvGME mod library
   (mod destination: `C:\Users\<your user>\Saved Games\DCS`).
2. Enable the mod in OvGME.
3. Start DCS (if it was open, close it and open it again).

Manual install: copy the `Scripts` and `Config` folders into `Saved Games\DCS\` (replace files).

## Opening the wheel with the keyboard

While in a mission, press **Ctrl + Shift + Q**. The wheel appears in the center of the screen.
Press the same combination to close it.

- Choose a wedge with the mouse (click). Each wedge is a menu option or a submenu.
- The circle in the center goes back; in the main menu, it closes the wheel.
- COM1, COM2 and GROUND CREW show the DCS radio menu (F1-F12) live and, when you click an option,
  they run it.

### Changing the key

Edit `Saved Games\DCS\Config\RadialCommsConfig.lua` and change the line:

```lua
hotkey = "Ctrl+Shift+q",
```

The valid key names are in `G:\DCS World\dxgui\bind\KeyNames.txt`
(for example `"Ctrl+Alt+r"` or `"f13"`). Restart DCS to apply the change.

## Using the wheel with a single joystick button

Designed for VR: **a single joystick button** does everything.

| Press | With the wheel closed | With the wheel open |
|---|---|---|
| **Long** (hold 1 s) | Opens the wheel | Closes the wheel |
| **Short** | Does nothing | Clicks the highlighted wedge |

Releasing the button after a long press does not click anything. Very brief presses
(less than 50 ms) are ignored as button noise.

### Assigning the button
1. Open the wheel with the keyboard (Ctrl+Shift+Q).
2. Click **Tools** and then **Assign joystick button**.
3. Within the next 12 seconds, press the joystick button you want to use.
4. The notice "Button assigned" appears. From then on, that button works as explained above.

The assignment is saved in `Saved Games\DCS\Config\RadialCommsJoystick.lua` and remembered between sessions.
If the button has the same number on two controllers, only the controller you assigned it on counts.

**Clearing or changing the button**
- Tools > **Clear joystick button** deletes the assignment.
- To change it, use **Assign joystick button** again and press another button.

**Tip:** choose a button that is not assigned to another function in DCS. If it is assigned,
pressing it may open the wheel and also run the other function.

### Which wedge is highlighted: cursor or head
With the wheel open, the highlighted wedge is the one **the mouse cursor** points at or the one you **look at with your head**,
whichever moved last. The short press clicks the one that is highlighted.

- **Head (VR or TrackIR):** when the wheel opens, your gaze at that moment is the center. Turn your head
  about 7° toward a wedge to highlight it. **Looking at a wedge never runs it by itself**: you have to press the button.
- **Going back with your head:** inside a submenu, look at the center: it is highlighted and a short press
  goes back.
- **Closing from the main menu:** use the long press. The center of the main menu is only highlighted
  after looking at a wedge and returning to the center, so that a short press right after opening the wheel (or
  going back) does not close it by mistake.
- The aircraft's own turns do not count as head movement.

### The gaze dot and line
To show where your head is pointing, the wheel draws a white mark:

- **A dot** that moves with your head. When the wheel opens it is in the center, and it reaches the edge when you turn 15°.
- **A line** from the center to the dot, which appears when you leave the dead zone (7°), that is, when your
  gaze starts to point at a wedge. When you return to the center the line disappears and the dot stays.

The mark always shows the head. The mouse has no mark and works as always.

### Options (`Saved Games\DCS\Config\RadialCommsConfig.lua`)
```lua
longPressSeconds = 1.0,  -- seconds holding the button for it to count as long
headSelect = true,       -- highlight wedges with the head (false = cursor only)
headDeadzone = 7,        -- degrees you must turn your head before highlighting
headMark = true,         -- gaze dot and line (false = hide them)
headMarkScale = 15,      -- degrees of turn at which the dot reaches the edge
```
Restart DCS after changing them. If the value is not a number greater than 0, the default is used.

## Uninstalling

With OvGME, disable the mod. If you copied it by hand, delete `Scripts\Hooks\RadialComms-hook.lua`,
`Scripts\RadialComms\` and the `Config\RadialComms*.lua` files. If you assigned a joystick button,
also delete `Config\RadialCommsJoystick.lua` (OvGME does not manage it).

## License and authorship

RadialComms © 2026 **xavisocies**.
License: [Creative Commons Attribution-NonCommercial 4.0 (CC BY-NC 4.0)](https://creativecommons.org/licenses/by-nc/4.0/deed.en) — full text in `LICENSE`.

- You can use, copy, share and modify the mod freely.
- If you share or modify it, you must credit the original author (xavisocies), link to this repository and state whether you made changes.
- It may not be sold or used for commercial purposes.

## Notice

RadialComms is an independent, free, fan-made mod. **It is not affiliated with, sponsored by or endorsed by Eagle Dynamics SA.**
DCS World and the related names are trademarks of their respective owners, and are mentioned only to indicate what the mod is compatible with.
