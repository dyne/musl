#include <curl/curl.h>
#include <libssh2.h>
#include <ncursesw/curses.h>
#include <openssl/ssl.h>
#include <string.h>
#include <zlib.h>

static int supports_ssh_compression(LIBSSH2_SESSION *session, int method) {
    const char **algorithms = NULL;
    int count = libssh2_session_supported_algs(session, method, &algorithms);
    if (count < 0) return 0;
    int found = 0;
    for (int i = 0; i < count; ++i) {
        if (strcmp(algorithms[i], "zlib@openssh.com") == 0) found = 1;
    }
    libssh2_free(session, algorithms);
    return found;
}

int main(void) {
    SSL_CTX *ctx = SSL_CTX_new(TLS_method());
    if (!ctx || !zlibVersion() || !curses_version() || libssh2_init(0)) return 1;
    SSL_CTX_free(ctx);
    LIBSSH2_SESSION *session = libssh2_session_init();
    if (!session) return 1;
    int compression = !libssh2_session_flag(session, LIBSSH2_FLAG_COMPRESS, 1) &&
                      supports_ssh_compression(session, LIBSSH2_METHOD_COMP_CS) &&
                      supports_ssh_compression(session, LIBSSH2_METHOD_COMP_SC);
    libssh2_session_free(session);
    libssh2_exit();
    const curl_version_info_data *info = curl_version_info(CURLVERSION_NOW);
    return !compression || !(info->features & CURL_VERSION_SSL) ||
           !(info->features & CURL_VERSION_LIBZ) || !info->libssh_version;
}
