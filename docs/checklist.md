# Checks that need a person

`scripts/gate.zsh` and `scripts/update-test.zsh` check what a script can check. These steps are for the
rest. They take about 25 minutes. Tick a box only if you did the step and saw what it says.

**What the scripts cannot see.** The panel over whatever is behind it. Hovering and animations. How a drag
feels: the scripts prove which axis a control follows and that it stays under the pointer, and no more.
Colours on a real display. Which picture macOS shows at which time. Real sleep. Permission questions and
Gatekeeper. The pictures they take are of the app's own windows with prepared content, nobody clicks in
them.

The steps use the Debug build. It is called **Solstice dev** and has its own settings, so a release you
have installed is not touched. The last section puts everything back.

## 1. Open it

- [ ] Build it and open it:
  ```sh
  xcodegen && xcodebuild -scheme Solstice -configuration Debug -derivedDataPath build/DerivedData -destination generic/platform=macOS build
  ```
  ```sh
  open build/DerivedData/Build/Products/Debug/Solstice.app
  ```
  A half sun over a wave appears on the right of the menu bar. No Dock icon. If you do not see it, look in
  **System Settings › Menu Bar** and allow Solstice dev there.
- [ ] Click the half sun. The panel opens with a picture, a coloured strip, four families, **Presets**,
  **New Shapes** and **Export Wallpaper**.
- [ ] Click **Ribbons**, **Depth** and **Crests**. The picture changes at once.
- [ ] Put a bright window in the top right corner of the screen and open the panel over it. Do the same with a
  dark one. The text stays readable. Repeat in the other appearance (System Settings › Appearance).
- [ ] Click the half sun, then **Open Studio…**. The panel closes, the Studio opens and Solstice appears in the Dock. Click a
  window of another app and move it over the Studio. It covers it. Click Solstice in the Dock and the Studio is in front again.
- [ ] Minimise the Studio with the yellow button and get it back with a click on Solstice in the Dock. Close it with the red button.
  The Dock icon goes away and the half sun stays.
- [ ] Click the half sun and press Esc. The panel closes. One click on the half sun opens it again.

## 2. Drag along each axis

The strip in the panel follows **left and right**:

- [ ] Press on the white ring, keep holding, move the mouse up and down. Nothing changes.
- [ ] Still holding, move left and right. The time below changes in quarters of an hour. The picture and the
  height of the sun go with it.
- [ ] Still holding, press Option. The ring does not jump, and now moves at a tenth of the speed.
- [ ] Click the strip somewhere else. The ring goes there.

The horizon follows **up and down**:

- [ ] Click **Open Studio…** at the bottom of the panel. Press on the white thumb to the right of the large
  picture, keep holding, move left and right. Nothing changes.
- [ ] Still holding, move up. The horizon in the picture rises and stays level with the thumb.
- [ ] Double-click the thumb. The horizon goes back to its default, a little below the middle.

The sun chart follows **left and right**:

- [ ] Click **Light**. Press in the chart and move sideways. The upright line follows and the picture changes
  with it. Moving up and down does nothing.

The tabs follow **left and right**:

- [ ] Press on the glass around the current tab, drag it across the others and let go between two. It settles
  on the nearest one. Flick it, and it goes further. A plain click and ⌘1 to ⌘6 work too.
- [ ] Your verdict: nothing sticks, lags or overshoots.

## 3. Export

- [ ] In the studio, click **Export**. Choose **Follows the Sun**, **5K** and 16 pictures. Click **Export
  Wallpaper**. It counts to 16 in about 6 seconds. Meanwhile the half sun in the menu bar is only an outline.
  Then it says "Saved" with the size.
- [ ] Click **Show in Finder**. There is a folder with a `.heic` and `manifest.json`. Select the `.heic` and
  press Space. You see the daylight picture.
- [ ] Choose **6K** and 24 pictures and export. Click **Cancel** after a few. It says "Export cancelled.
  Nothing was saved.", and Finder shows no new folder.
- [ ] Start it again. Open the panel and click **Quit**. The app closes at once, and there is no new folder.
  Open the app again.
- [ ] Start it again, then choose Apple menu › **Sleep**. Wake the Mac after ten seconds. The export carries on
  where it was and finishes.

## 4. Set it as wallpaper

This changes your wallpaper. First open **System Settings › Wallpaper** and note which one you have.

- [ ] Export "Follows the Sun" in 5K, then click **Set as Wallpaper**. The desktop changes on every display. If
  you use several Spaces, look at the others too and note whether they changed.
- [ ] In **System Settings › Wallpaper**, the menu next to the name offers Dynamic, Light (Still) and Dark
  (Still). Choose each still. Light is a day picture and Dark is a night picture. Go back to Dynamic.
- [ ] The picture on the desktop suits the sun outside. Look again after sunset. If it does not, look for
  Wallpaper in **System Settings › Privacy & Security › Location Services** and switch it on.
- [ ] Export **Light and Dark** and set it. The menu now offers Automatic. Switch between Light and Dark in
  **System Settings › Appearance**. The wallpaper switches with it.
- [ ] To undo, open **System Settings › Wallpaper** and click the one you noted.

## 5. Settings and presets

