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
# The numbers the app shows.
text += """
extern "C" __attribute__((visibility("default"))) uint64_t RexMetalGpuWaitNanoseconds() {
  return uint64_t(double(xe::gpu::metal::gpu_timing.wait_ticks.load(std::memory_order_relaxed)) *
                  1e9 / double(xe::Clock::QueryHostTickFrequency()));
}
"""
open(path, "w").write(text)
