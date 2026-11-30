#include <SDL3/SDL.h>
#include <SDL3/SDL_main.h>

#include <fcntl.h>
#include <linux/fb.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

static bool expect_color(int fd, size_t offset, unsigned bytes, Uint32 mask, Uint32 expected)
{
    Uint32 pixel = 0;
    return pread(fd, &pixel, bytes, (off_t)offset) == bytes && (pixel & mask) == expected;
}

static int draw(void)
{
    struct fb_fix_screeninfo fixed;
    struct fb_var_screeninfo var;
    int fd = open("/dev/fb0", O_RDONLY | O_CLOEXEC);
    if (fd < 0 || ioctl(fd, FBIOGET_FSCREENINFO, &fixed) < 0 ||
        ioctl(fd, FBIOGET_VSCREENINFO, &var) < 0) {
        perror("Reading /dev/fb0");
        if (fd >= 0) {
            close(fd);
        }
        return 1;
    }
    int result = 1;
    const char *stage = "initializing video";
    if (!SDL_SetHintWithPriority(SDL_HINT_VIDEO_DRIVER, "fbdev", SDL_HINT_OVERRIDE) ||
        !SDL_Init(SDL_INIT_VIDEO) || strcmp(SDL_GetCurrentVideoDriver(), "fbdev")) {
        goto done;
    }
    stage = "creating the fullscreen window";
    SDL_Window *window = SDL_CreateWindow("fbdev smoke", 100, 100, 0);
    if (!window || !(SDL_GetWindowFlags(window) & SDL_WINDOW_FULLSCREEN)) {
        goto done;
    }
    int width, height;
    if (!SDL_GetWindowSizeInPixels(window, &width, &height) ||
        width != (int)var.xres || height != (int)var.yres || width < 3 || height < 3) {
        goto done;
    }

    stage = "presenting a red software frame";
    SDL_Renderer *renderer = SDL_CreateRenderer(window, "software");
    if (!renderer || !SDL_SetRenderDrawColor(renderer, 255, 0, 0, 255) ||
        !SDL_RenderClear(renderer) || !SDL_RenderPresent(renderer)) {
        goto done;
    }
    const Uint32 red = ((1u << var.red.length) - 1u) << var.red.offset;
    const Uint32 green = ((1u << var.green.length) - 1u) << var.green.offset;
    const Uint32 blue = ((1u << var.blue.length) - 1u) << var.blue.offset;
    const Uint32 channels = red | green | blue;
    const unsigned bytes = var.bits_per_pixel / 8;
    const size_t origin = (size_t)var.yoffset * fixed.line_length + (size_t)var.xoffset * bytes;
    const size_t interior = origin + fixed.line_length + bytes;
    const size_t exterior = origin + 2 * fixed.line_length + 2 * bytes;
    if (!expect_color(fd, interior, bytes, channels, red) ||
        !expect_color(fd, exterior, bytes, channels, red)) {
        goto done;
    }
    SDL_DestroyRenderer(renderer);

    stage = "rejecting a second window";
    SDL_Window *second = SDL_CreateWindow("second", 100, 100, 0);
    if (second || !strstr(SDL_GetError(), "one fullscreen window")) {
        goto done;
    }
    stage = "updating a clipped rectangle without changing the rest of the screen";
    SDL_Surface *surface = SDL_GetWindowSurface(window);
    const SDL_Rect dirty = { -2, -2, 4, 4 };
    if (!surface || !SDL_FillSurfaceRect(surface, NULL, SDL_MapSurfaceRGB(surface, 0, 255, 0)) ||
        !SDL_UpdateWindowSurfaceRects(window, &dirty, 1) ||
        !expect_color(fd, interior, bytes, channels, green) ||
        !expect_color(fd, exterior, bytes, channels, red)) {
        goto done;
    }
    stage = "opening another window after destroying the first";
    SDL_DestroyWindow(window);
    if (!SDL_CreateWindow("reopened", 100, 100, 0)) {
        goto done;
    }
    printf("fbdev %ux%u at %u bpp passed fullscreen, presentation, clipping and reopen\n",
           var.xres, var.yres, var.bits_per_pixel);
    result = 0;

done:
    if (result) {
        fprintf(stderr, "fbdev failed while %s: %s\n", stage, SDL_GetError());
    }
    SDL_Quit();
    close(fd);
    return result;
}

int main(int argc, char **argv)
{
    if (argc == 2 && !strcmp(argv[1], "--draw")) {
        return draw();
    }
    if (argc != 1) {
        fprintf(stderr, "Usage: %s [--draw]\n", argv[0]);
        return 2;
    }
    for (int i = 0; i < SDL_GetNumVideoDrivers(); ++i) {
        if (!strcmp(SDL_GetVideoDriver(i), "fbdev")) {
            return 0;
        }
    }
    fprintf(stderr, "The packaged SDL3 is missing the fbdev video driver\n");
    return 1;
}
