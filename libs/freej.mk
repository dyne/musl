SLANG ?= slang-2.3.3
FFTW ?= fftw-3.3.10
SAMPLERATE ?= libsamplerate-0.2.2
LIBLO ?= liblo-0.32
OGG ?= libogg-1.3.6
VORBIS ?= libvorbis-1.3.7
THEORA ?= libtheora-1.2.0
SHOUT ?= libshout-2.4.6
SPEEX ?= speex-1.2.1
TIFF ?= tiff-4.7.1
WEBP ?= libwebp-1.6.0
PIPEWIRE ?= pipewire-1.4.2
FREI0R ?= frei0r-8bd7873af265493b69b39f5274851bfca59ebefd
MOZJS ?= firefox-161.0.1.source
MOZJS_JOBS ?= 3

PACKAGES += $(SLANG) $(FFTW) $(SAMPLERATE) $(LIBLO) $(OGG) $(VORBIS) $(THEORA) $(SHOUT) \
	$(SPEEX) $(TIFF) $(WEBP) $(PIPEWIRE) $(FREI0R)
ARCHIVES += $(addsuffix .tar.bz2,$(SLANG) $(PIPEWIRE)) \
	$(addsuffix .tar.xz,$(SAMPLERATE) $(OGG) $(VORBIS) $(THEORA) $(TIFF)) \
	$(addsuffix .tar.gz,$(FFTW) $(LIBLO) $(SHOUT) $(SPEEX) $(WEBP) $(FREI0R))
