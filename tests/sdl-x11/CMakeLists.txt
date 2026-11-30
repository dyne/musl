cmake_minimum_required(VERSION 3.22)
project(DyneSDLX11Consumer LANGUAGES C)

set(CMAKE_FIND_LIBRARY_SUFFIXES .a)
include("../cmake/RequireStaticPIE.cmake")
dyne_require_static_pie()
set(CMAKE_POSITION_INDEPENDENT_CODE ON)

find_package(SDL3 CONFIG REQUIRED COMPONENTS SDL3-static)
add_executable(sdl-x11 main.c)
target_link_libraries(sdl-x11 PRIVATE SDL3::SDL3-static)

find_package(PkgConfig REQUIRED)
list(APPEND PKG_CONFIG_ARGN --static --dont-define-prefix)
pkg_check_modules(SDL_PC REQUIRED IMPORTED_TARGET sdl3)
add_executable(sdl-x11-pkgconfig main.c)
target_link_libraries(sdl-x11-pkgconfig PRIVATE PkgConfig::SDL_PC)

enable_testing()
foreach(consumer sdl-x11 sdl-x11-pkgconfig)
  add_test(NAME ${consumer} COMMAND ${consumer})
  set_tests_properties(${consumer} PROPERTIES TIMEOUT 20 RUN_SERIAL TRUE)
endforeach()
