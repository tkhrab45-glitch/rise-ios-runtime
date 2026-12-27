#!/usr/bin/env python3
"""Moves the Metal driver of AmazingSpidermaniOS from the ReXGlue 0.13.1 module interface to 0.16.0.
usage: port_0160.py <metal_driver.mm>"""
import re, sys
path = sys.argv[1]
text = open(path).read()
start = text.index("class MetalXenosProvider final")
end = text.index("\n};\n", start) + 4
text = text[:start] + """class MetalXenosProvider final : public rex::Module, public rex::IDriverModule {
 public:
  REX_MODULE_NAME("rexgpu-xenos-metal")
  REX_SERVES(::rex::IDriverModule)
  REX_NEEDS(::rex::gpu::IGraphicsSystem)

  std::span<const rex::DriverRegistration> GetDrivers() const override { return kDrivers; }
};
""" + text[end:]
text, count = re.subn(r"constexpr std::array<rex::InterfaceType, 1> kRequired = [^;]*;\n", "", text)
assert count == 1
# Where the command thread waited, per frame of the last report.
call = "    ReportThreadTime(seconds);\n"
assert text.count(call) == 1
text = text.replace(call, call + "    ReportWaits(frames);\n")
place = "void OnGuestOutputRefreshed() {"
assert text.count(place) == 1
text = text.replace(place, """void ReportWaits(uint32_t frames) {
  static constexpr const char* kNames[] = {"memexport", "query", "fence", "trace", "uniforms",
                                           "resolve", "upload", "scaled copy", "snapshot", "dump",
                                           "guest read"};
  static uint64_t last_ns[std::size(kNames)];
  static uint64_t last_counts[std::size(kNames)];
  static uint64_t last_passes = 0;
  static uint64_t last_buffers = 0;
  auto& timing = xe::gpu::metal::gpu_timing;
  std::string text;
  for (size_t i = 0; i < std::size(kNames); ++i) {
    const uint64_t ns = timing.reason_ns[i].load(std::memory_order_relaxed);
    const uint64_t count = timing.reason_counts[i].load(std::memory_order_relaxed);
    if (count != last_counts[i]) {
      text += fmt::format(" {} {:.1f} ms in {:.1f},", kNames[i],
                          double(ns - last_ns[i]) * 1e-6 / frames,
                          double(count - last_counts[i]) / frames);
    }
    last_ns[i] = ns;
    last_counts[i] = count;
  }
  const uint64_t passes = timing.render_passes.load(std::memory_order_relaxed);
  const uint64_t buffers = timing.command_buffers.load(std::memory_order_relaxed);
  REXGPU_INFO("Metal: per frame, waits:{} {:.0f} render passes, {:.1f} command buffers, signals {}",
              text, double(passes - last_passes) / frames, double(buffers - last_buffers) / frames,
              !timing.hold_all_signals.load() ? "early"
              : timing.block_polls.load()     ? "held, polls wait"
                                              : "held");
  // The lines that waited for GPU output, and the constants loaded from it.
  static uint64_t last_site_ns[std::size(timing.sites)];
  static uint64_t last_site_counts[std::size(timing.sites)];
  static uint64_t last_loads = 0;
  static uint64_t last_late = 0;
  std::string sites;
  for (size_t i = 0; i < std::size(timing.sites); ++i) {
    const uint64_t ns = timing.sites[i].ns.load(std::memory_order_relaxed);
    const uint64_t count = timing.sites[i].count.load(std::memory_order_relaxed);
    if (count != last_site_counts[i]) {
      sites += fmt::format(" line {} {:.1f} ms in {:.2f},", timing.sites[i].line.load(),
                           double(ns - last_site_ns[i]) * 1e-6 / frames,
                           double(count - last_site_counts[i]) / frames);
    }
    last_site_ns[i] = ns;
    last_site_counts[i] = count;
  }
  const uint64_t loads = timing.exported_loads.load(std::memory_order_relaxed);
  const uint64_t late = timing.late_loads.load(std::memory_order_relaxed);
  const auto& load = timing.last_load;
  const auto number = [&](size_t i) { return std::bit_cast<float>(load[i].load()); };
  REXGPU_INFO("Metal: late constants {}, per frame {:.2f} of {:.2f} loads; last c{} x{} at {:08X}: "
              "{:g} {:g} {:g} {:g}; reads waited:{}",
              timing.late_constants.load() ? "on" : "off", double(late - last_late) / frames,
              double(loads - last_loads) / frames, load[0].load() / 4, load[1].load(),
              load[2].load(), number(3), number(4), number(5), number(6), sites);
  last_loads = loads;
  last_late = late;
  last_passes = passes;
  last_buffers = buffers;
}

""" + place)
text = text.replace("#include <atomic>\n", "#include <atomic>\n#include <bit>\n", 1)
# The picture settings of the app.
def swap(old, new):
    global text
    assert text.count(old) == 1, old
    text = text.replace(old, new)
swap("DEFINE_bool(metal_prebuild_stored_pipelines, false,",
     "DECLARE_bool(metal_presenter_use_metalfx);\nDEFINE_bool(metal_prebuild_stored_pipelines, false,")
