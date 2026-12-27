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
  last_passes = passes;
  last_buffers = buffers;
}

""" + place)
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
