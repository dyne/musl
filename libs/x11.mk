XORGPROTO ?= xorgproto-2026.1
XTRANS ?= xtrans-1.6.0
XCBPROTO ?= xcb-proto-1.17.0
LIBXAU ?= libXau-1.0.12
LIBXCB ?= libxcb-1.17.0
LIBX11 ?= libX11-1.8.14
LIBXEXT ?= libXext-1.3.7
LIBXFIXES ?= libXfixes-6.0.2
LIBXRENDER ?= libXrender-0.9.13
LIBXCURSOR ?= libXcursor-1.2.3
LIBXI ?= libXi-1.8.4
LIBXRANDR ?= libXrandr-1.5.5
LIBXSS ?= libXScrnSaver-1.2.5
LIBXTST ?= libXtst-1.2.5

X11_PACKAGES := $(XORGPROTO) $(XTRANS) $(XCBPROTO) $(LIBXAU) $(LIBXCB) $(LIBX11) \
	$(LIBXEXT) $(LIBXFIXES) $(LIBXRENDER) $(LIBXCURSOR) $(LIBXI) $(LIBXRANDR) $(LIBXSS) $(LIBXTST)
PACKAGES += $(X11_PACKAGES)
ARCHIVES += $(addsuffix .tar.xz,$(X11_PACKAGES))

SDL_X11_PATCHES := $(sort $(wildcard patches/$(SDL)/static-x11.patch))
X11_RECIPE_INPUTS := x11.mk $(SDL_X11_PATCHES)
SDL_X11_FLAGS := -DSDL_X11=ON -DSDL_X11_SHARED=OFF
SDL_X11_CONFIG = "$(B)/$(SDL)/build/include-config-release/build_config/SDL_build_config.h"
SDL_X11_CHECK = set -e; for feature in X11 X11_XCURSOR X11_XFIXES X11_XINPUT2 X11_XRANDR X11_XSCRNSAVER X11_XTEST; do \
	grep -Fx "\#define SDL_VIDEO_DRIVER_$$feature 1" $(SDL_X11_CONFIG); done

XORG_STATIC := --disable-shared --enable-static --with-pic
XCB_EXTENSIONS := composite damage dbe dpms dri2 dri3 glx present randr record render \
	resource screensaver shape shm sync xfixes xfree86-dri xinerama xinput xkb xtest xv xvmc

# Each installation owns its headers, archive, metadata and license notices.
# $(1) is the output group, $(2) is the source package, $(3) is the output
# list relative to the target prefix, $(4) is the prerequisite package groups,
# $(5) is the configure arguments, $(6) is the install arguments and $(7)
# overrides the primary license file name.
define xorg_install
$(1)_OUTPUTS := $$(addprefix $$(T)/,$(3)) $$(T)/share/licenses/$(2)/$(or $(7),COPYING)
$$($(1)_OUTPUTS) &: $$(B)/$(2)/.extracted $$(foreach package,$(4),$$($$(package)_OUTPUTS))
	cd "$$(B)/$(2)" && $$(AUTOCONF_ENV) CFLAGS="$$(CFLAGS) -fPIC" \
		./configure --prefix="$$(T)" --build=x86_64-linux-musl --host=$$(ARCH) $(5)
	$$(CACHE_ENV) $$(MAKE) -C "$$(B)/$(2)" -j$$(JOBS)
	$$(CACHE_ENV) $$(MAKE) -C "$$(B)/$(2)" install $(6)
	mkdir -p "$$(T)/share/licenses/$(2)"
	cp "$$(B)/$(2)"/COPYING* "$$(T)/share/licenses/$(2)/"
endef

$(eval $(call xorg_install,XORGPROTO,$(XORGPROTO),include/X11/Xproto.h share/pkgconfig/xproto.pc,,,,COPYING-x11proto))
$(eval $(call xorg_install,XTRANS,$(XTRANS),include/X11/Xtrans/Xtrans.h share/pkgconfig/xtrans.pc,,,))
$(eval $(call xorg_install,XCBPROTO,$(XCBPROTO),share/pkgconfig/xcb-proto.pc share/xcb/xproto.xml,,PYTHON=python3,))
$(eval $(call xorg_install,LIBXAU,$(LIBXAU),lib/libXau.a lib/pkgconfig/xau.pc include/X11/Xauth.h,XORGPROTO,$(XORG_STATIC),))
$(eval $(call xorg_install,LIBXCB,$(LIBXCB),lib/libxcb.a lib/pkgconfig/xcb.pc include/xcb/xcb.h,LIBXAU XCBPROTO,$(XORG_STATIC) $(addprefix --disable-,$(XCB_EXTENSIONS)) PYTHON=python3,))
# Compile the usual runtime fallback while staging the data inside the SDK.
X11_INSTALL_DATA := X11_DATADIR="$$(T)/share/X11" x11datadir="$$(T)/share/X11" \
	X11_LOCALEDATADIR="$$(T)/share/X11/locale"
