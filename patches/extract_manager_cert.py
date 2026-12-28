#!/usr/bin/env python3
"""Print "<cert_size_hex> <sha256_hex>" for an APK signing certificate.

Parses the APK Signature Scheme v2/v3 signing block and prints, for each
signer certificate, the DER size (0x%04x) and SHA-256 hex digest -- the two
values FinaSU Kbuild expects for a trusted manager signature slot
(KSU_EXPECTED_SIZE2 / KSU_EXPECTED_HASH2).

Usage: python3 extract_manager_cert.py <manager.apk> [apk ...]
Exits non-zero if no v2/v3 signing-block certificate is found.
"""

import hashlib
import struct
import sys

V2_BLOCK = 0x7109871A
V3_BLOCK = 0xF05368C0


def _u32(buf, off):
    return struct.unpack_from("<I", buf, off)[0]


def _u64(buf, off):
    return struct.unpack_from("<Q", buf, off)[0]


def signer_certs(payload):
    """Yield DER certs from one v2/v3 signing-block payload."""
    pos = 4
    end = 4 + _u32(payload, 0)
    while pos < end:
        signer_len = _u32(payload, pos)
        pos += 4
        signer = payload[pos:pos + signer_len]
        pos += signer_len
        signed = signer[4:4 + _u32(signer, 0)]
        r = 4 + _u32(signed, 0)
        certs_len = _u32(signed, r)
        r += 4
        certs = signed[r:r + certs_len]
        c = 0
        while c < certs_len:
            n = _u32(certs, c)
            c += 4
            yield certs[c:c + n]
            c += n


def extract_certs(data):
    magic = data.find(b"APK Sig Block 42")
    if magic < 0:
        return
    block_end = magic + 16
    block_start = block_end - _u64(data, magic - 8) - 8
    pairs = data[block_start + 8:block_end - 24]
    off = 0
    while off + 12 <= len(pairs):
        pair_len = _u64(pairs, off)
        off += 8
        pair_id = _u32(pairs, off)
        payload = pairs[off + 4:off + pair_len]
        if pair_id in (V2_BLOCK, V3_BLOCK):
            yield from signer_certs(payload)
        off += pair_len


def main():
    if len(sys.argv) < 2:
        print("usage: extract_manager_cert.py <apk> [apk ...]", file=sys.stderr)
        return 2
    seen = set()
    found = False
    for path in sys.argv[1:]:
        with open(path, "rb") as fh:
            for der in extract_certs(fh.read()):
                digest = hashlib.sha256(der).hexdigest()
                if digest in seen:
                    continue
                seen.add(digest)
                found = True
                print("0x%04x %s" % (len(der), digest))
    return 0 if found else 1


if __name__ == "__main__":
    sys.exit(main())
