"""Place the original Bookmarks row immediately above History on pinned 11.98."""

import hashlib
import struct
from pathlib import Path


SIDEBAR_FRAMEWORK = Path('Frameworks/T1Twitter.framework/T1Twitter')
ORIGINAL_SHA256 = '632b360d60ac1e095ef7a8d2f024dc8400ef12d75eafdbdf183aceb595831394'
ORDERED_SHA256 = 'b69b48a02ac55796c5a8a128a99057433befe84dc11bad3e910e0729747adac5'

# Only change destination offsets in the ordered Swift array of optional rows.
# x23 is the element stride, x25 is the first element in the full drawer, and
# the native compaction step still removes empty rows. Rotate slots 4..8:
# [History/Offline, A, B, C, Bookmarks] -> [Bookmarks, History/Offline, A, B, C].
# The alternate four-slot drawer keeps the same destinations as stock.
SLOT_INSTRUCTIONS = (
    (0x8A6BCC, 0xD37FFAFC, 0x8B170AFC),  # x28 = 5*stride, previously 2*stride.
    (0x8A6BD0, 0x8B170393, 0x8B1706F3),  # x19 = 3*stride, still.
    (0x8A6C14, 0x8B1C0308, 0x8B170708),  # Alternate row 2 still uses 2*stride.
    (0x8A6C60, 0x8B1C0328, 0x8B170728),  # Main row 2 still uses 2*stride.
    (0x8A6C74, 0x8B170B3C, 0x8B1C033C),  # History/Offline -> slot 5 on both paths.
    (0x8A6D30, 0x8B170AE8, 0x528000C8),  # Prepare x8 = 6.
    (0x8A6D34, 0x8B080328, 0x9B0866E8),  # A -> slot 6.
    (0x8A6D3C, 0x528000C8, 0x528000E8),  # B -> slot 7.
    (0x8A6D4C, 0xCB170268, 0xAA1303E8),  # C -> slot 8 (x19 = 8*stride).
    (0x8A6D68, 0x8B130320, 0x8B170B20),  # Empty Bookmarks -> slot 4.
    (0x8A6D80, 0x8B130328, 0x8B170B28),  # Present Bookmarks -> slot 4.
)


def order_sidebar_bookmarks(original: bytes) -> bytearray:
    if hashlib.sha256(original).hexdigest() != ORIGINAL_SHA256:
        raise ValueError('Sidebar order adjustment requires the exact pinned 11.98 framework')
    patched = bytearray(original)
    for offset, stock, replacement in SLOT_INSTRUCTIONS:
        if struct.unpack_from('<I', original, offset)[0] != stock:
            raise ValueError(f'Unexpected sidebar layout instruction at {offset:#x}')
        struct.pack_into('<I', patched, offset, replacement)
    if hashlib.sha256(patched).hexdigest() != ORDERED_SHA256:
        raise ValueError('Unexpected sidebar framework output')
    return patched
