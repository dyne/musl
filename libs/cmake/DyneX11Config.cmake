# CMake's FindX11 does not consistently export the static Xlib/XCB closure.
if(TARGET DyneX11::X11)
  return()
endif()
include(CMakeFindDependencyMacro)
find_dependency(Threads)
get_filename_component(_dyne_x11_prefix "${CMAKE_CURRENT_LIST_DIR}/../../.." ABSOLUTE)

function(_dyne_x11_import name archive)
  add_library(DyneX11::${name} STATIC IMPORTED)
  set_target_properties(DyneX11::${name} PROPERTIES
    IMPORTED_LOCATION "${_dyne_x11_prefix}/lib/lib${archive}.a"
    INTERFACE_INCLUDE_DIRECTORIES "${_dyne_x11_prefix}/include"
    INTERFACE_LINK_LIBRARIES "${ARGN}")
endfunction()

_dyne_x11_import(Xau Xau)
_dyne_x11_import(xcb xcb DyneX11::Xau Threads::Threads)
_dyne_x11_import(X11 X11 DyneX11::xcb Threads::Threads)
_dyne_x11_import(X11-xcb X11-xcb DyneX11::X11)
_dyne_x11_import(Xext Xext DyneX11::X11)
_dyne_x11_import(Xfixes Xfixes DyneX11::X11)
_dyne_x11_import(Xrender Xrender DyneX11::X11)
_dyne_x11_import(Xcursor Xcursor DyneX11::Xrender DyneX11::Xfixes)
_dyne_x11_import(Xi Xi DyneX11::Xext DyneX11::Xfixes)
_dyne_x11_import(Xrandr Xrandr DyneX11::Xext DyneX11::Xrender)
_dyne_x11_import(Xss Xss DyneX11::Xext)
_dyne_x11_import(Xtst Xtst DyneX11::Xi)
unset(_dyne_x11_prefix)
