# ReXGlue 0.16.0 runtime for iOS

Builds the [ReXGlue](https://github.com/rexglue/rexglue-sdk) 0.16.0 runtime libraries for arm64 iOS on a GitHub macOS runner. No game code or game files belong in this repository.

`patches/rexglue-0.16.0-ios.patch` carries the iOS changes of [AmazingSpidermaniOS](https://github.com/ibuhs/AmazingSpidermaniOS), which were written for ReXGlue 0.13.1, over to 0.16.0, plus two fixes: signed 16-bit resolves, and the last XMA frame of a stream that ends.

## App

`app/` is the iPhone host. The workflow builds it with a stub in place of the game, to test signing, start-up, Vulkan and the touch controls.
