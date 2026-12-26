import io
from contextlib import contextmanager
from dataclasses import dataclass
from pathlib import Path
from threading import BoundedSemaphore

from PIL import Image, ImageOps, UnidentifiedImageError

from flowtrace_server.auth.errors import ApiError
from flowtrace_server.persistence.private_files import private_open

MEDIA_FORMATS = {"image/jpeg": "JPEG", "image/png": "PNG", "image/webp": "WEBP"}
DECODE_SLOTS = BoundedSemaphore(2)


@dataclass(frozen=True)
class ImageInfo:
    width: int
    height: int
    thumbnail: bytes


@contextmanager
def decoded_image(open_source, media_type: str, max_pixels: int = 40_000_000):
    if media_type not in MEDIA_FORMATS:
        raise ApiError("image_format", 415)
    if not DECODE_SLOTS.acquire(blocking=False):
        raise ApiError("image_capacity", 503)
    expected = MEDIA_FORMATS[media_type]
    try:
        with (
            open_source() as binary,
            Image.open(binary, formats=list(MEDIA_FORMATS.values())) as probe,
        ):
            if probe.format != expected:
                raise ApiError("image_format", 415)
            if probe.width < 1 or probe.height < 1 or probe.width * probe.height > max_pixels:
                raise ApiError("image_dimensions", 422)
            if getattr(probe, "n_frames", 1) != 1:
                raise ApiError("image_animated", 422)
            probe.verify()
        with open_source() as binary, Image.open(binary, formats=[expected]) as source:
            source.load()
            yield ImageOps.exif_transpose(source)
    except ApiError:
        raise
    except Image.DecompressionBombError:
        raise ApiError("image_dimensions", 422) from None
    except (UnidentifiedImageError, OSError, ValueError, SyntaxError):
        raise ApiError("image_invalid", 422) from None
    finally:
        DECODE_SLOTS.release()


def clean_webp(image: Image.Image, quality: int) -> bytes:
    mode = "RGBA" if "A" in image.getbands() else "RGB"
    clean = Image.new(mode, image.size)
    clean.paste(image.convert(mode))
    output = io.BytesIO()
    clean.save(output, format="WEBP", quality=quality, method=4)
    return output.getvalue()


def validate_image(path: Path, media_type: str, max_pixels: int = 40_000_000) -> ImageInfo:
    with decoded_image(lambda: private_open(path, path.parent), media_type, max_pixels) as oriented:
        width, height = oriented.size
        oriented.thumbnail((640, 640), Image.Resampling.LANCZOS)
        return ImageInfo(width, height, clean_webp(oriented, quality=82))
