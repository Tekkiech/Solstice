# Licences

HorizonGlass is GPL-3.0-or-later. It has no third-party code and no dependencies beyond macOS.

## Projects read

Read for their approach. All code here was written for this app.

| Project | Licence | Read for |
|---|---|---|
| [mczachurski/wallpapper](https://github.com/mczachurski/wallpapper) | MIT | How the `solar`, `h24` and `apr` tags are written |
| [bcyran/timewall](https://github.com/bcyran/timewall) | MIT | How the same tags are read, and how a frame can be picked from the sun's position |
| [sindresorhus/macos-wallpaper](https://github.com/sindresorhus/macos-wallpaper) | MIT | Setting a wallpaper with `NSWorkspace`, and the bug where a changed file at the same path is not refreshed |
| [AerialScreensaver/ScreenSaverMinimal](https://github.com/AerialScreensaver/ScreenSaverMinimal) | MIT | What goes wrong with screen savers on recent macOS, and when to stop drawing |
| [Tekkiech/jdsp4mac](https://github.com/Tekkiech/jdsp4mac) | GPL-3.0 | Same author. The updater, release scripts, settings watcher and tab bar started there |

The colour space maths follows Björn Ottosson's published description of Oklab.

## Images

Everything the app draws comes from the shaders in `Sources/ShaderSource/metal`. The app icon is drawn
by the same shaders. No Apple wallpaper is included, traced or used as a source. The four families are
original abstract designs that take a general mood from an era of macOS.
