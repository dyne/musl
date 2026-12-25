# Target-local source/build directories prevent cross-target cache contamination.
.DEFAULT_GOAL := all
R := $(abspath ..)
ARCH ?= x86_64-linux-musl
SDL_PROFILE ?= static-x11
ifneq ($(SDL_PROFILE),headless)
ifneq ($(SDL_PROFILE),static-x11)
$(error SDL_PROFILE must be headless or static-x11)
endif
endif
PREFIX ?= $(R)/dyne/$(ARCH)
T := $(abspath $(PREFIX))
BUILD_ROOT ?= $(R)/build/libs
B := $(BUILD_ROOT)/$(ARCH)
SOURCE_CACHE ?= $(R)/.cache/sources
SOURCE_URLS ?= $(R)/sources.urls
CHECKSUMS ?= $(R)/sources.sha256
TOOLCHAIN ?= $(R)/dyne/gcc-musl
ifneq ($(filter / $(R) $(R)/dyne $(abspath $(TOOLCHAIN)),$(T)),)
$(error PREFIX must be a dedicated target library directory)
endif
JOBS ?= $(shell nproc)
CCACHE_LAUNCHER ?= $(shell command -v ccache 2>/dev/null)
CC := $(CCACHE_LAUNCHER) $(TOOLCHAIN)/bin/$(ARCH)-gcc --static
CXX := $(CCACHE_LAUNCHER) $(TOOLCHAIN)/bin/$(ARCH)-g++ --static
AR := $(TOOLCHAIN)/bin/$(ARCH)-ar
RANLIB := $(TOOLCHAIN)/bin/$(ARCH)-ranlib
TARGET_CPU_FLAGS ?= $(if $(filter x86_64-linux-musl,$(ARCH)),-march=x86-64 -mtune=generic)
TARGET_OPT_FLAGS ?= -O2
TARGET_COMMON_FLAGS = -g0 $(TARGET_CPU_FLAGS) -fstack-protector-all -D_FORTIFY_SOURCE=2 -fno-strict-overflow
USER_CFLAGS := $(filter-out undefined default,$(origin CFLAGS))
USER_CXXFLAGS := $(filter-out undefined default,$(origin CXXFLAGS))
CFLAGS ?= $(TARGET_OPT_FLAGS) $(TARGET_COMMON_FLAGS)
CXXFLAGS ?= $(CFLAGS)
LDFLAGS ?= -static
BUILD_CC ?= cc
BUILD_CFLAGS ?= -O2

# Configure each package explicitly. In particular, command-line flags must
# not override its generated Makefiles or propagate into build-host generators.
MAKEOVERRIDES :=
unexport CFLAGS CXXFLAGS LDFLAGS

# Release-optimised codecs use their own optimisation defaults unless the
# caller supplied full flags. Ordinary Meson packages specify -O2 only once.
UPSTREAM_CFLAGS = $(if $(USER_CFLAGS),$(CFLAGS),$(TARGET_COMMON_FLAGS))
UPSTREAM_CXXFLAGS = $(if $(or $(USER_CXXFLAGS),$(USER_CFLAGS)),$(CXXFLAGS),$(TARGET_COMMON_FLAGS))
MESON_OPTIMIZATION = $(if $(and $(filter -O2,$(lastword $(filter -O%,$(CFLAGS)))),$(filter -O2,$(lastword $(filter -O%,$(CXXFLAGS))))),2,plain)
MESON_CFLAGS = $(if $(filter plain,$(MESON_OPTIMIZATION)),$(CFLAGS),$(filter-out -O%,$(CFLAGS)))
MESON_CXXFLAGS = $(if $(filter plain,$(MESON_OPTIMIZATION)),$(CXXFLAGS),$(filter-out -O%,$(CXXFLAGS)))
CMAKE_POLICY_CFLAGS = $(CFLAGS)
CMAKE_POLICY_CXXFLAGS = $(CXXFLAGS)
GMP_CPU_CONFIG = $(if $(filter x86_64-linux-musl,$(ARCH)),--enable-fat)
export PKG_CONFIG_LIBDIR := $(T)/lib/pkgconfig:$(T)/share/pkgconfig
export PKG_CONFIG_PATH :=
export PKG_CONFIG_SYSROOT_DIR :=

