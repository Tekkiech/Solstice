# Findings

Measured on an M1 Pro with 16 GB, macOS 27.3.1, Xcode 27.3. "Peak" is
`ledger_phys_footprint_peak`, the number Activity Monitor calls Memory.

## Bounded memory for many 6K frames

`CGImageDestination` keeps the pixels of **every** frame until `CGImageDestinationFinalize` returns. All
encoding happens inside that call. Rendering frames one at a time is therefore not enough.

6016×3384, one `CGImageDestination`, synthetic frames:

| How the frame reaches ImageIO | Bits | Frames | Peak |
|---|---|---|---|
| Ordinary image in memory | 8 | 6 | 639 MB, growing 81 MB per frame |
| Drawn on demand, pointer callback | 8 | 6 | 639 MB. Asked for one at a time, but all released at the end |
| Drawn on demand, copy callback | 8 | 16 | 1541 MB. CoreGraphics keeps its own copy of each |
| Drawn on demand, pointer callback | 10 | 16 | 1663 MB |
| **Drawn on demand into a mapped temporary file** | 10 | 6 | 352 MB |
| **Drawn on demand into a mapped temporary file** | 10 | 16 | **359 MB** |

The last approach is what the app uses. Each frame is a `MAP_SHARED` mapping of a file that is unlinked
as soon as it is opened. ImageIO may keep its pointer for as long as it likes, the contents stay valid,
and the kernel can write the pages out when memory is short, so they do not count towards the app's
footprint. The 16-frame file is byte for byte the same as the one made from ordinary memory. With memory
to spare almost nothing reaches the disk: 4.7 MB of traffic during a run that mapped 1.3 GB.

Because the file has no name, a crash or `kill -9` cannot leave it behind.

### Real exports

The table above used synthetic frames. With frames drawn by Metal and encoded for real (Horizon Light,
quality 0.9), one export at a time:

| Size | Pictures | Peak | File | Time |
|---|---|---|---|---|
| 6016×3384 | 2 | 370 MB | 4.0 MB | 1.0 s |
| 6016×3384 | 16 | 465 MB | 38.0 MB | 7.8 s |
| 6016×3384 | 24 | 500 MB | 57.0 MB | 11.5 s |
| 5120×2880 | 16 | 350 MB | 28.5 MB | 6.3 s |

Two things made the peak grow with the number of pictures:

- **Metal's tile buffers.** 4.25 MB per picture, freed only when `Finalize` returned, because every
  callback runs inside that one call and shares its autorelease pool. A pool per picture fixed it.
- **The compressed file.** ImageIO keeps the encoded pictures in memory and then assembles a second copy
  before writing. Tracing the footprint after each step showed the last rise inside `Finalize`, not in
  this app's check or checksum afterwards. This part cannot be avoided through ImageIO.

So memory follows the size of the finished file, about 6 MB per picture, and not the pixels, which are
81 MB per picture. The gate was first written as "the peak at 16 pictures is within 10% of the peak at
4", which assumed that nothing at all would grow, and the real encoder missed it (385 to 459 MB). It now
checks what matters: less than 7.5 MB per added picture, and less than 600 MB in total. The buffer leak
above would fail it.

### Worst case

Quality and grain decide the size of the file, and with it the memory. All with 24 pictures at 6K:

| Quality | Grain | File | Peak |
|---|---|---|---|
| 90% (default) | 15% (default) | 57 MB | 500 MB |
| 95% | 100% | 319 MB | 1025 MB |
| 100% | 100% | 519 MB | 1409 MB |

Bytes per pixel at full grain go from 0.57 at 93% to 0.80 at 99% and 1.04 at 100%, so the app stops at
95%. The peak at the most demanding settings is therefore about 1 GB. Two ways around ImageIO's copies
were considered: a `CGDataConsumer` that writes to disk made it worse (888 MB instead of 713 MB for 8
pictures, because ImageIO hands over the whole file in one piece), and writing the HEIF container without
ImageIO would work but is a file format implementation to maintain. Not done.

Disk space still has to exist in case the kernel needs it. `F_PREALLOCATE` reserves a frame's 81 MB in
1.3 ms and fails with "No space left on device" when it cannot, which is a clean error in place of a
crash later.

## Ten bits

A CGImage in `RGB101010` format gives a 10-bit HEIC (`Depth` 10, Display P3) at 4 bytes per pixel. A
16-bit source also gives 10 bits and costs twice the memory. The wallpapers Apple installs on macOS 27.3.1
are 8-bit.

## Stopping an export