swap("std::atomic<bool> g_fill_display{false};\n", """std::atomic<bool> g_fill_display{false};

// Rows of the drawable, the way the guest picture is brought to that size, and the filter for
// jagged edges.
std::atomic<int> g_drawable_height{720};
int g_scaler = 0;
int g_antialiasing = 0;
float g_picture_size = 1.0f;
""")
swap("void AnswerDrawableAspectRatio(UIView* view) {\n", """CGFloat DrawableHeight(id, SEL) {
  return CGFloat(g_drawable_height.load(std::memory_order_relaxed));
}

void AnswerDrawableAspectRatio(UIView* view) {
  class_addMethod([view class], NSSelectorFromString(@"xeniaDrawableHeight"),
                  reinterpret_cast<IMP>(&DrawableHeight), "d@:");
""")
swap("  rex::Result<void> Initialize(rex::IDriverContext& context) override {\n", """  // UI thread.
  void SetPicture(int height, int scaler, int antialiasing, float size) {
    const bool resized = g_drawable_height.exchange(height, std::memory_order_relaxed) != height;
    g_scaler = scaler;
    g_antialiasing = antialiasing;
    g_picture_size = size;
#if TARGET_OS_IPHONE
    if (view_) {
      view_.transform = CGAffineTransformMakeScale(size, size);
      view_.superview.backgroundColor = UIColor.blackColor;
    }
#endif
    if (window_ && resized) {
      window_->RefreshSurfaceSize();
    }
    ApplyPicture();
  }

  rex::Result<void> Initialize(rex::IDriverContext& context) override {
""")
swap("        presenter->AddUIDrawerFromUIThread(&overlay_drawer_, 0);\n",
     "        presenter->AddUIDrawerFromUIThread(&overlay_drawer_, 0);\n        ApplyPicture();\n")
swap(" private:\n  void QueuePark() {\n", """ private:
  // UI thread. Does nothing before a title is attached, which calls it again.
  void ApplyPicture() {
    xe::ui::Presenter* presenter = graphics_system_ ? graphics_system_->presenter() : nullptr;
    if (!presenter) {
      return;
    }
    using PostEffect = xe::gpu::CommandProcessor::SwapPostEffect;
    graphics_system_->command_processor()->SetDesiredSwapPostEffect(
        g_antialiasing == 2   ? PostEffect::kFxaaExtreme
        : g_antialiasing == 1 ? PostEffect::kFxaa
                              : PostEffect::kNone);
    cvars::metal_presenter_use_metalfx = g_scaler == 3;
    using Config = xe::ui::Presenter::GuestOutputPaintConfig;
    Config config = presenter->GetGuestOutputPaintConfigFromUIThread();
    config.SetEffect(g_scaler == 1   ? Config::Effect::kCas
                     : g_scaler == 2 ? Config::Effect::kFsr
                                     : Config::Effect::kBilinear);
    presenter->SetGuestOutputPaintConfigFromUIThread(config);
  }

  void QueuePark() {
""")
swap("  last_passes = passes;\n", """  REXGPU_INFO("Metal: picture limit {}, height {}, scaler {}, antialiasing {}, anisotropic {}, "
              "size {:.0f}%; low power mode {}",
              cvars::framerate_limit, g_drawable_height.load(std::memory_order_relaxed), g_scaler,
              g_antialiasing, cvars::anisotropic_override, g_picture_size * 100.0f,
              NSProcessInfo.processInfo.lowPowerModeEnabled ? "on" : "off");
  last_passes = passes;
""")
# The numbers the app shows.
text += """
extern "C" __attribute__((visibility("default"))) uint64_t RexMetalGpuWaitNanoseconds() {
  return uint64_t(double(xe::gpu::metal::gpu_timing.wait_ticks.load(std::memory_order_relaxed)) *
                  1e9 / double(xe::Clock::QueryHostTickFrequency()));
}

extern "C" __attribute__((visibility("default"))) void RexMetalSetSync(bool early, bool block) {
  xe::gpu::metal::gpu_timing.hold_all_signals.store(!early, std::memory_order_relaxed);
  xe::gpu::metal::gpu_timing.block_polls.store(block, std::memory_order_relaxed);
}

// Whether constants a shader wrote may be those of the frame before.
extern "C" __attribute__((visibility("default"))) void RexMetalSetLateConstants(bool late) {
  xe::gpu::metal::gpu_timing.late_constants.store(late, std::memory_order_relaxed);
}

// UI thread only, before or after the title starts. A limit of 0 is the game's own rate.
extern "C" __attribute__((visibility("default"))) void RexMetalSetPicture(
    int frame_limit, int height, int scaler, int antialiasing, int anisotropic, float size) {
  cvars::framerate_limit = uint32_t(frame_limit);
  cvars::anisotropic_override = anisotropic;
  if (hosted::metal::MetalDriver* driver = hosted::metal::MetalDriver::Current()) {
    driver->SetPicture(height, scaler, antialiasing, size);
  }
}
"""
open(path, "w").write(text)

# XeniOS 2.4.7 asks the kernel for the title too.
import os
shim = os.path.join(os.path.dirname(path), "shim/xenia/kernel/kernel_state.h")
text = open(shim).read()
place = "  uint32_t GetIdleProcess() const { return 0; }\n"
assert text.count(place) == 1
open(shim, "w").write(
    text.replace(place, place + "  uint32_t title_id() const { return gpu_host()->TitleId(); }\n"))
