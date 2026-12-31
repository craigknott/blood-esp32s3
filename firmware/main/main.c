#include <inttypes.h>
#include <stdio.h>
#include "pixel.h"

static void sample(uint32_t r, uint32_t g, uint32_t b)
{
    uint32_t value = pixel_rgb565(r, g, b);
    printf("RGB %" PRIu32 " %" PRIu32 " %" PRIu32 " %" PRIu32 "\n", r, g, b, value);
}

void app_main(void)
{
    sample(0, 0, 0);
    sample(255, 255, 255);
    sample(255, 0, 0);
    sample(0, 255, 0);
    sample(0, 0, 255);
    sample(7, 3, 7);
    sample(8, 4, 8);
    sample(UINT32_MAX, 256, 0x80000080);
    for (uint32_t i = 0; i < 256; ++i) {
        sample(i, 255 - i, (i * 73 + 13) & 255);
    }
    puts("RGB done");
}

#ifndef ESP_PLATFORM
int main(void)
{
    app_main();
    return 0;
}
#endif
