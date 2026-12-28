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
  static uint64_t last_passes = 0;
  static uint64_t last_buffers = 0;
  auto& timing = xe::gpu::metal::gpu_timing;
  const uint64_t passes = timing.render_passes.load(std::memory_order_relaxed);
  const uint64_t buffers = timing.command_buffers.load(std::memory_order_relaxed);
  REXGPU_INFO("Metal: per frame, {:.0f} render passes, {:.1f} command buffers, signals {}",
              double(passes - last_passes) / frames, double(buffers - last_buffers) / frames,
              !timing.hold_all_signals.load() ? "early"
              : timing.block_polls.load()     ? "held, polls wait"
                                              : "held");
  // The lines that waited for GPU output, and the constants loaded from it.
  static uint64_t last_site_ns[std::size(timing.sites)];
  static uint64_t last_site_counts[std::size(timing.sites)];
  static uint64_t last_loads = 0;
  static uint64_t last_copies = 0;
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
  const uint64_t loads = timing.gpu_constant_loads.load(std::memory_order_relaxed);
  const uint64_t copies = timing.gpu_constant_copies.load(std::memory_order_relaxed);
  REXGPU_INFO("Metal: GPU constants {}, per frame {:.1f} loads and {:.1f} copies; reads waited:{}",
              timing.gpu_constants.load() ? "on" : "off", double(loads - last_loads) / frames,
              double(copies - last_copies) / frames, sites);
  // What the command processor thread built or waited for in the middle of frames, and what the
  // pipelines differ by.
  using Report = xe::gpu::metal::PipelineReport;
  Report& report = xe::gpu::metal::pipeline_report;
  static uint64_t last_wait_counts[4];
  static uint64_t last_wait_ticks[4];
  static uint64_t last_skipped = 0;
  Report::Wait* const waits[] = {&report.shader_builds, &report.shader_waits,
                                 &report.pipeline_builds, &report.pipeline_waits};
  static constexpr const char* kWaitNames[] = {"shader builds", "shader waits", "pipeline builds",
                                               "pipeline waits"};
  const double tick_ms = 1000.0 / double(xe::Clock::QueryHostTickFrequency());
  std::string stalls;
  for (size_t i = 0; i < std::size(waits); ++i) {
    const uint64_t count = waits[i]->count.load(std::memory_order_relaxed);
    const uint64_t ticks = waits[i]->ticks.load(std::memory_order_relaxed);
    const uint64_t longest = waits[i]->longest_ticks.exchange(0, std::memory_order_relaxed);
    stalls += fmt::format(" {} {} in {:.0f} ms (longest {:.0f}),", count - last_wait_counts[i],
                          kWaitNames[i], double(ticks - last_wait_ticks[i]) * tick_ms,
                          double(longest) * tick_ms);
    last_wait_counts[i] = count;
    last_wait_ticks[i] = ticks;
  }
  const uint64_t skipped = report.skipped_draws.load(std::memory_order_relaxed);
  REXGPU_INFO("Metal: draws stopped for{} skipped draws {}", stalls, skipped - last_skipped);
  auto& textures = xe::gpu::texture_check_report;
  static uint64_t last_textures[3];
  const uint64_t now_textures[3] = {textures.checked.load(std::memory_order_relaxed),
                                    textures.same.load(std::memory_order_relaxed),
                                    textures.same_used.load(std::memory_order_relaxed)};
  double texture_checks[3];
  for (size_t i = 0; i < 3; ++i) {
    texture_checks[i] = double(now_textures[i] - last_textures[i]) / frames;
    last_textures[i] = now_textures[i];
  }
  REXGPU_INFO("Metal: per frame, {:.1f} textures checked after a write, {:.1f} of them the same, "
              "{:.1f} in what they use", texture_checks[0], texture_checks[1], texture_checks[2]);
  last_skipped = skipped;
  // Why the command processor thread had nothing to do.
  static uint64_t last_guest_ticks[2][2];
  static uint64_t last_guest_counts[2][2];
  auto& guest = xe::gpu::guest_wait_report;
  std::string idle;
  for (size_t poll = 0; poll < 2; ++poll) {
    for (size_t held = 0; held < 2; ++held) {
      const uint64_t ticks = guest.ticks[poll][held].load(std::memory_order_relaxed);
      const uint64_t count = guest.count[poll][held].load(std::memory_order_relaxed);
      idle += fmt::format(" {}{} {:.1f} ms in {:.1f},", poll ? "poll" : "no commands",
                          held ? " with held signals" : "",
                          double(ticks - last_guest_ticks[poll][held]) * tick_ms / frames,
                          double(count - last_guest_counts[poll][held]) / frames);
      last_guest_ticks[poll][held] = ticks;
      last_guest_counts[poll][held] = count;
    }
  }
  static uint64_t last_passed = 0;
  const uint64_t passed = xe::gpu::flip_waits_passed.load(std::memory_order_relaxed);
  idle += fmt::format(" passed {:.1f} flip waits;", double(passed - last_passed) / frames);
  last_passed = passed;
  REXGPU_INFO("Metal: command thread idle per frame:{} last poll {:08X} info {:X}", idle,
              guest.poll_address.load(std::memory_order_relaxed),
              guest.poll_info.load(std::memory_order_relaxed));
  std::string parts;
  for (size_t i = 0; i < Report::kPartCount; ++i) {
    parts += fmt::format(" {} {},", Report::kPartNames[i],
                         report.without[i].load(std::memory_order_relaxed));
  }
  REXGPU_INFO("Metal: {} pipelines of {} shader pairs, {} without pixel shader, {} specialized now; "
              "left without:{}",
              report.pipelines.load(std::memory_order_relaxed),
              report.shader_pairs.load(std::memory_order_relaxed),
              report.depth_only.load(std::memory_order_relaxed),
              report.specialized.load(std::memory_order_relaxed), parts);
  last_loads = loads;
  last_copies = copies;
  last_passes = passes;
  last_buffers = buffers;
}