# makekeys runs on the build host, including when both tuples are x86-64.
X11_BUILD_TOOLS := CC_FOR_BUILD="$$(BUILD_CC)" CFLAGS_FOR_BUILD=" $$(BUILD_CFLAGS)" \
	CPPFLAGS_FOR_BUILD=" " LDFLAGS_FOR_BUILD=" "
$(eval $(call xorg_install,LIBX11,$(LIBX11),lib/libX11.a lib/libX11-xcb.a lib/pkgconfig/x11.pc lib/pkgconfig/x11-xcb.pc include/X11/Xlib.h share/X11/locale/locale.dir share/X11/locale/compose.dir share/X11/locale/locale.alias share/X11/locale/en_US.UTF-8/Compose share/X11/locale/en_US.UTF-8/XLC_LOCALE,LIBXCB XTRANS,$(XORG_STATIC) $(X11_BUILD_TOOLS) --disable-loadable-i18n --disable-loadable-xcursor --enable-xlocaledir --disable-specs --without-xmlto --datadir=/usr/share --with-locale-lib-dir=/usr/lib/X11/locale,$(X11_INSTALL_DATA)))
$(eval $(call xorg_install,LIBXEXT,$(LIBXEXT),lib/libXext.a lib/pkgconfig/xext.pc include/X11/extensions/Xext.h,LIBX11,$(XORG_STATIC),))
$(eval $(call xorg_install,LIBXFIXES,$(LIBXFIXES),lib/libXfixes.a lib/pkgconfig/xfixes.pc include/X11/extensions/Xfixes.h,LIBX11,$(XORG_STATIC),))
$(eval $(call xorg_install,LIBXRENDER,$(LIBXRENDER),lib/libXrender.a lib/pkgconfig/xrender.pc include/X11/extensions/Xrender.h,LIBX11,$(XORG_STATIC),))
$(eval $(call xorg_install,LIBXCURSOR,$(LIBXCURSOR),lib/libXcursor.a lib/pkgconfig/xcursor.pc include/X11/Xcursor/Xcursor.h,LIBXFIXES LIBXRENDER,$(XORG_STATIC) --with-icondir=/usr/share/icons,))
$(eval $(call xorg_install,LIBXI,$(LIBXI),lib/libXi.a lib/pkgconfig/xi.pc include/X11/extensions/XInput2.h,LIBXEXT LIBXFIXES,$(XORG_STATIC),))
$(eval $(call xorg_install,LIBXRANDR,$(LIBXRANDR),lib/libXrandr.a lib/pkgconfig/xrandr.pc include/X11/extensions/Xrandr.h,LIBXEXT LIBXRENDER,$(XORG_STATIC),))
$(eval $(call xorg_install,LIBXSS,$(LIBXSS),lib/libXss.a lib/pkgconfig/xscrnsaver.pc include/X11/extensions/scrnsaver.h,LIBXEXT,$(XORG_STATIC),))
$(eval $(call xorg_install,LIBXTST,$(LIBXTST),lib/libXtst.a lib/pkgconfig/xtst.pc include/X11/extensions/XTest.h,LIBXI,$(XORG_STATIC),))

X11_CONFIG := $(T)/lib/cmake/DyneX11/DyneX11Config.cmake
$(X11_CONFIG): cmake/DyneX11Config.cmake $(B)/config
	install -Dm644 "$<" "$@"

$(B)/$(SDL)/.static-x11-patched: $(B)/$(SDL)/.extracted
	patch -d "$(B)/$(SDL)" -p1 < "$(SDL_X11_PATCHES)"
	touch "$@"

SDL_X11_INPUTS := $(B)/$(SDL)/.static-x11-patched $(X11_CONFIG) \
	$(LIBXCURSOR_OUTPUTS) $(LIBXRANDR_OUTPUTS) $(LIBXSS_OUTPUTS) $(LIBXTST_OUTPUTS)
OUTPUTS += $(X11_CONFIG) $(foreach package,XORGPROTO XTRANS XCBPROTO LIBXAU LIBXCB LIBX11 \
	LIBXEXT LIBXFIXES LIBXRENDER LIBXCURSOR LIBXI LIBXRANDR LIBXSS LIBXTST,$($(package)_OUTPUTS))
