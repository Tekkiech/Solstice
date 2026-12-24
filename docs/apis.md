# APIs and where they are declared

Line numbers are from the macOS 27.3 SDK (Xcode 27.3). Paths are relative to
`$(xcrun --show-sdk-path)/System/Library/Frameworks` unless they start with `usr/`. The app's minimum
is macOS 14.4, so anything newer needs `#available`. "Since" is read from the header or interface. The
`MTLDevice` methods have no annotation of their own, so theirs is that of `MTLCreateSystemDefaultDevice`.

## Rendering

| API | Header | Since | Used for |
|---|---|---|---|
| `MTLDevice.makeLibrary(source:options:)` | `Metal.framework/Headers/MTLDevice.h:787` | 10.11 | Compiles the embedded shader text at launch |
| `MTLDevice.makeBuffer(length:options:)` | `Metal.framework/Headers/MTLDevice.h:683` | 10.11 | One tile, shared with the CPU |
| `dispatchThreads(_:threadsPerThreadgroup:)` | `Metal.framework/Headers/MTLComputeCommandEncoder.h:243` | 10.13 | Tiles that are not a multiple of the group size |
| `gpuStartTime`, `gpuEndTime` | `Metal.framework/Headers/MTLCommandBuffer.h:289,294` | 10.15 | Milliseconds per tile in the log |

## Writing the wallpaper

| API | Header | Since | Used for |
|---|---|---|---|
| `CGImageDestinationCreateWithURL` | `ImageIO.framework/Headers/CGImageDestination.h:176` | 10.4 | The multi-image `public.heic` file |
| `CGImageDestinationAddImage` | `CGImageDestination.h:205` | 10.4 | Frames after the first |
| `CGImageDestinationAddImageAndMetadata` | `CGImageDestination.h:248` | 10.8 | First frame, which carries the dynamic tag |
| `CGImageDestinationFinalize` | `CGImageDestination.h:241` | 10.4 | Encodes every frame. All the work happens here |
| `kCGImageDestinationLossyCompressionQuality` | `CGImageDestination.h:47` | 10.4 | Quality |
| `CGDataProviderCreateDirect` | `CoreGraphics.framework/Headers/CGDataProvider.h:132` | 10.5 | Renders a frame when ImageIO first asks for it |
| `kCGImagePixelFormatRGB101010` | `CoreGraphics.framework/Headers/CGImage.h:63` | 10.14 | 10 bits per channel in 4 bytes |
| `CGImageMetadataCreateMutable` | `ImageIO.framework/Headers/CGImageMetadata.h:65` | 10.8 | Container for the tag |
| `CGImageMetadataRegisterNamespaceForPrefix` | `CGImageMetadata.h:430` | 10.8 | `apple_desktop` prefix |
| `CGImageMetadataTagCreate` | `CGImageMetadata.h:273` | 10.8 | The tag |
| `CGImageMetadataSetTagWithPath` | `CGImageMetadata.h:451` | 10.8 | Puts it in the container |
| `CGImageMetadataCopyStringValueWithPath` | `CGImageMetadata.h:406` | 10.8 | Reads it back to verify an export |
| `CGImageSourceCopyMetadataAtIndex` | `ImageIO.framework/Headers/CGImageSource.h:420` | 10.8 | Reads it back to verify an export |
| `F_PREALLOCATE` | `usr/include/sys/fcntl.h` | | Reserves disk space for a frame before it is drawn |
| `phys_footprint`, `ledger_phys_footprint_peak` | `usr/include/mach/task_info.h:369,376` | | Memory numbers in the log |

The dynamic tags themselves are **not in any header**. See `dynamic-tags.md`.

## App

| API | Declared in | Since | Used for |
|---|---|---|---|
| `MenuBarExtra`, `.menuBarExtraStyle(.window)` | SwiftUI interface | 13.0 | The app |
| `NSWorkspace.setDesktopImageURL(_:for:options:)` | `AppKit.framework/Headers/NSWorkspace.h:227` | 10.6 | "Set as Wallpaper", only when clicked |
| `SMAppService.mainApp` | `ServiceManagement.framework/Headers/SMAppService.h:91` | 13.0 | Open at login |
| `ProcessInfo.beginActivity(options:reason:)` | `Foundation.framework/Headers/NSProcessInfo.h:409` | 10.9 | No App Nap or idle sleep during an export |
| `glassEffect`, `.glassProminent`, `safeAreaBar`, `scrollEdgeEffectStyle` | SwiftUI interface | **26.0** | Liquid Glass, always behind `#available` |
| `SCShareableContent.currentProcess`, `SCScreenshotManager.captureImage` | `ScreenCaptureKit.framework/Headers/SCShareableContent.h:159`, `SCScreenshotManager.h:153` | **14.4**, 14.0 | Pictures of the app's own windows for `--snapshots`, without a permission |
| `ScreenSaverView` | `ScreenSaver.framework/Headers/ScreenSaverView.h:33` | 10.0 | The moving wallpaper |
| `NSScreen.displayLink(target:selector:)` | `AppKit.framework/Headers/NSScreen.h:141` | 14.0 | Pictures in step with the display while the wallpaper comes to rest |
| `CAMetalLayer` | `QuartzCore.framework/Headers/CAMetalLayer.h:54` | 10.11 | What the saver draws on |
| `onGeometryChange(for:of:action:)` with one new value | SwiftUICore interface | 13.0 | Measured panel height. The form with old and new values needs 15.0 |
