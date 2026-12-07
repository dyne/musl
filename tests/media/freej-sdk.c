#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include <SDL3/SDL.h>
#include <SDL3_image/SDL_image.h>
#include <fftw3.h>
#include <frei0r/bundle.h>
#include <lo/lo.h>
#include <ogg/ogg.h>
#include <pipewire/pipewire.h>
#include <samplerate.h>
#include <shout/shout.h>
#include <slang.h>
#include <theora/theora.h>
#include <tiffio.h>
#include <vorbis/vorbisenc.h>
#include <webp/encode.h>

static void check(int condition, const char *description)
{
    if (!condition) {
        fprintf(stderr, "%s\n", description);
        exit(EXIT_FAILURE);
    }
}

static void check_pixel(SDL_Surface *surface, const char *codec)
{
    Uint8 red, green, blue;
    check(surface && SDL_ReadSurfacePixel(surface, 0, 0, &red, &green, &blue, NULL), codec);
    check(red == 15 && green == 63 && blue == 127, codec);
    SDL_DestroySurface(surface);
}

static void check_sdl(void)
{
    int alsa = 0;
    for (int i = 0; i < SDL_GetNumAudioDrivers(); i++)
        alsa |= strcmp(SDL_GetAudioDriver(i), "alsa") == 0;
    check(alsa, "SDL ALSA audio driver");

    uint8_t rgb[] = {15, 63, 127};
    uint8_t *webp = NULL;
    size_t size = WebPEncodeLosslessRGB(rgb, 1, 1, 3, &webp);
    check(size > 0, "WebP fixture encoding");
    check_pixel(IMG_Load_IO(SDL_IOFromConstMem(webp, size), true), "SDL_image WebP decode");
    WebPFree(webp);

    char path[] = "/tmp/dyne-tiff-XXXXXX";
    int fd = mkstemp(path);
    check(fd >= 0, "TIFF fixture creation");
    TIFF *tiff = TIFFFdOpen(fd, path, "w");
    check(tiff != NULL, "TIFF fixture opening");
    TIFFSetField(tiff, TIFFTAG_IMAGEWIDTH, 1);
    TIFFSetField(tiff, TIFFTAG_IMAGELENGTH, 1);
    TIFFSetField(tiff, TIFFTAG_SAMPLESPERPIXEL, 3);
    TIFFSetField(tiff, TIFFTAG_BITSPERSAMPLE, 8);
    TIFFSetField(tiff, TIFFTAG_PLANARCONFIG, PLANARCONFIG_CONTIG);
    TIFFSetField(tiff, TIFFTAG_PHOTOMETRIC, PHOTOMETRIC_RGB);
    TIFFSetField(tiff, TIFFTAG_COMPRESSION, COMPRESSION_ADOBE_DEFLATE);
    check(TIFFWriteScanline(tiff, rgb, 0, 0) >= 0, "TIFF fixture encoding");
    TIFFClose(tiff);
    SDL_Surface *surface = IMG_Load(path);
    unlink(path);
    check_pixel(surface, "SDL_image TIFF decode");
}

int main(void)
{
    check(SDL_GetVersion() >= SDL_VERSIONNUM(3, 4, 20), "SDL version");
    check_sdl();
    check(SLang_Version >= 20303, "S-Lang");
    check(src_is_valid_ratio(0.5), "libsamplerate");
    lo_message message = lo_message_new();
    check(message && lo_message_add_int32(message, 42) == 0, "liblo");
    lo_message_free(message);

    double samples[4] = {1, 0, 0, 0};
    fftw_complex transformed[3];
    fftw_plan fft = fftw_plan_dft_r2c_1d(4, samples, transformed, FFTW_ESTIMATE);
    check(fft != NULL, "FFTW plan");
    fftw_execute(fft);
    check(transformed[0][0] == 1, "FFTW transform");
    fftw_destroy_plan(fft);

    ogg_stream_state ogg;
    check(ogg_stream_init(&ogg, 1) == 0, "Ogg stream");
    ogg_stream_clear(&ogg);
    vorbis_info vorbis;
    vorbis_info_init(&vorbis);
    check(vorbis_encode_init_vbr(&vorbis, 2, 48000, 0.3f) == 0, "Vorbis encoder");
    vorbis_info_clear(&vorbis);
    check(theora_version_number() != 0, "Theora");
    shout_init();
    shout_t *shout = shout_new();
    check(shout != NULL, "libshout");
    shout_free(shout);
    shout_shutdown();

    pw_init(NULL, NULL);
    struct pw_loop *loop = pw_loop_new(NULL);
    check(loop != NULL, "PipeWire built-in SPA support");
    struct pw_context *context = pw_context_new(loop, NULL, 0);
    check(context != NULL, "PipeWire native client context");
    pw_context_destroy(context);
    pw_loop_destroy(loop);
    pw_deinit();
    check(f0r_bundle_plugin_count() == 3, "FreeJ frei0r bundle");
    return 0;
}
