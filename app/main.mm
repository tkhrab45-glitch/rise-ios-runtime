// The iPhone host of the recompiled game.
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#include <dlfcn.h>
#include <mach/mach.h>

#include <atomic>
#include <chrono>
#include <fstream>
#include <iterator>
#include <string>
#include <string_view>
#include <type_traits>
#include <vector>

#include <SDL3/SDL_hints.h>
#include <SDL3/SDL_main.h>

#include <rex/app/title_app.h>
#include <rex/gpu/graphics_system.h>
#include <rex/platform/native_window.h>
#include <rex/settings_registry.h>
#include <rex/ui/ui_system.h>

#include "game_source.h"
#import "launcher.h"
#import "settings_panel.h"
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
  g_integrity = reinterpret_cast<bool (*)()>(dlsym(library, "RiseIntegrityOK"));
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

// The Metal driver of a private copy of the app. The system refuses it below iOS 26, and the app
// then draws with Vulkan.
struct MetalDriver {
  void (*set_paused)(bool) = nullptr;
  uint64_t (*busy_ns)() = nullptr;
  uint64_t (*wait_ns)() = nullptr;
  uint64_t (*backlog)() = nullptr;
  bool (*prebuild)(uint64_t*, uint64_t*) = nullptr;
  bool (*set_fill)(bool) = nullptr;
  void (*set_sync)(bool, bool) = nullptr;
  void (*set_late)(bool) = nullptr;
  void (*set_picture)(int, int, int, int, int, float) = nullptr;
  void (*set_finish)(const float*, int) = nullptr;
};
MetalDriver g_metal;

// Set when the game library is loaded: tells whether the app's mark is untouched.
bool (*g_integrity)() = nullptr;

bool HasMetalDriver() {
  if (@available(iOS 26.0, *)) {
    NSString* path = [NSBundle.mainBundle.privateFrameworksPath
        stringByAppendingPathComponent:@"librexgpu-xenos-metal.dylib"];
    return [NSFileManager.defaultManager fileExistsAtPath:path];
  }
  return false;
}