- [ ] In the studio, click **General**, then **Open Settings File**. It opens in your text editor. Set
  `family=crests` and save. The preview follows at once.
- [ ] Set `horizon=9` and save. The studio says that it is outside 0.15 to 0.85 and which value it uses. Move the
  horizon with the thumb. The message goes away and the file has the new number.
- [ ] Click **Presets**. Type a name and click **Save**. Rename it and duplicate it with the ⋯ button, then use
  **Move to Trash** on both. They are in the Trash.
- [ ] In **General**, tick **Open at login**. **System Settings › General › Login Items & Extensions** lists
  Solstice. Untick it. It is gone from the list.

## 6. A folder macOS protects

Picking a folder with **Choose…** counts as permission, so macOS should not ask then. To see the question, set
the folder another way. `scripts/gate.zsh` checks what the app says after a refusal. The question itself needs you.

- [ ] Quit Solstice dev. Point it at the Desktop and forget any earlier answer:
  ```sh
  defaults write tech.tekkiech.solstice.dev outputFolder "$HOME/Desktop"
  ```
  ```sh
  tccutil reset SystemPolicyDesktopFolder tech.tekkiech.solstice.dev
  ```
- [ ] Open it with this command. macOS asks at once whether Solstice dev may use the Desktop folder, because
  the app looks there for leftovers of an interrupted export. Click **Don't Allow**.
  ```sh
  open build/DerivedData/Build/Products/Debug/Solstice.app
  ```
  If you clicked **Allow**, quit the app and start this section again.
- [ ] Export a wallpaper. The app says that macOS does not let it save there, with a button **Open Privacy
  Settings**. Nothing new appears on the Desktop.
- [ ] Click that button. Under **Files & Folders**, switch on Desktop Folder for Solstice dev. If macOS wants to
  reopen the app for that, let it. Export again. The folder appears on the Desktop.
- [ ] To undo, quit the app and run:
  ```sh
  defaults delete tech.tekkiech.solstice.dev outputFolder
  ```
  ```sh
  tccutil reset SystemPolicyDesktopFolder tech.tekkiech.solstice.dev
  ```

The other services are `SystemPolicyDocumentsFolder`, `SystemPolicyDownloadsFolder`,
`SystemPolicyRemovableVolumes` and `SystemPolicyNetworkVolumes`. A release has the ID
`tech.tekkiech.solstice`. macOS takes an ad-hoc Debug build for a new app after every rebuild, so it asks
again then.

## 7. First launch of a release

Before there is a release, mark a local build as downloaded:

  ```sh
  scripts/build-release.sh
  ```
  ```sh
  xattr -w com.apple.quarantine "0081;$(printf %x $(date +%s));Safari;" build/dist/Solstice.app
  ```
  ```sh
  open build/dist/Solstice.app
  ```

Then do the second, third and fourth step below. After a release is on GitHub, do them all:

- [ ] Download the zip **with a browser**. `gh` and `curl` do not mark a download, so macOS would not block it.
  Unzip it, move Solstice to Applications and open it.
- [ ] macOS shows "Solstice.app" Not Opened. Click **Done**.
- [ ] Open **System Settings › Privacy & Security**, scroll down to Security and click **Open Anyway**. Click **Open
  Anyway** again and confirm. The half sun appears.
- [ ] Quit it and open it again. macOS asks nothing.
- [ ] After the next release, the panel offers it. Click **Install**. The app closes and comes back with the
  new version in Studio › General. macOS does not block it.

## 8. Screen saver

- [ ] In the studio, click **Motion**, then **Use as Screen Saver**. It says that it is installed. Click **Open System
  Settings**, then **Screen Saver…**, and choose **Solstice dev** under Other.
- [ ] Export the same look and set it as wallpaper. Back in the screen saver settings, click **Preview**. The desktop
  fades into the same picture, with no black in between, and the shapes begin to move.
- [ ] Wait ten seconds and move the mouse. The movement carries on behind your windows and comes to rest in about five
  seconds. Nothing jumps or flashes.
- [ ] Start it without Preview, with a hot corner or by waiting. It ends the same way. An app that keeps the display
  awake also keeps the screen saver from starting by itself.
- [ ] Let it run until your Mac asks for a password. The lock screen stands still. After you unlock, the picture makes
  one short wave.
- [ ] Choose another family in the studio and click **Use This Look** in Motion. The next start shows it. You do not have
  to choose the screen saver again.
- [ ] Untick **Come to rest on the desktop**. Now the screen saver simply ends.
- [ ] Click **Remove**. It is gone from System Settings too.

## 9. Put everything back

- [ ] In Studio › Motion click **Remove**, if the screen saver is still installed.
- [ ] Quit Solstice dev and run:
  ```sh
  rm -r ~/Library/Application\ Support/Solstice\ dev ~/Library/Logs/Solstice\ dev ~/Library/HTTPStorages/tech.tekkiech.solstice.dev
  ```
  ```sh
  defaults delete tech.tekkiech.solstice.dev
  ```
  The wallpapers you exported are in `~/Pictures/Solstice`. Move them to the Trash if you do not want them.
- [ ] If you opened a release build in section 7 and do not want to keep it, quit it and do the same for
  `Solstice` without " dev" and `tech.tekkiech.solstice` without ".dev".
