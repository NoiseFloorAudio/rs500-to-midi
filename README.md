# NoiseFloor RS500 to MIDI

Menu bar app for Mac that turns a Logitech presentation remote into a MIDI controller. It intercepts the two
page buttons, so they no longer reach macOS, and sends MIDI through a virtual port named **NF R500s**.
Tested with a Logitech R500 over Bluetooth.

Website: <https://noiseflooraudio.com>

Not affiliated with or endorsed by Logitech. Product names belong to their owners.

## Build and install

macOS 13 or later, with the Xcode command line tools.

1. Build: `./scripts/build-app.sh` (signs ad hoc; set `IDENTITY` to sign with your own Developer ID).
2. Drag `~/Library/Developer/RS500sToMIDI/NoiseFloor RS500 to MIDI.app` to `/Applications` and open it.
3. Grant "Input Monitoring" (System Settings → Privacy & Security). The app's menu has a shortcut to it.
   If the menu still doesn't say "Remote intercepted", quit and reopen the app.
4. In the app's menu, enable "Open at Login".

## Use

In the music software, choose the MIDI input **NF R500s** (channel 1 by default).

Each button has a different controller for each gesture (six in all):

| Gesture | Forward | Back | MIDI |
|---|---|---|---|
| Short press | CC1 | CC2 | 127 and 0 |
| Double press | CC3 | CC4 | 127, latched until the next press, which sends 0 |
| Press and hold | CC5 | CC6 | 127 while held, 0 on release |

The numbers are defaults (`PresenterButton.controller(for:)` in `PressDetector.swift`).

While a controller is latched, the menu bar icon shows a dot (●).
While the menu is open it shows two headers, Forward and Back, each with three live rows (Short, Double, Long controller): ● lit while held or latched,
a short flash on a single press, ○ at rest. Nothing is drawn or timed while the menu is closed.

## Menu

- **Remote**: "Automatic" (whichever is present), R500 over Bluetooth or R500 over USB receiver, with "Scan Again".
  The USB receiver has not been tested yet.
- **MIDI Output**: the virtual port "NF R500s" (default) or another MIDI port on the Mac. When another is chosen,
  the virtual one stays silent; if the chosen one is not connected, nothing is sent and the menu says so.
- **Version** and **About**, with the link to noiseflooraudio.com.

A single press is sent when the double-press window closes (300 ms by default, adjustable in the menu).

If the app is force-quit (`kill -9`), the remote's keys stay muted until it is reconnected or the app is reopened.

## Licence

Free for personal and studio use. You may study this code and adapt it, for example to other platforms, as long
as nobody charges for it or for anything derived from it. Derived software is always free and never sold, must
credit and link to NoiseFloor as the original, and must say clearly that it has nothing to do with NoiseFloor.
See [LICENSE](LICENSE) for the full terms.
This is source-available software, not open source.
