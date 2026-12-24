# The tags that make a wallpaper dynamic

macOS decides whether a `.heic` with several images is a dynamic wallpaper from one XMP tag on the
first image. Apple does not document it.

## Header check

Searching every header and Swift interface in the macOS 27.3 SDK for `apple_desktop` and
`ns.apple.com/namespace` finds **nothing**:

```sh
grep -rlE "apple_desktop|ns\.apple\.com/namespace" --include='*.h' --include='*.swiftinterface' \
  "$(xcrun --show-sdk-path)/System/Library/Frameworks"
```

Only the functions that write metadata are public (`CGImageMetadata.h`, see `apis.md`). The names below
come from files and binaries on a Mac, so they can change in any macOS release. After a major update,
repeat the two checks at the end of this page.

## Format

| | |
|---|---|
| Namespace | `http://ns.apple.com/namespace/1.0/` |
| Prefix | `apple_desktop` |
| Tag type | `kCGImageMetadataTypeString` (1) |
| Value | Base64 of a binary property list |
| Where | Image 0 only |

**`apple_desktop:apr`**, light and dark pictures:

```
{ l = <index of the light image>; d = <index of the dark image>; }
```

**`apple_desktop:solar`**, by position of the sun:

```
{ ap = { l = …; d = …; };                          the two stills, for people who choose Light or Dark
  si = ( { a = <altitude, degrees>;                 one entry per sun position
           z = <azimuth, degrees clockwise from north>;
           i = <image index>; }, … ); }
```

**`apple_desktop:h24`**, by the clock: the same with `ti = ( { t = <fraction of the day>; i = …; } )` in
place of `si`. HorizonGlass does not write this one.

## How each was confirmed

| Tag | Evidence | Status |
|---|---|---|
| `apr` | Read from `/System/Library/Desktop Pictures/Sonoma.heic` on macOS 27.3.1: string tag, binary plist, `{d=1; l=0}` | Confirmed on a system file |
| `solar` | The tag name is in `WallpaperAgent`, `WallpaperDynamicExtension` and `WallpaperImageExtension` on macOS 27.3.1. Keys agree between wallpapper (writes) and timewall (reads) | Name confirmed on the system, keys from two independent projects |
| `h24` | As `solar` | Not used here |

No solar wallpaper is installed by default (Solar Gradients is a download), so its keys have not been
read from an Apple file.

## Location

macOS's own text for a solar wallpaper is "This wallpaper changes throughout the day, based on your
location." if it may use the location, and "This wallpaper changes throughout the day." if not
(`WallpaperImageExtension.appex/Contents/Resources/Localizable.loctable`, macOS 27.3.1). The extension has
the location entitlement. How it picks a picture without a location is not documented and was not tested.

With a location it goes by the height of the real sun, not by the clock. Seen on macOS 27.3.1 in late
December: at 10:40, with the sun about 12.5° up, a wallpaper of 16 pictures showed the one for 7° in the
morning, which belongs to 6:46 on the day the wallpaper is drawn for. By the clock it would have been the
one for 10:30, at 35°. The next picture was for 18°. So in winter a wallpaper is darker than its hours suggest,
and the brightest pictures may not appear at all.

The same file has the names of the options in System Settings: Dynamic, Automatic, Light (Still) and
Dark (Still).

## Where the references disagree

- **`ap` in a solar file.** timewall treats it as optional; wallpapper writes it only when asked.
  HorizonGlass always writes it, so Light (Still) and Dark (Still) have something to show.
- **Picking a frame.** macOS's rule is not published. timewall splits the day into rising and setting by
  azimuth, then takes the nearest altitude. HorizonGlass writes both numbers from one real solar day, so
  either reading gives the right frame.
- **Memory.** wallpapper loads every frame, then finalizes. At 6K that is 81 MB per frame at 8 bits. See
  `findings.md`.

## Repeating the check on a new macOS

```sh
strings -a /System/Library/ExtensionKit/Extensions/WallpaperImageExtension.appex/Contents/MacOS/WallpaperImageExtension | grep apple_desktop
hgtool inspect "/System/Library/Desktop Pictures/Sonoma.heic"
```

The first should list `apr`, `h24` and `solar`. The second should print an appearance tag with light 0
and dark 1.
