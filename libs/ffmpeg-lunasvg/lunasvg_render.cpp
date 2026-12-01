/* SPDX-License-Identifier: LGPL-2.1-or-later */
#include "lunasvg_render.h"

#include <cerrno>
#include <new>
#include <utility>

#include <lunasvg.h>

struct LunaSvgDocument {
    std::unique_ptr<lunasvg::Document> document;
};

int ff_lunasvg_load(LunaSvgDocument **result, const uint8_t *data, size_t size,
                   float *width, float *height)
{
    try {
        auto document = lunasvg::Document::loadFromData(reinterpret_cast<const char *>(data), size);
        if (!document)
            return -EINVAL;
        *width = document->width();
        *height = document->height();
        *result = new LunaSvgDocument{std::move(document)};
        return 0;
    } catch (const std::bad_alloc &) {
        return -ENOMEM;
    } catch (...) {
        return -EINVAL;
    }
}

int ff_lunasvg_render(const LunaSvgDocument *svg, uint8_t *data, int width,
                     int height, int stride)
{
    try {
        lunasvg::Bitmap bitmap(data, width, height, stride);
        if (bitmap.isNull())
            return -ENOMEM;
        bitmap.clear(0);
        const auto &document = *svg->document;
        document.render(bitmap, lunasvg::Matrix::scaled(width / document.width(),
                                                        height / document.height()));
        bitmap.convertToRGBA();
        return 0;
    } catch (const std::bad_alloc &) {
        return -ENOMEM;
    } catch (...) {
        return -EINVAL;
    }
}

void ff_lunasvg_free(LunaSvgDocument *svg)
{
    delete svg;
}
