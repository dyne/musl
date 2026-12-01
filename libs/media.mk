PIXMAN ?= pixman-0.46.4
LIBPNG ?= libpng-1.6.59
LIBXML2 ?= libxml2-2.15.4
FONTCONFIG ?= fontconfig-2.18.4
FRIBIDI ?= fribidi-1.0.18
CAIRO ?= cairo-1.18.6
PANGO ?= pango-1.58.2
LUNASVG ?= lunasvg-3.5.0
PLUTOVG ?= plutovg-1.3.3
ALSA ?= alsa-lib-1.2.16.1

LUNASVG_PATCHES := $(sort $(wildcard patches/$(LUNASVG)/*.patch))
MEDIA_INPUTS := $(sort $(wildcard execinfo/*))
LIBRARY_PATCHES += $(LUNASVG_PATCHES)

MEDIA_PACKAGES := $(PIXMAN) $(LIBPNG) $(LIBXML2) $(FONTCONFIG) $(FRIBIDI) $(CAIRO) $(PANGO) $(LUNASVG) $(PLUTOVG) $(ALSA)
MEDIA_ARCHIVES := $(addsuffix .tar.xz,$(filter-out $(LIBPNG) $(LUNASVG) $(PLUTOVG) $(ALSA),$(MEDIA_PACKAGES))) \
	$(addsuffix .tar.gz,$(LIBPNG) $(LUNASVG) $(PLUTOVG)) $(ALSA).tar.bz2
PACKAGES += $(MEDIA_PACKAGES)
ARCHIVES += $(MEDIA_ARCHIVES)

EXECINFO_OUTPUTS := $(T)/lib/libexecinfo.a $(T)/include/execinfo.h $(T)/lib/pkgconfig/execinfo.pc
PIXMAN_OUTPUTS := $(T)/lib/libpixman-1.a $(T)/include/pixman-1/pixman.h $(T)/lib/pkgconfig/pixman-1.pc
LIBPNG_OUTPUTS := $(T)/lib/libpng16.a $(T)/include/png.h $(T)/lib/pkgconfig/libpng.pc
LIBXML2_OUTPUTS := $(T)/lib/libxml2.a $(T)/include/libxml2/libxml/parser.h $(T)/lib/pkgconfig/libxml-2.0.pc
FONTCONFIG_OUTPUTS := $(T)/lib/libfontconfig.a $(T)/include/fontconfig/fontconfig.h \
	$(T)/lib/pkgconfig/fontconfig.pc $(T)/etc/fonts/fonts.conf
FRIBIDI_OUTPUTS := $(T)/lib/libfribidi.a $(T)/include/fribidi/fribidi.h $(T)/lib/pkgconfig/fribidi.pc
CAIRO_OUTPUTS := $(addprefix $(T)/lib/lib,$(addsuffix .a,cairo cairo-gobject)) \
	$(addprefix $(T)/include/cairo/,cairo.h cairo-gobject.h) \
	$(addprefix $(T)/lib/pkgconfig/,$(addsuffix .pc,cairo cairo-gobject cairo-png))
PANGO_OUTPUTS := $(addprefix $(T)/lib/lib,$(addsuffix -1.0.a,pango pangocairo pangoft2)) \
	$(addprefix $(T)/include/pango-1.0/pango/,pango.h pangocairo.h pangoft2.h) \
	$(addprefix $(T)/lib/pkgconfig/,$(addsuffix .pc,pango pangocairo pangoft2))
PLUTOVG_OUTPUTS := $(T)/lib/libplutovg.a $(T)/include/plutovg/plutovg.h \
	$(T)/lib/pkgconfig/plutovg.pc $(T)/lib/cmake/plutovg/plutovgConfig.cmake
LUNASVG_OUTPUTS := $(T)/lib/liblunasvg.a $(T)/include/lunasvg/lunasvg.h \
	$(T)/lib/pkgconfig/lunasvg.pc $(T)/lib/cmake/lunasvg/lunasvgConfig.cmake
ALSA_OUTPUTS := $(T)/lib/libasound.a $(T)/include/alsa/asoundlib.h \
	$(T)/lib/pkgconfig/alsa.pc $(T)/share/alsa/alsa.conf
MEDIA_OUTPUTS := $(EXECINFO_OUTPUTS) $(PIXMAN_OUTPUTS) $(LIBPNG_OUTPUTS) $(LIBXML2_OUTPUTS) \
	$(FONTCONFIG_OUTPUTS) $(FRIBIDI_OUTPUTS) $(CAIRO_OUTPUTS) $(PANGO_OUTPUTS) \
	$(PLUTOVG_OUTPUTS) $(LUNASVG_OUTPUTS) $(ALSA_OUTPUTS)
OUTPUTS += $(MEDIA_OUTPUTS)

MEDIA_CROSS := $(B)/media-cross.ini

$(MEDIA_CROSS): $(B)/config
	{ printf '%s\n' '[binaries]' \
		"c = [$(MESON_LAUNCHER)'$(TOOLCHAIN)/bin/$(ARCH)-gcc']" \
		"cpp = [$(MESON_LAUNCHER)'$(TOOLCHAIN)/bin/$(ARCH)-g++']" \
		"ar = '$(AR)'" "strip = '$(TOOLCHAIN)/bin/$(ARCH)-strip'" "pkg-config = 'pkg-config'"; \
	  printf '%s\n' '[host_machine]' "system = 'linux'" "endian = 'little'" \
		"cpu_family = '$(TARGET_CPU)'" "cpu = '$(TARGET_CPU)'"; \
	  printf '%s\n' '[properties]' 'needs_exe_wrapper = true' "pkg_config_libdir = '$(PKG_CONFIG_LIBDIR)'"; \
	} > "$@"

MEDIA_ENV = $(CACHE_ENV) env CFLAGS="$(MESON_CFLAGS)" CXXFLAGS="$(MESON_CXXFLAGS)" LDFLAGS="$(LDFLAGS) -L$(T)/lib"
media-setup = meson setup "$(B)/$(1)/build" "$(B)/$(1)" --cross-file "$(MEDIA_CROSS)" \
	--prefix "$(T)" --libdir lib --buildtype release --default-library static --wrap-mode nodownload \
	-Db_staticpic=true -Dpkgconfig.relocatable=true
media-ordinary-setup = $(call media-setup,$(1)) -Doptimization=$(MESON_OPTIMIZATION)

define media-install
$(CACHE_ENV) meson compile -C "$(B)/$(1)/build" -j $(JOBS)
$(CACHE_ENV) meson install -C "$(B)/$(1)/build" --no-rebuild
endef

$(EXECINFO_OUTPUTS) &: $(B)/config $(MEDIA_INPUTS)
	mkdir -p "$(B)/execinfo" "$(T)/lib"
	$(AUTOCONF_ENV) $(CC) $(CFLAGS) -fPIC -funwind-tables -c execinfo/execinfo.c -o "$(B)/execinfo/execinfo.o"
	$(AR) rcs "$(T)/lib/libexecinfo.a" "$(B)/execinfo/execinfo.o"
	install -Dm644 execinfo/execinfo.h "$(T)/include/execinfo.h"
	install -Dm644 execinfo/execinfo.pc "$(T)/lib/pkgconfig/execinfo.pc"

$(PIXMAN_OUTPUTS) &: $(B)/$(PIXMAN)/.extracted $(MEDIA_CROSS)
	$(MEDIA_ENV) $(call media-ordinary-setup,$(PIXMAN)) -Dtests=disabled -Ddemos=disabled -Dgtk=disabled -Dlibpng=disabled
	$(call media-install,$(PIXMAN))
	install -Dm644 "$(B)/$(PIXMAN)/COPYING" "$(T)/share/licenses/pixman/COPYING"

$(LIBPNG_OUTPUTS) &: $(B)/$(LIBPNG)/.extracted $(T)/lib/libz.a
	$(CMAKE_CONFIGURE) -S "$(B)/$(LIBPNG)" -B "$(B)/$(LIBPNG)/build" $(CMAKE_FLAGS) \
		-DCMAKE_INSTALL_LIBDIR=lib -DCMAKE_POSITION_INDEPENDENT_CODE=ON -DZLIB_ROOT="$(T)" \
		-DPNG_SHARED=OFF -DPNG_STATIC=ON -DPNG_TESTS=OFF -DPNG_TOOLS=OFF
	$(CACHE_ENV) cmake --build "$(B)/$(LIBPNG)/build" --parallel $(JOBS)
	$(CACHE_ENV) cmake --install "$(B)/$(LIBPNG)/build"
	install -Dm644 "$(B)/$(LIBPNG)/LICENSE" "$(T)/share/licenses/libpng/LICENSE"

$(LIBXML2_OUTPUTS) &: $(B)/$(LIBXML2)/.extracted
	$(CMAKE_CONFIGURE) -S "$(B)/$(LIBXML2)" -B "$(B)/$(LIBXML2)/build" $(CMAKE_FLAGS) \
		-DCMAKE_INSTALL_LIBDIR=lib -DCMAKE_POSITION_INDEPENDENT_CODE=ON -DBUILD_SHARED_LIBS=OFF \
		-DLIBXML2_WITH_PROGRAMS=OFF -DLIBXML2_WITH_TESTS=OFF -DLIBXML2_WITH_MODULES=OFF
	$(CACHE_ENV) cmake --build "$(B)/$(LIBXML2)/build" --parallel $(JOBS)
	$(CACHE_ENV) cmake --install "$(B)/$(LIBXML2)/build"
	install -Dm644 "$(B)/$(LIBXML2)/Copyright" "$(T)/share/licenses/libxml2/Copyright"

$(FONTCONFIG_OUTPUTS) &: $(B)/$(FONTCONFIG)/.extracted $(MEDIA_CROSS) $(FREETYPE_OUTPUTS) $(LIBXML2_OUTPUTS)
	$(MEDIA_ENV) $(call media-ordinary-setup,$(FONTCONFIG)) \
		-Dxml-backend=libxml2 -Dcache-build=disabled -Ddoc=disabled -Dnls=disabled -Dtests=disabled -Dtools=disabled \
		-Dbaseconfig-dir=/etc/fonts -Dtemplate-dir=/etc/fonts/conf.avail -Dcache-dir=/var/cache/fontconfig
	$(CACHE_ENV) meson compile -C "$(B)/$(FONTCONFIG)/build" -j $(JOBS)
	$(CACHE_ENV) meson install -C "$(B)/$(FONTCONFIG)/build" --no-rebuild --destdir "$(B)/$(FONTCONFIG)/stage"
	mkdir -p "$(T)/etc"
	cp -a "$(B)/$(FONTCONFIG)/stage$(T)/." "$(T)/"
	cp -a "$(B)/$(FONTCONFIG)/stage/etc/fonts" "$(T)/etc/"
	install -Dm644 "$(B)/$(FONTCONFIG)/COPYING" "$(T)/share/licenses/fontconfig/COPYING"

$(FRIBIDI_OUTPUTS) &: $(B)/$(FRIBIDI)/.extracted $(MEDIA_CROSS)
	$(MEDIA_ENV) $(call media-ordinary-setup,$(FRIBIDI)) -Dbin=false -Ddocs=false -Dtests=false
	$(call media-install,$(FRIBIDI))
	install -Dm644 "$(B)/$(FRIBIDI)/COPYING" "$(T)/share/licenses/fribidi/COPYING"

$(CAIRO_OUTPUTS) &: $(B)/$(CAIRO)/.extracted $(MEDIA_CROSS) $(PIXMAN_OUTPUTS) $(LIBPNG_OUTPUTS) \
	$(FONTCONFIG_OUTPUTS) $(FREETYPE_OUTPUTS) $(GLIB_OUTPUTS) $(T)/lib/libz.a
	$(MEDIA_ENV) $(call media-ordinary-setup,$(CAIRO)) \
		-Dpng=enabled -Dglib=enabled -Dfontconfig=enabled -Dfreetype=enabled -Dzlib=enabled \
		-Dxlib=disabled -Dxcb=disabled -Dxlib-xcb=disabled -Dgtk2-utils=disabled \
		-Dlzo=disabled -Dspectre=disabled -Dtests=disabled
	$(call media-install,$(CAIRO))
	install -dm755 "$(T)/share/licenses/cairo"
	install -m644 "$(B)/$(CAIRO)"/COPYING* "$(T)/share/licenses/cairo/"

# Pango's tools link statically while the unprepared sysroot still contains libatomic.so.
$(PANGO_OUTPUTS) &: $(B)/$(PANGO)/.extracted $(MEDIA_CROSS) $(CAIRO_OUTPUTS) $(FONTCONFIG_OUTPUTS) \
	$(FREETYPE_OUTPUTS) $(FRIBIDI_OUTPUTS) $(HARFBUZZ_OUTPUTS) $(GLIB_OUTPUTS)
	$(MEDIA_ENV) $(call media-ordinary-setup,$(PANGO)) \
		-Dprefer_static=true -Dcairo=enabled -Dfontconfig=enabled -Dfreetype=enabled -Dlibthai=disabled -Dxft=disabled \
		-Dintrospection=disabled -Dbuild-testsuite=false -Dbuild-examples=false
	$(call media-install,$(PANGO))
	install -Dm644 "$(B)/$(PANGO)/COPYING" "$(T)/share/licenses/pango/COPYING"

$(PLUTOVG_OUTPUTS) &: $(B)/$(PLUTOVG)/.extracted
	$(CMAKE_CONFIGURE) -S "$(B)/$(PLUTOVG)" -B "$(B)/$(PLUTOVG)/build" $(CMAKE_FLAGS) \
		-DCMAKE_INSTALL_LIBDIR=lib -DBUILD_SHARED_LIBS=OFF -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
		-DPLUTOVG_BUILD_EXAMPLES=OFF
	$(CACHE_ENV) cmake --build "$(B)/$(PLUTOVG)/build" --parallel $(JOBS)
	$(CACHE_ENV) cmake --install "$(B)/$(PLUTOVG)/build"
	install -dm755 "$(T)/share/licenses/plutovg"
	install -m644 "$(B)/$(PLUTOVG)/LICENSE" "$(B)/$(PLUTOVG)/source/FTL.TXT" \
		"$(B)/$(PLUTOVG)"/source/plutovg-stb-*.h "$(T)/share/licenses/plutovg/"

$(B)/$(LUNASVG)/.patched: $(B)/$(LUNASVG)/.extracted $(LUNASVG_PATCHES)
	@set -e; for source_patch in $(LUNASVG_PATCHES); do \
		patch --fuzz=0 -d "$(B)/$(LUNASVG)" -p1 < "$$source_patch"; \
	done
	touch "$@"

$(LUNASVG_OUTPUTS) &: $(B)/$(LUNASVG)/.patched $(PLUTOVG_OUTPUTS)
	$(CMAKE_CONFIGURE) -S "$(B)/$(LUNASVG)" -B "$(B)/$(LUNASVG)/build" $(CMAKE_FLAGS) \
		-DCMAKE_INSTALL_LIBDIR=lib -DBUILD_SHARED_LIBS=OFF -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
		-DLUNASVG_BUILD_EXAMPLES=OFF -DUSE_SYSTEM_PLUTOVG=ON \
		-DLUNASVG_DISABLE_EXTERNAL_RESOURCES=ON
	$(CACHE_ENV) cmake --build "$(B)/$(LUNASVG)/build" --parallel $(JOBS)
	$(CACHE_ENV) cmake --install "$(B)/$(LUNASVG)/build"
	install -Dm644 "$(B)/$(LUNASVG)/LICENSE" "$(T)/share/licenses/lunasvg/LICENSE"

$(ALSA_OUTPUTS) &: $(B)/$(ALSA)/.extracted
	cd "$(B)/$(ALSA)" && $(AUTOCONF_ENV) CFLAGS="$(CFLAGS) -fPIC" \
		./configure --prefix="$(T)" --build=x86_64-linux-musl --host=$(ARCH) \
		--disable-shared --enable-static --without-versioned --without-libdl \
		--disable-python --disable-aload --with-configdir=/usr/share/alsa
	$(CACHE_ENV) $(MAKE) -C "$(B)/$(ALSA)" -j$(JOBS)
	$(CACHE_ENV) $(MAKE) -C "$(B)/$(ALSA)" install DESTDIR="$(B)/$(ALSA)/stage"
	cp -a "$(B)/$(ALSA)/stage$(T)/." "$(T)/"
	mkdir -p "$(T)/share"
	cp -a "$(B)/$(ALSA)/stage/usr/share/alsa" "$(T)/share/"
	sed -i 's|^prefix=.*|prefix=$${pcfiledir}/../..|' "$(T)/lib/pkgconfig/alsa.pc"
	install -Dm644 "$(B)/$(ALSA)/COPYING" "$(T)/share/licenses/alsa-lib/COPYING"
