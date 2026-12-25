#include <stdio.h>
#include <sys/socket.h>
#include <unistd.h>
#include <wayland-client.h>

int main(void)
{
    int sockets[2];
    if (socketpair(AF_UNIX, SOCK_STREAM, 0, sockets) != 0)
        return 1;
    struct wl_display *display = wl_display_connect_to_fd(sockets[0]);
    if (!display) {
        close(sockets[1]);
        return 2;
    }
    struct wl_registry *registry = wl_display_get_registry(display);
    const int has_registry = registry != NULL;
    const int written = wl_display_flush(display);
    char request[16];
    const int received = recv(sockets[1], request, sizeof request, MSG_DONTWAIT);
    if (registry)
        wl_registry_destroy(registry);
    wl_display_disconnect(display);
    close(sockets[1]);
    if (!has_registry || written <= 0 || received != written)
        return 3;
    puts("Static Wayland client sent a registry request over a local socket");
    return 0;
}