// After the runtime has loaded the driver.
void FindMetalDriver() {
  NSString* path = [NSBundle.mainBundle.privateFrameworksPath
      stringByAppendingPathComponent:@"librexgpu-xenos-metal.dylib"];
  void* library = dlopen(path.fileSystemRepresentation, RTLD_LAZY | RTLD_NOLOAD);
  if (!library) {
    return;
  }
  const auto find = [&](auto& function, const char* name) {
    function = reinterpret_cast<std::decay_t<decltype(function)>>(dlsym(library, name));
  };
  find(g_metal.set_paused, "RexMetalSetPaused");
  find(g_metal.busy_ns, "RexMetalGpuBusyNanoseconds");
  find(g_metal.wait_ns, "RexMetalGpuWaitNanoseconds");
  find(g_metal.backlog, "RexMetalShaderBacklog");
  find(g_metal.prebuild, "RexMetalShaderPrebuildProgress");
  find(g_metal.set_fill, "RexMetalSetFillDisplay");
  find(g_metal.set_sync, "RexMetalSetSync");
  find(g_metal.set_picture, "RexMetalSetPicture");
  find(g_metal.set_late, "RexMetalSetLateConstants");
  find(g_metal.set_finish, "RexMetalSetFinish");
}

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
                    if (g_metal.set_paused) {
                      g_metal.set_paused(true);
                    }
                  }];
  [center addObserverForName:UIApplicationDidBecomeActiveNotification
                      object:nil
                       queue:nil
                  usingBlock:^(NSNotification*) {
                    rex_host_gpu_paused.store(0);
                    if (g_metal.set_paused) {
                      g_metal.set_paused(false);
                    }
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

NSString* HeatInThai() {
  switch (NSProcessInfo.processInfo.thermalState) {
    case NSProcessInfoThermalStateNominal:
      return @"เย็น";
    case NSProcessInfoThermalStateFair:
      return @"อุ่น";
    case NSProcessInfoThermalStateSerious:
      return @"ร้อน";
    case NSProcessInfoThermalStateCritical:
      return @"ร้อนจัด";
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
    // The game's library reads this one itself while the game goes on.
    [NSUserDefaults.standardUserDefaults registerDefaults:@{@"auto_scene" : @1}];

    UIWindow* launcher = nil;
    if (Setting(@"show_launcher") != 0) {
      launcher = RunLauncher(HasMetalDriver(), @(documents.c_str()));
    }
    // After the page, so that a file copied while it was open counts.
    const GameSource source = FindGame(documents);
    NSLog(@"Game files: %s, state %d", source.path.c_str(), static_cast<int>(source.state));
    const bool vulkan = Setting(@"vulkan") != 0;
    const bool use_metal = HasMetalDriver() && !vulkan;
    std::vector<std::string> settings{
        "--app.root=" + documents,
        "--title.game_root=" + source.path,
        "--hid.shared_pads=true",
        "--kernel.headless=true",
        use_metal ? "--gpu.driver=metal" : "--gpu.driver=vulkan",
        "--gpu.vulkan.async_skip_incomplete_frames=false",
        "--gpu.anisotropic_override=-1",
        "--gpu.xenos.readback_resolve=fast",
        "--gpu.xenos.readback_resolve_max_kb=8",
        "--gpu.xenos.readback_memexport_fast=false",
        "--apu.max_queued_frames=" + std::to_string(static_cast<int>(Setting(@"audio_buffer"))),
        "--apu.force_stereo=true",
        "--apu.gain=" + std::to_string(Setting(@"volume")),
        "--kernel.user_language=" + std::to_string(static_cast<int>(Setting(@"language"))),
    };
    // The renderer does not stop for what shaders export: the signals that tell the game about it
    // are held until the GPU is done.
    std::string metal_options =
        std::string("--async_shader_compilation=") + (Setting(@"background_shaders") != 0 ? "true" : "false") +
        " --precise_interpolation=" + (Setting(@"precise_pixels") != 0 ? "true" : "false") +
        " --metal_prebuild_stored_pipelines=" +
        (Setting(@"prebuild_shaders") != 0 ? "true " : "false ") +
        "--memexport_await_vertex_exports=false --memexport_await_pixel_exports=false";
    // One setting per line, for tests without a new build. "metal:--name=value" is an option of the
    // Metal driver.
    if (std::ifstream file(documents + "/settings.txt"); file) {
      for (std::string line; std::getline(file, line);) {
        while (!line.empty() && (line.back() == '\r' || line.back() == ' ')) {
          line.pop_back();
        }
        if (line.starts_with("--")) {
          settings.push_back(line);
        } else if (line.starts_with("metal:--")) {
          metal_options += " " + line.substr(6);
        }
      }
    }
    setenv("REX_METAL_OPTIONS", metal_options.c_str(), 1);
    // Read by the game's library, which leaves the game's own size when it is empty.
    const char* scene = "";
    switch (static_cast<int>(Setting(@"scene_height"))) {
      case 448:
        scene = "800x448";
        break;
      case 512:
        scene = "896x512";
        break;
      case 576:
        scene = "1024x576";
        break;
      case 640:
        scene = "1152x640";
        break;
    }
    setenv("RISE_SCENE_SIZE", scene, 1);
    // Writing a log file is off by default so it does not use space over time. The budget caps it
    // when the player turns it on to catch a problem.
    const bool write_log = Setting(@"log_file") != 0;
    settings.push_back(std::string("--log.file=") + (write_log ? "true" : "false"));
    settings.push_back("--log.folder_budget=20000000");
    if (!write_log) {
      NSString* logs = @((documents + "/logs").c_str());
      for (NSString* name in [NSFileManager.defaultManager contentsOfDirectoryAtPath:logs error:nil]) {
        [NSFileManager.defaultManager removeItemAtPath:[logs stringByAppendingPathComponent:name]
                                                 error:nil];
      }
    }
    // SDL lowers other apps while it plays when nothing is asked for.
    if (const int session = static_cast<int>(Setting(@"audio_session"))) {
      SDL_SetHint(SDL_HINT_AUDIO_CATEGORY, session == 1 ? "playback" : "ambient");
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
    const bool started = static_cast<bool>(app.Init(rex::CLIArgList::Parse(settings)));
    launcher.hidden = YES;
    launcher.rootViewController = nil;
    launcher = nil;
    if (started) {
      const bool metal = std::string_view(app.GetGraphics().GetDriverName()) == "metal";
      if (metal) {
        FindMetalDriver();
      }
      TouchControls* controls = nil;
      if (const auto window = app.GetUI().GetNativeWindow();
          window && window->type == rex::NativeWindow::Type::kUIKit) {
        UIWindow* host = (__bridge UIWindow*)window->window;
        controls = [[TouchControls alloc] initWithFrame:host.bounds];
        [host addSubview:controls];
        host.windowScene.keyWindow.rootViewController.view.multipleTouchEnabled = YES;
      }
      UIDevice.currentDevice.batteryMonitoringEnabled = YES;

      const auto apply = [&app, controls, metal] {
        [controls loadSettings];
        controls.showsStatus = Setting(@"status_line") != 0;
        UIApplication.sharedApplication.idleTimerDisabled = Setting(@"keep_awake") != 0;
        auto& registry = rex::GetSettingsRegistry();
        (void)registry.SetText("apu.gain", std::to_string(Setting(@"volume")));
        (void)registry.SetText("apu.mute", Setting(@"mute") != 0 ? "true" : "false");
        (void)registry.SetText("hid.vibration", Setting(@"vibration") != 0 ? "true" : "false");
        (void)registry.SetText("hid.left_stick_deadzone",
                               std::to_string(Setting(@"left_deadzone")));
        (void)registry.SetText("hid.right_stick_deadzone",
                               std::to_string(Setting(@"right_deadzone")));
        if (!metal) {
          return;
        }
        if (g_metal.set_fill) {
          g_metal.set_fill(Setting(@"fill") != 0);
        }
        const int sync = static_cast<int>(Setting(@"sync"));
        if (g_metal.set_sync) {
          g_metal.set_sync(false, sync == 1);
        }
        if (g_metal.set_late) {
          g_metal.set_late(sync == 0);
        }
        const int scaler = static_cast<int>(Setting(@"scaler"));
        if (g_metal.set_picture) {
          const CGSize screen = UIScreen.mainScreen.nativeBounds.size;
          const int limit = static_cast<int>(Setting(@"frame_limit"));
          const int height = static_cast<int>(Setting(@"output_height"));
          g_metal.set_picture(
              // The game's library lets the game go up to 60. The driver only slows it down.
              limit == 60 ? 0 : limit,
              height ? height : static_cast<int>(MIN(screen.width, screen.height)), scaler,
              static_cast<int>(Setting(@"antialiasing")), static_cast<int>(Setting(@"anisotropic")),
              Setting(@"picture_size"));
        }
        if (g_metal.set_finish) {
          const float finish[] = {
              Setting(@"sharpness"), Setting(@"saturation"), Setting(@"brightness"),
              Setting(@"contrast"),  Setting(@"gamma"),      Setting(@"warmth"),
              Setting(@"vignette"),  Setting(@"grain"),      Setting(@"filter"),
              scaler == 2 ? 1.0f : 0.0f, Setting(@"dither"),
          };
          g_metal.set_finish(finish, static_cast<int>(std::size(finish)));
        }
      };
      apply();
      TouchControls* __weak weak_controls = controls;
      controls.gearTapped = ^{
        UIView* host = weak_controls.superview;
        SettingsPanel* panel = [[SettingsPanel alloc] initWithFrame:host.bounds
                                                              metal:HasMetalDriver()];
        panel.changed = ^{
          apply();
        };
        panel.arrange = ^{
          [weak_controls arrange];
        };
        [host addSubview:panel];
      };

      bool running = true;
      if (!has_game) {
        controls.message = [NSString
            stringWithFormat:@"Runtime started.\nGraphics: %s\n\nThis app has no game in it.\nTry "
                             @"the buttons and sticks.",
                             app.GetGraphics().GetDriverName().c_str()];
      } else if (g_integrity && !g_integrity()) {
        controls.message = @"ไฟล์แอปนี้ถูกแก้ไข จึงเปิดเกมไม่ได้\nกรุณาติดตั้งตัวจริงจาก แอดทอส (สแกน QR ที่หน้าแรก)";
        running = false;
      } else if (source.state == GameState::kReady) {
        running = static_cast<bool>(app.LaunchTitle());
      } else {
        controls.message = @"No game files, or the copy is not complete.\nCopy Rom.img into this "
                           @"app's folder, then open the app again.";
      }

      __block int mode = 0;
      controls.statusTapped = ^{
        if (metal) {
          return;
        }
        mode = (mode + 1) % static_cast<int>(std::size(kTestModes));
        ApplyTestMode(mode);
      };

      auto next = std::chrono::steady_clock::now();
      unsigned long long last[3]{};
      unsigned long long last_frame = 0;
      uint64_t last_busy = 0;
      uint64_t last_wait = 0;
      while (running && app.RunFrame()) {
        @autoreleasepool {
          if (const auto now = std::chrono::steady_clock::now(); now >= next) {
            next = now + std::chrono::milliseconds(1000);
            const auto stats = app.GetGraphics().GetFrameStats();
            const double frames =
                stats.frame_count > last_frame ? stats.frame_count - last_frame : 1;
            last_frame = stats.frame_count;
            const int line = static_cast<int>(Setting(@"status_line"));
            if (line < 3) {
              NSString* text = [NSString stringWithFormat:@"%.0f FPS", stats.fps];
              if (line == 2) {
                text = [text stringByAppendingFormat:@"   แบต %.0f%%   %@",
                                                     UIDevice.currentDevice.batteryLevel * 100,
                                                     HeatInThai()];
              }
              controls.status = text;
              continue;
            }
            if (metal) {
              // Per frame: milliseconds the GPU works and milliseconds waited for it.
              const uint64_t busy = g_metal.busy_ns ? g_metal.busy_ns() : 0;
              const uint64_t wait = g_metal.wait_ns ? g_metal.wait_ns() : 0;
              uint64_t done = 0;
              uint64_t total = 0;
              NSString* shaders = @"";
              if (g_metal.prebuild && g_metal.prebuild(&done, &total)) {
                shaders = [NSString stringWithFormat:@"   shaders %llu/%llu", done, total];
              } else if (const uint64_t left = g_metal.backlog ? g_metal.backlog() : 0) {
                shaders = [NSString stringWithFormat:@"   shaders %llu", left];
              }
              controls.status = [NSString
                  stringWithFormat:@"[M]  %.1f FPS   gpu %.0fms wait %.0fms   %.0f MB   %@%@",
                                   stats.fps, (busy - last_busy) / frames / 1e6,
                                   (wait - last_wait) / frames / 1e6, MemoryMegabytes(), Heat(),
                                   shaders];
              last_busy = busy;
              last_wait = wait;
              continue;
            }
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