When a frame's callback returns NULL, ImageIO asks once more, then `Finalize` returns false within 20 ms
and no file is written. Cancel, quit and render errors all use this path.

## Shaders without the Metal toolchain

Since Xcode 26 the offline Metal compiler is a separate download. The app embeds its `.metal` files with
C23 `#embed` and compiles them at launch, so a clean clone builds with Xcode alone. clang lists the
embedded file in its dependency output, so editing a shader rebuilds it.

## Interface

- **An app may capture its own windows without permission** from macOS 14.4, with
  `SCShareableContent.currentProcess` (the header says so, and no prompt appeared). Those pictures include
  Liquid Glass, which `cacheDisplay(in:to:)` leaves out: with a glass view in the window it drew nothing
  behind it at all. Conditions found by testing: the window must touch a screen (one point is enough), and
  titled windows are pulled onto the screen unless `constrainFrameRect(_:to:)` is overridden.
- **A window grows into place when it is ordered in.** A picture taken 120 ms later can show it at 99.5% of
  its size, with soft text and edges. With `animationBehavior = .none`, 60 of 60 pictures were sharp.
- **macOS has no app for `.conf` files** (the type is dynamic and `urlForApplication(toOpen:)` returns nil), so
  the settings file is opened with the app for plain text.
- **Controls draw differently in an inactive app**, so pictures taken while someone else has the keyboard
  show a grey main button in dark mode. Snapshots only take the keyboard when the Mac has been idle for 30 s.
- **`.glassProminent` with the Graphite accent colour** is white on light grey, contrast 1.8:1 in light
  mode. The export button has its own tint, measured at 6.2:1 in light and 5.9:1 in dark.
- **SwiftUI gestures accept `NSEvent`s sent with `window.sendEvent`**, without any permission, so a script
  can check which axis a control follows. It found that a `DragGesture(minimumDistance: 1)` anchored at the
  first event trails the pointer by that event's travel. Anchor at `startLocation`. `NSEvent.modifierFlags`
  reads the real keyboard, so Option is covered by unit tests on `DragScale` instead.
- **An app can move into the Dock and out again** with `setActivationPolicy`. macOS hands over the menu bar when an app becomes
  active. One that is active already, because someone opened it again from Applications, keeps the menus of the app before.
  Taking the Dock icon a moment earlier, `deactivate`, setting the menu again and hiding the menu bar for a moment did not
  help. What works is to let the Dock step in, and to come forward one turn of the run loop after `didResignActive`.
  From within that notification it worked in 1 of 8 openings. `NSApp.hide` instead of the Dock wakes the app before,
  and that one may take the front back when it is awake: 17 ms later with one app, never in time with a slow one
  (`scripts/slow-app.swift`, 0 of 8 openings right, with the Dock 12 of 12). After the last window closes, macOS
  gives the keyboard back by itself.
- **An app that is still starting takes the front once it is ready**, whoever has it by then. macOS calls it launched (`isFinishedLaunching`) well before
  that, so a test that puts another app in front has to wait for that app's window.
- **Whether someone is using the Mac cannot be read from the event counters alone.** `CGEventSource` missed trackpad clicks and swipes that `WindowServer` logged
  (`deferredActivation`, `DoDeferredOrdering`). A click elsewhere brings that app forward, and a full-screen app adds a slide between desktops.
- **`perform(_:with:afterDelay:)` stands still while a mouse button is held** on a button, stepper or text field, because AppKit then runs the run loop in
  `eventTracking`. If the window is closed in the meantime, it stays in that mode even after the button is let go. The studio then stepped back and never came
  forward, in every second opening. With `inModes: [.common]` it does. `--test-studio` presses its own red button to check that.
- **`NSApp.isActive` is true while only the panel of a `MenuBarExtra` is open.** `NSRunningApplication.current.isActive` is
  not, and that is what macOS goes by.
- **The panel of a `MenuBarExtra` has to be closed with `dismiss`.** After `NSWindow.close` SwiftUI takes it for open, and the
  next click on the icon does nothing. `onExitCommand` hears Esc only while a control has the focus. A button with
  `.keyboardShortcut(.cancelAction)` always does.
- **A `MenuBarExtra` ignores `performClick` and mouse events sent to its button.** Accessibility's press works, so
  `scripts/panel-walk.swift` uses that.
- **A `UserDefaults` suite becomes a file as soon as anything is written or removed**, and
  `removePersistentDomain` leaves an empty one behind. Test runs only read theirs.

## Screen saver

Seen on macOS 27.3.1.

