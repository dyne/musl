#include <SDL3/SDL.h>
#include <SDL3/SDL_main.h>
#include <X11/Xutil.h>
#include <X11/extensions/XTest.h>
#include <X11/keysym.h>
#include <locale.h>
#include <stdio.h>
#include <string.h>

static int fail(const char *operation)
{
    fprintf(stderr, "%s failed (SDL: %s)\n", operation, SDL_GetError());
    return 1;
}

static bool receive_key(SDL_Window *window)
{
    const Uint64 deadline = SDL_GetTicks() + 3000;
    SDL_Event event;
    while (SDL_GetTicks() < deadline) {
        if (SDL_WaitEventTimeout(&event, 50) && event.type == SDL_EVENT_KEY_DOWN &&
            event.key.windowID == SDL_GetWindowID(window) &&
            event.key.scancode == SDL_SCANCODE_A) {
            return true;
        }
    }
    return false;
}

int main(void)
{
    if (!setlocale(LC_ALL, "") || !SDL_Init(SDL_INIT_VIDEO)) {
        return fail("locale setup or SDL video initialization");
    }
    if (strcmp(SDL_GetCurrentVideoDriver(), "x11") != 0) {
        return fail("selecting SDL's X11 driver");
    }
    SDL_Window *window = SDL_CreateWindow("Static SDL3 X11", 160, 120, 0);
    if (!window || !SDL_SyncWindow(window)) {
        return fail("mapping an X11 window");
    }
    SDL_PropertiesID properties = SDL_GetWindowProperties(window);
    Display *display = SDL_GetPointerProperty(properties, SDL_PROP_WINDOW_X11_DISPLAY_POINTER, NULL);
    Window xwindow = SDL_GetNumberProperty(properties, SDL_PROP_WINDOW_X11_WINDOW_NUMBER, 0);
    if (!display || !xwindow || !XSupportsLocale() || !XSetLocaleModifiers("@im=none")) {
        return fail("finding the X11 window or initializing Xlib's locale");
    }
    XIM input = XOpenIM(display, NULL, NULL, NULL);
    if (!input) {
        return fail("opening Xlib's locale input method");
    }
    XCloseIM(input);

    SDL_Renderer *renderer = SDL_CreateRenderer(window, "software");
    if (!renderer || !SDL_SetRenderDrawColor(renderer, 255, 0, 0, 255) ||
        !SDL_RenderClear(renderer) || !SDL_RenderPresent(renderer)) {
        return fail("presenting a software-rendered frame");
    }
    XSync(display, False);
    XImage *image = XGetImage(display, xwindow, 80, 60, 1, 1, AllPlanes, ZPixmap);
    if (!image) {
        return fail("reading the presented window pixel");
    }
    const unsigned long pixel = XGetPixel(image, 0, 0);
    const unsigned long color_mask = image->red_mask | image->green_mask | image->blue_mask;
    const bool red = image->red_mask && (pixel & color_mask) == image->red_mask;
    XDestroyImage(image);
    if (!red) {
        return fail("checking the software frame visible on X11");
    }

    XSetInputFocus(display, xwindow, RevertToParent, CurrentTime);
    const KeyCode key = XKeysymToKeycode(display, XK_a);
    if (!key || !XTestFakeKeyEvent(display, key, True, CurrentTime) ||
        !XTestFakeKeyEvent(display, key, False, CurrentTime)) {
        return fail("injecting an X11 keyboard event");
    }
    XSync(display, False);
    if (!receive_key(window)) {
        return fail("receiving the injected SDL keyboard event");
    }

    SDL_DestroyRenderer(renderer);
    SDL_DestroyWindow(window);
    SDL_Quit();
    puts("X11 software frame and keyboard event verified");
    return 0;
}
