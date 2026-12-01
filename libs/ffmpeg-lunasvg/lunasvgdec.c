/*
 * SPDX-License-Identifier: LGPL-2.1-or-later
 * Decoder options derived from FFmpeg's librsvg decoder
 * Copyright (c) 2017 Rostislav Pehlivanov <atomnuker@gmail.com>
 */
#include <math.h>

#include "avcodec.h"
#include "codec_internal.h"
#include "decode.h"
#include "libavutil/opt.h"
#include "lunasvg_render.h"

typedef struct LunaSvgContext {
    const AVClass *class;
    int width;
    int height;
    int keep_ar;
} LunaSvgContext;

static int lunasvg_decode_frame(AVCodecContext *avctx, AVFrame *frame,
                                int *got_frame, AVPacket *packet)
{
    const LunaSvgContext *context = avctx->priv_data;
    LunaSvgDocument *svg = NULL;
    float intrinsic_width, intrinsic_height;
    double width, height;
    int ret;

    *got_frame = 0;
    ret = ff_lunasvg_load(&svg, packet->data, packet->size, &intrinsic_width, &intrinsic_height);
    if (ret < 0)
        return ret == AVERROR(EINVAL) ? AVERROR_INVALIDDATA : ret;
    if (!isfinite(intrinsic_width) || !isfinite(intrinsic_height) ||
        intrinsic_width <= 0 || intrinsic_height <= 0) {
        ret = AVERROR_INVALIDDATA;
        goto end;
    }

    width = context->width ? context->width : ceil(intrinsic_width);
    height = context->height ? context->height : ceil(intrinsic_height);
    if (context->keep_ar) {
        if (context->width)
            height = round(width * intrinsic_height / intrinsic_width);
        else if (context->height)
            width = round(height * intrinsic_width / intrinsic_height);
    }
    if (width < 1 || height < 1 || width > INT_MAX || height > INT_MAX) {
        ret = AVERROR_INVALIDDATA;
        goto end;
    }

    ret = ff_set_dimensions(avctx, (int)width, (int)height);
    if (ret < 0)
        goto end;
    avctx->pix_fmt = AV_PIX_FMT_RGBA;
    ret = ff_get_buffer(avctx, frame, 0);
    if (ret < 0)
        goto end;

    ret = ff_lunasvg_render(svg, frame->data[0], frame->width, frame->height, frame->linesize[0]);
    if (ret == 0) {
        frame->pict_type = AV_PICTURE_TYPE_I;
        frame->flags |= AV_FRAME_FLAG_KEY;
        *got_frame = 1;
    }
end:
    ff_lunasvg_free(svg);
    return ret;
}

#define OFFSET(field) offsetof(LunaSvgContext, field)
#define DEC (AV_OPT_FLAG_DECODING_PARAM | AV_OPT_FLAG_VIDEO_PARAM)
static const AVOption options[] = {
    { "width", "Width to render to (0 for default)", OFFSET(width), AV_OPT_TYPE_INT, { .i64 = 0 }, 0, INT_MAX, DEC },
    { "height", "Height to render to (0 for default)", OFFSET(height), AV_OPT_TYPE_INT, { .i64 = 0 }, 0, INT_MAX, DEC },
    { "keep_ar", "Keep aspect ratio with custom width/height", OFFSET(keep_ar), AV_OPT_TYPE_BOOL, { .i64 = 1 }, 0, 1, DEC },
    { NULL },
};

static const AVClass lunasvg_decoder_class = {
    .class_name = "LunaSVG",
    .item_name  = av_default_item_name,
    .option     = options,
    .version    = LIBAVUTIL_VERSION_INT,
};

const FFCodec ff_lunasvg_decoder = {
    .p.name         = "lunasvg",
    CODEC_LONG_NAME("LunaSVG rasterizer"),
    .p.priv_class   = &lunasvg_decoder_class,
    .p.type         = AVMEDIA_TYPE_VIDEO,
    .p.id           = AV_CODEC_ID_SVG,
    .p.capabilities = AV_CODEC_CAP_DR1,
    .p.wrapper_name = "lunasvg",
    FF_CODEC_DECODE_CB(lunasvg_decode_frame),
    .priv_data_size = sizeof(LunaSvgContext),
};
