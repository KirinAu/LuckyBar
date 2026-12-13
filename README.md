# MacOSBarPlugin

One menu bar icon for battery (ring), Wi-Fi (center) and volume (four dots).
Click it for memory, storage, CPU, Wi-Fi, battery and volume.

- Build: `./build.sh` (needs only the Xcode Command Line Tools)
- Run: `open build/MacOSBarPlugin.app`
- Draw sample icons and the panel to PNG: `build/MacOSBarPlugin.app/Contents/MacOS/MacOSBarPlugin --preview <folder>`

The ring is green on external power (bolt = charging, plug = connected but not charging) red at 20% or below and yellow in Low Power Mode.
On battery power the percentage replaces the bolt or plug.
When Bluetooth headphones connect, their symbol replaces Wi-Fi in blue for about two seconds.

Click the Wi-Fi row to list nearby networks and switch. macOS asks for Location permission to show the current name;
rebuilding the app can make it ask again. Passwords you choose to remember are kept in your login keychain
("MacOSBarPlugin Wi-Fi"); otherwise they are only passed to macOS.
Black strips beside (or below) the notch show live download and upload speed; clicks pass through it.
They hide while an app is in full screen.
K and M mean KB/s and MB/s. Move or hide it with Customize > Network Speed.

Choose panel sections and Open at Login under **Customize** in the panel.

Icon style inspired by [Status Trio](https://github.com/lingyired/status-trio); no code is shared.
The arrow on the volume row lists sound outputs to switch between.

The two bars beside the icon show CPU (left) and memory (right). They rise and fall with the live load.
The memory bar turns orange or red when macOS reports memory pressure. Change them with Customize > Activity Bars.