FREEJ_PATCHES := $(sort $(wildcard patches/$(PIPEWIRE)/*.patch patches/$(FREI0R)/*.patch))
SAMPLERATE_CMAKE_PATCH := patches/$(SAMPLERATE)/cmake-policy-range.patch
LIBRARY_PATCHES += $(FREEJ_PATCHES) $(SAMPLERATE_CMAKE_PATCH)
MEDIA_INPUTS += pipewire-client.conf

SLANG_OUTPUTS := $(T)/lib/libslang.a $(T)/include/slang.h $(T)/lib/pkgconfig/slang.pc
FFTW_OUTPUTS := $(T)/lib/libfftw3.a $(T)/include/fftw3.h $(T)/lib/pkgconfig/fftw3.pc
SAMPLERATE_OUTPUTS := $(T)/lib/libsamplerate.a $(T)/include/samplerate.h $(T)/lib/pkgconfig/samplerate.pc
LIBLO_OUTPUTS := $(T)/lib/liblo.a $(T)/include/lo/lo.h $(T)/lib/pkgconfig/liblo.pc
OGG_OUTPUTS := $(T)/lib/libogg.a $(T)/include/ogg/ogg.h $(T)/lib/pkgconfig/ogg.pc
VORBIS_OUTPUTS := $(addprefix $(T)/lib/lib,$(addsuffix .a,vorbis vorbisenc vorbisfile)) \
	$(addprefix $(T)/lib/pkgconfig/,$(addsuffix .pc,vorbis vorbisenc vorbisfile)) \
	$(T)/include/vorbis/codec.h $(T)/include/vorbis/vorbisenc.h
THEORA_OUTPUTS := $(addprefix $(T)/lib/lib,$(addsuffix .a,theora theoradec theoraenc)) \
	$(addprefix $(T)/lib/pkgconfig/,$(addsuffix .pc,theora theoradec theoraenc)) $(T)/include/theora/theora.h
SHOUT_OUTPUTS := $(T)/lib/libshout.a $(T)/include/shout/shout.h $(T)/lib/pkgconfig/shout.pc
SPEEX_OUTPUTS := $(T)/lib/libspeex.a $(T)/include/speex/speex.h $(T)/lib/pkgconfig/speex.pc
TIFF_OUTPUTS := $(T)/lib/libtiff.a $(T)/include/tiffio.h $(T)/lib/pkgconfig/libtiff-4.pc
WEBP_LIBRARIES := libwebp libwebpdemux libwebpmux libsharpyuv
WEBP_OUTPUTS := $(addprefix $(T)/lib/,$(addsuffix .a,$(WEBP_LIBRARIES))) \
	$(addprefix $(T)/lib/pkgconfig/,$(addsuffix .pc,$(WEBP_LIBRARIES))) \
	$(T)/include/webp/decode.h $(T)/include/webp/demux.h
PIPEWIRE_OUTPUTS := $(T)/lib/libpipewire-0.3.a $(T)/lib/pkgconfig/libpipewire-0.3.pc \
	$(T)/lib/pkgconfig/libspa-0.2.pc $(T)/include/pipewire-0.3/pipewire/pipewire.h \
	$(T)/include/spa-0.2/spa/support/plugin.h $(T)/share/pipewire/client.conf
FREI0R_OUTPUTS := $(T)/lib/libfrei0r-bundle-static.a $(T)/include/frei0r.h $(T)/include/frei0r/bundle.h
MOZJS_OUTPUTS := $(T)/lib/libmozjs-161.a $(T)/lib/pkgconfig/mozjs-161.pc $(T)/include/mozjs-161/jsapi.h
OUTPUTS += $(SLANG_OUTPUTS) $(FFTW_OUTPUTS) $(SAMPLERATE_OUTPUTS) $(LIBLO_OUTPUTS) \
	$(OGG_OUTPUTS) $(VORBIS_OUTPUTS) $(THEORA_OUTPUTS) $(SHOUT_OUTPUTS) $(SPEEX_OUTPUTS) \
	$(TIFF_OUTPUTS) $(WEBP_OUTPUTS) $(PIPEWIRE_OUTPUTS) $(FREI0R_OUTPUTS)

ifeq ($(ARCH),x86_64-linux-musl)
PACKAGES += $(MOZJS)
ARCHIVES += $(MOZJS).tar.xz
OUTPUTS += $(MOZJS_OUTPUTS)
LIBRARY_PATCHES += $(sort $(wildcard patches/$(MOZJS)/*.patch))
MEDIA_INPUTS += $(R)/scripts/build-mozjs.sh

$(B)/$(MOZJS)/.extracted: $(SOURCE_CACHE)/$(MOZJS).tar.xz $(B)/config | fetch
	rm -rf "$(B)/$(MOZJS)"
	mkdir -p "$(B)/$(MOZJS)"
	tar -xf "$<" -C "$(B)/$(MOZJS)" --strip-components=1 \
		--exclude='*/testing/web-platform/tests' --exclude='*/js/src/tests/test262'
	touch "$@"

$(B)/$(MOZJS)/.patched: $(B)/$(MOZJS)/.extracted $(sort $(wildcard patches/$(MOZJS)/*.patch))
	@set -e; for source_patch in $(sort $(wildcard patches/$(MOZJS)/*.patch)); do \
		patch --fuzz=0 -d "$(B)/$(MOZJS)" -p1 < "$$source_patch"; \
	done
	touch "$@"

$(MOZJS_OUTPUTS) &: $(B)/$(MOZJS)/.patched $(T)/lib/libz.a
	$(CACHE_ENV) bash "$(R)/scripts/build-mozjs.sh" "$(B)/$(MOZJS)" "$(T)" "$(TOOLCHAIN)" "$(MOZJS_JOBS)"
endif

define build-freej-autotools
cd "$(B)/$(1)" && $(AUTOCONF_ENV) CFLAGS="$(CFLAGS) -fPIC" \
	CPPFLAGS="-I$(T)/include" LDFLAGS="$(LDFLAGS) -L$(T)/lib" PKG_CONFIG="pkg-config --static" \
	./configure --prefix="$(T)" --libdir="$(T)/lib" --build=x86_64-linux-musl --host=$(ARCH) \
	--enable-static --disable-shared $(2)
$(CACHE_ENV) $(MAKE) -C "$(B)/$(1)" -j$(JOBS)
$(CACHE_ENV) $(MAKE) -C "$(B)/$(1)" install
endef

$(SLANG_OUTPUTS) &: $(B)/$(SLANG)/.extracted
	cd "$(B)/$(SLANG)" && $(AUTOCONF_ENV) CFLAGS="$(CFLAGS) -fPIC" \
		./configure --prefix="$(T)" --libdir="$(T)/lib" --build=x86_64-linux-musl --host=$(ARCH)
	$(CACHE_ENV) $(MAKE) -C "$(B)/$(SLANG)/src" -j$(JOBS) AR_CR="$(AR) cr" RANLIB="$(RANLIB)" static
	$(CACHE_ENV) $(MAKE) -C "$(B)/$(SLANG)/src" RANLIB="$(RANLIB)" install-static
	$(MAKE) -C "$(B)/$(SLANG)" install-pkgconfig
	install -Dm644 "$(B)/$(SLANG)/COPYING" "$(T)/share/licenses/slang/COPYING"

$(FFTW_OUTPUTS) &: $(B)/$(FFTW)/.extracted
	$(call build-freej-autotools,$(FFTW),--disable-doc)
	install -Dm644 "$(B)/$(FFTW)/COPYING" "$(T)/share/licenses/fftw/COPYING"

$(B)/$(SAMPLERATE)/.patched: $(B)/$(SAMPLERATE)/.extracted $(SAMPLERATE_CMAKE_PATCH)
	patch --fuzz=0 -d "$(B)/$(SAMPLERATE)" -p1 < "$(SAMPLERATE_CMAKE_PATCH)"
	touch "$@"

$(SAMPLERATE_OUTPUTS) &: $(B)/$(SAMPLERATE)/.patched
	$(CMAKE_CONFIGURE) -S "$(B)/$(SAMPLERATE)" -B "$(B)/$(SAMPLERATE)/build" $(FFMPEG_CMAKE_FLAGS) \
		-DLIBSAMPLERATE_EXAMPLES=OFF -DLIBSAMPLERATE_INSTALL=ON
	$(CACHE_ENV) cmake --build "$(B)/$(SAMPLERATE)/build" --parallel $(JOBS)
	$(CACHE_ENV) cmake --install "$(B)/$(SAMPLERATE)/build"
	install -Dm644 "$(B)/$(SAMPLERATE)/COPYING" "$(T)/share/licenses/libsamplerate/COPYING"

$(LIBLO_OUTPUTS) &: $(B)/$(LIBLO)/.extracted
	$(call build-freej-autotools,$(LIBLO),--enable-threads --disable-tools --disable-examples)
	install -Dm644 "$(B)/$(LIBLO)/COPYING" "$(T)/share/licenses/liblo/COPYING"

$(OGG_OUTPUTS) &: $(B)/$(OGG)/.extracted
	$(call build-freej-autotools,$(OGG))
	install -Dm644 "$(B)/$(OGG)/COPYING" "$(T)/share/licenses/libogg/COPYING"

$(VORBIS_OUTPUTS) &: $(B)/$(VORBIS)/.extracted $(OGG_OUTPUTS)
	$(call build-freej-autotools,$(VORBIS),--disable-oggtest)
	install -Dm644 "$(B)/$(VORBIS)/COPYING" "$(T)/share/licenses/libvorbis/COPYING"

$(THEORA_OUTPUTS) &: $(B)/$(THEORA)/.extracted $(OGG_OUTPUTS) $(VORBIS_OUTPUTS)
	# The ARM assembly probe selects a CPU override that drops the SDK's hard-float FPU.
	$(call build-freej-autotools,$(THEORA),--disable-doc --disable-examples --disable-oggtest --disable-vorbistest \
		$(if $(filter arm-linux-musleabihf,$(ARCH)),--disable-asm))
	install -Dm644 "$(B)/$(THEORA)/COPYING" "$(T)/share/licenses/libtheora/COPYING"
	install -Dm644 "$(B)/$(THEORA)/LICENSE" "$(T)/share/licenses/libtheora/LICENSE"

$(SPEEX_OUTPUTS) &: $(B)/$(SPEEX)/.extracted $(OGG_OUTPUTS)
	$(call build-freej-autotools,$(SPEEX),--disable-binaries)
	install -Dm644 "$(B)/$(SPEEX)/COPYING" "$(T)/share/licenses/speex/COPYING"

$(SHOUT_OUTPUTS) &: $(B)/$(SHOUT)/.extracted $(OGG_OUTPUTS) $(VORBIS_OUTPUTS) $(THEORA_OUTPUTS) \
	$(SPEEX_OUTPUTS) $(T)/lib/libssl.a $(T)/lib/libcrypto.a
	$(call build-freej-autotools,$(SHOUT),--disable-tools)
	install -Dm644 "$(B)/$(SHOUT)/COPYING" "$(T)/share/licenses/libshout/COPYING"

$(WEBP_OUTPUTS) &: $(B)/$(WEBP)/.extracted
	$(CMAKE_CONFIGURE) -S "$(B)/$(WEBP)" -B "$(B)/$(WEBP)/build" $(FFMPEG_CMAKE_FLAGS) \
		-DWEBP_BUILD_ANIM_UTILS=OFF -DWEBP_BUILD_CWEBP=OFF -DWEBP_BUILD_DWEBP=OFF -DWEBP_BUILD_GIF2WEBP=OFF \
		-DWEBP_BUILD_IMG2WEBP=OFF -DWEBP_BUILD_VWEBP=OFF -DWEBP_BUILD_WEBPINFO=OFF \
		-DWEBP_BUILD_WEBPMUX=OFF -DWEBP_BUILD_EXTRAS=OFF
	$(CACHE_ENV) cmake --build "$(B)/$(WEBP)/build" --parallel $(JOBS)
	$(CACHE_ENV) cmake --install "$(B)/$(WEBP)/build"
	install -Dm644 "$(B)/$(WEBP)/COPYING" "$(T)/share/licenses/libwebp/COPYING"
	install -Dm644 "$(B)/$(WEBP)/PATENTS" "$(T)/share/licenses/libwebp/PATENTS"

$(TIFF_OUTPUTS) &: $(B)/$(TIFF)/.extracted $(T)/lib/libz.a
	$(call build-freej-autotools,$(TIFF),--disable-tools --disable-tests --disable-docs --disable-cxx \
		--disable-jpeg --disable-zstd --disable-jbig --disable-lerc --disable-lzma --disable-webp --disable-libdeflate)
	install -Dm644 "$(B)/$(TIFF)/LICENSE.md" "$(T)/share/licenses/libtiff/LICENSE.md"

$(B)/$(PIPEWIRE)/.patched: $(B)/$(PIPEWIRE)/.extracted $(wildcard patches/$(PIPEWIRE)/*.patch)
	@set -e; for source_patch in $(sort $(wildcard patches/$(PIPEWIRE)/*.patch)); do \
		patch --fuzz=0 -d "$(B)/$(PIPEWIRE)" -p1 < "$$source_patch"; \
	done
	touch "$@"

$(PIPEWIRE_OUTPUTS) &: $(B)/$(PIPEWIRE)/.patched $(MEDIA_CROSS)
	$(MEDIA_ENV) $(call media-ordinary-setup,$(PIPEWIRE)) \
		-Dauto_features=disabled -Dspa-plugins=enabled -Dsupport=enabled -Ddbus=disabled -Dflatpak=disabled \
		-Dsystemd-user-service=disabled -Dpipewire-jack=disabled -Djack=disabled -Dpipewire-v4l2=disabled \
		-Dexamples=disabled -Dtests=disabled -Dsession-managers=
	$(CACHE_ENV) meson compile -C "$(B)/$(PIPEWIRE)/build" -j $(JOBS) pipewire-0.3:static_library
	$(CACHE_ENV) meson install -C "$(B)/$(PIPEWIRE)/build" --no-rebuild --tags devel
	install -Dm644 pipewire-client.conf "$(T)/share/pipewire/client.conf"
	install -Dm644 "$(B)/$(PIPEWIRE)/COPYING" "$(T)/share/licenses/pipewire/COPYING"
	install -Dm644 "$(B)/$(PIPEWIRE)/LICENSE" "$(T)/share/licenses/pipewire/LICENSE"

$(B)/$(FREI0R)/.patched: $(B)/$(FREI0R)/.extracted $(wildcard patches/$(FREI0R)/*.patch)
	@set -e; for source_patch in $(sort $(wildcard patches/$(FREI0R)/*.patch)); do \
		patch --fuzz=0 -d "$(B)/$(FREI0R)" -p1 < "$$source_patch"; \
	done
	touch "$@"

$(FREI0R_OUTPUTS) &: $(B)/$(FREI0R)/.patched
	$(CMAKE_CONFIGURE) -S "$(B)/$(FREI0R)" -B "$(B)/$(FREI0R)/build" $(FFMPEG_CMAKE_FLAGS) \
		-DFREI0R_BUILD_BUNDLE=ON '-DFREI0R_BUNDLE_PLUGINS=brightness;invert0r;onecol0r' \
		-DWITHOUT_CAIRO=ON -DWITHOUT_GAVL=ON -DWITHOUT_OPENCV=ON
	$(CACHE_ENV) cmake --build "$(B)/$(FREI0R)/build" --parallel $(JOBS) --target frei0r-bundle
	install -Dm644 "$(B)/$(FREI0R)/build/libfrei0r-bundle-static.a" "$(T)/lib/libfrei0r-bundle-static.a"
	install -Dm644 "$(B)/$(FREI0R)/include/frei0r.h" "$(T)/include/frei0r.h"
	install -Dm644 "$(B)/$(FREI0R)/include/frei0r/bundle.h" "$(T)/include/frei0r/bundle.h"
	install -Dm644 "$(B)/$(FREI0R)/COPYING" "$(T)/share/licenses/frei0r/COPYING"
