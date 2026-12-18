"""Adjust only the native timeline carousel metrics in the pinned 11.98 build."""

import hashlib
import struct
from pathlib import Path


CAROUSEL_FRAMEWORK = Path('Frameworks/TwitterAppSPMMigration.framework/TwitterAppSPMMigration')
ORIGINAL_SHA256 = 'f866e843222d5e6cb802d9408bac6ce25fdfb621695bbcb2c9a6a35729023465'
COMPACT_SHA256 = 'de68661f6eb384f575bfafb0082a278e3e138d1fd37978de00ee05f62c229b7d'

# These two Swift once initializers load a double into x9 with MOVZ before
# storing it. Their slots only feed the carousel's native layout and image
# layers. The layout still computes every cell frame and the content width,
# so taps, clipping, overlays and the natural scroll bounds stay in sync.
# Each entry anchors the entire initializer rather than just its immediate.
STOCK_INITIALIZERS = (
    (0x1636DA0, 0xF9065D09, 4.0),  # Inter-item spacing, in points.
    (0x1636DB0, 0xF9065509, 6.0),  # Corner radius, in points.
)


def compact_carousel_layout(original: bytes) -> bytearray:
    if hashlib.sha256(original).hexdigest() != ORIGINAL_SHA256:
        raise ValueError('Carousel layout adjustment requires the exact pinned 11.98 framework')
    patched = bytearray(original)
    for offset, store, points in STOCK_INITIALIZERS:
        if struct.unpack_from('<4I', original, offset) != (0xF001A4A8, 0xD2E80509, store, 0xD65F03C0):
            raise ValueError(f'Unexpected carousel initializer at {offset:#x}')
        immediate = struct.unpack('<Q', struct.pack('<d', points))[0]
        if immediate & ((1 << 48) - 1):
            raise ValueError('Carousel value cannot fit in one instruction')
        struct.pack_into('<I', patched, offset + 4, 0xD2E00009 | ((immediate >> 48) << 5))
    if hashlib.sha256(patched).hexdigest() != COMPACT_SHA256:
        raise ValueError('Unexpected compact carousel framework output')
    return patched
