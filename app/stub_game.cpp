// Stands in for the recompiled game in the test app.
#include <rex/kernel/recompiled_module.h>

rex::kernel::RecompiledModule& GetRecompiledModule() {
  static rex::kernel::RecompiledModule module("rise", rex::ppc::PPCImage{});
  return module;
}
