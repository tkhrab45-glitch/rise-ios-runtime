// The iPhone host of the recompiled game.
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#include <dlfcn.h>
#include <mach/mach.h>

#include <atomic>
#include <chrono>
#include <string>
#include <vector>

#include <SDL3/SDL_hints.h>
#include <SDL3/SDL_main.h>

#include <rex/app/title_app.h>
#include <rex/gpu/graphics_system.h>
#include <rex/platform/native_window.h>
#include <rex/ui/ui_system.h>

#import "touch_controls.h"

rex::kernel::RecompiledModule& GetRecompiledModule();

#if defined(RISE_STUB)
// The game library of a private copy of the app, or null.
static rex::kernel::RecompiledModule* LoadGameLibrary() {
  NSString* path = [NSBundle.mainBundle.privateFrameworksPath
      stringByAppendingPathComponent:@"librise_game.dylib"];
  if (![NSFileManager.defaultManager fileExistsAtPath:path]) {
    return nullptr;
  }
  void* library = dlopen(path.fileSystemRepresentation, RTLD_NOW | RTLD_LOCAL);
  if (!library) {
    NSLog(@"The game library does not load: %s", dlerror());
    return nullptr;
  }
  using Entry = rex::kernel::RecompiledModule* (*)();
  const auto entry = reinterpret_cast<Entry>(dlsym(library, "RiseRecompiledModule"));
  return entry ? entry() : nullptr;
}
#endif

// iOS stops the GPU work of an app in the background. The Vulkan driver looks this up by name and
// waits while it is set.
extern "C" __attribute__((used, visibility("default"))) std::atomic<int> rex_host_gpu_paused{0};

namespace {

class RiseApp final : public rex::app::TitleApp {
 public:
  explicit RiseApp(rex::kernel::RecompiledModule& game) : TitleApp("rise", game) {}
};

void WatchForeground() {
  NSNotificationCenter* center = NSNotificationCenter.defaultCenter;
  [center addObserverForName:UIApplicationWillResignActiveNotification
                      object:nil
                       queue:nil
                  usingBlock:^(NSNotification*) {
                    rex_host_gpu_paused.store(1);
                  }];
  [center addObserverForName:UIApplicationDidBecomeActiveNotification
                      object:nil
                       queue:nil
                  usingBlock:^(NSNotification*) {
                    rex_host_gpu_paused.store(0);
                  }];
}

double MemoryMegabytes() {
  task_vm_info_data_t info{};
  mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
  if (task_info(mach_task_self(), TASK_VM_INFO, reinterpret_cast<task_info_t>(&info), &count) !=
      KERN_SUCCESS) {
    return 0;
  }
  return static_cast<double>(info.phys_footprint) / (1024 * 1024);
}

NSString* Heat() {
  switch (NSProcessInfo.processInfo.thermalState) {
    case NSProcessInfoThermalStateNominal:
      return @"cool";
    case NSProcessInfoThermalStateFair:
      return @"warm";
    case NSProcessInfoThermalStateSerious:
      return @"hot";
    case NSProcessInfoThermalStateCritical:
      return @"very hot";
  }
  return @"";
}

}  // namespace

int main(int argc, char** argv) {
  @autoreleasepool {
    const std::string documents =
        [NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory
                                             inDomains:NSUserDomainMask]
            .firstObject.fileSystemRepresentation;
    const std::string game = documents + "/rottr-game";

    std::vector<std::string> settings{
        "--app.root=" + documents,
        "--title.game_root=" + game,
        "--hid.shared_pads=true",
        "--kernel.headless=true",
        "--gpu.driver=vulkan",
        "--gpu.vulkan.async_skip_incomplete_frames=false",
        "--gpu.anisotropic_override=-1",
        "--gpu.xenos.readback_resolve=fast",
        "--gpu.xenos.readback_resolve_max_kb=8",
        "--gpu.xenos.readback_memexport_fast=false",
    };
    for (int i = 1; i < argc; ++i) {
      settings.emplace_back(argv[i]);
    }

    WatchForeground();
    SDL_SetHint(SDL_HINT_ORIENTATIONS, "LandscapeLeft LandscapeRight");

#if defined(RISE_STUB)
    rex::kernel::RecompiledModule* const library = LoadGameLibrary();
    const bool has_game = library != nullptr;
    RiseApp app(has_game ? *library : GetRecompiledModule());
#else
    const bool has_game = true;
    RiseApp app(GetRecompiledModule());
#endif
    if (app.Init(rex::CLIArgList::Parse(settings))) {
      TouchControls* controls = nil;
      if (const auto window = app.GetUI().GetNativeWindow();
          window && window->type == rex::NativeWindow::Type::kUIKit) {
        UIWindow* host = (__bridge UIWindow*)window->window;
        controls = [[TouchControls alloc] initWithFrame:host.bounds];
        [host addSubview:controls];
        host.windowScene.keyWindow.rootViewController.view.multipleTouchEnabled = YES;
      }
      UIApplication.sharedApplication.idleTimerDisabled = YES;

      bool running = true;
      if (!has_game) {
        controls.message = [NSString
            stringWithFormat:@"Runtime started.\nGraphics: %s\n\nThis app has no game in it.\nTry "
                             @"the buttons and sticks.",
                             app.GetGraphics().GetDriverName().c_str()];
      } else if ([NSFileManager.defaultManager
                     fileExistsAtPath:@((game + "/default.xex").c_str())]) {
        running = static_cast<bool>(app.LaunchTitle());
      } else {
        controls.message = @"No game files.\nCopy the folder rottr-game into this app's folder in "
                           @"the Files app, then open the app again.";
      }

      auto next = std::chrono::steady_clock::now();
      while (running && app.RunFrame()) {
        @autoreleasepool {
          if (const auto now = std::chrono::steady_clock::now(); now >= next) {
            next = now + std::chrono::milliseconds(500);
            controls.status = [NSString
                stringWithFormat:@"%.1f FPS   %.0f MB   %@", app.GetGraphics().GetFrameStats().fps,
                                 MemoryMegabytes(), Heat()];
          }
        }
      }
      [controls removeFromSuperview];
    }
    return app.Shutdown();
  }
}
