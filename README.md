# HorizonGlass

HorizonGlass is a menu bar app that makes dynamic wallpapers for your Mac. You choose a family of shapes, place the horizon and set the colours. HorizonGlass then draws that scene with the sun in up to 24 positions and saves it as one `.heic` file. macOS changes the picture through the day by itself, so the app does not have to stay open.

![The four families, one per row, at sunrise, late morning, sunset and night](docs/images/families.jpg)

The families are Horizon Light, Ribbons & Ridges, Depth Gradient and Glass Crests. Each nods to an era of macOS between Catalina and Tahoe. They are original abstract designs, computed by Metal shaders. No Apple wallpaper is included, traced or used as a source.

- **Two kinds of wallpaper.** "Follows the Sun" holds a whole day in 8 to 24 pictures. "Light and Dark" holds two that switch with the appearance of your Mac.
- **5K or 6K.** 5120 × 2880 or 6016 × 3384 pixels with 10 bits per channel in Display P3.
- **Seeds.** A number decides the shapes. The same seed and settings bring the same scene back, and a `manifest.json` next to every wallpaper records them.
- **A screen saver.** Any look can also move while you are away. It starts from the wallpaper and comes to rest on the desktop when you are back.
- **A settings file you can edit.** Change it in any text editor and the preview follows.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/studio-dark.png">
  <img alt="The studio window with a large preview, the strip for the time of day and the page for shape and colour" src="docs/images/studio-light.png">
</picture>

HorizonGlass needs macOS 14.4 or later on Apple silicon. It has only been tested on macOS 27.3.1 on an M1 Pro.

## Install

HorizonGlass is free and only distributed here, so Apple has not notarised it. macOS blocks it the first time you open it, and you allow it once.

1. Download `HorizonGlass-<version>-arm64.zip` from [Releases](../../releases), unzip it and move `HorizonGlass.app` to Applications.
2. Open it. macOS shows **"HorizonGlass.app" Not Opened** and says Apple could not verify it is free of malware. Click **Done**, not Move to Bin.
3. Open **System Settings › Privacy & Security**, scroll down to Security and click **Open Anyway** next to the HorizonGlass message. Click **Open Anyway** again in the next dialog and confirm with Touch ID or your password.

   If you prefer Terminal, this does the same:
   ```sh
   xattr -dr com.apple.quarantine /Applications/HorizonGlass.app
   ```
4. A half sun over a wave appears in the menu bar. That is HorizonGlass. It has no Dock icon.

### Updates

When a new version is out, the panel shows it. Click **Install** and HorizonGlass downloads the update, checks that it is signed with the same certificate as the copy you have, replaces itself and reopens. Updates installed this way skip the Open Anyway step.

## Use

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/panel-dark.png">
  <img alt="The menu bar panel" src="docs/images/panel-light.png" width="300" align="right">
</picture>

Click the half sun in the menu bar. The panel has a preview, the four families, your presets and **Export Wallpaper**.

Drag along the coloured strip to see the scene at another time of day. The small sun and moon below it mark the pictures used for Light and Dark. **New Shapes** draws the scene with another seed.

**Open Studio…** opens a window with the rest. The slider beside the large preview moves the horizon up and down. **Look** has the shape and the colours. **Light** has the path of the sun, the times for Light and Dark, and your latitude. **Motion** has the screen saver. **Export** has the size, the number of pictures, the quality and the folder. **Presets** keeps looks under a name. Eight come with the app.

Hold Option while you drag the strip, the horizon or the sun chart for fine steps. Double-click a number to get its default back.

When an export is done, **Set as Wallpaper** puts it on every display. Nothing else in the app changes your wallpaper. You can also add the file in **System Settings › Wallpaper**, under Your Photos, with **Add Photo › Choose File**. The menu next to the wallpaper's name there switches between the changing wallpaper and its two stills.

<br clear="right">

### Screen saver

In Studio › Motion, click **Use as Screen Saver**. Then open **System Settings › Wallpaper**, click **Screen Saver…** and choose HorizonGlass under Other. You do this once. To show another look later, set it up in the studio and click **Use This Look**.

If your wallpaper has the same look, the screen saver starts from the picture on your desktop, in the same light, and the shapes begin to move. When you come back, the movement carries on behind your windows for a few seconds and settles into the wallpaper. HorizonGlass has to be open for that. You can turn it off on the same page. **Remove** takes the screen saver off your Mac.

### Your files

