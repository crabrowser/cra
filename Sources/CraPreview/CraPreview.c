#include "CraPreview.h"
#include <arpa/inet.h>
#include <curl/curl.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>

int CraPreviewPublicAddress(int family, const void *address) {
    const uint8_t *ip = address;
    if (family == AF_INET6) {
        // Global unicast only, excluding transition and documentation networks.
        return (ip[0] & 0xe0) == 0x20 &&
               !(ip[0] == 0x20 && (ip[1] == 2 || (ip[1] == 1 &&
                  (ip[2] < 2 || (ip[2] == 0x0d && ip[3] == 0xb8)))));
    }
    if (family != AF_INET) return 0;
    return ip[0] != 0 && ip[0] != 10 && ip[0] != 127 && ip[0] < 224 &&
           !(ip[0] == 100 && ip[1] >= 64 && ip[1] <= 127) &&
           !(ip[0] == 169 && ip[1] == 254) &&
           !(ip[0] == 172 && ip[1] >= 16 && ip[1] <= 31) &&
           !(ip[0] == 192 && (ip[1] == 168 || (ip[1] == 0 && ip[2] <= 2) ||
                              (ip[1] == 88 && ip[2] == 99))) &&
           !(ip[0] == 198 && (ip[1] == 18 || ip[1] == 19 || (ip[1] == 51 && ip[2] == 100))) &&
           !(ip[0] == 203 && ip[1] == 0 && ip[2] == 113);
}

static curl_socket_t openPublic(void *context, curlsocktype purpose, struct curl_sockaddr *target) {
    (void)context;
    if (purpose != CURLSOCKTYPE_IPCXN) return CURL_SOCKET_BAD;
    const void *ip;
    if (target->family == AF_INET) ip = &((struct sockaddr_in *)&target->addr)->sin_addr;
    else if (target->family == AF_INET6) ip = &((struct sockaddr_in6 *)&target->addr)->sin6_addr;
    else return CURL_SOCKET_BAD;
    if (!CraPreviewPublicAddress(target->family, ip)) return CURL_SOCKET_BAD;
    return socket(target->family, target->socktype, target->protocol);
}

typedef struct { CraPreviewResponse response; size_t limit; } Transfer;

static size_t receive(char *bytes, size_t size, size_t count, void *context) {
    Transfer *transfer = context;
    CraPreviewResponse *result = &transfer->response;
    if (!size || count > (transfer->limit - result->count) / size) return 0;
    size_t length = size * count;
    unsigned char *buffer = realloc(result->bytes, result->count + length);
    if (!buffer) return 0;
    result->bytes = buffer;
    memcpy(buffer + result->count, bytes, length);
    result->count += length;
    return length;
}

void CraPreviewFree(CraPreviewResponse result) {
    free(result.bytes);
    free(result.location);
    free(result.mime);
}

static pthread_once_t once = PTHREAD_ONCE_INIT;
static CURLcode initialized;
static void initialize(void) { initialized = curl_global_init(CURL_GLOBAL_DEFAULT); }

CraPreviewResponse CraPreviewGet(const char *url, size_t limit, long milliseconds) {
    pthread_once(&once, initialize);
    if (initialized != CURLE_OK || !limit || milliseconds <= 0) return (CraPreviewResponse){0};
    CURL *curl = curl_easy_init();
    if (!curl) return (CraPreviewResponse){0};
    Transfer transfer = {.limit = limit};
    // A fresh handle has no cookies, redirect following or connection pool. A proxy
    // would resolve the host again beyond the socket policy, so never use one.
#define SET(option, value) if (curl_easy_setopt(curl, option, value) != CURLE_OK) goto failed
    SET(CURLOPT_URL, url);
    SET(CURLOPT_PROTOCOLS_STR, "http,https");
    SET(CURLOPT_DISALLOW_USERNAME_IN_URL, 1L);
    SET(CURLOPT_PROXY, "");
    SET(CURLOPT_NOSIGNAL, 1L);
    SET(CURLOPT_TIMEOUT_MS, milliseconds);
    SET(CURLOPT_OPENSOCKETFUNCTION, openPublic);
    SET(CURLOPT_WRITEFUNCTION, receive);
    SET(CURLOPT_WRITEDATA, &transfer);
    SET(CURLOPT_ACCEPT_ENCODING, "");
    SET(CURLOPT_USERAGENT, "Cra/1.0 (link preview)");
#undef SET
    if (curl_easy_perform(curl) != CURLE_OK) goto failed;
    char *location = NULL, *mime = NULL;
    curl_easy_getinfo(curl, CURLINFO_RESPONSE_CODE, &transfer.response.status);
    curl_easy_getinfo(curl, CURLINFO_REDIRECT_URL, &location);
    curl_easy_getinfo(curl, CURLINFO_CONTENT_TYPE, &mime);
    if (location) transfer.response.location = strdup(location);
    if (mime) transfer.response.mime = strdup(mime);
    curl_easy_cleanup(curl);
    return transfer.response;
failed:
    curl_easy_cleanup(curl);
    CraPreviewFree(transfer.response);
    return (CraPreviewResponse){0};
}
