# The iPhone app. Builds in one tree with the patched ReXGlue source, REXSDK_DIR.
#
# RISE_GAME_DIR names the folder with generated/default and src/rise_hooks.cpp. Without it the app
# holds no game. It then loads Frameworks/librise_game.dylib when somebody adds that library to
# their own copy, and otherwise tests signing, start-up, Vulkan and the touch controls.
cmake_minimum_required(VERSION 3.25)
project(rise LANGUAGES C CXX OBJCXX)

set(CMAKE_CXX_STANDARD 23)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
set(CMAKE_OBJCXX_STANDARD 23)
set(CMAKE_OBJCXX_STANDARD_REQUIRED ON)

set(REXSDK_DIR "" CACHE PATH "Patched ReXGlue 0.16.0 source tree")
set(RISE_GAME_DIR "" CACHE PATH "Folder with the generated game code, empty for the test app")
set(RISE_BUNDLE_ID "org.riserecomp.ios" CACHE STRING "Bundle identifier")

add_subdirectory("${REXSDK_DIR}" rexglue-sdk)

add_executable(
  rise MACOSX_BUNDLE main.mm launcher.mm phone_rumble.mm settings_panel.mm theme.mm
                     touch_controls.mm
)
target_link_libraries(rise PRIVATE rex::sdk SDL3::SDL3 "-framework Foundation" "-framework UIKit"
                                   "-framework QuartzCore" "-framework CoreGraphics"
                                   "-framework CoreHaptics" "-framework CoreImage"
                                   "-framework CoreMotion" "-framework GameController")
target_compile_options(rise PRIVATE $<$<COMPILE_LANGUAGE:OBJCXX>:-fobjc-arc>)
rexglue_apply_target_settings(rise)
rexglue_link_host_allocator(rise)

if (RISE_GAME_DIR)
  include("${RISE_GAME_DIR}/generated/default/sources.cmake")
  rexglue_recomp_options(recomp_options recomp_optimized)
  add_library(rise_game OBJECT ${GENERATED_SOURCES} "${RISE_GAME_DIR}/src/rise_hooks.cpp")
  target_include_directories(
    rise_game PRIVATE "${RISE_GAME_DIR}" "${RISE_GAME_DIR}/generated/default"
  )
  target_link_libraries(rise_game PRIVATE rex::sdk)
  rexglue_apply_target_settings(rise_game)
  target_precompile_headers(rise_game PRIVATE "${RISE_GAME_DIR}/generated/default/rise_pch.h")
  target_compile_options(rise_game PRIVATE ${recomp_options})
  target_link_libraries(rise PRIVATE rise_game)
else ()
  target_sources(rise PRIVATE stub_game.cpp)
  target_compile_definitions(rise PRIVATE RISE_STUB=1)
endif ()

set_target_properties(
  rise
  PROPERTIES MACOSX_BUNDLE_INFO_PLIST "${CMAKE_CURRENT_SOURCE_DIR}/Info.plist.in"
             MACOSX_BUNDLE_GUI_IDENTIFIER "${RISE_BUNDLE_ID}"
             BUILD_WITH_INSTALL_RPATH ON
             INSTALL_RPATH "@executable_path/Frameworks"
             ENABLE_EXPORTS ON
)

# The runtime loads its modules from the folder of librexbase, so everything goes into Frameworks.
set(modules rexbase rexppc rexkernel rexapp rexfilesystem rexapu rexhid rexui rexgpu rexxam rexxbdm
            rexgpu-xenos-vulkan rexapu-sdl3 rexhid-sdl3 rexui-sdl3 SDL3-shared
)
add_dependencies(rise ${modules})
set(frameworks "$<TARGET_BUNDLE_DIR:rise>/Frameworks")
add_custom_command(
  TARGET rise
  POST_BUILD
  COMMAND ${CMAKE_COMMAND} -E make_directory "${frameworks}"
  VERBATIM
)
foreach (module IN LISTS modules)
  add_custom_command(
    TARGET rise
    POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy "$<TARGET_FILE:${module}>"
            "${frameworks}/$<TARGET_SONAME_FILE_NAME:${module}>"
    VERBATIM
  )
endforeach ()
