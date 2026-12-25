"""Offline behavioral regression tests for downloads, builds and publication."""
import hashlib
import http.server
import io
import json
import os
import re
from pathlib import Path
import shutil
import subprocess
import tarfile
import tempfile
import threading
import unittest
import importlib.util

ROOT = Path(__file__).resolve().parents[1]


def run(*args, cwd=ROOT, env=None):
    return subprocess.run(args, cwd=cwd, env=env, text=True,
                          stdout=subprocess.PIPE, stderr=subprocess.STDOUT)


class Workspace(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="dyne-test-")
        self.addCleanup(self.temp.cleanup)
        self.work = Path(self.temp.name)

    def ok(self, result):
        self.assertEqual(result.returncode, 0, result.stdout)
        return result


class Downloads(Workspace):
    def setUp(self):
        super().setUp()
        self.payload = b"verified source archive\n"
        self.manifest = self.work / "sources.sha256"
        self.manifest.write_text(hashlib.sha256(self.payload).hexdigest() + "  source.tar.gz\n")
        self.dest = self.work / "directory with spaces/source.tar.gz"
        payload = self.payload
        self.requests = []
        requests = self.requests

        class Handler(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                requests.append(self.path)
                if "/releases/download/" in self.path:
                    self.send_response(302)
                    asset = "/fresh-asset" if "?source_request=" in self.path else "/stale-asset"
                    self.send_header("Location", asset)
                    self.end_headers()
                    return
                if self.path.startswith("/stale"):
                    self.send_error(618)
                    return
                self.send_response(404 if self.path.startswith("/missing") else 200)
                self.end_headers()
                self.wfile.write(b"wrong bytes" if self.path == "/wrong" else payload)

            def log_message(self, *args):
                pass

        self.server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()
        self.addCleanup(self.stop_server)

    def stop_server(self):
        self.server.shutdown()
        self.server.server_close()
        self.thread.join()

    def download(self, path="/source"):
        url = f"http://127.0.0.1:{self.server.server_port}{path}"
        return run("sh", str(ROOT / "scripts/download.sh"), url,
                   str(self.dest), str(self.manifest))

    def test_download_and_cached_reuse_preserve_mtime(self):
        self.ok(self.download())
        before = self.dest.stat().st_mtime_ns
        self.ok(self.download("/missing"))  # Cached input must not need a network request.
        self.assertEqual(self.dest.read_bytes(), self.payload)
        self.assertEqual(self.dest.stat().st_mtime_ns, before)

    def test_corrupted_cached_file_is_rejected(self):
        self.dest.parent.mkdir()
        self.dest.write_bytes(b"corrupted")
        self.assertNotEqual(self.download().returncode, 0)
        self.assertEqual(self.dest.read_bytes(), b"corrupted")

    def test_http_error_does_not_publish_a_file(self):
        result = self.download("/missing")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Source download failed: source.tar.gz", result.stdout)
        self.assertEqual(self.requests, ["/missing"])
        self.assertFalse(self.dest.exists())
        self.assertEqual(list(self.dest.parent.glob("*.tmp.*")), [])

    def test_release_download_requests_a_fresh_redirect(self):
        release = "/project/source/releases/download/v1/source.tar.gz"
        self.ok(self.download(release))
        self.assertRegex(self.requests[0], rf"^{re.escape(release)}\?source_request=[A-Za-z0-9]+$")
        self.assertEqual(self.requests[1:], ["/fresh-asset"])
        self.assertEqual(self.dest.read_bytes(), self.payload)

    def test_failed_release_download_does_not_publish_a_file(self):
        self.assertNotEqual(self.download("/stale-asset").returncode, 0)
        self.assertTrue(self.requests)
        self.assertFalse(self.dest.exists())
        self.assertEqual(list(self.dest.parent.glob("*.tmp.*")), [])

    def test_wrong_digest_does_not_publish_a_file(self):
        self.assertNotEqual(self.download("/wrong").returncode, 0)
        self.assertFalse(self.dest.exists())
        self.assertEqual(list(self.dest.parent.glob("*.tmp.*")), [])

    def test_unknown_or_duplicate_digest_fails_closed(self):
        self.manifest.write_text("")
        self.assertNotEqual(self.download().returncode, 0)
        self.manifest.write_text(("0" * 64 + "  source.tar.gz\n") * 2)
        self.assertNotEqual(self.download().returncode, 0)
        self.assertFalse(self.dest.exists())

    def test_url_manifest_download_and_explicit_mirror_override(self):
        urls = self.work / "sources.urls"
        base = f"http://127.0.0.1:{self.server.server_port}"
        urls.write_text(f"source.tar.gz {base}/source\n")
        self.ok(run("sh", str(ROOT / "scripts/download.sh"), "", str(self.dest),
                    str(self.manifest), "source.tar.gz", str(urls)))
        self.assertEqual(self.dest.read_bytes(), self.payload)
        self.dest.unlink()
        # An explicit URL takes precedence, including when the manifest is absent.
        self.ok(run("sh", str(ROOT / "scripts/download.sh"), base + "/source",
                    str(self.dest), str(self.manifest), "source.tar.gz", str(self.work / "absent")))

    def test_failed_origin_download_falls_back_to_pinned_mirror(self):
        urls = self.work / "sources.urls"
        base = f"http://127.0.0.1:{self.server.server_port}"
        urls.write_text(f"source.tar.gz {base}/missing {base}/source\n")
        self.ok(run("sh", str(ROOT / "scripts/download.sh"), "", str(self.dest),
                    str(self.manifest), "source.tar.gz", str(urls)))
        self.assertEqual(self.requests, ["/missing", "/source"])
        self.assertEqual(self.dest.read_bytes(), self.payload)

    def test_missing_duplicate_or_invalid_url_fails_closed(self):
        urls = self.work / "sources.urls"
        for entries in ["", "source.tar.gz file:///etc/passwd\n",
                        "source.tar.gz https://example.org/a\n" * 2]:
            urls.write_text(entries)
            result = run("sh", str(ROOT / "scripts/download.sh"), "", str(self.dest),
                         str(self.manifest), "source.tar.gz", str(urls))
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("Missing or invalid source URL entry", result.stdout)
            self.assertFalse(self.dest.exists())

    def test_make_fetches_compiler_and_libraries_from_manifest_without_legacy_mirror(self):
        # Run the actual Make download rules against an empty source tree.
        for directory, filename in [("gcc-musl", "Makefile"), ("libs", "GNUmakefile")]:
            (self.work / directory).mkdir()
            shutil.copy(ROOT / directory / filename, self.work / directory / filename)
        for makefile in ["media.mk", "ffmpeg.mk", "freej.mk", "x11.mk", "wayland.mk"]:
            shutil.copy(ROOT / "libs" / makefile, self.work / "libs")
        shutil.copytree(ROOT / "gcc-musl/hashes", self.work / "gcc-musl/hashes")
        shutil.copytree(ROOT / "scripts", self.work / "scripts")
        pins = dict(line.split()[:2] for line in (ROOT / "sources.urls").read_text().splitlines())
        names = list(pins)
        digest = hashlib.sha256(self.payload).hexdigest()
        self.manifest.write_text("".join(f"{digest}  {name}\n" for name in names))
        base = f"http://127.0.0.1:{self.server.server_port}"
        urls = self.work / "sources.urls"
        urls.write_text("".join(f"{name} {base}/upstream/{name}\n" for name in names))
        gcc_archive = next(name for name in names if name.startswith("gcc-"))
        self.ok(run("make", "-C", "gcc-musl", "sources/config.sub", "sources/" + gcc_archive,
                    "SOURCES_URL=" + base + "/missing", cwd=self.work))
        self.ok(run("make", "-C", "libs", "fetch", "SDL_PROFILE=headless", cwd=self.work))
        x11_names = [name for name, url in pins.items() if url.startswith("https://xorg.freedesktop.org/")]
        self.assertTrue(x11_names)
        desktop_names = x11_names + [name for name in names if name.startswith("wayland-")]
        self.assertTrue(all("/upstream/" + name not in self.requests for name in desktop_names))
        fetches = [("-C", "gcc-musl", "fetch-sources")]
        fetches += [("-C", "libs", "fetch", "ARCH=" + arch)
                    for arch in ("x86_64-linux-musl", "arm-linux-musleabihf", "riscv64-linux-musl", "aarch64-linux-musl")]
        for args in fetches:
            self.ok(run("make", *args, "SOURCES_URL=" + base + "/missing", cwd=self.work))
        self.assertEqual(sorted(self.requests), sorted("/upstream/" + name for name in names + [next(n for n in names if n.startswith("gmp-"))]))
        self.assertEqual((self.work / "gcc-musl/sources/config.sub").read_bytes(), self.payload)
        before = list(self.requests)
        for args in fetches:
            self.ok(run("make", *args, "SOURCES_URL=" + base + "/missing", cwd=self.work))
        self.assertEqual(self.requests, before)  # Verified local cache needs no network.


class LibraryBuilds(Workspace):
    """Use real Make dependencies/extraction with lightweight install fixtures."""
    def setUp(self):
        super().setUp()
        (self.work / "libs").mkdir()
        shutil.copy(ROOT / "GNUmakefile", self.work / "GNUmakefile")
        shutil.copytree(ROOT / "scripts", self.work / "scripts")
        shutil.copy(ROOT / "settings.cmake", self.work / "settings.cmake")
        cache = self.work / ".cache/sources"
        cache.mkdir(parents=True)
        recipe = (ROOT / "libs/GNUmakefile").read_text()
        shutil.copy(ROOT / "libs/GNUmakefile", self.work / "libs")
        for makefile in ["media.mk", "ffmpeg.mk", "freej.mk"]:
            shutil.copy(ROOT / "libs" / makefile, self.work / "libs")
        shutil.copytree(ROOT / "libs/execinfo", self.work / "libs/execinfo")
        shutil.copytree(ROOT / "libs/patches", self.work / "libs/patches")
        shutil.copytree(ROOT / "libs/cmake", self.work / "libs/cmake")
        shutil.copytree(ROOT / "libs/sdl-fbdev", self.work / "libs/sdl-fbdev")
        shutil.copytree(ROOT / "libs/ffmpeg-lunasvg", self.work / "libs/ffmpeg-lunasvg")
        shutil.copy(ROOT / "libs/pipewire-client.conf", self.work / "libs")
        query = self.work / "fixture.mk"
        query.write_text('fixture-inputs:\n\t@printf "%s\\n" "$(LIBSSL)" "$(CURL).tar.xz" "$(PACKAGES)" "$(ARCHIVES)"\n')
        archives = set()
        for arch in ("x86_64-linux-musl", "arm-linux-musleabihf"):
            inputs = self.ok(run("make", "-s", "-C", "libs", "-f", "GNUmakefile", "-f", str(query),
                                 "fixture-inputs", "ARCH=" + arch, "SDL_PROFILE=headless",
                                 cwd=self.work)).stdout.splitlines()
            self.ssl_package, self.curl_archive, packages, archive_list = inputs
            if arch == "x86_64-linux-musl":
                self.package_count = len(packages.split()) + 1  # execinfo
            archives.update(archive_list.split())
        manifest = []
        for name in sorted(archives):
            compression = name.rsplit(".", 1)[1]
            with tarfile.open(cache / name, "w:" + compression) as archive:
                content = b"source fixture\n"
                member = tarfile.TarInfo(name.split(".tar.")[0] + "/input")
                member.size = len(content)
                archive.addfile(member, io.BytesIO(content))
            manifest.append(hashlib.sha256((cache / name).read_bytes()).hexdigest() + "  " + name)
        (self.work / "sources.sha256").write_text("\n".join(manifest) + "\n")
        compiler = self.work / "dyne/gcc-musl/bin"
        compiler.mkdir(parents=True)
        for arch in ["x86_64-linux-musl", "arm-linux-musleabihf", "aarch64-linux-musl"]:
            (compiler / (arch + "-gcc")).write_text("compiler fixture")
        recipe += '\n$(T)/lib/libssl.a $(T)/lib/libcrypto.a &:\n'
        recipe += '\t@mkdir -p "$(T)/lib"\n\t@touch "$(T)/lib/libssl.a" "$(T)/lib/libcrypto.a"\n'
        recipe += '\t@echo ssl >> "$(T)/order"\n'
        for output, name in [("lib/libz.a", "z"), ("lib/libssh2.a", "ssh"),
                             ("lib/libcurl.a", "curl"), ("lib/libncursesw.a", "ncurses"),
                             ("lib/libkyotocabinet.a", "kyoto"), ("bin/ccache", "ccache")]:
            recipe += f'\n$(T)/{output}:\n\t@mkdir -p "$(T)/lib" "$(T)/bin"\n'
            if name == "curl":
                recipe += '\t@test -f "$(T)/lib/libssh2.a" && test -f "$(T)/lib/libz.a"\n'
            recipe += f'\t@touch "$@"\n\t@echo {name} >> "$(T)/order"\n'
        recipe += '\n$(B)/$(ZMQ)/.patched:\n\t@touch "$@"\n'
        recipe += '\n$(B)/$(HARFBUZZ)/.patched:\n\t@touch "$@"\n'
        recipe += '\n$(B)/$(READLINE)/.patched:\n\t@touch "$@"\n'
        recipe += '\n$(B)/$(SDL)/.fbdev-patched $(B)/$(SDLIMAGE)/.patched:\n\t@touch "$@"\n'
        recipe += '\n$(B)/$(LUNASVG)/.patched $(B)/$(FFMPEG)/.patched:\n\t@touch "$@"\n'
        recipe += '\n$(B)/$(SAMPLERATE)/.patched $(B)/$(PIPEWIRE)/.patched $(B)/$(FREI0R)/.patched:\n\t@touch "$@"\n'
        recipe += '\n$(LIBMAGIC_DIR)/host/magic/magic.mgc:\n\t@mkdir -p "$(dir $@)"\n\t@touch "$@"\n'
        for variable, name in [("BOOST", "boost"), ("SQLITE", "sqlite"), ("GMP", "gmp"),
                               ("NETTLE", "nettle"), ("GNUTLS", "gnutls"), ("SODIUM", "sodium"),
                               ("ZMQ", "zmq"), ("SDL", "sdl"), ("SDLIMAGE", "sdlimage"),
                               ("SDLTTF", "sdlttf"), ("FREETYPE", "freetype"), ("HARFBUZZ", "harfbuzz"),
                               ("IMGUI", "imgui"), ("READLINE", "readline"), ("LIBFFI", "ffi"),
                               ("PCRE2", "pcre2"), ("GLIB", "glib"), ("LIBUUID", "uuid"), ("LIBMAGIC", "magic"),
                               ("EXECINFO", "execinfo"), ("PIXMAN", "pixman"), ("LIBPNG", "png"),
                               ("LIBXML2", "xml"), ("FONTCONFIG", "fontconfig"), ("FRIBIDI", "fribidi"),
                               ("CAIRO", "cairo"), ("PANGO", "pango"), ("PLUTOVG", "plutovg"),
                               ("LUNASVG", "lunasvg"), ("ALSA", "alsa"),
                               ("DAV1D", "dav1d"), ("VPX", "vpx"), ("OPUS", "opus"), ("HWY", "hwy"), ("BROTLI", "brotli"),
                               ("LCMS2", "lcms2"), ("JXL", "jxl"), ("ASS", "ass"), ("ZIMG", "zimg"),
                               ("BZIP2", "bz2"), ("XZ", "xz"), ("FFMPEG", "ffmpeg"),
                               ("SLANG", "slang"), ("FFTW", "fftw"), ("SAMPLERATE", "samplerate"),
                               ("LIBLO", "lo"), ("OGG", "ogg"), ("VORBIS", "vorbis"), ("THEORA", "theora"),
                               ("SHOUT", "shout"), ("SPEEX", "speex"), ("TIFF", "tiff"), ("WEBP", "webp"),
                               ("PIPEWIRE", "pipewire"), ("FREI0R", "frei0r")]:
            recipe += f'\n$({variable}_OUTPUTS) &:\n'
            recipe += f'\t@for output in $({variable}_OUTPUTS); do mkdir -p "$$(dirname "$$output")"; touch "$$output"; done\n'
            recipe += f'\t@echo {name} >> "$(T)/order"\n'
            if variable in {"HWY", "BROTLI", "JXL"}:
                recipe += f'\t@printf "%s\\n" "$(CMAKE_POLICY_CXXFLAGS)" > "$(T)/{name}.flags"\n'
        (self.work / "libs/GNUmakefile").write_text(recipe)
        with (self.work / "GNUmakefile").open("a") as f:
            f.write('\ngcc:\n\t@echo gcc >> gcc-invocations\n')
        self.target = self.work / "dyne/x86_64-linux-musl"

    def make(self, *args):
        return self.ok(run("make", "--no-print-directory", "-j4", "SDL_PROFILE=headless",
                           *args, cwd=self.work))

    def order(self):
        return (self.target / "order").read_text().splitlines()

    def test_existing_ssl_does_not_skip_other_packages_and_repeat_is_noop(self):
        (self.target / "lib").mkdir(parents=True)
        (self.target / "lib/libssl.a").touch()
        self.make("libs")
        first = self.order()
        self.assertEqual(set(first), {"ssl", "z", "ssh", "curl", "ncurses", "kyoto", "ccache",
                                      "boost", "sqlite", "gmp", "nettle", "gnutls", "sodium", "zmq",
                                      "sdl", "sdlimage", "sdlttf", "freetype", "harfbuzz", "imgui", "readline",
                                      "ffi", "pcre2", "glib", "uuid", "execinfo", "pixman", "png", "xml",
                                      "fontconfig", "fribidi", "cairo", "pango", "plutovg", "lunasvg", "alsa", "magic",
                                      "dav1d", "vpx", "opus", "hwy", "brotli", "lcms2", "jxl", "ass", "zimg",
                                      "bz2", "xz", "ffmpeg", "slang", "fftw", "samplerate", "lo",
                                      "ogg", "vorbis", "theora", "shout", "speex", "tiff", "webp",
                                      "pipewire", "frei0r"})
        self.assertLess(first.index("ssl"), first.index("ssh"))
        self.assertLess(first.index("ssh"), first.index("curl"))
        for dependency, dependent in [("gmp", "nettle"), ("nettle", "gnutls"),
                                      ("z", "gnutls"), ("gnutls", "zmq"), ("sodium", "zmq"),
                                      ("sdl", "sdlimage"), ("sdl", "sdlttf"), ("z", "freetype"),
                                      ("freetype", "harfbuzz"), ("harfbuzz", "sdlttf"), ("sdl", "imgui"),
                                      ("ncurses", "readline"), ("ffi", "glib"), ("pcre2", "glib"),
                                      ("z", "glib"), ("z", "png"), ("z", "magic"), ("xml", "fontconfig"),
                                      ("pixman", "cairo"), ("png", "cairo"), ("fontconfig", "cairo"),
                                      ("cairo", "pango"), ("fribidi", "pango"), ("plutovg", "lunasvg"),
                                      ("hwy", "jxl"), ("brotli", "jxl"), ("lcms2", "jxl"),
                                      ("fontconfig", "ass"), ("alsa", "sdl"),
                                      ("tiff", "sdlimage"), ("webp", "sdlimage"),
                                      ("ogg", "vorbis"), ("vorbis", "theora"),
                                      ("theora", "shout"), ("speex", "shout")]:
            self.assertLess(first.index(dependency), first.index(dependent))
        for dependency in ["dav1d", "vpx", "opus", "jxl", "ass", "zimg", "bz2", "xz", "lunasvg", "gnutls"]:
            self.assertLess(first.index(dependency), first.index("ffmpeg"))
        self.make("libs")
        self.assertEqual(self.order(), first)
        self.assertEqual((self.work / "gcc-invocations").read_text().splitlines(), ["gcc", "gcc"])

    def test_missing_compiler_fails_before_clearing_staged_libraries(self):
        self.target.mkdir(parents=True)
        marker = self.target / "keep-on-preflight-failure"
        marker.write_text("previous build\n")
        (self.work / "dyne/gcc-musl/bin/x86_64-linux-musl-gcc").unlink()
        result = run("make", "libs", "SDL_PROFILE=headless", cwd=self.work)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(marker.read_text(), "previous build\n")

    def test_missing_crypto_rebuilds_ssl_and_dependents(self):
        self.make("libs")
        before = len(self.order())
        (self.target / "lib/libcrypto.a").unlink()
        self.make("libs")
        rebuilt = self.order()[before:]
        self.assertCountEqual(rebuilt, ["ssl", "ssh", "curl", "shout"])
        self.assertLess(rebuilt.index("ssl"), rebuilt.index("ssh"))
        self.assertLess(rebuilt.index("ssh"), rebuilt.index("curl"))
        self.assertLess(rebuilt.index("ssl"), rebuilt.index("shout"))

    def test_flags_rebuild_and_target_build_directories_are_isolated(self):
        self.make("libs")
        before = (self.target / "lib/libcurl.a").stat().st_mtime_ns
        (self.target / "obsolete-header.h").touch()
        self.make("libs", "ARCH=arm-linux-musleabihf")
        other = self.work / "dyne/arm-linux-musleabihf/lib/libcurl.a"
        other_before = other.stat().st_mtime_ns
        self.make("libs", "TARGET_OPT_FLAGS=-O1")
        self.assertEqual(len(self.order()), self.package_count)
        after = (self.target / "lib/libcurl.a").stat().st_mtime_ns
        self.assertGreater(after, before)
        self.assertFalse((self.target / "obsolete-header.h").exists())
        self.make("libs", "TARGET_OPT_FLAGS=-O1")
        self.assertEqual((self.target / "lib/libcurl.a").stat().st_mtime_ns, after)
        self.assertEqual(other.stat().st_mtime_ns, other_before)
        for arch in ["x86_64-linux-musl", "arm-linux-musleabihf"]:
            self.assertTrue((self.work / "build/libs" / arch / self.ssl_package / "input").is_file())

    def test_aarch64_jxl_size_policy_is_private_under_parallel_make(self):
        arch = "aarch64-linux-musl"
        self.make("libs", "ARCH=" + arch, "CXXFLAGS=-O1 -DKEEP")
        target = self.work / "dyne" / arch
        self.assertEqual((target / "jxl.flags").read_text().split(), ["-DKEEP", "-Os"])
        for name in ("hwy", "brotli"):
            self.assertEqual((target / (name + ".flags")).read_text().split(), ["-O1", "-DKEEP"])

    def test_clean_removes_headers_metadata_ncurses_and_kyoto(self):
        self.make("libs")
        (self.target / "include").mkdir(exist_ok=True)
        (self.target / "include/stale.h").touch()
        self.ok(run("make", "-C", "libs", "clean", "SDL_PROFILE=headless", cwd=self.work))
        self.assertFalse(self.target.exists())
        self.assertTrue((self.work / "libs/GNUmakefile").is_file())

    def test_cached_corruption_rejected_even_for_direct_installed_target(self):
        self.make("libs")
        (self.work / ".cache/sources" / self.curl_archive).write_bytes(b"bad cache")
        result = run("make", "-C", "libs", "SDL_PROFILE=headless",
                     str(self.target / "lib/libcurl.a"), cwd=self.work)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("failed SHA-256 verification", result.stdout)

    def test_toolchain_source_state_change_rebuilds_libraries(self):
        self.make("libs")
        before = (self.target / "lib/libcurl.a").stat().st_mtime_ns
        state = self.work / "build/toolchain/x86_64-linux-musl/config"
        state.parent.mkdir(parents=True)
        state.write_text("updated libc source patch\n")
        self.make("libs")
        self.assertGreater((self.target / "lib/libcurl.a").stat().st_mtime_ns, before)

    def test_missing_secure_metadata_reinstalls_and_relinks_dependents(self):
        self.make("libs")
        before = len(self.order())
        (self.target / "lib/pkgconfig/gnutls.pc").unlink()
        self.make("libs")
        self.assertEqual(set(self.order()[before:]), {"gnutls", "zmq", "ffmpeg"})
        before = len(self.order())
        (self.target / "lib/cmake/ZeroMQ/ZeroMQConfig.cmake").unlink()
        self.make("libs")
        self.assertEqual(self.order()[before:], ["zmq"])

    def test_library_patch_change_invalidates_build_and_obsolete_prefix(self):
        self.make("libs")
        marker = self.target / "obsolete.h"
        marker.touch()
        patch = next((self.work / "libs/patches").glob("zeromq-*/*.patch"))
        patch.write_text(patch.read_text() + "\n")
        self.make("libs")
        self.assertFalse(marker.exists())
        self.assertEqual(len(self.order()), self.package_count)

    def test_missing_sdl_metadata_and_font_header_rebuild_dependency_closure(self):
        self.make("libs")
        before = len(self.order())
        (self.target / "lib/cmake/SDL3/SDL3Config.cmake").unlink()
        self.make("libs")
        self.assertEqual(set(self.order()[before:]), {"sdl", "sdlimage", "sdlttf", "imgui"})
        before = len(self.order())
        (self.target / "include/freetype2/ft2build.h").unlink()
        self.make("libs")
        self.assertEqual(set(self.order()[before:]),
                         {"freetype", "harfbuzz", "sdlttf", "fontconfig", "cairo", "pango", "ass", "ffmpeg"})
        before = len(self.order())
        (self.target / "include/imgui/backends/imgui_impl_sdl3.h").unlink()
        self.make("libs")
        self.assertEqual(self.order()[before:], ["imgui"])

    def test_package_patches_and_helpers_invalidate_staged_prefix(self):
        self.make("libs")
        inputs = [next((self.work / "libs/patches").glob("harfbuzz-*/*.patch")),
                  next((self.work / "libs/patches").glob("readline-*/*.patch")),
                  self.work / "libs/cmake/harfbuzzConfig.cmake",
                  self.work / "libs/cmake/imgui/CMakeLists.txt"]
        for package_input in inputs:
            marker = self.target / "obsolete-font-metadata"
            marker.touch()
            package_input.write_text(package_input.read_text() + "\n")
            self.make("libs")
            self.assertFalse(marker.exists())
            self.assertEqual(len(self.order()), self.package_count)

    def test_missing_readline_archives_headers_and_metadata_reinstall_together(self):
        self.make("libs")
        for output in ["lib/libreadline.a", "lib/libhistory.a", "include/readline/readline.h",
                       "include/readline/history.h", "include/readline/rltypedefs.h",
                       "lib/pkgconfig/readline.pc", "lib/pkgconfig/history.pc"]:
            before = len(self.order())
            (self.target / output).unlink()
            self.make("libs")
            self.assertEqual(self.order()[before:], ["readline"])
            self.assertTrue((self.target / output).is_file())

    def test_missing_glib_dependency_or_metadata_reinstalls_the_affected_packages(self):
        self.make("libs")
        for output, rebuilt in [
            ("include/ffitarget.h", ["ffi", "glib"]),
            ("lib/pkgconfig/libpcre2-8.pc", ["pcre2", "glib"]),
            ("lib/glib-2.0/include/glibconfig.h", ["glib"]),
            ("lib/pkgconfig/gio-unix-2.0.pc", ["glib"]),
        ]:
            with self.subTest(output=output):
                before = len(self.order())
                (self.target / output).unlink()
                self.make("libs")
                self.assertEqual(self.order()[before:], rebuilt + ["cairo", "pango"])
                self.assertTrue((self.target / output).is_file())

    def test_missing_svg_metadata_rebuilds_downstream_packages(self):
        self.make("libs")
        for output, rebuilt in [
            ("lib/pkgconfig/cairo-png.pc", ["cairo", "pango"]),
            ("lib/pkgconfig/pangoft2.pc", ["pango"]),
            ("include/plutovg/plutovg.h", ["plutovg", "lunasvg", "ffmpeg"]),
            ("lib/cmake/lunasvg/lunasvgConfig.cmake", ["lunasvg", "ffmpeg"]),
        ]:
            with self.subTest(output=output):
                before = len(self.order())
                (self.target / output).unlink()
                self.make("libs")
                self.assertEqual(self.order()[before:], rebuilt)
                self.assertTrue((self.target / output).is_file())

    def test_missing_ffmpeg_outputs_and_dependencies_rebuild(self):
        self.make("libs")
        for output, rebuilt in [
            ("lib/pkgconfig/libjxl_threads.pc", ["jxl", "ffmpeg"]),
            ("lib/pkgconfig/opus.pc", ["opus", "ffmpeg"]),
            ("bin/ffprobe", ["ffmpeg"]),
            ("include/libavformat/avformat.h", ["ffmpeg"]),
            ("lib/libswscale.a", ["ffmpeg"]),
            ("lib/pkgconfig/libavcodec.pc", ["ffmpeg"]),
        ]:
            with self.subTest(output=output):
                before = len(self.order())
                (self.target / output).unlink()
                self.make("libs")
                self.assertEqual(self.order()[before:], rebuilt)
                self.assertTrue((self.target / output).is_file())

    def test_missing_uuid_outputs_reinstall_together(self):
        self.make("libs")
        for output in ["lib/libuuid.a", "include/uuid/uuid.h", "lib/pkgconfig/uuid.pc"]:
            with self.subTest(output=output):
                before = len(self.order())
                (self.target / output).unlink()
                self.make("libs")
                self.assertEqual(self.order()[before:], ["uuid"])
                self.assertTrue((self.target / output).is_file())

    def test_missing_magic_database_reinstalls_libmagic(self):
        self.make("libs")
        database = self.target / "share/misc/magic.mgc"
        database.unlink()
        before = len(self.order())
        self.make("libs")
        self.assertEqual(self.order()[before:], ["magic"])
        self.assertTrue(database.is_file())


class PackagePolicy(Workspace):
    def test_recipes_select_the_right_optimisation_interface(self):
        arch = "x86_64-linux-musl"
        prefix = self.work / "prefix"
        fixture = self.work / "ignore-installed-prerequisites.mk"
        fixture.write_text(
            'policy-prerequisites:\n'
            '\t@printf "%s\\n" $(B)/config '
            '$(foreach package,$(NCURSES) $(BZIP2) $(ZLIB) $(PIXMAN) $(DAV1D) $(VPX) $(OPUS),'
            '$(B)/$(package)/.extracted) $(MEDIA_CROSS) $(B)/$(FFMPEG)/.patched '
            '$(DAV1D_OUTPUTS) $(VPX_OUTPUTS) $(OPUS_OUTPUTS) $(JXL_OUTPUTS) $(ASS_OUTPUTS) $(ZIMG_OUTPUTS) '
            '$(BZIP2_OUTPUTS) $(XZ_OUTPUTS) $(LUNASVG_OUTPUTS) $(GNUTLS_OUTPUTS) '
            '$(FREETYPE_OUTPUTS) $(HARFBUZZ_OUTPUTS) $(FONTCONFIG_OUTPUTS) '
            '$(FRIBIDI_OUTPUTS) $(LIBXML2_OUTPUTS) $(T)/lib/libz.a\n')
        make = ["make", "--no-print-directory", "-C", str(ROOT / "libs"), "-f", "GNUmakefile",
                "-f", str(fixture), "ARCH=" + arch, "BUILD_ROOT=" + str(self.work / "build"),
                "PREFIX=" + str(prefix), "CCACHE_LAUNCHER=", "MAKE=true"]
        prerequisites = self.ok(run(*make, "policy-prerequisites")).stdout.splitlines()
        env = {key: value for key, value in os.environ.items() if key not in {"CFLAGS", "CXXFLAGS"}}
        targets = [prefix / "lib" / library for library in
                   ["libncursesw.a", "libbz2.a", "libz.a", "libpixman-1.a", "libdav1d.a", "libvpx.a"]]
        for target in [*targets, prefix / "bin/ffmpeg"]:
            package = target.name
            ignore = [f"--old-file={path}" for path in prerequisites if path != str(target)]
            with self.subTest(package=package):
                plan = self.ok(run(*make, "-n", "-o", "fetch", *ignore, str(target), env=env)).stdout
                self.assertIn("-march=x86-64 -mtune=generic", plan)
                self.assertIn("-fstack-protector-all", plan)
                if package in {"libncursesw.a", "libbz2.a", "libz.a"}:
                    self.assertRegex(plan, r'(?:CFLAGS|CMAKE_C_FLAGS)="-O2 ')
                elif package == "libpixman-1.a":
                    self.assertIn("-Doptimization=2", plan)
                    self.assertNotIn('CFLAGS="-O2 ', plan)
                else:
                    self.assertNotRegex(plan, r"(?<![\w/])-O[0-9sg]\b")
                    if package == "libvpx.a":
                        self.assertIn('--extra-cflags="-g0 ', plan)
                        self.assertNotIn(' CFLAGS="', plan)


class ToolchainState(Workspace):
    def test_selected_sources_have_unique_urls_digests_and_compiler_catalog_entries(self):
        digests = {name: digest for digest, name in
                   (line.split() for line in (ROOT / "sources.sha256").read_text().splitlines())}
        urls = {key: locations for key, *locations in
                map(str.split, (ROOT / "sources.urls").read_text().splitlines())}
        self.assertEqual(len(digests), len((ROOT / "sources.sha256").read_text().splitlines()))
        self.assertEqual(len(urls), len((ROOT / "sources.urls").read_text().splitlines()))
        self.assertEqual(set(urls), set(digests))
        self.assertTrue(all(re.fullmatch(r"[0-9a-f]{64}", digest) for digest in digests.values()))
        for locations in urls.values():
            self.assertTrue(locations)
            self.assertEqual(len(locations), len(set(locations)))
            self.assertTrue(all(url.startswith(("https://", "git+https://")) for url in locations))
            self.assertTrue(all("files.dyne.org" not in url for url in locations))
        probe = self.work / "sources.mk"
        probe.write_text('show-sources:\n\t@printf "%s\\n" $(ARCHIVES) config.sub.$(CONFIG_SUB_REV)\n')
        for flavor in ["static-small", "shared-optim"]:
            config = ROOT / "gcc-musl" / ("config." + flavor + ".mak")
            result = self.ok(run("make", "--no-print-directory", "-s", "-C", str(ROOT / "gcc-musl"),
                                 "-f", "Makefile", "-f", str(config), "-f", str(probe), "show-sources"))
            names = result.stdout.splitlines()
            self.assertEqual(len(names), 8)
            for name in names:
                self.assertIn(name, urls)
                self.assertTrue((ROOT / "gcc-musl/hashes" / (name + ".sha1")).is_file())

    def test_new_hashes_and_patches_are_visible_while_generated_sources_are_ignored(self):
        self.ok(run("git", "init", "-q", cwd=self.work))
        shutil.copy(ROOT / ".gitignore", self.work / ".gitignore")
        (self.work / "gcc-musl").mkdir()
        shutil.copy(ROOT / "gcc-musl/.gitignore", self.work / "gcc-musl/.gitignore")
        for name in ["gcc-musl/hashes/new.tar.xz.sha1", "gcc-musl/patches/gcc-99/fix.diff"]:
            self.assertNotEqual(run("git", "check-ignore", "-q", name, cwd=self.work).returncode, 0)
        for name in ["gcc-musl/gcc-99/source.c", "gcc-musl/config.mak", "gcc-musl/sources/gcc-99.tar.xz"]:
            self.ok(run("git", "check-ignore", "-q", name, cwd=self.work))

    def test_target_tuple_does_not_override_leaf_project_architecture(self):
        leaf = self.work / "leaf.mk"
        leaf.write_text('ARCH = x86_64\nleaf:\n\t@printf "%s\\n" "$(ARCH)" "$(CFLAGS)"\n')
        probe = self.work / "probe.mk"
        probe.write_text('probe:\n\t@$(MAKE) --no-print-directory -f ' + str(leaf) + ' leaf\n')
        result = self.ok(run("make", "--no-print-directory", "-C", str(ROOT / "gcc-musl"),
                             "-f", "Makefile", "-f", str(probe), "probe",
                             "ARCH=x86_64-linux-musl", "CFLAGS=-Os -DKEPT"))
        self.assertEqual(result.stdout, "x86_64\n-Os -DKEPT\n")

    def test_legacy_flavor_does_not_leak_into_musl_configure_arguments(self):
        fixture = self.work / "options.mk"
        fixture.write_text('show-options:\n\t@printf "%s\\n" "$(BUILD_FLAVOR)" "$(MUSL_CONFIG)"\n')
        result = self.ok(run("make", "--no-print-directory", "-f", str(ROOT / "GNUmakefile"),
                             "-f", str(fixture), "show-options", "MUSL_CONFIG=shared-optim"))
        self.assertEqual(result.stdout, "shared-optim\n\n")

    def test_legacy_flavor_child_receives_libc_flags_instead_of_flavor_name(self):
        fixture = self.work / "child.mk"
        fixture.write_text('show-child:\n\t@$(MAKE) --no-print-directory -s -C gcc-musl '
                           '-f Makefile -f config.static-small.mak print-config\n')
        result = self.ok(run("make", "--no-print-directory", "-f", str(ROOT / "GNUmakefile"),
                             "-f", str(fixture), "show-child", "MUSL_CONFIG=static-small"))
        line = next(line for line in result.stdout.splitlines() if line.startswith("MUSL_CFLAGS="))
        self.assertIn('-fPIC', line)
        self.assertNotIn('static-small', line)

    def test_host_bootstrap_libc_and_gcc_defaults_have_separate_channels(self):
        arches = ["x86_64-linux-musl", "arm-linux-musleabihf",
                  "aarch64-linux-musl", "riscv64-linux-musl"]
        for arch in arches:
            with self.subTest(arch=arch):
                result = self.ok(run("make", "-s", "-C", str(ROOT / "gcc-musl"),
                                     "-f", "Makefile", "-f", "config.static-small.mak",
                                     "print-config", "ARCH=" + arch, "CFLAGS=-march=native",
                                     "CFLAGS_FOR_TARGET=-O1"))
                config = dict(line.split("=", 1) for line in result.stdout.splitlines()
                              if "=" in line)
                self.assertEqual(config["HOST_CFLAGS"].split(),
                                 ["-g0", "-Os", "-march=x86-64", "-mtune=generic"])
                self.assertIn('CFLAGS="' + config["HOST_CFLAGS"] + '"', config["COMMON_CONFIG"])
                cpu = ["-march=x86-64", "-mtune=generic"] if arch == arches[0] else []
                self.assertEqual(config["MUSL_CFLAGS"].split(), ["-fPIC"] + cpu)
                expected = ["--with-arch=x86-64", "--with-tune=generic"] if cpu else []
                self.assertEqual(config["GCC_TARGET_CPU_CONFIG"].split(), expected)
                self.assertEqual(config["CFLAGS_FOR_TARGET"], "-O1")

    def test_shared_flavor_retains_explicit_host_native_optimisation(self):
        result = self.ok(run("make", "-s", "-C", str(ROOT / "gcc-musl"),
                             "-f", "Makefile", "-f", "config.shared-optim.mak",
                             "print-config", "ARCH=x86_64-linux-musl"))
        self.assertIn("HOST_CFLAGS=-g0 -O3 -march=native\n", result.stdout)
        self.assertIn("MUSL_CFLAGS=-fPIC -march=x86-64 -mtune=generic\n", result.stdout)

    def test_external_sources_are_not_populated_or_modified(self):
        external = self.work / "immutable-sources"
        result = run("make", "-C", str(ROOT / "gcc-musl"), "fetch-sources", "SOURCES=" + str(external))
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("immutable SOURCES", result.stdout)
        self.assertFalse(external.exists())

    def test_changed_configuration_invalidates_only_selected_target(self):
        (self.work / "scripts").mkdir()
        shutil.copy(ROOT / "scripts/toolchain-state.sh", self.work / "scripts/toolchain-state.sh")
        for name in ["GNUmakefile", "sources.sha256", "gcc-musl/config.mak",
                     "gcc-musl/litecross/Makefile", "gcc-musl/patches/gcc/fix.diff",
                     "scripts/compiler-cache.sh"]:
            p = self.work / name
            p.parent.mkdir(parents=True, exist_ok=True)
            p.write_text("fixture\n")
        makefile = self.work / "gcc-musl/Makefile"
        makefile.write_text('HOST_CFLAGS ?= -Os\nprint-config:\n'
                            '\t@printf "%s\\n" "HOST_CFLAGS=$(HOST_CFLAGS)"\n')
        script = str(ROOT / "scripts/toolchain-state.sh")
        arch = "arm-linux-musleabihf"
        self.ok(run("sh", script, arch, cwd=self.work))
        selected = self.work / "gcc-musl/build/local" / arch
        selected.mkdir(parents=True)
        (selected / ".lc_built").touch()
        other = self.work / "gcc-musl/build/local/x86_64-linux-musl"
        other.mkdir()
        self.ok(run("sh", script, arch, cwd=self.work))
        self.assertTrue((selected / ".lc_built").exists())
        changed = dict(os.environ, HOST_CFLAGS="-O1")
        self.ok(run("sh", script, arch, cwd=self.work, env=changed))
        self.assertFalse(selected.exists())
        self.assertTrue(other.exists())
        selected.mkdir()
        (selected / ".lc_built").touch()
        self.ok(run("sh", script, arch, cwd=self.work, env=changed))
        self.assertTrue((selected / ".lc_built").exists())


class Preparation(Workspace):
    def setUp(self):
        super().setUp()
        self.arch = "arm-linux-musleabihf"
        self.compiler = self.work / "dyne/gcc-musl"
        self.target = self.work / "dyne" / self.arch
        (self.compiler / "bin").mkdir(parents=True)
        (self.compiler / self.arch / "lib").mkdir(parents=True)
        (self.target / "lib").mkdir(parents=True)
        (self.work / "README.md").write_text("[Documentation](https://example.org)\n")
        shutil.copy(ROOT / "settings.cmake", self.work / "settings.cmake")
        (self.work / "input.c").write_text("int main(void) {return 0;}\n")
        self.ok(run("cc", "input.c", "-o", str(self.compiler / "bin/compiler"), cwd=self.work))
        shutil.copy(self.compiler / "bin/compiler", self.target / "lib/a file with spaces")
        script = '#!/bin/sh\nprintf "%s\\n" "$*" >> "' + str(self.work / "stripped") + '"\n'
        self.stripper = self.compiler / "bin" / (self.arch + "-strip")
        self.stripper.write_text(script)
        self.stripper.chmod(0o755)
        self.host = self.work / "host-strip"
        self.host.write_text(script.replace("stripped", "host-stripped"))
        self.host.chmod(0o755)
        self.env = dict(os.environ, HOST_STRIP=str(self.host))

    def test_foreign_pruning_correct_strip_tools_and_readmes(self):
        for directory in [self.compiler / self.arch / "lib", self.target / "lib"]:
            (directory / "libbad.so.1").write_text("prune")
            (directory / "libbad.so").symlink_to("libbad.so.1")
            (directory / "libbad.la").write_text("prune")
        other = self.compiler / "x86_64-linux-musl/lib"
        other.mkdir(parents=True)
        (other / "libkeep.so").write_text("other target")
        self.ok(run("bash", str(ROOT / "prepare.sh"), self.arch, cwd=self.work, env=self.env))
        self.assertFalse((self.target / "lib/libbad.so").is_symlink())
        self.assertFalse((self.compiler / self.arch / "lib/libbad.so.1").exists())
        self.assertTrue((other / "libkeep.so").exists())
        self.assertIn("a file with spaces", (self.work / "stripped").read_text())
        self.assertIn("bin/compiler", (self.work / "host-stripped").read_text())
        self.assertEqual((self.compiler / "README.txt").read_text(), "Documentation\n")
        self.assertEqual((self.target / "README.txt").read_bytes(), (self.compiler / "README.txt").read_bytes())

    def test_strip_error_propagates(self):
        self.env["HOST_STRIP"] = "/bin/false"
        self.assertNotEqual(run("bash", str(ROOT / "prepare.sh"), self.arch,
                                cwd=self.work, env=self.env).returncode, 0)

    def test_host_binutils_inside_target_directory_use_host_strip(self):
        directory = self.compiler / self.arch / "bin"
        directory.mkdir()
        shutil.copy(self.compiler / "bin/compiler", directory / "readelf")
        self.ok(run("bash", str(ROOT / "prepare.sh"), self.arch, cwd=self.work, env=self.env))
        self.assertIn(self.arch + "/bin/readelf", (self.work / "host-stripped").read_text())
        self.assertNotIn(self.arch + "/bin/readelf", (self.work / "stripped").read_text())

    def test_wayland_scanner_in_target_prefix_uses_host_strip(self):
        directory = self.target / "bin"
        directory.mkdir()
        shutil.copy(self.compiler / "bin/compiler", directory / "wayland-scanner")
        self.ok(run("bash", str(ROOT / "prepare.sh"), self.arch, cwd=self.work, env=self.env))
        scanner_path = self.arch + "/bin/wayland-scanner"
        self.assertIn(scanner_path, (self.work / "host-stripped").read_text())
        self.assertNotIn(scanner_path, (self.work / "stripped").read_text())
        self.assertIn("a file with spaces", (self.work / "stripped").read_text())

    def test_invalid_target_is_rejected(self):
        self.assertNotEqual(run("bash", str(ROOT / "prepare.sh"), "../escape",
                                cwd=self.work, env=self.env).returncode, 0)

    def test_preparation_removes_build_host_paths_from_library_metadata(self):
        metadata = self.target / "lib/pkgconfig/libcurl.pc"
        metadata.parent.mkdir()
        metadata.write_text(f"prefix=/home/runner/work/musl/musl/dyne/{self.arch}\n"
                            "Libs: -L${prefix}/lib -lcurl -lssh2 -lz -lcrypto\n")
        protocol = self.target / "share/pkgconfig/xproto.pc"
        protocol.parent.mkdir(parents=True)
        protocol.write_text(f"prefix=/home/runner/work/musl/musl/dyne/{self.arch}\n"
                            "includedir=${prefix}/include\n")
        self.ok(run("bash", str(ROOT / "prepare.sh"), self.arch, cwd=self.work, env=self.env))
        self.assertIn("prefix=${pcfiledir}/../..", metadata.read_text())
        self.assertNotIn("/home/runner", metadata.read_text())
        self.assertIn("prefix=${pcfiledir}/../..", protocol.read_text())
        self.assertNotIn("/home/runner", protocol.read_text())


class Release(Workspace):
    def publication_step(self, draft):
        import yaml
        workflow = yaml.load((ROOT / ".github/workflows/main.yml").read_text(), Loader=yaml.BaseLoader)
        step = next(s for s in workflow["jobs"]["release"]["steps"]
                    if s.get("name") == "Stage GitHub release assets for recoverable publication")
        (self.work / "release-notes.txt").write_text("Release notes\n")
        executable = self.work / "gh"
        executable.write_text('#!/bin/sh\nif [ "$2" = view ]; then printf "%s\\n" "' + draft +
                              '"; else printf "%s\\n" "$*" >> operations; fi\n')
        executable.chmod(0o755)
        env = dict(os.environ, PATH=str(self.work) + os.pathsep + os.environ["PATH"], RELEASE_TAG="v1.2.3")
        return run("bash", "-e", "-o", "pipefail", "-c", step["run"], cwd=self.work, env=env)

    def test_published_assets_cannot_be_replaced(self):
        self.assertNotEqual(self.publication_step("false").returncode, 0)
        self.assertFalse((self.work / "operations").exists())

    def test_draft_assets_can_be_retried(self):
        self.ok(self.publication_step("true"))
        operations = (self.work / "operations").read_text()
        self.assertIn("release upload v1.2.3", operations)
        self.assertIn("release/SOURCE-ARCHIVES.tsv", operations)

    def test_source_manifest_uses_canonical_urls_and_exact_filenames(self):
        script = ROOT / "scripts/source-manifest.py"
        result = subprocess.run(["python3", script],
                                input="gcc-16.2.0.tar.xz\nconfig.sub.3d5db9ebe860\ngcc-16.2.0.tar.xz\n",
                                text=True, capture_output=True, check=True)
        rows = [line.split("\t") for line in result.stdout.splitlines()]
        self.assertEqual([row[0] for row in rows], ["config.sub", "gcc-16.2.0.tar.xz"])
        self.assertEqual(rows[1][1], "https://gcc.gnu.org/pub/gcc/releases/gcc-16.2.0/gcc-16.2.0.tar.xz")
        for _, _, digest in rows:
            self.assertRegex(digest, r"^[0-9a-f]{64}$")
        unknown = subprocess.run(["python3", script], input="unlisted.tar.gz\n", text=True, capture_output=True)
        self.assertNotEqual(unknown.returncode, 0)
        self.assertIn("Missing source provenance", unknown.stderr)

    def test_archive_rejects_missing_layout_shared_libraries_and_path_traversal(self):
        spec = importlib.util.spec_from_file_location("check_archive", ROOT / "scripts/check-archive.py")
        checker = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(checker)
        prefix = "dyne/x86_64-linux-musl/"
        cases = {
            "dyne/README.txt": "missing package files",
            "../escape": "unexpected archive path",
            prefix + "lib/libbad.so.1": "unexpected target shared library",
            prefix + "share/firefox/root/usr/lib/firefox/firefox": "obsolete SDK package",
            prefix + "lib/libmozjs-161.a": "obsolete SDK package",
        }
        for name, message in cases.items():
            archive = self.work / "bad.tar.xz"
            with tarfile.open(archive, "w:xz") as output:
                entry = tarfile.TarInfo(name)
                entry.size = 1
                output.addfile(entry, io.BytesIO(b"x"))
            with self.assertRaisesRegex(ValueError, message):
                checker.check("x86_64-linux-musl", archive)

    def test_manifest_has_one_archive_per_target_and_reruns_cleanly(self):
        for suffix in ["x86_64", "arm_hf", "arm_64", "riscv_64"]:
            name = f"dyne-gcc-musl-{suffix}.tar.xz"
            (self.work / name).write_bytes(name.encode())
        script = str(ROOT / "scripts/release-checksums.sh")
        self.ok(run("bash", script, str(self.work)))
        first = (self.work / "SHA256SUMS.txt").read_bytes()
        self.assertEqual(len(first.splitlines()), 4)
        self.ok(run("bash", script, str(self.work)))
        self.assertEqual((self.work / "SHA256SUMS.txt").read_bytes(), first)
        extra = self.work / "dyne-gcc-musl-arm_hf-static-x11.tar.xz"
        extra.write_bytes(b"obsolete profile archive")
        self.assertNotEqual(run("bash", script, str(self.work)).returncode, 0)
        extra.unlink()
        (self.work / "dyne-gcc-musl-arm_hf.tar.xz").unlink()
        self.assertNotEqual(run("bash", script, str(self.work)).returncode, 0)

    def test_retry_tag_must_match_built_commit(self):
        self.ok(run("git", "init", "-q", cwd=self.work))
        for name, value in [("user.name", "Fixture"), ("user.email", "test@example.org")]:
            self.ok(run("git", "config", name, value, cwd=self.work))
        self.ok(run("git", "commit", "--allow-empty", "-m", "one", cwd=self.work))
        self.ok(run("git", "tag", "v1.0.0", cwd=self.work))
        script = str(ROOT / "scripts/assert-release-tag.sh")
        self.ok(run("bash", script, "v1.0.0", "HEAD", cwd=self.work))
        self.ok(run("git", "commit", "--allow-empty", "-m", "two", cwd=self.work))
        self.assertNotEqual(run("bash", script, "v1.0.0", "HEAD", cwd=self.work).returncode, 0)
        self.assertNotEqual(run("bash", script, "1.0.0", "HEAD", cwd=self.work).returncode, 0)

    def test_release_graph_validates_before_tagging_and_never_deletes_tags(self):
        import yaml
        workflow = yaml.load((ROOT / ".github/workflows/main.yml").read_text(), Loader=yaml.BaseLoader)
        jobs = workflow["jobs"]
        self.assertIn("pull_request", workflow["on"])
        self.assertEqual(jobs["sources"]["needs"], "checks")
        self.assertEqual(jobs["gcc-musl-build"]["needs"], "sources")
        fetch_sources = next(step["run"] for step in jobs["sources"]["steps"]
                             if step.get("name") == "Fetch and verify compiler and library sources")
        for target in jobs["gcc-musl-build"]["strategy"]["matrix"]["include"]:
            self.assertIn(target["target"], fetch_sources)
        self.assertNotIn("if", jobs["gcc-musl-build"])
        self.assertIn("gcc-musl-build", jobs["release"]["needs"])
        self.assertFalse(any("delete-tag" in json.dumps(job) for job in jobs.values()))
        config = json.loads((ROOT / ".releaserc").read_text())
        self.assertEqual(config["tagFormat"], "v${version}")
        steps = jobs["release"]["steps"]
        checksum = next(i for i, s in enumerate(steps) if "release-checksums.sh" in s.get("run", ""))
        tagging = next(i for i, s in enumerate(steps) if s.get("id") == "semantic-release")
        self.assertLess(checksum, tagging)


class CMakeSettings(Workspace):
    def test_release_compiler_commands_keep_baseline_or_explicit_overrides(self):
        arch = "x86_64-linux-musl"
        toolchain = self.work / "dyne/gcc-musl"
        (toolchain / "bin").mkdir(parents=True)
        (toolchain / arch).symlink_to("/")
        for tool in ("gcc", "g++", "ar", "ranlib"):
            (toolchain / "bin" / f"{arch}-{tool}").symlink_to(shutil.which(tool))
        (self.work / "CMakeLists.txt").write_text(
            'cmake_minimum_required(VERSION 3.20)\nproject(Fixture C CXX)\n'
            'add_executable(probe main.c probe.cc)\n'
            'set_target_properties(probe PROPERTIES POSITION_INDEPENDENT_CODE ON)\n')
        (self.work / "main.c").write_text("int main(void) { return 0; }\n")
        (self.work / "probe.cc").write_text("int probe() { return 0; }\n")
        env = {key: value for key, value in os.environ.items() if key not in {"CFLAGS", "CXXFLAGS"}}
        for name, options, environment in [
                ("default", [], env),
                ("override", ["-DCMAKE_C_FLAGS=-O1 -DKEEP_C"],
                 dict(env, CFLAGS="-O3", CXXFLAGS="-Os -DKEEP_CXX"))]:
            build = self.work / name
            with self.subTest(name=name):
                self.ok(run("cmake", "-S", str(self.work), "-B", str(build),
                            "-DCMAKE_TOOLCHAIN_FILE=" + str(ROOT / "settings.cmake"),
                            "-DROOT=" + str(self.work), "-DCCACHE=OFF", "-DFORCE_STATIC=ON",
                            "-DCMAKE_EXPORT_COMPILE_COMMANDS=ON", *options, env=environment))
                self.ok(run("cmake", "--build", str(build)))
                commands = json.loads((build / "compile_commands.json").read_text())
                for command in commands:
                    flags = command["command"].split()
                    self.assertIn("-DNDEBUG", flags)
                    self.assertIn("-fPIE", flags)
                    optimisation = [flag for flag in flags if flag.startswith("-O")]
                    if name == "default":
                        self.assertEqual(optimisation, ["-O2"])
                        self.assertTrue({"-march=x86-64", "-mtune=generic", "-fstack-protector-all",
                                         "-D_FORTIFY_SOURCE=2", "-fno-strict-overflow"} <= set(flags))
                    elif command["file"].endswith(".c"):
                        self.assertEqual(optimisation, ["-O1"])
                        self.assertIn("-DKEEP_C", flags)
                    else:
                        self.assertEqual(optimisation, ["-Os"])
                        self.assertIn("-DKEEP_CXX", flags)
                self.assertIn("statically linked", self.ok(run("file", str(build / "probe"))).stdout)

    def test_host_ccache_lookup_ignores_target_package_binary(self):
        host_bin = self.work / "host/bin"
        target_bin = self.work / "dyne/arm-linux-musleabihf/bin"
        for directory in [host_bin, target_bin]:
            directory.mkdir(parents=True)
            executable = directory / "ccache"
            executable.write_text("#!/bin/sh\nexit 99\n")
            executable.chmod(0o755)
        (self.work / "CMakeLists.txt").write_text(
            'cmake_minimum_required(VERSION 3.20)\nproject(Fixture NONE)\n'
            'file(WRITE "${CMAKE_BINARY_DIR}/launcher" "${CMAKE_C_COMPILER_LAUNCHER}")\n')
        self.ok(run("cmake", "-S", str(self.work), "-B", str(self.work / "build"),
                    "-DCMAKE_TOOLCHAIN_FILE=" + str(ROOT / "settings.cmake"),
                    "-DROOT=" + str(self.work), "-DARCH=arm-linux-musleabihf", "-DCCACHE=ON",
                    env=dict(os.environ, PATH=str(host_bin) + os.pathsep + os.environ["PATH"])))
        self.assertEqual((self.work / "build/launcher").read_text(), str(host_bin / "ccache"))

    def test_documented_install_option_sysroot_and_user_flags(self):
        (self.work / "CMakeLists.txt").write_text(
            'cmake_minimum_required(VERSION 3.20)\nproject(Fixture NONE)\n'
            'file(WRITE "${CMAKE_BINARY_DIR}/result" '
            '"${CMAKE_INSTALL_PREFIX}\\n${CMAKE_SYSROOT}\\n${CMAKE_C_FLAGS}\\n${CMAKE_SYSTEM_PROCESSOR}\\n$ENV{PKG_CONFIG_LIBDIR}\\n$ENV{PKG_CONFIG_PATH}\\n$ENV{PKG_CONFIG_SYSROOT_DIR}\\n")\n')
        self.ok(run("cmake", "-S", str(self.work), "-B", str(self.work / "build"),
                    "-DCMAKE_TOOLCHAIN_FILE=" + str(ROOT / "settings.cmake"),
                    "-DROOT=" + str(self.work), "-DARCH=aarch64-linux-musl",
                    "-DCCACHE=OFF", "-DFOR_MUSL_DYNE=ON", "-DCMAKE_C_FLAGS=-DCUSTOM",
                    env=dict(os.environ, PKG_CONFIG_PATH="/host/packages",
                             PKG_CONFIG_LIBDIR="/host/lib", PKG_CONFIG_SYSROOT_DIR="/host/sysroot")))
        values = (self.work / "build/result").read_text().splitlines()
        self.assertEqual(values, [str(self.work / "dyne/aarch64-linux-musl"),
                                  str(self.work / "dyne/gcc-musl/aarch64-linux-musl"),
                                  "-DCUSTOM", "aarch64",
                                  str(self.work / "dyne/aarch64-linux-musl/lib/pkgconfig") + ":" +
                                  str(self.work / "dyne/aarch64-linux-musl/share/pkgconfig"), "", ""])


if __name__ == "__main__":
    unittest.main()
