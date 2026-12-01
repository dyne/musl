#include <lunasvg.h>

#include <array>
#include <cstdio>
#include <cstring>

int main(int argc, char **argv)
{
    if (argc != 2 || !lunasvg_add_font_face_from_file("Dyne Smoke", false, false, argv[1]))
        return 1;
    constexpr char svg[] =
        "<svg xmlns='http://www.w3.org/2000/svg' width='32' height='32'>"
        "<rect width='12' height='12' fill='#0080ff'/>"
        "<text x='1' y='28' font-family='Dyne Smoke' font-size='12'>A</text></svg>";
    auto document = lunasvg::Document::loadFromData(svg);
    if (!document)
        return 2;
    auto bitmap = document->renderToBitmap();
    if (bitmap.isNull() || bitmap.width() != 32 || bitmap.height() != 32)
        return 3;
    bool has_text = false;
    bitmap.convertToRGBA();
    const std::array<unsigned char, 4> expected{0, 128, 255, 255};
    if (std::memcmp(bitmap.data(), expected.data(), expected.size()) != 0)
        return 4;
    for (int row = 16; row < bitmap.height(); ++row) {
        const auto *pixels = bitmap.data() + row * bitmap.stride();
        for (int col = 0; col < bitmap.width(); ++col)
            has_text |= pixels[4 * col + 3] != 0;
    }
    return has_text ? 0 : 5;
}
