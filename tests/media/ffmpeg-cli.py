"""Smoke-test the packaged FFmpeg binaries using only in-memory I/O."""
import base64
import json
from pathlib import Path
import struct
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

raw_input = ["-f", "rawvideo", "-pixel_format", "bgra", "-video_size", "32x32",
             "-framerate", "8", "-i", "pipe:0"]
frame = bytes(range(256)) * 16
frames = frame + frame[::-1]

reference = run(ffmpeg, [*raw_input, "-c:v", "ffv1", "-level", "3",
                         "-f", "matroska", "pipe:1"], frames)
decoded = run(ffmpeg, ["-i", "pipe:0", "-pix_fmt", "bgra", "-f", "rawvideo", "pipe:1"],
              reference)
if decoded != frames:
    raise SystemExit("FFV1 Matroska export did not preserve the BGRA frames")

with tempfile.TemporaryDirectory() as temporary:
    audio = Path(temporary) / "audio.s16le"
    # Two frames at 8 fps match a quarter second of mono audio at 48 kHz.
    period = struct.pack("<48h", *([8192] * 24 + [-8192] * 24))
    audio.write_bytes(period * 250)
    webm = run(ffmpeg, [*raw_input, "-f", "s16le", "-ar", "48000", "-ac", "1",
                       "-i", str(audio), "-c:v", "libvpx-vp9", "-pix_fmt", "yuv420p",
                       "-c:a", "libopus", "-f", "webm", "pipe:1"], frames)

streams = json.loads(run(ffprobe, ["-show_entries", "stream=codec_type,codec_name",
                                   "-of", "json", "pipe:0"], webm))["streams"]
if {stream["codec_type"]: stream["codec_name"] for stream in streams} != {
    "video": "vp9", "audio": "opus",
}:
    raise SystemExit(f"Unexpected WebM streams: {streams}")

video = run(ffmpeg, ["-i", "pipe:0", "-map", "0:v:0",
                     "-pix_fmt", "yuv420p", "-f", "rawvideo", "pipe:1"], webm)
audio = run(ffmpeg, ["-i", "pipe:0", "-map", "0:a:0", "-f", "s16le", "pipe:1"], webm)
if len(video) != 2 * 32 * 32 * 3 // 2 or not any(audio):
    raise SystemExit("Could not decode both frames and audio from the WebM export")
