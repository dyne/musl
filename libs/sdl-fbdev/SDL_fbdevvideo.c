/* SPDX-License-Identifier: Zlib */
#include "SDL_internal.h"
#include "../SDL_sysvideo.h"

#include <errno.h>
#include <fcntl.h>
#include <linux/fb.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <unistd.h>

struct SDL_VideoData
{
    int fd;
    void *mapping;
    size_t mapping_size;
    size_t offset;
    size_t pitch;
    SDL_PixelFormat format;
    int width;
    int height;
    SDL_Window *window;
    SDL_Surface *buffer;
};

static Uint32 FBDEV_ChannelMask(struct fb_bitfield channel, Uint32 bpp)
{
    if (!channel.length || channel.length > 10 || channel.offset >= bpp ||
        channel.length > bpp - channel.offset || channel.msb_right) {
        return 0;
    }
    return ((1u << channel.length) - 1u) << channel.offset;
}

static bool FBDEV_VideoInit(SDL_VideoDevice *device)
{
    struct SDL_VideoData *data = device->internal;
    struct fb_fix_screeninfo fixed;
    struct fb_var_screeninfo var;
    SDL_DisplayMode mode;

    data->fd = open("/dev/fb0", O_RDWR | O_CLOEXEC);
    if (data->fd < 0) {
        return SDL_SetError("Opening /dev/fb0: %s", strerror(errno));
    }
    if (ioctl(data->fd, FBIOGET_FSCREENINFO, &fixed) < 0 ||
        ioctl(data->fd, FBIOGET_VSCREENINFO, &var) < 0) {
        return SDL_SetError("Querying /dev/fb0: %s", strerror(errno));
    }
    if (fixed.type != FB_TYPE_PACKED_PIXELS || fixed.visual != FB_VISUAL_TRUECOLOR ||
        var.grayscale || var.nonstd || (var.vmode & FB_VMODE_YWRAP) ||
        (var.bits_per_pixel != 16 && var.bits_per_pixel != 24 && var.bits_per_pixel != 32)) {
        return SDL_SetError("/dev/fb0 needs an unwrapped 16-, 24- or 32-bit packed true-color mode");
    }

    const Uint32 red = FBDEV_ChannelMask(var.red, var.bits_per_pixel);
    const Uint32 green = FBDEV_ChannelMask(var.green, var.bits_per_pixel);
    const Uint32 blue = FBDEV_ChannelMask(var.blue, var.bits_per_pixel);
    const Uint32 alpha = FBDEV_ChannelMask(var.transp, var.bits_per_pixel);
    if (!red || !green || !blue || (var.transp.length && !alpha)) {
        return SDL_SetError("Invalid color masks on /dev/fb0");
    }
    data->format = SDL_GetPixelFormatForMasks(var.bits_per_pixel, red, green, blue, alpha);
    if (!data->format) {
        return SDL_SetError("Unsupported pixel format on /dev/fb0");
    }

    const Uint64 bytes = var.bits_per_pixel / 8;
    const Uint64 right = (Uint64)var.xoffset + var.xres;
    const Uint64 bottom = (Uint64)var.yoffset + var.yres;
    if (!var.xres || !var.yres || var.xres > SDL_MAX_SINT32 || var.yres > SDL_MAX_SINT32 ||
        right > var.xres_virtual || bottom > var.yres_virtual ||
        right * bytes > fixed.line_length) {
        return SDL_SetError("Invalid virtual screen geometry on /dev/fb0");
    }
    if ((bottom - 1) * fixed.line_length + right * bytes > fixed.smem_len ||
        fixed.smem_len > (size_t)SDL_MAX_SINT32) {
        return SDL_SetError("Visible screen does not fit video memory on /dev/fb0");
    }

    data->mapping_size = fixed.smem_len;
    data->mapping = mmap(NULL, data->mapping_size, PROT_READ | PROT_WRITE, MAP_SHARED, data->fd, 0);
    if (data->mapping == MAP_FAILED) {
        return SDL_SetError("Mapping /dev/fb0: %s", strerror(errno));
    }
    data->offset = (size_t)var.yoffset * fixed.line_length + (size_t)var.xoffset * bytes;
    data->pitch = fixed.line_length;
    data->width = (int)var.xres;
    data->height = (int)var.yres;

    SDL_zero(mode);
    mode.format = data->format;
    mode.w = data->width;
    mode.h = data->height;
    return SDL_AddBasicVideoDisplay(&mode) != 0;
}

static void FBDEV_VideoQuit(SDL_VideoDevice *device)
{
    struct SDL_VideoData *data = device->internal;
    if (data->mapping != MAP_FAILED) {
        munmap(data->mapping, data->mapping_size);
    }
    if (data->fd >= 0) {
        close(data->fd);
    }
}