- **macOS's process for outside screen savers is arm64e** (`legacyScreenSaver`, no plain arm64 slice). A
  sandboxed arm64e test program with the same entitlements refused an arm64 bundle and loaded one with both, so
  the saver is built for both. `xcodebuild` needs `-destination generic/platform=macOS` for that.
- **It may read any file but write only in its container.** So the app writes what to show into a small file next to its
  settings, and the saver reads that at every start. Nothing has to be installed again for another look.
- **The bundle has to name its executable** (`CFBundleExecutable`). Without it macOS guesses from the bundle's file name,
  and a copy under another name was "not signed at all" and would not load.
- **Views are left behind.** From macOS 14 on `stopAnimation` is often not called at the end, and each run makes
  new views ([ScreenSaverMinimal](https://github.com/AerialScreensaver/ScreenSaverMinimal) documents it). A view
  stops on the `com.apple.screensaver.willstop` notification, when a newer one takes its display, and when
  someone has been using the Mac for half a minute.
- **Drawing was too slow to move.** Two things changed that. Outlines depend on nothing but x, so they are worked out
  once per picture and looked up. And the moving picture takes four samples only next to something sharp, one
  elsewhere. GPU time for a picture at 3024×1964, M1 Pro at full speed:

  | Family | Before | Now |
  |---|---|---|
  | Horizon Light | 150 ms | 14 ms |
  | Ribbons & Ridges | 20 ms | 4 ms |
  | Depth Gradient | 10 ms | 6 ms |
  | Glass Crests | 18 ms | 6 ms |

  Glass Crests already looked its outlines up in the first column. Before that, a still of it took 120 ms. It takes 25 now.
  Of the colour values in a still, about 5 in a million at most differ from before by more than two steps of 1023.
- **A moving picture shows mistakes a still hides.** The first version averaged some edge pixels over the wrong number
  of samples. `testAtRestTheMovingPictureIsTheStill` compares both ways of drawing. And where curved glass magnified
  the thin line of a crest behind it, a red or green blot appeared in 13 of 100 moments of one look. While the
  picture moves, such lines now fade.
- **A view is faded in before it may begin.** macOS makes the view, shows it, and calls `startAnimation` about half a
  second later. A view that waits for that call makes the desktop fade to black: in a test the first picture came
  after 600 to 900 ms. The saver now puts the still wallpaper into the same screen update that shows the view
  (`presentsWithTransaction`), and it is there after 30 to 60 ms. `SaverHost` films this for the gate.
- **The ending can be smooth without private calls.** `loginwindow` posts `com.apple.screensaver.willstop`, and 16 ms later
  `WallpaperAgent` logs its change from idle to default. The app draws the same movement in a window between the
  wallpaper and the desktop icons and lets it settle in five seconds. In real runs its first picture came after 20 to
  57 ms, and macOS removed the screen saver after 300 to 370 ms. Both follow `CACurrentMediaTime`, which is
  the same in every process, so nothing but the start time has to be passed on. A sandboxed process may post a
  distributed notification with a text, but not with a dictionary.
- **In a real run macOS starts an old view first and a new one half a second later**, calls `startAnimation`
  twice, and always reports the window as not visible (`occlusionState`), so that cannot be used to stop drawing.
- **macOS counts the screen as locked during every real screen saver**, also when no password is due. Then
  `com.apple.screenIsUnlocked` follows `willstop` within 15 ms. Only an unlock that comes later means that the lock screen was
  there. It shows the still wallpaper, so the app then starts a short wave from rest. A run from the Preview button is
  never locked, so it does not show such mistakes.
- **Old views keep their memory.** macOS holds on to the view of every run. Six runs took 403 MB. A view now lets go of its
  buffers and its `CAMetalLayer` two seconds after it stops, and six runs take 15 MB.

## Release

- **A virtual Mac may have no working HEIC encoder.** GitHub's runners listed one that refused every picture
  ([actions/runner-images#9791](https://github.com/actions/runner-images/issues/9791)). On CI the exporter's
  tests first try to encode one small picture and are skipped, with a warning on the run, if that fails.
  `scripts/gate.zsh` covers them on a real Mac.
- **`codesign` on a normal Mac finds an identity in a keychain that is not on the search list** when given
  `--keychain`. Only GitHub's runners need the list changed, so `build-release.sh` changes it only there.
- **The updater test starts from the weakest attack that matters**: a certificate with the same name and
  another key. With the requirement check removed, that download was installed.
- **An `XCTSkip` thrown inside `XCTAssertThrowsError` is not a skip.** It counts as the error under test.