| File or folder | Contents |
|---|---|
| `~/Pictures/HorizonGlass/` | A folder for each wallpaper, with the `.heic` and its `manifest.json`. You can choose another place in Studio › Export. |
| `~/Library/Application Support/HorizonGlass/HorizonGlass.conf` | The current look as plain text |
| `~/Library/Application Support/HorizonGlass/presets/` | Presets, in the same format |
| `~/Library/Screen Savers/HorizonGlass.saver` | The screen saver, once you have asked for it. An update of the app updates it. |
| `~/Library/Application Support/HorizonGlass/Screen Saver.conf` | The look the screen saver shows |
| `~/Library/Logs/HorizonGlass/live.log` | Times, sizes and memory, for reporting a problem |

Studio › General opens the settings file and shows the log. HorizonGlass changes only the values in `HorizonGlass.conf`. Your comments stay, and so do lines it does not know. If it cannot use a value, it tells you which one and what it used in its place.

A wallpaper appears in its folder when it is complete. If you cancel or an export fails, nothing half finished stays behind. After a crash, the next launch cleans up.

## Privacy

HorizonGlass goes online for two things. It asks GitHub for the latest release at launch and once a day, and it downloads an update when you click Install. You can turn the check off in Studio › General.

**A wallpaper gives away its latitude.** A file that follows the sun holds the sun's positions for the latitude you set, and `manifest.json` names it. Anyone you give them to can read it. It is in whole degrees, and the first guess is the city your time zone is named after. HorizonGlass never asks for your location. To share a wallpaper without your own latitude, set another one in Studio › Light before you export.

macOS may ask for permission if you save wallpapers on the Desktop, in Documents, in Downloads or on another disk. HorizonGlass needs it to save them there and to remove its own unfinished ones. No other permission is involved.

To go by the sun where you are, macOS itself needs Location Services switched on for Wallpaper. HorizonGlass does not see that location.

## Limits

- Apple does not document the tags that make a picture dynamic. [docs/dynamic-tags.md](docs/dynamic-tags.md) says what HorizonGlass writes and how each part was confirmed. A macOS update could change what they do.
- The sun's path in the file is that of an equinox. In winter the sun stays lower, so macOS may never reach the brightest pictures.
- macOS switches from one picture to the next. With more pictures the steps are smaller.
- On an M1 Pro, a 6K wallpaper with 24 pictures takes about 12 seconds. It needs 2.5 GB of free disk space while it draws and about 500 MB of memory. With the grain and the quality at their highest, it needs about 1 GB of memory.
- The lock screen stands still. Apple gives other apps no way to move it, so if your Mac asks for a password after the screen saver, the movement stops there and a short wave follows once you are in.
- Horizon Light moves at 30 pictures a second, the other families at 60.
- The interface is in English only.

## Build

You need Xcode 26 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
brew install xcodegen
git clone https://github.com/Tekkiech/HorizonGlass.git
cd HorizonGlass
xcodegen && xcodebuild -scheme HorizonGlass -configuration Debug -derivedDataPath build/DerivedData -destination generic/platform=macOS build
open build/DerivedData/Build/Products/Debug/HorizonGlass.app
```

A Debug build calls itself HorizonGlass dev and has settings and a screen saver of its own, so it can run next to a release. The generic destination matters for the screen saver. Without it the build leaves out arm64e, and macOS's own process for screen savers runs as that.

| Command | What it does |
|---|---|
| `xcodebuild test -scheme HorizonGlass -derivedDataPath build/DerivedData` | Runs the unit tests. This leaves the arm64e half out of the screen saver, so build again before you try it. |
| `scripts/gate.zsh` | Runs the app on folders of its own and checks settings, exports, memory, crashes, a full disk, the screen saver, dragging and every screen. Takes about a minute. |
| `scripts/update-test.zsh` | Puts the updater through wrong downloads and a right one, with a throwaway certificate |
| `scripts/build-release.sh` | Builds and checks a release zip |
| `hgtool`, next to the Debug app | Draws, exports and inspects wallpapers from Terminal |

[docs/findings.md](docs/findings.md) has the measurements behind the design, [docs/apis.md](docs/apis.md) the system calls it uses, and [docs/checklist.md](docs/checklist.md) the checks that need a person.

## Licence

HorizonGlass is free software under the [GNU General Public License](LICENSE), version 3 or later. It has no third-party code. [docs/licences.md](docs/licences.md) lists the projects that were read for their approach.
