/* SPDX-License-Identifier: LGPL-2.1-or-later */
#ifndef AVCODEC_LUNASVG_RENDER_H
#define AVCODEC_LUNASVG_RENDER_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct LunaSvgDocument LunaSvgDocument;

int ff_lunasvg_load(LunaSvgDocument **result, const uint8_t *data, size_t size,
                   float *width, float *height);
int ff_lunasvg_render(const LunaSvgDocument *svg, uint8_t *data, int width,
                     int height, int stride);
void ff_lunasvg_free(LunaSvgDocument *svg);

#ifdef __cplusplus
}
#endif

#endif
