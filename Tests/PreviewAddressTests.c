#include "CraPreview.h"
#include <arpa/inet.h>
#include <assert.h>
#include <string.h>
#include <poll.h>
#include <stdio.h>
#include <unistd.h>

static int allowed(const char *ip) {
    unsigned char address[16];
    int family = strchr(ip, ':') ? AF_INET6 : AF_INET;
    assert(inet_pton(family, ip, address) == 1);
    return CraPreviewPublicAddress(family, address);
}

int main(void) {
    const char *blocked[] = {"127.0.0.1", "0.0.0.0", "10.0.0.1", "172.16.0.1", "172.31.255.255",
        "192.168.0.1", "169.254.169.254", "100.64.0.1", "224.0.0.1", "::1", "::ffff:127.0.0.1",
        "fd00::1", "fe80::1", "ff02::1", "64:ff9b::a00:1", "2002:7f00:1::", "2001:db8::1"};
    for (size_t i = 0; i < sizeof(blocked) / sizeof(*blocked); ++i) assert(!allowed(blocked[i]));
    assert(allowed("1.1.1.1") && allowed("172.32.0.1") && allowed("2606:4700:4700::1111"));
    // A refused destination must see no connection, even when its name requires DNS.
    int listener = socket(AF_INET, SOCK_STREAM, 0);
    struct sockaddr_in local = {.sin_family = AF_INET, .sin_addr.s_addr = htonl(INADDR_LOOPBACK)};
    socklen_t length = sizeof(local);
    assert(listener >= 0 && bind(listener, (struct sockaddr *)&local, length) == 0);
    assert(getsockname(listener, (struct sockaddr *)&local, &length) == 0 && listen(listener, 1) == 0);
    char url[80];
    snprintf(url, sizeof(url), "http://localhost:%u/", (unsigned)ntohs(local.sin_port));
    CraPreviewResponse refused = CraPreviewGet(url, 100, 500);
    struct pollfd watched = {.fd = listener, .events = POLLIN};
    assert(refused.status == 0 && poll(&watched, 1, 0) == 0);
    CraPreviewFree(refused);
    close(listener);

    CraPreviewResponse result = CraPreviewGet("file:///dev/null", 100, 1000);
    assert(result.status == 0 && result.count == 0);
    CraPreviewFree(result);
}
