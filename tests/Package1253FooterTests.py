import runpy
import struct
import unittest
from pathlib import Path


PACKAGER = runpy.run_path(Path(__file__).resolve().parents[1] / "tools/package-1253-ui-preview.py")
PATCH = PACKAGER["use_native_footer"]


class NativeFooterTests(unittest.TestCase):
    def test_only_declared_branches_change(self):
        for framework, branches in PACKAGER["FOOTER_BRANCHES"].items():
            with self.subTest(framework=framework):
                original = bytearray(max(b[2] for b in branches) + 4)
                for offset, signature, destination, first_word in branches:
                    struct.pack_into("<2I", original, offset - 4, *signature)
                    struct.pack_into("<I", original, destination, first_word)
                actual = PATCH(original, branches)
                for offset, signature, destination, _ in branches:
                    branch = struct.unpack_from("<I", actual, offset)[0]
                    self.assertEqual(branch >> 26, 0b000101)
                    self.assertEqual(offset + 4 * (branch & 0x03FFFFFF), destination)
                    struct.pack_into("<I", actual, offset, signature[-1])
                self.assertEqual(actual, original)

    def test_rejects_unknown_signature_and_destination(self):
        original = bytearray(16)
        struct.pack_into("<2I", original, 0, 0xAA1303F4, 0x34000040)
        for signature, destination in (
            ((0, 0x34000040), 12),
            ((0xAA1303F4, 0x34000040), 8),
            ((0xAA1303F4, 0x34000040), 16),
        ):
            with self.subTest(signature=signature, destination=destination):
                with self.assertRaises(SystemExit):
                    PATCH(original, [(4, signature, destination, 0)])


if __name__ == "__main__":
    unittest.main()