static bool FBDEV_CreateWindow(SDL_VideoDevice *device, SDL_Window *window, SDL_PropertiesID props)
{
    struct SDL_VideoData *data = device->internal;
    (void)props;
    if (data->window) {
        return SDL_SetError("fbdev supports one fullscreen window");
    }
    data->window = window;
    return true;
}

static void FBDEV_DestroyWindow(SDL_VideoDevice *device, SDL_Window *window)
{
    if (device->internal->window == window) {
        device->internal->window = NULL;
    }
}

static void FBDEV_GetWindowSizeInPixels(SDL_VideoDevice *device, SDL_Window *window, int *w, int *h)
{
    (void)window;
    *w = device->internal->width;
    *h = device->internal->height;
}

static bool FBDEV_CreateWindowFramebuffer(SDL_VideoDevice *device, SDL_Window *window,
                                          SDL_PixelFormat *format, void **pixels, int *pitch)
{
    struct SDL_VideoData *data = device->internal;
    (void)window;
    SDL_Surface *buffer = SDL_CreateSurface(data->width, data->height, data->format);
    if (!buffer) {
        return false;
    }
    SDL_DestroySurface(data->buffer);
    data->buffer = buffer;
    *format = buffer->format;
    *pixels = buffer->pixels;
    *pitch = buffer->pitch;
    return true;
}

static bool FBDEV_UpdateWindowFramebuffer(SDL_VideoDevice *device, SDL_Window *window,
                                          const SDL_Rect *rects, int numrects)
{
    struct SDL_VideoData *data = device->internal;
    (void)window;
    if (!data->buffer) {
        return SDL_SetError("No fbdev window surface");
    }
    const SDL_Rect bounds = { 0, 0, data->width, data->height };
    const size_t bytes = SDL_BYTESPERPIXEL(data->format);
    Uint8 *display = (Uint8 *)data->mapping + data->offset;
    const Uint8 *pixels = data->buffer->pixels;
    for (int i = 0; i < numrects; ++i) {
        SDL_Rect rect;
        if (SDL_GetRectIntersection(&bounds, &rects[i], &rect)) {
            for (int y = rect.y; y < rect.y + rect.h; ++y) {
                const size_t x = (size_t)rect.x * bytes;
                SDL_memcpy(display + (size_t)y * data->pitch + x,
                           pixels + (size_t)y * data->buffer->pitch + x,
                           (size_t)rect.w * bytes);
            }
        }
    }
    return true;
}

static void FBDEV_DestroyWindowFramebuffer(SDL_VideoDevice *device, SDL_Window *window)
{
    struct SDL_VideoData *data = device->internal;
    if (data->window == window) {
        SDL_DestroySurface(data->buffer);
        data->buffer = NULL;
    }
}

static void FBDEV_FreeDevice(SDL_VideoDevice *device)
{
    SDL_free(device->internal);
    SDL_free(device);
}

static SDL_VideoDevice *FBDEV_CreateDevice(void)
{
    // Direct display access is opt-in. Keep ordinary video driver probing passive.
    const char *driver = SDL_GetHint(SDL_HINT_VIDEO_DRIVER);
    if (!driver || !*driver) {
        return NULL;
    }
    SDL_VideoDevice *device = SDL_calloc(1, sizeof(*device));
    if (!device) {
        return NULL;
    }
    device->internal = SDL_calloc(1, sizeof(*device->internal));
    if (!device->internal) {
        SDL_free(device);
        return NULL;
    }
    device->internal->fd = -1;
    device->internal->mapping = MAP_FAILED;
    device->device_caps = VIDEO_DEVICE_CAPS_FULLSCREEN_ONLY;
    device->checked_texture_framebuffer = true;
    device->VideoInit = FBDEV_VideoInit;
    device->VideoQuit = FBDEV_VideoQuit;
    device->CreateSDLWindow = FBDEV_CreateWindow;
    device->DestroyWindow = FBDEV_DestroyWindow;
    device->GetWindowSizeInPixels = FBDEV_GetWindowSizeInPixels;
    device->CreateWindowFramebuffer = FBDEV_CreateWindowFramebuffer;
    device->UpdateWindowFramebuffer = FBDEV_UpdateWindowFramebuffer;
    device->DestroyWindowFramebuffer = FBDEV_DestroyWindowFramebuffer;
    device->free = FBDEV_FreeDevice;
    return device;
}

VideoBootStrap FBDEV_bootstrap = {
    "fbdev", "Linux framebuffer (/dev/fb0)",
    FBDEV_CreateDevice, NULL, false
};
