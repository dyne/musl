cmake_minimum_required(VERSION 3.22)
project(DyneMediaConsumers LANGUAGES C CXX)

include("${CMAKE_CURRENT_LIST_DIR}/../cmake/RequireStaticPIE.cmake")
dyne_require_static_pie()
set(CMAKE_POSITION_INDEPENDENT_CODE ON)
set(CMAKE_FIND_LIBRARY_SUFFIXES .a)

find_package(PkgConfig REQUIRED)
find_package(Python3 REQUIRED COMPONENTS Interpreter)
list(APPEND PKG_CONFIG_ARGN --dont-define-prefix --static)
find_package(lunasvg CONFIG REQUIRED)
pkg_check_modules(SVG REQUIRED IMPORTED_TARGET lunasvg)
pkg_check_modules(EXECINFO REQUIRED IMPORTED_TARGET execinfo)
pkg_check_modules(ALSA REQUIRED IMPORTED_TARGET alsa)
pkg_check_modules(FFMPEG REQUIRED IMPORTED_TARGET
  libavformat libavfilter libavdevice libavcodec libavutil libswresample libswscale)
pkg_check_modules(FREEJ REQUIRED IMPORTED_TARGET sdl3 sdl3-image slang fftw3 samplerate liblo
  ogg vorbis vorbisenc theora shout libpipewire-0.3 libtiff-4 libwebp)
find_library(FREI0R_BUNDLE frei0r-bundle-static REQUIRED)

add_executable(svg svg.cpp)
target_link_libraries(svg PRIVATE lunasvg::lunasvg)
add_executable(svg-pkgconfig svg.cpp)
target_link_libraries(svg-pkgconfig PRIVATE PkgConfig::SVG)
set(font "${CMAKE_CURRENT_BINARY_DIR}/smoke.ttf")
add_custom_command(OUTPUT "${font}"
  COMMAND "${Python3_EXECUTABLE}" "${CMAKE_CURRENT_SOURCE_DIR}/../sdl/make-font.py" "${font}"
  DEPENDS ../sdl/make-font.py VERBATIM)
add_custom_target(svg-font DEPENDS "${font}")
add_dependencies(svg svg-font)
add_dependencies(svg-pkgconfig svg-font)

add_executable(execinfo execinfo.cpp)
target_compile_options(execinfo PRIVATE -funwind-tables -fno-optimize-sibling-calls)
target_link_libraries(execinfo PRIVATE PkgConfig::EXECINFO)

add_executable(alsa alsa.c)
target_link_libraries(alsa PRIVATE PkgConfig::ALSA)

add_executable(ffmpeg-api ffmpeg.c)
target_link_libraries(ffmpeg-api PRIVATE PkgConfig::FFMPEG)
add_executable(freej-sdk freej-sdk.c)
set_target_properties(freej-sdk PROPERTIES LINKER_LANGUAGE CXX POSITION_INDEPENDENT_CODE OFF)
target_link_libraries(freej-sdk PRIVATE PkgConfig::FREEJ "${FREI0R_BUNDLE}")
if(ARCH STREQUAL "arm-linux-musleabihf")
  # Libatomic's fallback lock code has text relocations in a static PIE.
  set_property(TARGET ffmpeg-api PROPERTY POSITION_INDEPENDENT_CODE OFF)
endif()

enable_testing()
add_test(NAME svg COMMAND svg "${font}")
add_test(NAME svg-pkgconfig COMMAND svg-pkgconfig "${font}")
add_test(NAME execinfo COMMAND execinfo)
add_test(NAME alsa COMMAND alsa)
add_test(NAME freej-sdk COMMAND freej-sdk)
set_tests_properties(freej-sdk PROPERTIES
  ENVIRONMENT "PIPEWIRE_CONFIG_DIR=${TARGET_PREFIX}/share/pipewire")
add_test(NAME ffmpeg-api COMMAND ffmpeg-api)
add_test(NAME ffmpeg-cli COMMAND "${Python3_EXECUTABLE}" "${CMAKE_CURRENT_SOURCE_DIR}/ffmpeg-cli.py"
  "${TARGET_PREFIX}/bin/ffmpeg" "${TARGET_PREFIX}/bin/ffprobe")
if(ARCH STREQUAL "x86_64-linux-musl")
  pkg_check_modules(MOZJS REQUIRED IMPORTED_TARGET mozjs-161)
  add_executable(mozjs mozjs.cpp)
  target_compile_features(mozjs PRIVATE cxx_std_20)
  set_property(TARGET mozjs PROPERTY POSITION_INDEPENDENT_CODE OFF)
  target_link_libraries(mozjs PRIVATE PkgConfig::MOZJS)
  add_test(NAME mozjs COMMAND mozjs)
endif()
