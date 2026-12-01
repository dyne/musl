"""Smoke-test the packaged FFmpeg binaries using only in-memory I/O."""
import base64
import json
from pathlib import Path
import subprocess
import sys
import tempfile

svg = (b"<svg xmlns='http://www.w3.org/2000/svg' width='32' height='32'>"
       b"<rect width='32' height='32' fill='#0080ff'/></svg>")
ffmpeg, ffprobe, *runner = sys.argv[1:]


def run(program, args, data):
    return subprocess.run([*runner, program, "-v", "error", *args],
                          input=data, stdout=subprocess.PIPE, check=True).stdout


def decode_svg(data, *options):
    return run(ffmpeg, ["-f", "svg_pipe", "-frame_size", str(len(data)), *options,
                        "-i", "pipe:0", "-frames:v", "1",
                        "-pix_fmt", "rgba", "-f", "rawvideo", "pipe:1"], data)


pixels = decode_svg(svg)
if pixels != b"\x00\x80\xff\xff" * (32 * 32):
    raise SystemExit("Unexpected FFmpeg RGBA buffer")

png = run(ffmpeg, ["-f", "svg_pipe", "-frame_size", str(len(svg)), "-i", "pipe:0",
                   "-frames:v", "1", "-c:v", "png", "-f", "image2pipe", "pipe:1"], svg)
stream, = json.loads(run(ffprobe, ["-show_entries", "stream=codec_name,width,height",
                                   "-of", "json", "pipe:0"], png))["streams"]
if stream != {"codec_name": "png", "width": 32, "height": 32}:
    raise SystemExit(f"Unexpected FFprobe output: {stream}")

alpha_svg = (b"<svg xmlns='http://www.w3.org/2000/svg' width='32' height='16'>"
             b"<rect width='16' height='16' fill='red' opacity='0.5'/></svg>")
alpha_pixels = decode_svg(alpha_svg, "-c:v", "lunasvg", "-width", "16")
if alpha_pixels not in {
    (bytes((255, 0, 0, alpha)) * 8 + bytes(8 * 4)) * 8
    for alpha in (127, 128)
}:
    raise SystemExit("Unexpected resized FFmpeg RGBA buffer with straight alpha")

def image_svg(uri):
    return (f'<svg xmlns="http://www.w3.org/2000/svg" width="32" height="32">'
            f'<image href="{uri}" width="32" height="32"/></svg>').encode()


with tempfile.TemporaryDirectory() as temporary:
    image = Path(temporary) / "external.png"
    image.write_bytes(png)
    if decode_svg(image_svg(str(image))) != bytes(32 * 32 * 4):
        raise SystemExit("FFmpeg loaded a local image referenced by an SVG")

embedded = image_svg("data:image/png;base64," + base64.b64encode(png).decode())
if decode_svg(embedded) != pixels:
    raise SystemExit("FFmpeg could not render a PNG embedded in an SVG")
