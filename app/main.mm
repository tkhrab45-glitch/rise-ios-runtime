// The iPhone host of the recompiled game.
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#include <dlfcn.h>
#include <mach/mach.h>

#include <atomic>
#include <chrono>
#include <fstream>
#include <string>
#include <vector>

#include <SDL3/SDL_hints.h>
#include <SDL3/SDL_main.h>

#include <rex/app/title_app.h>
#include <rex/gpu/graphics_system.h>
#include <rex/platform/native_window.h>
#include <rex/settings_registry.h>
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
// Submissions, blocking waits for the GPU and their microseconds, counted by the Vulkan driver.
extern "C" __attribute__((used, visibility("default"))) std::atomic<unsigned long long>
    rex_host_gpu_stats[3]{};

namespace {

class RiseApp final : public rex::app::TitleApp {
 public:
  explicit RiseApp(rex::kernel::RecompiledModule& game) : TitleApp("rise", game) {}
};

// Ways to copy GPU results back to the game. A tap on the line at the top goes to the next one, to
// compare speed and picture without a new build.
struct TestMode {
  const char* memexport;
  const char* memexport_fast;
  const char* resolve;
};
constexpr TestMode kTestModes[] = {
    {"true", "false", "fast"},
    {"true", "true", "fast"},
    {"false", "false", "fast"},
    {"false", "false", "none"},
};

void ApplyTestMode(int index) {
  const TestMode& mode = kTestModes[index];
  auto& settings = rex::GetSettingsRegistry();
  const auto set = [&](const char* name, const char* value) {
    if (!settings.SetText(name, value)) {
      NSLog(@"%s was not set", name);
    }
  };
  set("gpu.xenos.readback_memexport", mode.memexport);
  set("gpu.xenos.readback_memexport_fast", mode.memexport_fast);
  set("gpu.xenos.readback_resolve", mode.resolve);
}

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
    // One setting per line, for tests without a new build.
    if (std::ifstream file(documents + "/settings.txt"); file) {
      for (std::string line; std::getline(file, line);) {
        while (!line.empty() && (line.back() == '\r' || line.back() == ' ')) {
          line.pop_back();
        }
        if (line.starts_with("--")) {
          settings.push_back(line);
        }
      }
    }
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

      __block int mode = 0;
      controls.statusTapped = ^{
        mode = (mode + 1) % static_cast<int>(std::size(kTestModes));
        ApplyTestMode(mode);
      };

      auto next = std::chrono::steady_clock::now();
      unsigned long long last[3]{};
      unsigned long long last_frame = 0;
      while (running && app.RunFrame()) {
        @autoreleasepool {
          if (const auto now = std::chrono::steady_clock::now(); now >= next) {
            next = now + std::chrono::milliseconds(1000);
            const auto stats = app.GetGraphics().GetFrameStats();
            const double frames =
                stats.frame_count > last_frame ? stats.frame_count - last_frame : 1;
            last_frame = stats.frame_count;
            double per_frame[3];
            for (int i = 0; i < 3; ++i) {
              const unsigned long long total = rex_host_gpu_stats[i].load();
              per_frame[i] = (total - last[i]) / frames;
              last[i] = total;
            }
            // Mode, frame rate, and per frame: submissions, waits and milliseconds waited.
            controls.status = [NSString
                stringWithFormat:@"[%d]  %.1f FPS   s%.0f w%.0f %.0fms   %.0f MB   %@", mode + 1,
                                 stats.fps, per_frame[0], per_frame[1], per_frame[2] / 1000,
                                 MemoryMegabytes(), Heat()];
          }
        }
      }
      [controls removeFromSuperview];
    }
    return app.Shutdown();
  }
}
