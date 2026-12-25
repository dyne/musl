WAYLAND ?= wayland-1.24.0
WAYLAND_PROTOCOLS ?= wayland-protocols-1.45

PACKAGES += $(WAYLAND) $(WAYLAND_PROTOCOLS)
ARCHIVES += $(WAYLAND).tar.xz $(WAYLAND_PROTOCOLS).tar.xz

WAYLAND_DIR := $(B)/$(WAYLAND)
WAYLAND_HOST := $(WAYLAND_DIR)/host
WAYLAND_LIBRARIES := client cursor egl server
WAYLAND_OUTPUTS := $(addprefix $(T)/lib/libwayland-,$(addsuffix .a,$(WAYLAND_LIBRARIES))) \
	$(addprefix $(T)/lib/pkgconfig/wayland-,$(addsuffix .pc,$(WAYLAND_LIBRARIES))) \
	$(addprefix $(T)/include/wayland-,client.h client-core.h client-protocol.h cursor.h egl.h) \
	$(T)/bin/wayland-scanner $(T)/lib/pkgconfig/wayland-scanner.pc $(T)/share/wayland/wayland.xml \
	$(T)/share/licenses/$(WAYLAND)/COPYING
WAYLAND_PROTOCOL_OUTPUTS := $(T)/share/pkgconfig/wayland-protocols.pc \
	$(T)/share/wayland-protocols/stable/xdg-shell/xdg-shell.xml \
	$(T)/share/licenses/$(WAYLAND_PROTOCOLS)/COPYING
OUTPUTS += $(WAYLAND_OUTPUTS) $(WAYLAND_PROTOCOL_OUTPUTS)
WAYLAND_RECIPE_INPUTS := wayland.mk

# wayland-scanner runs on the SDK build host for every target. Its Expat
# dependency belongs to the host, while libffi below belongs to the target.
$(WAYLAND_HOST)/lib/pkgconfig/wayland-scanner.pc $(WAYLAND_HOST)/bin/wayland-scanner &: $(WAYLAND_DIR)/.extracted
	env -u PKG_CONFIG_LIBDIR CC="$(BUILD_CC)" CFLAGS="$(BUILD_CFLAGS)" LDFLAGS=-static \
		meson setup "$(WAYLAND_DIR)/host-build" "$(WAYLAND_DIR)" --prefix "$(WAYLAND_HOST)" \
		--libdir lib --buildtype release --wrap-mode nodownload -Dprefer_static=true \
		-Dlibraries=false -Dtests=false -Ddocumentation=false -Ddtd_validation=false
	meson compile -C "$(WAYLAND_DIR)/host-build" -j $(JOBS)
	meson install -C "$(WAYLAND_DIR)/host-build" --no-rebuild

$(WAYLAND_OUTPUTS) &: $(WAYLAND_HOST)/lib/pkgconfig/wayland-scanner.pc $(WAYLAND_HOST)/bin/wayland-scanner $(LIBFFI_OUTPUTS)
	{ printf '%s\n' '[binaries]' \
		"c = [$(MESON_LAUNCHER) '$(TOOLCHAIN)/bin/$(ARCH)-gcc']" \
		"ar = '$(AR)'" "pkg-config = 'pkg-config'"; \
	  printf '%s\n' '[host_machine]' "system = 'linux'" "endian = 'little'" \
		"cpu_family = '$(TARGET_CPU)'" "cpu = '$(TARGET_CPU)'"; \
	  printf '%s\n' '[properties]' 'needs_exe_wrapper = true' "pkg_config_libdir = '$(PKG_CONFIG_LIBDIR)'"; \
	} > "$(WAYLAND_DIR)/cross.ini"
	$(CACHE_ENV) env PKG_CONFIG_LIBDIR="$(WAYLAND_HOST)/lib/pkgconfig" CFLAGS="$(MESON_CFLAGS)" LDFLAGS="$(LDFLAGS)" \
		meson setup "$(WAYLAND_DIR)/target-build" "$(WAYLAND_DIR)" --cross-file "$(WAYLAND_DIR)/cross.ini" \
		--prefix "$(T)" --libdir lib --buildtype release -Doptimization=$(MESON_OPTIMIZATION) \
		--default-library static --wrap-mode nodownload -Db_staticpic=true -Dpkgconfig.relocatable=true \
		-Dscanner=false -Dtests=false -Ddocumentation=false -Ddtd_validation=false --reconfigure
	$(CACHE_ENV) meson compile -C "$(WAYLAND_DIR)/target-build" -j $(JOBS)
	$(CACHE_ENV) meson install -C "$(WAYLAND_DIR)/target-build" --no-rebuild
	install -Dm755 "$(WAYLAND_HOST)/bin/wayland-scanner" "$(T)/bin/wayland-scanner"
	install -Dm644 "$(WAYLAND_HOST)/lib/pkgconfig/wayland-scanner.pc" "$(T)/lib/pkgconfig/wayland-scanner.pc"
	sed -i 's|^prefix=.*|prefix=$${pcfiledir}/../..|' "$(T)/lib/pkgconfig/wayland-scanner.pc"
	install -Dm644 "$(WAYLAND_DIR)/protocol/wayland.xml" "$(T)/share/wayland/wayland.xml"
	install -Dm644 "$(WAYLAND_DIR)/COPYING" "$(T)/share/licenses/$(WAYLAND)/COPYING"

# Meson generates protocol headers with a build-host scanner even with tests disabled.
$(WAYLAND_PROTOCOL_OUTPUTS) &: $(B)/$(WAYLAND_PROTOCOLS)/.extracted \
	$(WAYLAND_HOST)/lib/pkgconfig/wayland-scanner.pc $(WAYLAND_HOST)/bin/wayland-scanner
	env PKG_CONFIG_LIBDIR="$(WAYLAND_HOST)/lib/pkgconfig" meson setup "$(B)/$(WAYLAND_PROTOCOLS)/build" "$(B)/$(WAYLAND_PROTOCOLS)" \
		--prefix "$(T)" --libdir lib --wrap-mode nodownload -Dtests=false -Dpkgconfig.relocatable=true --reconfigure
	meson install -C "$(B)/$(WAYLAND_PROTOCOLS)/build"
	# The protocol data template sets prefix directly instead of using Meson's generator.
	sed -i 's|^prefix=.*|prefix=$${pcfiledir}/../..|' "$(T)/share/pkgconfig/wayland-protocols.pc"
	install -Dm644 "$(B)/$(WAYLAND_PROTOCOLS)/COPYING" "$(T)/share/licenses/$(WAYLAND_PROTOCOLS)/COPYING"