LIBSSL ?= libressl-4.4.0
ZLIB ?= zlib-ng-2.3.3
CURL ?= curl-8.23.0
SSH2 ?= libssh2-1.11.1
CCACHE ?= ccache-4.14.2
NCURSES ?= ncurses-6.6
READLINE ?= readline-8.3
KYOTOCAB ?= kyotocabinet-1.2.80
BOOST ?= boost-1.92.0
SQLITE ?= sqlite-autoconf-3540100
ZMQ ?= zeromq-4.3.5
GMP ?= gmp-6.3.0
NETTLE ?= nettle-3.10.2
GNUTLS ?= gnutls-3.8.13
SODIUM ?= libsodium-1.0.22
SDL ?= SDL3-3.4.20
SDLIMAGE ?= SDL3_image-3.4.8
SDLTTF ?= SDL3_ttf-3.2.2
FREETYPE ?= freetype-2.15.0
HARFBUZZ ?= harfbuzz-15.0.0
IMGUI ?= imgui-1.93.0
LIBFFI ?= libffi-3.8.1
PCRE2 ?= pcre2-10.49
GLIB ?= glib-2.90.1
LIBUUID ?= util-linux-2.42.4
LIBMAGIC ?= file-5.48
BOOST_VERSION := $(patsubst boost-%,%,$(BOOST))
ZMQ_PATCHES := $(sort $(wildcard patches/$(ZMQ)/*.patch))
HARFBUZZ_PATCHES := $(sort $(wildcard patches/$(HARFBUZZ)/*.patch))
READLINE_PATCHES := $(sort $(wildcard patches/$(READLINE)/*.patch))
SDL_FBDEV_PATCH := patches/$(SDL)/fbdev.patch
SDL_FBDEV_SOURCE := sdl-fbdev/SDL_fbdevvideo.c
SDLIMAGE_PATCH := patches/$(SDLIMAGE)/static-codec-dependencies.patch
LIBRARY_PATCHES := $(ZMQ_PATCHES) $(HARFBUZZ_PATCHES) $(READLINE_PATCHES) $(SDL_FBDEV_PATCH) $(SDLIMAGE_PATCH)
PACKAGE_CMAKE := $(sort $(wildcard cmake/*.cmake cmake/imgui/*))

SDL_X11_FLAGS := -DSDL_X11=OFF

PACKAGES := $(LIBSSL) $(ZLIB) $(CURL) $(SSH2) $(CCACHE) $(NCURSES) $(READLINE) $(KYOTOCAB) $(BOOST) $(SQLITE) $(GMP) $(NETTLE) $(GNUTLS) $(SODIUM) $(ZMQ) $(SDL) $(SDLIMAGE) $(SDLTTF) $(FREETYPE) $(HARFBUZZ) $(IMGUI) $(LIBFFI) $(PCRE2) $(GLIB) $(LIBUUID) $(LIBMAGIC)
ARCHIVES := $(LIBSSL).tar.gz $(ZLIB).tar.gz $(CURL).tar.xz $(SSH2).tar.xz $(CCACHE).tar.xz $(NCURSES).tar.gz $(KYOTOCAB).tar.gz \
	$(BOOST).tar.xz $(SQLITE).tar.gz $(GMP).tar.xz $(NETTLE).tar.gz $(GNUTLS).tar.xz $(SODIUM).tar.gz $(ZMQ).tar.gz \
	$(SDL).tar.gz $(SDLIMAGE).tar.gz $(SDLTTF).tar.gz $(FREETYPE).tar.xz $(HARFBUZZ).tar.xz $(IMGUI).tar.gz $(READLINE).tar.gz \
	$(LIBFFI).tar.gz $(PCRE2).tar.gz $(GLIB).tar.xz $(LIBUUID).tar.xz $(LIBMAGIC).tar.gz
READLINE_OUTPUTS := $(T)/lib/libreadline.a $(T)/lib/libhistory.a \
	$(addprefix $(T)/include/readline/,readline.h history.h keymaps.h chardefs.h tilde.h rlstdc.h rlconf.h rltypedefs.h) \
	$(T)/lib/pkgconfig/readline.pc $(T)/lib/pkgconfig/history.pc
BOOST_OUTPUTS := $(T)/include/boost/version.hpp $(T)/include/boost/multi_index_container.hpp \
	$(T)/lib/cmake/Boost-$(BOOST_VERSION)/BoostConfig.cmake
SQLITE_OUTPUTS := $(T)/lib/libsqlite3.a $(T)/include/sqlite3.h $(T)/lib/pkgconfig/sqlite3.pc
ZMQ_OUTPUTS := $(T)/lib/libzmq.a $(T)/include/zmq.h $(T)/lib/cmake/ZeroMQ/ZeroMQConfig.cmake \
	$(T)/lib/pkgconfig/libzmq.pc
GMP_OUTPUTS := $(T)/lib/libgmp.a $(T)/include/gmp.h $(T)/lib/pkgconfig/gmp.pc
NETTLE_OUTPUTS := $(T)/lib/libnettle.a $(T)/lib/libhogweed.a $(T)/include/nettle/version.h \
	$(T)/lib/pkgconfig/nettle.pc $(T)/lib/pkgconfig/hogweed.pc
GNUTLS_OUTPUTS := $(T)/lib/libgnutls.a $(T)/include/gnutls/gnutls.h $(T)/lib/pkgconfig/gnutls.pc
SODIUM_OUTPUTS := $(T)/lib/libsodium.a $(T)/include/sodium.h $(T)/lib/pkgconfig/libsodium.pc
SDL_OUTPUTS := $(T)/lib/libSDL3.a $(T)/include/SDL3/SDL.h $(T)/lib/pkgconfig/sdl3.pc \
	$(T)/lib/cmake/SDL3/SDL3Config.cmake
SDLIMAGE_OUTPUTS := $(T)/lib/libSDL3_image.a $(T)/include/SDL3_image/SDL_image.h \
	$(T)/lib/pkgconfig/sdl3-image.pc $(T)/lib/cmake/SDL3_image/SDL3_imageConfig.cmake
SDLTTF_OUTPUTS := $(T)/lib/libSDL3_ttf.a $(T)/include/SDL3_ttf/SDL_ttf.h \
	$(T)/lib/pkgconfig/sdl3-ttf.pc $(T)/lib/cmake/SDL3_ttf/SDL3_ttfConfig.cmake
FREETYPE_OUTPUTS := $(T)/lib/libfreetype.a $(T)/include/freetype2/ft2build.h \
	$(T)/lib/pkgconfig/freetype2.pc
HARFBUZZ_OUTPUTS := $(T)/lib/libharfbuzz.a $(T)/include/harfbuzz/hb.h \
	$(T)/lib/pkgconfig/harfbuzz.pc $(T)/lib/cmake/harfbuzz/harfbuzzConfig.cmake \
	$(T)/lib/cmake/harfbuzz/harfbuzz-targets.cmake
IMGUI_OUTPUTS := $(T)/lib/libimgui.a $(T)/include/imgui/imgui.h \
	$(T)/include/imgui/backends/imgui_impl_sdl3.h $(T)/include/imgui/backends/imgui_impl_sdlrenderer3.h \
	$(T)/lib/pkgconfig/imgui.pc $(T)/lib/cmake/imgui/imguiConfig.cmake $(T)/lib/cmake/imgui/imguiTargets.cmake
LIBFFI_OUTPUTS := $(T)/lib/libffi.a $(T)/include/ffi.h $(T)/include/ffitarget.h $(T)/lib/pkgconfig/libffi.pc \
	$(T)/share/licenses/libffi/LICENSE
PCRE2_OUTPUTS := $(T)/lib/libpcre2-8.a $(T)/include/pcre2.h $(T)/lib/pkgconfig/libpcre2-8.pc \
	$(T)/share/licenses/pcre2/LICENCE.md
GLIB_OUTPUTS := $(addprefix $(T)/lib/lib,$(addsuffix -2.0.a,glib gobject gmodule gthread gio)) \
	$(addprefix $(T)/lib/pkgconfig/,$(addsuffix -2.0.pc,glib gobject gmodule gmodule-no-export gthread gio gio-unix)) \
	$(addprefix $(T)/include/glib-2.0/,glib.h glib-object.h gmodule.h gio/gio.h) \
	$(T)/include/gio-unix-2.0/gio/gunixinputstream.h $(T)/lib/glib-2.0/include/glibconfig.h \
	$(T)/share/licenses/glib/COPYING $(T)/share/licenses/glib/gvdb/COPYING
LIBUUID_OUTPUTS := $(T)/lib/libuuid.a $(T)/include/uuid/uuid.h $(T)/lib/pkgconfig/uuid.pc \
	$(T)/share/licenses/libuuid/COPYING $(T)/share/licenses/libuuid/COPYING.BSD-3-Clause
LIBMAGIC_DIR := $(B)/$(LIBMAGIC)
LIBMAGIC_OUTPUTS := $(T)/lib/libmagic.a $(T)/include/magic.h $(T)/lib/pkgconfig/libmagic.pc \
	$(T)/share/misc/magic.mgc $(T)/share/licenses/libmagic/COPYING
LIBMAGIC_FLAGS := --disable-shared --enable-static --disable-bzlib --disable-xzlib \
	--disable-zstdlib --disable-lzlib --disable-libseccomp --disable-landlock
OUTPUTS := $(T)/lib/libssl.a $(T)/lib/libcrypto.a $(T)/lib/libz.a \
	$(T)/lib/libcurl.a $(T)/lib/libssh2.a $(T)/lib/libncursesw.a \
	$(T)/lib/libkyotocabinet.a $(T)/bin/ccache $(BOOST_OUTPUTS) $(SQLITE_OUTPUTS) $(GMP_OUTPUTS) $(NETTLE_OUTPUTS) $(GNUTLS_OUTPUTS) $(SODIUM_OUTPUTS) $(ZMQ_OUTPUTS) \
	$(SDL_OUTPUTS) $(SDLIMAGE_OUTPUTS) $(SDLTTF_OUTPUTS) $(FREETYPE_OUTPUTS) $(HARFBUZZ_OUTPUTS) $(IMGUI_OUTPUTS) $(READLINE_OUTPUTS) \
	$(LIBFFI_OUTPUTS) $(PCRE2_OUTPUTS) $(GLIB_OUTPUTS) $(LIBUUID_OUTPUTS) $(LIBMAGIC_OUTPUTS)
CACHE_ENV = sh "$(R)/scripts/compiler-cache.sh" "$(CCACHE_LAUNCHER)" "$(TOOLCHAIN)/bin/$(ARCH)-gcc"
comma := ,
MESON_LAUNCHER = $(if $(CCACHE_LAUNCHER),'$(CCACHE_LAUNCHER)'$(comma))
TARGET_CPU := $(firstword $(subst -, ,$(ARCH)))
AUTOCONF_TOOLS = $(CACHE_ENV) env CC="$(CC)" CXX="$(CXX)" AR="$(AR)" RANLIB="$(RANLIB)" LDFLAGS="$(LDFLAGS)"
AUTOCONF_ENV = $(AUTOCONF_TOOLS) CFLAGS="$(CFLAGS)" CXXFLAGS="$(CXXFLAGS)"
CMAKE_CONFIGURE = $(CACHE_ENV) env LDFLAGS="$(LDFLAGS)" cmake
CMAKE_FLAGS = -G Ninja -DARCH=$(ARCH) -DROOT="$(R)" -DTARGET_PREFIX="$(T)" \
	-DCMAKE_TOOLCHAIN_FILE="$(R)/settings.cmake" -DTOOLCHAIN_PREFIX="$(TOOLCHAIN)" \
	-DCMAKE_INSTALL_PREFIX="$(T)" -DCMAKE_C_FLAGS="$(CMAKE_POLICY_CFLAGS) -static" \
	-DCMAKE_CXX_FLAGS="$(CMAKE_POLICY_CXXFLAGS) -static" -DFORCE_STATIC=ON \
	-DCCACHE=$(if $(CCACHE_LAUNCHER),ON,OFF)

include media.mk
include ffmpeg.mk
include freej.mk
ifeq ($(SDL_PROFILE),static-x11)
include x11.mk
include wayland.mk
endif

.PHONY: all fetch print-source-keys build clean FORCE
# Verify every cached input before any extraction or compilation starts.
all: build
print-source-keys:
	@printf '%s\n' $(ARCHIVES)

fetch: $(addprefix $(SOURCE_CACHE)/,$(ARCHIVES))
	@set -e; for archive in $(ARCHIVES); do \
		sh "$(R)/scripts/download.sh" "" "$(SOURCE_CACHE)/$$archive" "$(CHECKSUMS)" "$$archive" "$(SOURCE_URLS)"; \
	done
build: $(OUTPUTS)

$(B)/config: FORCE
	@mkdir -p "$(B)"
	@set -e; { $(foreach key,ARCH T TOOLCHAIN CC CXX AR RANLIB TARGET_CPU_FLAGS TARGET_OPT_FLAGS CFLAGS CXXFLAGS LDFLAGS BUILD_CC BUILD_CFLAGS UPSTREAM_CFLAGS UPSTREAM_CXXFLAGS MESON_OPTIMIZATION GMP_CPU_CONFIG FFMPEG_OPTFLAGS DAV1D_OPTFLAGS AARCH64_JXL_OPT_FLAGS JXL_CFLAGS JXL_CXXFLAGS PACKAGES ARCHIVES CCACHE_LAUNCHER SDL_PROFILE,printf '%s\n' '$(key)=$($(key))';) \
		sha256sum GNUmakefile media.mk ffmpeg.mk freej.mk $(X11_RECIPE_INPUTS) $(WAYLAND_RECIPE_INPUTS) "$(R)/settings.cmake" "$(CHECKSUMS)" "$(TOOLCHAIN)/bin/$(ARCH)-gcc"; \
		$(foreach input,$(LIBRARY_PATCHES) $(SDL_FBDEV_SOURCE) $(PACKAGE_CMAKE) $(MEDIA_INPUTS),sha256sum "$(input)";) \
		if test "$(TOOLCHAIN)" = "$(R)/dyne/gcc-musl" && test -f "$(R)/build/toolchain/$(ARCH)/config"; then \
			sha256sum "$(R)/build/toolchain/$(ARCH)/config"; \
		fi; \
	} > "$@.tmp"
	@if cmp -s "$@.tmp" "$@"; then rm -f "$@.tmp"; else \
		rm -rf "$(T)"; mv -f "$@.tmp" "$@"; \
	fi

# Re-extract on configuration/version changes; never reuse another target's CMake cache.
define extract
$(B)/$(1)/.extracted: $(SOURCE_CACHE)/$(2) $(B)/config | fetch
	rm -rf "$(B)/$(1)"
	mkdir -p "$(B)/$(1)"
	tar -xf "$$<" -C "$(B)/$(1)" --strip-components=1
	touch "$$@"
endef
$(foreach archive,$(ARCHIVES),$(eval $(call extract,$(firstword $(subst .tar., ,$(archive))),$(archive))))

# These explicit file targets allow direct builds after fetching sources.
$(addprefix $(SOURCE_CACHE)/,$(ARCHIVES)):
	sh "$(R)/scripts/download.sh" "" "$@" "$(CHECKSUMS)" "$(notdir $@)" "$(SOURCE_URLS)"

# GNU make grouped targets rebuild LibreSSL when either archive is missing.
$(T)/lib/libssl.a $(T)/lib/libcrypto.a &: $(B)/$(LIBSSL)/.extracted
	cd "$(B)/$(LIBSSL)" && $(AUTOCONF_ENV) ./configure --prefix="$(T)" \
		--build=x86_64-linux-musl --host=$(ARCH) --disable-shared --disable-tests --disable-dependency-tracking
	$(CACHE_ENV) $(MAKE) -C "$(B)/$(LIBSSL)" -j$(JOBS)
	$(CACHE_ENV) $(MAKE) -C "$(B)/$(LIBSSL)" install

$(T)/lib/libz.a: $(B)/$(ZLIB)/.extracted
	$(CMAKE_CONFIGURE) -S "$(B)/$(ZLIB)" -B "$(B)/$(ZLIB)/build" $(CMAKE_FLAGS) \
		-DZLIB_COMPAT=ON -DZLIB_ENABLE_TESTS=OFF -DZLIBNG_ENABLE_TESTS=OFF \
		-DWITH_SANITIZER=OFF -DWITH_GTEST=OFF -DBUILD_SHARED_LIBS=OFF -DCMAKE_POSITION_INDEPENDENT_CODE=ON
	$(CACHE_ENV) cmake --build "$(B)/$(ZLIB)/build" --parallel $(JOBS)
	$(CACHE_ENV) cmake --install "$(B)/$(ZLIB)/build"
	sed -i -e 's|^prefix=.*|prefix=$${pcfiledir}/../..|' \
		-e 's|^exec_prefix=.*|exec_prefix=$${prefix}|' -e 's|^libdir=.*|libdir=$${prefix}/lib|' \
		-e 's|^includedir=.*|includedir=$${prefix}/include|' "$(T)/lib/pkgconfig/zlib.pc"

$(LIBFFI_OUTPUTS) &: $(B)/$(LIBFFI)/.extracted
	cd "$(B)/$(LIBFFI)" && $(AUTOCONF_ENV) CFLAGS="$(CFLAGS) -fPIC" \
		./configure --prefix="$(T)" --libdir="$(T)/lib" --build=x86_64-linux-musl --host=$(ARCH) \
		--disable-shared --enable-static --with-pic --disable-docs
	$(CACHE_ENV) $(MAKE) -C "$(B)/$(LIBFFI)" -j$(JOBS)
	$(CACHE_ENV) $(MAKE) -C "$(B)/$(LIBFFI)" install
	sed -i -e 's|^prefix=.*|prefix=$${pcfiledir}/../..|' \
		-e 's|^libdir=.*|libdir=$${prefix}/lib|' "$(T)/lib/pkgconfig/libffi.pc"
	install -Dm644 "$(B)/$(LIBFFI)/LICENSE" "$(T)/share/licenses/libffi/LICENSE"

$(PCRE2_OUTPUTS) &: $(B)/$(PCRE2)/.extracted
	$(CMAKE_CONFIGURE) -S "$(B)/$(PCRE2)" -B "$(B)/$(PCRE2)/build" $(CMAKE_FLAGS) \
		-DCMAKE_INSTALL_LIBDIR=lib -DBUILD_SHARED_LIBS=OFF -DBUILD_STATIC_LIBS=ON \
		-DCMAKE_POSITION_INDEPENDENT_CODE=ON -DPCRE2_BUILD_PCRE2GREP=OFF -DPCRE2_BUILD_TESTS=OFF
	$(CACHE_ENV) cmake --build "$(B)/$(PCRE2)/build" --parallel $(JOBS)
	$(CACHE_ENV) cmake --install "$(B)/$(PCRE2)/build"
	sed -i 's|^prefix=.*|prefix=$${pcfiledir}/../..|' "$(T)"/lib/pkgconfig/libpcre2-*.pc
	install -Dm644 "$(B)/$(PCRE2)/LICENCE.md" "$(T)/share/licenses/pcre2/LICENCE.md"

$(LIBUUID_OUTPUTS) &: $(B)/$(LIBUUID)/.extracted
	cd "$(B)/$(LIBUUID)" && $(AUTOCONF_ENV) CFLAGS="$(CFLAGS) -fPIC" \
		./configure --prefix="$(T)" --build=x86_64-linux-musl --host=$(ARCH) --localstatedir=/var \
		--disable-all-programs --enable-libuuid --disable-shared --enable-static --with-pic \
		--disable-nls --disable-asciidoc --disable-bash-completion --without-python
	$(CACHE_ENV) $(MAKE) -C "$(B)/$(LIBUUID)" -j$(JOBS)
	$(CACHE_ENV) $(MAKE) -C "$(B)/$(LIBUUID)" \
		install-usrlib_execLTLIBRARIES install-uuidincHEADERS install-pkgconfigDATA
	sed -i -e 's|^prefix=.*|prefix=$${pcfiledir}/../..|' \
		-e 's|^exec_prefix=.*|exec_prefix=$${prefix}|' -e 's|^libdir=.*|libdir=$${prefix}/lib|' \
		-e 's|^includedir=.*|includedir=$${prefix}/include|' "$(T)/lib/pkgconfig/uuid.pc"
	install -Dm644 "$(B)/$(LIBUUID)/libuuid/COPYING" "$(T)/share/licenses/libuuid/COPYING"
	install -Dm644 "$(B)/$(LIBUUID)/Documentation/licenses/COPYING.BSD-3-Clause" \
		"$(T)/share/licenses/libuuid/COPYING.BSD-3-Clause"

# Compile the database with a native file binary from the same pinned release.
$(LIBMAGIC_DIR)/host/magic/magic.mgc: $(LIBMAGIC_DIR)/.extracted
	mkdir -p "$(LIBMAGIC_DIR)/host"
	cd "$(LIBMAGIC_DIR)/host" && env CC="$(BUILD_CC)" CFLAGS="$(BUILD_CFLAGS)" CPPFLAGS='' LDFLAGS='' LIBS='' \
		../configure $(LIBMAGIC_FLAGS) --disable-zlib
	$(MAKE) -C "$(LIBMAGIC_DIR)/host/src" -j$(JOBS)
	$(MAKE) -C "$(LIBMAGIC_DIR)/host/magic" magic.mgc

$(LIBMAGIC_OUTPUTS) &: $(LIBMAGIC_DIR)/host/magic/magic.mgc $(T)/lib/libz.a
	mkdir -p "$(LIBMAGIC_DIR)/target"
	cd "$(LIBMAGIC_DIR)/target" && $(AUTOCONF_ENV) CFLAGS="$(CFLAGS) -fPIC" CPPFLAGS="-I$(T)/include" \
		LDFLAGS="$(LDFLAGS) -L$(T)/lib" LIBS=-lm \
		../configure --prefix="$(T)" --datadir=/usr/share --build=x86_64-linux-musl --host=$(ARCH) \
		$(LIBMAGIC_FLAGS) --enable-zlib --with-pic
	$(CACHE_ENV) $(MAKE) -C "$(LIBMAGIC_DIR)/target/src" magic.h
	$(CACHE_ENV) $(MAKE) -C "$(LIBMAGIC_DIR)/target/src" -j$(JOBS) libmagic.la
	install -Dm644 "$(LIBMAGIC_DIR)/target/src/.libs/libmagic.a" "$(T)/lib/libmagic.a"
	install -Dm644 "$(LIBMAGIC_DIR)/target/src/magic.h" "$(T)/include/magic.h"
	install -Dm644 "$(LIBMAGIC_DIR)/target/libmagic.pc" "$(T)/lib/pkgconfig/libmagic.pc"
	sed -i -e 's|^prefix=.*|prefix=$${pcfiledir}/../..|' \
		-e 's|^exec_prefix=.*|exec_prefix=$${prefix}|' -e 's|^libdir=.*|libdir=$${prefix}/lib|' \
		-e 's|^includedir=.*|includedir=$${prefix}/include|' \
		-e '/^includedir=/a\magic_database=$${prefix}/share/misc/magic.mgc' "$(T)/lib/pkgconfig/libmagic.pc"
	install -Dm644 "$(LIBMAGIC_DIR)/host/magic/magic.mgc" "$(T)/share/misc/magic.mgc"
	install -Dm644 "$(LIBMAGIC_DIR)/COPYING" "$(T)/share/licenses/libmagic/COPYING"

# Keep host tools native and limit Meson's target pkg-config lookup to this prefix.
$(GLIB_OUTPUTS) &: $(B)/$(GLIB)/.extracted $(LIBFFI_OUTPUTS) $(PCRE2_OUTPUTS) $(T)/lib/libz.a
	{ printf '%s\n' '[binaries]' \
		"c = [$(MESON_LAUNCHER) '$(TOOLCHAIN)/bin/$(ARCH)-gcc']" \
		"cpp = [$(MESON_LAUNCHER) '$(TOOLCHAIN)/bin/$(ARCH)-g++']" \
		"ar = '$(AR)'" "pkg-config = 'pkg-config'"; \
	  printf '%s\n' '[host_machine]' "system = 'linux'" "endian = 'little'" \
		"cpu_family = '$(TARGET_CPU)'" "cpu = '$(TARGET_CPU)'"; \
	  printf '%s\n' '[properties]' 'needs_exe_wrapper = true' "pkg_config_libdir = '$(PKG_CONFIG_LIBDIR)'"; \
	} > "$(B)/$(GLIB)/cross.ini"
	$(CACHE_ENV) env CFLAGS="$(MESON_CFLAGS)" CXXFLAGS="$(MESON_CXXFLAGS)" LDFLAGS="$(LDFLAGS)" \
		meson setup "$(B)/$(GLIB)/build" "$(B)/$(GLIB)" --cross-file "$(B)/$(GLIB)/cross.ini" \
		--prefix "$(T)" --libdir lib --buildtype release -Doptimization=$(MESON_OPTIMIZATION) \
		--default-library static --wrap-mode nodownload \
		-Db_staticpic=true -Dpkgconfig.relocatable=true -Dtests=false -Dintrospection=disabled \
		-Dnls=disabled -Ddocumentation=false -Dman-pages=disabled -Dlibelf=disabled \
		-Dlibmount=disabled -Dselinux=disabled -Dsysprof=disabled -Ddtrace=disabled -Dsystemtap=disabled
	$(CACHE_ENV) meson compile -C "$(B)/$(GLIB)/build" -j $(JOBS)
	$(CACHE_ENV) meson install -C "$(B)/$(GLIB)/build" --no-rebuild
	install -Dm644 "$(B)/$(GLIB)/COPYING" "$(T)/share/licenses/glib/COPYING"
	install -Dm644 "$(B)/$(GLIB)/subprojects/gvdb/COPYING" "$(T)/share/licenses/glib/gvdb/COPYING"

$(T)/lib/libssh2.a: $(B)/$(SSH2)/.extracted $(T)/lib/libssl.a $(T)/lib/libcrypto.a $(T)/lib/libz.a
	$(CMAKE_CONFIGURE) -S "$(B)/$(SSH2)" -B "$(B)/$(SSH2)/build" $(CMAKE_FLAGS) \
		-DBUILD_SHARED_LIBS=OFF -DBUILD_TESTING=OFF -DBUILD_EXAMPLES=OFF -DCRYPTO_BACKEND=OpenSSL \
		-DENABLE_ZLIB_COMPRESSION=ON
	$(CACHE_ENV) cmake --build "$(B)/$(SSH2)/build" --parallel $(JOBS)
	$(CACHE_ENV) cmake --install "$(B)/$(SSH2)/build"

$(T)/lib/libcurl.a: $(B)/$(CURL)/.extracted $(T)/lib/libssl.a $(T)/lib/libcrypto.a $(T)/lib/libz.a $(T)/lib/libssh2.a
	$(CMAKE_CONFIGURE) -S "$(B)/$(CURL)" -B "$(B)/$(CURL)/build" $(CMAKE_FLAGS) \
		-DBUILD_SHARED_LIBS=OFF -DBUILD_STATIC_LIBS=ON -DBUILD_STATIC_CURL=ON \
		-DCURL_LTO=OFF -DENABLE_THREADED_RESOLVER=ON -DCURL_USE_LIBPSL=OFF \
		-DBUILD_LIBCURL_DOCS=OFF -DBUILD_MISC_DOCS=OFF -DENABLE_CURL_MANUAL=OFF \
		-DCURL_USE_OPENSSL=ON -DCURL_USE_LIBSSH2=ON -DCURL_BROTLI=OFF -DCURL_ZSTD=OFF \
		-DOPENSSL_USE_STATIC_LIBS=TRUE
	$(CACHE_ENV) cmake --build "$(B)/$(CURL)/build" --parallel $(JOBS)
	$(CACHE_ENV) cmake --install "$(B)/$(CURL)/build"

# Non-empty blanks keep ncurses' native-build branch from falling back to
# target preprocessor and linker flags for its generators.
$(T)/lib/libncursesw.a: $(B)/$(NCURSES)/.extracted
	cd "$(B)/$(NCURSES)" && $(AUTOCONF_ENV) CFLAGS="$(CFLAGS) -fPIC" \
		BUILD_CC="$(BUILD_CC)" BUILD_CPP="$(BUILD_CC) -E" BUILD_CFLAGS=" $(BUILD_CFLAGS)" \
		BUILD_CPPFLAGS=' ' BUILD_LDFLAGS=' ' BUILD_LIBS=' ' \
		./configure --prefix="$(T)" \
		--build=x86_64-linux-musl --host=$(ARCH) --enable-widec \
		--with-normal --without-shared --without-cxx-binding --without-ada \
		--without-debug --without-tests --without-progs --disable-db-install \
		--with-default-terminfo-dir=/usr/share/terminfo \
		--with-terminfo-dirs=/etc/terminfo:/lib/terminfo:/usr/share/terminfo
	$(CACHE_ENV) $(MAKE) -C "$(B)/$(NCURSES)" -j$(JOBS)
	$(CACHE_ENV) $(MAKE) -C "$(B)/$(NCURSES)" install

# Official upstream patches use -p0 and advance patchlevel in order.
$(B)/$(READLINE)/.patched: $(B)/$(READLINE)/.extracted $(READLINE_PATCHES)
	@set -e; for source_patch in $(READLINE_PATCHES); do \
		patch --fuzz=0 -d "$(B)/$(READLINE)" -p0 < "$$source_patch"; \
	done
	touch "$@"

$(READLINE_OUTPUTS) &: $(B)/$(READLINE)/.patched $(T)/lib/libncursesw.a
	cd "$(B)/$(READLINE)" && $(AUTOCONF_ENV) CFLAGS="$(CFLAGS) -fPIC" \
		CPPFLAGS="-I$(T)/include -I$(T)/include/ncursesw" LDFLAGS="$(LDFLAGS) -L$(T)/lib" \
		bash_cv_termcap_lib=libncursesw ./configure --prefix="$(T)" --libdir="$(T)/lib" \
		--build=x86_64-linux-musl --host=$(ARCH) --enable-static --disable-shared --with-curses
	$(CACHE_ENV) $(MAKE) -C "$(B)/$(READLINE)" -j$(JOBS) static
	$(CACHE_ENV) $(MAKE) -C "$(B)/$(READLINE)" install-static
	sed -i -e 's|^prefix=.*|prefix=$${pcfiledir}/../..|' \
		-e 's|^exec_prefix=.*|exec_prefix=$${prefix}|' -e 's|^libdir=.*|libdir=$${prefix}/lib|' \
		-e 's|^includedir=.*|includedir=$${prefix}/include|' \
		"$(T)/lib/pkgconfig/readline.pc" "$(T)/lib/pkgconfig/history.pc"
	# ncurses does not install a .pc file in our profile; export the static closure directly.
	sed -i -e 's|^Requires.private:.*|Libs.private: -lncursesw|' "$(T)/lib/pkgconfig/readline.pc"
	rm -f "$(T)/lib/libreadline.old" "$(T)/lib/libhistory.old"
	mkdir -p "$(T)/share/licenses/readline"
	cp "$(B)/$(READLINE)/COPYING" "$(T)/share/licenses/readline/"

$(T)/lib/libkyotocabinet.a: $(B)/$(KYOTOCAB)/.extracted
	cd "$(B)/$(KYOTOCAB)" && $(AUTOCONF_ENV) ./configure --prefix="$(T)" \
		--build=x86_64-linux-musl --host=$(ARCH) --enable-static --disable-shared --disable-zlib
	# Upstream adds -march=native and -O2: preserve the selected target flags.
	$(CACHE_ENV) $(MAKE) -C "$(B)/$(KYOTOCAB)" -j$(JOBS) \
		CFLAGS="$(CFLAGS) -fPIC -fsigned-char" CXXFLAGS="$(CXXFLAGS) -fPIC -fsigned-char"
	$(CACHE_ENV) $(MAKE) -C "$(B)/$(KYOTOCAB)" install \
		CFLAGS="$(CFLAGS) -fPIC -fsigned-char" CXXFLAGS="$(CXXFLAGS) -fPIC -fsigned-char"

$(T)/bin/ccache: $(B)/$(CCACHE)/.extracted
	$(CMAKE_CONFIGURE) -S "$(B)/$(CCACHE)" -B "$(B)/$(CCACHE)/build" $(CMAKE_FLAGS) \
		-DHTTP_STORAGE_BACKEND=OFF -DENABLE_TESTING=OFF -DREDIS_STORAGE_BACKEND=OFF -DSTATIC_LINK=ON
	$(CACHE_ENV) cmake --build "$(B)/$(CCACHE)/build" --parallel $(JOBS)
	$(CACHE_ENV) cmake --install "$(B)/$(CCACHE)/build"

# Upstream's Bitcoin-compatible header-only profile supplies relocatable CMake
# packages. Also install the complete header tree, without compiled Boost libs.
$(BOOST_OUTPUTS) &: $(B)/$(BOOST)/.extracted
	$(CMAKE_CONFIGURE) -S "$(B)/$(BOOST)" -B "$(B)/$(BOOST)/build" $(CMAKE_FLAGS) \
		-DCMAKE_INSTALL_LIBDIR=lib -DBOOST_INCLUDE_LIBRARIES="multi_index;test" \
		-DBOOST_TEST_HEADERS_ONLY=ON -DBOOST_ENABLE_MPI=OFF -DBOOST_ENABLE_PYTHON=OFF \
		-DBOOST_INSTALL_LAYOUT=system -DBUILD_TESTING=OFF -DCMAKE_DISABLE_FIND_PACKAGE_ICU=ON
	$(CACHE_ENV) cmake --install "$(B)/$(BOOST)/build"
	@set -e; for headers in "$(B)/$(BOOST)"/libs/*/include "$(B)/$(BOOST)"/libs/numeric/*/include; do \
		if test -d "$$headers"; then cp -R "$$headers/." "$(T)/include/"; fi; \
	done
	mkdir -p "$(T)/share/licenses/boost"
	cp "$(B)/$(BOOST)/LICENSE_1_0.txt" "$(T)/share/licenses/boost/"

$(SQLITE_OUTPUTS) &: $(B)/$(SQLITE)/.extracted
	cd "$(B)/$(SQLITE)" && $(AUTOCONF_ENV) CC_FOR_BUILD="$(BUILD_CC) $(BUILD_CFLAGS)" \
		CFLAGS="$(CFLAGS) -fPIC -DSQLITE_DQS=0 -DSQLITE_DEFAULT_MEMSTATUS=0" \
		./configure --prefix="$(T)" --libdir="$(T)/lib" --build=x86_64-linux-musl --host=$(ARCH) \
		--disable-shared --disable-readline --disable-load-extension
	$(CACHE_ENV) $(MAKE) -C "$(B)/$(SQLITE)" -j$(JOBS) libsqlite3.a
	$(CACHE_ENV) $(MAKE) -C "$(B)/$(SQLITE)" install-lib install-headers install-pc
	sed -i -e 's|^prefix=.*|prefix=$${pcfiledir}/../..|' \
		-e 's|^exec_prefix=.*|exec_prefix=$${prefix}|' -e 's|^libdir=.*|libdir=$${prefix}/lib|' \
		-e 's|^includedir=.*|includedir=$${prefix}/include|' "$(T)/lib/pkgconfig/sqlite3.pc"

# GCC's host GMP is separate: applications need an ARCH-targeted copy.
$(GMP_OUTPUTS) &: $(B)/$(GMP)/.extracted
	cd "$(B)/$(GMP)" && $(AUTOCONF_ENV) CFLAGS="$(CFLAGS) -std=gnu17" CC_FOR_BUILD="$(BUILD_CC) $(BUILD_CFLAGS)" \
		./configure --prefix="$(T)" --libdir="$(T)/lib" \
		--build=x86_64-linux-musl --host=$(ARCH) --disable-shared --enable-static --with-pic $(GMP_CPU_CONFIG)
	$(CACHE_ENV) $(MAKE) -C "$(B)/$(GMP)" -j$(JOBS)
	$(CACHE_ENV) $(MAKE) -C "$(B)/$(GMP)" install
	sed -i -e 's|^prefix=.*|prefix=$${pcfiledir}/../..|' \
		-e 's|^exec_prefix=.*|exec_prefix=$${prefix}|' -e 's|^libdir=.*|libdir=$${prefix}/lib|' \
		-e 's|^includedir=.*|includedir=$${prefix}/include|' "$(T)/lib/pkgconfig/gmp.pc"
	mkdir -p "$(T)/share/licenses/gmp"
	cp "$(B)/$(GMP)"/COPYING* "$(T)/share/licenses/gmp/"

# Nettle 3 is the supported API used by GnuTLS 3.8 (Nettle 4 changes it).
# FFmpeg's AArch64 link exceeds the GOT limit of Nettle's default -fpic.
$(NETTLE_OUTPUTS) &: $(B)/$(NETTLE)/.extracted $(GMP_OUTPUTS)
	cd "$(B)/$(NETTLE)" && $(AUTOCONF_ENV) CPPFLAGS="-I$(T)/include" \
		CC_FOR_BUILD="$(BUILD_CC) $(BUILD_CFLAGS)" \
		$(if $(filter aarch64,$(TARGET_CPU)),lsh_cv_sys_ccpic=-fPIC) \
		LDFLAGS="$(LDFLAGS) -L$(T)/lib" ./configure --prefix="$(T)" --libdir="$(T)/lib" \
		--build=x86_64-linux-musl --host=$(ARCH) --disable-shared --enable-static --enable-pic --disable-documentation
	$(CACHE_ENV) $(MAKE) -C "$(B)/$(NETTLE)" -j$(JOBS) libnettle.a libhogweed.a
	$(CACHE_ENV) $(MAKE) -C "$(B)/$(NETTLE)" install-static install-headers install-pkgconfig
	sed -i -e 's|^prefix=.*|prefix=$${pcfiledir}/../..|' \
		-e 's|^exec_prefix=.*|exec_prefix=$${prefix}|' -e 's|^libdir=.*|libdir=$${prefix}/lib|' \
		-e 's|^includedir=.*|includedir=$${prefix}/include|' "$(T)/lib/pkgconfig/nettle.pc" "$(T)/lib/pkgconfig/hogweed.pc"
	mkdir -p "$(T)/share/licenses/nettle"
	cp "$(B)/$(NETTLE)"/COPYING* "$(T)/share/licenses/nettle/"

$(GNUTLS_OUTPUTS) &: $(B)/$(GNUTLS)/.extracted $(NETTLE_OUTPUTS) $(GMP_OUTPUTS) $(T)/lib/libz.a
	cd "$(B)/$(GNUTLS)" && $(AUTOCONF_ENV) CPPFLAGS="-I$(T)/include" \
		LDFLAGS="$(LDFLAGS) -L$(T)/lib" PKG_CONFIG="pkg-config --static" \
		./configure --prefix="$(T)" --libdir="$(T)/lib" --build=x86_64-linux-musl --host=$(ARCH) \
		--disable-shared --enable-static --with-pic --disable-doc --disable-tools --disable-tests \
		--disable-cxx --disable-nls --disable-libdane --without-idn --without-p11-kit --without-tpm --without-tpm2 \
		--with-included-libtasn1 --with-included-unistring --with-zlib=link --without-brotli --without-zstd \
		--with-default-trust-store-file=/etc/ssl/certs/ca-certificates.crt
	$(CACHE_ENV) $(MAKE) -C "$(B)/$(GNUTLS)" -j$(JOBS)
	$(CACHE_ENV) $(MAKE) -C "$(B)/$(GNUTLS)" install
	sed -i -e 's|^prefix=.*|prefix=$${pcfiledir}/../..|' \
		-e 's|^exec_prefix=.*|exec_prefix=$${prefix}|' -e 's|^libdir=.*|libdir=$${prefix}/lib|' \
		-e 's|^includedir=.*|includedir=$${prefix}/include|' "$(T)/lib/pkgconfig/gnutls.pc"
	mkdir -p "$(T)/share/licenses/gnutls"
	cp "$(B)/$(GNUTLS)"/COPYING* "$(T)/share/licenses/gnutls/"

$(SODIUM_OUTPUTS) &: $(B)/$(SODIUM)/.extracted
	cd "$(B)/$(SODIUM)" && $(AUTOCONF_ENV) CFLAGS="$(CFLAGS) -fPIC" \
		./configure --prefix="$(T)" --libdir="$(T)/lib" --build=x86_64-linux-musl --host=$(ARCH) \
		--disable-shared --enable-static --with-pic
	$(CACHE_ENV) $(MAKE) -C "$(B)/$(SODIUM)" -j$(JOBS)
	$(CACHE_ENV) $(MAKE) -C "$(B)/$(SODIUM)" install
	sed -i -e 's|^prefix=.*|prefix=$${pcfiledir}/../..|' \
		-e 's|^exec_prefix=.*|exec_prefix=$${prefix}|' -e 's|^libdir=.*|libdir=$${prefix}/lib|' \
		-e 's|^includedir=.*|includedir=$${prefix}/include|' "$(T)/lib/pkgconfig/libsodium.pc"
	mkdir -p "$(T)/share/licenses/libsodium"
	cp "$(B)/$(SODIUM)/LICENSE" "$(T)/share/licenses/libsodium/"

$(B)/$(ZMQ)/.patched: $(B)/$(ZMQ)/.extracted $(ZMQ_PATCHES)
	@set -e; for source_patch in $(ZMQ_PATCHES); do \
		patch --fuzz=0 -d "$(B)/$(ZMQ)" -p1 < "$$source_patch"; \
	done
	touch "$@"

$(ZMQ_OUTPUTS) &: $(B)/$(ZMQ)/.patched $(GNUTLS_OUTPUTS) $(SODIUM_OUTPUTS)
	$(CMAKE_CONFIGURE) -S "$(B)/$(ZMQ)" -B "$(B)/$(ZMQ)/build" $(CMAKE_FLAGS) \
		-DCMAKE_INSTALL_LIBDIR=lib -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
		-DBUILD_SHARED=OFF -DBUILD_STATIC=ON -DBUILD_TESTS=OFF -DZMQ_BUILD_TESTS=OFF \
		-DWITH_DOCS=OFF -DENABLE_CPACK=OFF -DENABLE_DRAFTS=ON -DENABLE_CURVE=ON \
		-DWITH_LIBSODIUM=ON -DWITH_LIBSODIUM_STATIC=ON -DWITH_LIBBSD=OFF -DWITH_OPENPGM=OFF -DWITH_NORM=OFF \
		-DENABLE_WS=ON -DWITH_TLS=ON -DWITH_NSS=OFF
	$(CACHE_ENV) cmake --build "$(B)/$(ZMQ)/build" --parallel $(JOBS)
	$(CACHE_ENV) cmake --install "$(B)/$(ZMQ)/build"
	sed -i -e 's|^prefix=.*|prefix=$${pcfiledir}/../..|' \
		-e 's|^exec_prefix=.*|exec_prefix=$${prefix}|' -e 's|^libdir=.*|libdir=$${prefix}/lib|' \
		-e 's|^includedir=.*|includedir=$${prefix}/include|' "$(T)/lib/pkgconfig/libzmq.pc"
	mkdir -p "$(T)/share/licenses/zeromq"
	cp "$(B)/$(ZMQ)/LICENSE" "$(T)/share/licenses/zeromq/"

$(B)/$(SDL)/.fbdev-patched: $(B)/$(SDL)/.extracted
	install -Dm644 "$(SDL_FBDEV_SOURCE)" "$(B)/$(SDL)/src/video/fbdev/SDL_fbdevvideo.c"
	@if ! patch -d "$(B)/$(SDL)" --dry-run --force --reverse --fuzz=0 -p1 < "$(SDL_FBDEV_PATCH)" >/dev/null 2>&1; then \
		patch -d "$(B)/$(SDL)" --batch --forward --fuzz=0 -p1 < "$(SDL_FBDEV_PATCH)"; \
	fi
	touch "$@"

# Keep offscreen and direct framebuffer rendering in both profiles.
$(SDL_OUTPUTS) &: $(B)/$(SDL)/.fbdev-patched $(SDL_X11_INPUTS) $(ALSA_OUTPUTS)
	$(CMAKE_CONFIGURE) -S "$(B)/$(SDL)" -B "$(B)/$(SDL)/build" $(CMAKE_FLAGS) \
		-DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_LIBDIR=lib -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
		-DSDL_SHARED=OFF -DSDL_STATIC=ON -DSDL_RELOCATABLE=ON -DSDL_DEPS_SHARED=OFF \
		-DSDL_TESTS=OFF -DSDL_TEST_LIBRARY=OFF -DSDL_EXAMPLES=OFF -DSDL_INSTALL_CPACK=OFF \
		-DSDL_UNIX_CONSOLE_BUILD=ON $(SDL_X11_FLAGS) -DSDL_WAYLAND=OFF -DSDL_KMSDRM=OFF -DSDL_OPENGL=OFF -DSDL_OPENGLES=OFF \
		-DSDL_VULKAN=OFF -DSDL_GPU=OFF -DSDL_OFFSCREEN=ON -DSDL_DUMMYVIDEO=ON \
		-DSDL_ALSA=ON -DSDL_ALSA_SHARED=OFF -DSDL_JACK=OFF -DSDL_PIPEWIRE=OFF -DSDL_PULSEAUDIO=OFF -DSDL_SNDIO=OFF -DSDL_OSS=OFF \
		-DSDL_DBUS=OFF -DSDL_IBUS=OFF -DSDL_LIBUDEV=OFF -DSDL_LIBURING=OFF -DSDL_HIDAPI=OFF \
		-DSDL_CAMERA=OFF -DSDL_DIALOG=OFF -DSDL_LOADSO=OFF -DSDL_RPI=OFF -DSDL_ROCKCHIP=OFF -DSDL_VIVANTE=OFF
	$(CACHE_ENV) cmake --build "$(B)/$(SDL)/build" --parallel $(JOBS)
	$(SDL_X11_CHECK)
	$(CACHE_ENV) cmake --install "$(B)/$(SDL)/build"
	mkdir -p "$(T)/share/licenses/SDL3"
	cp "$(B)/$(SDL)/LICENSE.txt" "$(T)/share/licenses/SDL3/"

$(B)/$(SDLIMAGE)/.patched: $(B)/$(SDLIMAGE)/.extracted $(SDLIMAGE_PATCH)
	patch --fuzz=0 -d "$(B)/$(SDLIMAGE)" -p1 < "$(SDLIMAGE_PATCH)"
	touch "$@"

$(SDLIMAGE_OUTPUTS) &: $(B)/$(SDLIMAGE)/.patched $(SDL_OUTPUTS) $(TIFF_OUTPUTS) $(WEBP_OUTPUTS)
	$(CMAKE_CONFIGURE) -S "$(B)/$(SDLIMAGE)" -B "$(B)/$(SDLIMAGE)/build" $(CMAKE_FLAGS) \
		-DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_LIBDIR=lib -DCMAKE_POSITION_INDEPENDENT_CODE=ON -DBUILD_SHARED_LIBS=OFF \
		-DSDLIMAGE_VENDORED=OFF -DSDLIMAGE_DEPS_SHARED=OFF -DSDLIMAGE_RELOCATABLE=ON \
		-DSDLIMAGE_BACKEND_STB=ON -DSDLIMAGE_PNG_LIBPNG=OFF -DSDLIMAGE_AVIF=OFF \
		-DSDLIMAGE_JXL=OFF -DSDLIMAGE_TIF=ON -DSDLIMAGE_WEBP=ON \
		-DSDLIMAGE_SAMPLES=OFF -DSDLIMAGE_TESTS=OFF -DSDLIMAGE_INSTALL_CPACK=OFF
	$(CACHE_ENV) cmake --build "$(B)/$(SDLIMAGE)/build" --parallel $(JOBS)
	$(CACHE_ENV) cmake --install "$(B)/$(SDLIMAGE)/build"
	mkdir -p "$(T)/share/licenses/SDL3_image"
	cp "$(B)/$(SDLIMAGE)/LICENSE.txt" "$(T)/share/licenses/SDL3_image/"
	# Preserve notices belonging to the compiled-in image codecs.
	cp $(addprefix "$(B)/$(SDLIMAGE)/src/",stb_image.h nanosvg.h nanosvgrast.h) "$(T)/share/licenses/SDL3_image/"

# HarfBuzz uses FreeType's rasterizer; disable FreeType's reverse dependency to
# keep an acyclic static dependency graph. Reuse our target zlib for .gz fonts.
$(FREETYPE_OUTPUTS) &: $(B)/$(FREETYPE)/.extracted $(T)/lib/libz.a
	$(CMAKE_CONFIGURE) -S "$(B)/$(FREETYPE)" -B "$(B)/$(FREETYPE)/build" $(CMAKE_FLAGS) \
		-DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_LIBDIR=lib -DCMAKE_POSITION_INDEPENDENT_CODE=ON -DBUILD_SHARED_LIBS=OFF \
		-DFT_REQUIRE_ZLIB=ON -DFT_DISABLE_BZIP2=ON -DFT_DISABLE_PNG=ON \
		-DFT_DISABLE_HARFBUZZ=ON -DFT_DISABLE_BROTLI=ON
	$(CACHE_ENV) cmake --build "$(B)/$(FREETYPE)/build" --parallel $(JOBS)
	$(CACHE_ENV) cmake --install "$(B)/$(FREETYPE)/build"
	sed -i -e 's|^prefix=.*|prefix=$${pcfiledir}/../..|' "$(T)/lib/pkgconfig/freetype2.pc"
	mkdir -p "$(T)/share/licenses/freetype"
	cp "$(B)/$(FREETYPE)/LICENSE.TXT" "$(B)/$(FREETYPE)/docs/FTL.TXT" "$(B)/$(FREETYPE)/docs/GPLv2.TXT" "$(T)/share/licenses/freetype/"

$(B)/$(HARFBUZZ)/.patched: $(B)/$(HARFBUZZ)/.extracted $(HARFBUZZ_PATCHES)
	@set -e; for source_patch in $(HARFBUZZ_PATCHES); do \
		patch --fuzz=0 -d "$(B)/$(HARFBUZZ)" -p1 < "$$source_patch"; \
	done
	touch "$@"

$(HARFBUZZ_OUTPUTS) &: $(B)/$(HARFBUZZ)/.patched $(FREETYPE_OUTPUTS)
	$(CMAKE_CONFIGURE) -S "$(B)/$(HARFBUZZ)" -B "$(B)/$(HARFBUZZ)/build" $(CMAKE_FLAGS) \
		-DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_LIBDIR=lib -DCMAKE_POSITION_INDEPENDENT_CODE=ON -DBUILD_SHARED_LIBS=OFF \
		-DHB_HAVE_FREETYPE=ON -DHB_HAVE_CAIRO=OFF -DHB_HAVE_GLIB=OFF -DHB_HAVE_ICU=OFF -DHB_HAVE_GRAPHITE2=OFF \
		-DHB_BUILD_UTILS=OFF -DHB_BUILD_SUBSET=OFF -DHB_BUILD_RASTER=OFF -DHB_BUILD_VECTOR=OFF -DHB_BUILD_GPU=OFF \
		-DHB_BUILD_GPU_DEMO=OFF -DBUILD_TESTING=OFF
	$(CACHE_ENV) cmake --build "$(B)/$(HARFBUZZ)/build" --parallel $(JOBS)
	$(CACHE_ENV) cmake --install "$(B)/$(HARFBUZZ)/build"
	mv "$(T)/lib/cmake/harfbuzz/harfbuzzConfig.cmake" "$(T)/lib/cmake/harfbuzz/harfbuzz-targets.cmake"
	cp cmake/harfbuzzConfig.cmake "$(T)/lib/cmake/harfbuzz/harfbuzzConfig.cmake"
	sed -i -e 's|^prefix=.*|prefix=$${pcfiledir}/../..|' \
		-e '/^Libs.private:/s/$$/ -lstdc++/' "$(T)/lib/pkgconfig/harfbuzz.pc"
	mkdir -p "$(T)/share/licenses/harfbuzz"
	cp "$(B)/$(HARFBUZZ)/COPYING" "$(T)/share/licenses/harfbuzz/"

$(SDLTTF_OUTPUTS) &: $(B)/$(SDLTTF)/.extracted $(SDL_OUTPUTS) $(FREETYPE_OUTPUTS) $(HARFBUZZ_OUTPUTS)
	$(CMAKE_CONFIGURE) -S "$(B)/$(SDLTTF)" -B "$(B)/$(SDLTTF)/build" $(CMAKE_FLAGS) \
		-DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_LIBDIR=lib -DCMAKE_POSITION_INDEPENDENT_CODE=ON -DBUILD_SHARED_LIBS=OFF \
		-DSDLTTF_VENDORED=OFF -DSDLTTF_HARFBUZZ=ON -DSDLTTF_PLUTOSVG=OFF \
		-DSDLTTF_RELOCATABLE=ON -DSDLTTF_SAMPLES=OFF -DSDLTTF_INSTALL_CPACK=OFF
	$(CACHE_ENV) cmake --build "$(B)/$(SDLTTF)/build" --parallel $(JOBS)
	$(CACHE_ENV) cmake --install "$(B)/$(SDLTTF)/build"
	mkdir -p "$(T)/share/licenses/SDL3_ttf"
	cp "$(B)/$(SDLTTF)/LICENSE.txt" "$(T)/share/licenses/SDL3_ttf/"

# Upstream intentionally ships source files rather than a CMake package.
# Bundle only the SDL3 platform/SDL_Renderer3 backends; fonts use bundled stb.
$(IMGUI_OUTPUTS) &: $(B)/$(IMGUI)/.extracted $(SDL_OUTPUTS)
	$(CMAKE_CONFIGURE) -S cmake/imgui -B "$(B)/$(IMGUI)/build" $(CMAKE_FLAGS) \
		-DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_LIBDIR=lib -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
		-DIMGUI_SOURCE_DIR="$(B)/$(IMGUI)" -DIMGUI_VERSION="$(patsubst imgui-%,%,$(IMGUI))"
	$(CACHE_ENV) cmake --build "$(B)/$(IMGUI)/build" --parallel $(JOBS)
	$(CACHE_ENV) cmake --install "$(B)/$(IMGUI)/build"

clean:
	rm -rf "$(B)" "$(T)"
