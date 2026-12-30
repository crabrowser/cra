#pragma once
#include <stddef.h>
#include <stdint.h>

typedef struct {
    unsigned char *bytes;
    size_t count;
    long status;
    char *location;
    char *mime;
} CraPreviewResponse;

// One anonymous HTTP hop, with an address check on every socket. Caller frees the response.
CraPreviewResponse CraPreviewGet(const char *url, size_t limit, long milliseconds);
void CraPreviewFree(CraPreviewResponse response);
int CraPreviewPublicAddress(int family, const void *address);