""" + place)
text = text.replace("#include <atomic>\n", "#include <atomic>\n#include <bit>\n", 1)
own = '#include "xenia/gpu/metal/metal_compile_activity.h"\n'
assert text.count(own) == 1
text = text.replace(own, own + '#include "xenia/gpu/metal/metal_pipeline_report.h"\n'
                               '#include "xenia/gpu/metal/metal_command_processor.h"\n'
                               '#include "xenia/gpu/texture_cache.h"\n'
                               '#include "xenia/ui/ios/gpu_lab/metal_pass_metrics.h"\n'
                               '#include "xenia/ui/metal/metal_picture_finish.h"\n')
# Every 20 seconds, the passes of a frame that take the GPU the longest.
start = '      xe::InitializeLogging("rexgpu-xenos-metal");\n'
assert text.count(start) == 1
text = text.replace(start, start + """      xe::gpu::metal::pass_metrics_log = [](const std::string& line) {
        REXGPU_INFO("Metal: timed frame: {}", line);
      };
      xe::gpu::metal::MetalCommandProcessor::SetSwapObserverFactory(
          &xe::gpu::metal::MetalPassMetrics::Make);
""")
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

// Whether the GPU passes constants shaders wrote on to the draws by itself.
extern "C" __attribute__((visibility("default"))) void RexMetalSetLateConstants(bool late) {
  xe::gpu::metal::gpu_timing.gpu_constants.store(late, std::memory_order_relaxed);
  xe::gpu::pass_flip_waits.store(late, std::memory_order_relaxed);
}

// How the picture is finished on its way to the screen, in the order of the fields.
extern "C" __attribute__((visibility("default"))) void RexMetalSetFinish(const float* values,
                                                                         int count) {
  if (count != 11) {
    return;
  }
  xe::ui::metal::SetPictureFinish({.sharpness = values[0],
                                   .saturation = values[1],
                                   .brightness = values[2],
                                   .contrast = values[3],
                                   .gamma = values[4],
                                   .warmth = values[5],
                                   .vignette = values[6],
                                   .grain = values[7],
                                   .filter = int(values[8]),
                                   .cubic = values[9] != 0.0f,
                                   .dither = values[10] != 0.0f});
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

# XeniOS asks the kernel for the title too.
import os
shim = os.path.join(os.path.dirname(path), "shim/xenia/kernel/kernel_state.h")
text = open(shim).read()
place = "  uint32_t GetIdleProcess() const { return 0; }\n"
assert text.count(place) == 1
open(shim, "w").write(
    text.replace(place, place + "  uint32_t title_id() const { return gpu_host()->TitleId(); }\n"))

# The presenter comes from the built library otherwise.
recompile = os.path.join(os.path.dirname(path), "recompile.py")
text = open(recompile).read()
place = 'if target == "xenia-ui-metal" and os.path.normpath(source) not in patched:'
assert text.count(place) == 1
open(recompile, "w").write(text.replace(
    place, place[:-1] + ' and not source.endswith("/metal_presenter.mm"):'))
