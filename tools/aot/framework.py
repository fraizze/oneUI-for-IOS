#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
#
# Added for oneUI for iOS (2026-12-24); not part of Kernarium.
"""Wraps pre-translated code ("AOT blob") as the iOS framework the engine loads, without a Mac.

  framework.py OFFICIAL.ipa BLOB OUT          OUT receives the file UmlArm64Aot
  framework.py OFFICIAL.ipa --check           proves the method: the official blob must give the official file

Kernarium makes this file with Apple's linker from one line of assembly (darwin/cpu/arm64/aot/aot_blob.S): it holds the
blob, two names for its start and its end, no data and no fixup. So another blob only moves the offsets that come after
it. The header is the official file's; the names, the offsets and the anonymous signature are made here. The tool that
installs the app replaces that signature with the owner's.
"""
import hashlib
import mmap
import pathlib
import struct
import sys
import zipfile

PLACE = "Payload/Andarium.app/Frameworks/UmlArm64Aot.framework/"
PAGE = 1 << 14
START = PAGE                    # the code begins one page after the header
IDENTIFIER = b"org.uml-darwin.arm64-aot"
# Offsets from the start of __LINKEDIT, in the linker's own order.
FIXUPS, TRIE, STARTS, SYMBOLS, STRINGS, SIGNATURE = 0, 0x30, 0x60, 0x68, 0x88, 0xB0
SEGMENT, UUID, SYMTAB, ID, LOAD, DYSYMTAB, BUILD, SOURCE = 0x19, 0x1B, 0x2, 0xD, 0xC, 0xB, 0x32, 0x2A
PLACES = {0x80000034: FIXUPS, 0x80000033: TRIE, 0x26: STARTS, 0x29: SYMBOLS, 0x1D: SIGNATURE}
ENCRYPTION = 0x2C


def up(value: int, to: int = PAGE) -> int:
    return -(-value // to) * to


def uleb(value: int) -> bytes:
    out = bytearray()
    while True:
        out.append(value & 0x7F | (0x80 if value > 0x7F else 0))
        value >>= 7
        if not value:
            return bytes(out)


def link_edit(end: int) -> bytes:
    """What follows the code, up to the signature."""
    fixups = struct.pack("<7I", 0, 0x20, 0x2C, 0x2C, 0, 1, 0).ljust(0x20, b"\0") + struct.pack("<III", 2, 0, 0)
    name, address = b"_uml_aot_blob\0", uleb(end)
    if len(address) != 5:
        raise SystemExit("the code is too short or too long for this layout")
    last = bytes([1 + len(address), 0]) + address + b"\0"               # _uml_aot_blob_end
    at = 0x15
    both = bytes([1 + len(uleb(START)), 0]) + uleb(START) + b"\x01_end\0" + bytes([at])
    trie = (b"\0\x01" + name + bytes([at + len(last)])).ljust(at, b"\0") + last + both
    strings = b"\0\0\0\0_uml_aot_blob\0_uml_aot_blob_end\0"
    symbols = struct.pack("<IBBHQ", 4, 0xF, 1, 0, START) + struct.pack("<IBBHQ", 18, 0xF, 1, 0, end)
    return (fixups.ljust(TRIE, b"\0") + trie.ljust(STARTS - TRIE, b"\0") + uleb(START).ljust(8, b"\0") + symbols
            + strings.ljust(SIGNATURE - STRINGS, b"\0"))


def signature_size(limit: int) -> int:
    pages = -(-limit // PAGE)
    return 36 + 88 + len(IDENTIFIER) + 1 + 32 * (3 + pages) + 12 + 8


def header(official: bytes, size: int, uuid: bytes) -> bytes:
    """The official load commands with the sizes of this blob."""
    out = bytearray(official)
    after = up(START + size)
    room = up(signature_size(after + SIGNATURE), 16) + 16
    count, at = struct.unpack_from("<I", out, 16)[0], 32
    for _ in range(count):
        kind, length = struct.unpack_from("<II", out, at)
        if kind == SEGMENT:
            name = bytes(out[at + 8:at + 24]).rstrip(b"\0")
            if name == b"__TEXT":
                struct.pack_into("<QQQQ", out, at + 24, 0, after, 0, after)
                struct.pack_into("<Q", out, at + 72 + 40, size)
            elif name == b"__LINKEDIT":
                struct.pack_into("<QQQQ", out, at + 24, after, up(SIGNATURE + room), after, SIGNATURE + room)
            else:
                raise SystemExit(f"an unknown segment: {name}")
        elif kind in PLACES:
            struct.pack_into("<I", out, at + 8, after + PLACES[kind])
            if kind == 0x1D:
                struct.pack_into("<I", out, at + 12, room)
        elif kind == SYMTAB:
            struct.pack_into("<IIII", out, at + 8, after + SYMBOLS, 2, after + STRINGS, SIGNATURE - STRINGS)
        elif kind == UUID:
            out[at + 8:at + 24] = uuid
        elif kind == ENCRYPTION:
            struct.pack_into("<III", out, at + 8, START, after - START, 0)
        elif kind not in (ID, LOAD, DYSYMTAB, BUILD, SOURCE):
            raise SystemExit(f"an unknown load command: {kind:#x}")
        at += length
    return bytes(out), room


def signature(file, limit: int, text: int, room: int, info: bytes, resources: bytes) -> bytes:
    """An anonymous ("ad hoc") signature: the SHA-256 of each 16 KiB of the file."""
    requirements, empty = struct.pack(">III", 0xFADE0C01, 12, 0), struct.pack(">II", 0xFADE0B01, 8)
    pages = [hashlib.sha256(file[a:min(a + PAGE, limit)]).digest() for a in range(0, limit, PAGE)]
    special = [hashlib.sha256(x).digest() for x in (resources, requirements, info)]
    identity, hashes = 88, 88 + len(IDENTIFIER) + 1 + 32 * len(special)
    length = hashes + 32 * len(pages)
    directory = struct.pack(">IIIIIIIIIBBBBI", 0xFADE0C02, length, 0x20400, 2, hashes, identity, len(special), len(pages),
                            limit, 32, 2, 0, 14, 0)
    directory += struct.pack(">IIIQQQQ", 0, 0, 0, 0, 0, text, 0) + IDENTIFIER + b"\0" + b"".join(special + pages)
    first = 36
    blobs = [(0, directory), (2, requirements), (0x10000, empty)]
    index, body = b"", b""
    for slot, blob in blobs:
        index += struct.pack(">II", slot, first + len(body))
        body += blob
    return (struct.pack(">III", 0xFADE0CC0, first + len(body), len(blobs)) + index + body).ljust(room, b"\0")


def wrap(ipa: zipfile.ZipFile, blob, out: pathlib.Path, uuid: bytes | None = None) -> str:
    with ipa.open(PLACE + "UmlArm64Aot") as f:
        official = f.read(START)
    if any(official[32 + struct.unpack_from("<I", official, 20)[0]:]):
        raise SystemExit("the official header is not the one this was written for")
    size = len(blob)
    if uuid is None:
        made = bytearray(hashlib.sha256(blob).digest()[:16])
        made[6], made[8] = made[6] & 0x0F | 0x30, made[8] & 0x3F | 0x80
        uuid = bytes(made)
    head, room = header(official, size, uuid)
    after = up(START + size)
    with out.open("w+b") as f:
        f.write(head)
        for a in range(0, size, 1 << 24):
            f.write(blob[a:a + (1 << 24)])
        f.write(bytes(after - START - size))
        f.write(link_edit(START + size))
        f.flush()
        with mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ) as whole:
            signed = signature(whole, after + SIGNATURE, after, room, ipa.read(PLACE + "Info.plist"),
                               ipa.read(PLACE + "_CodeSignature/CodeResources"))
        f.write(signed)
    with out.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def official_parts(ipa: zipfile.ZipFile, folder: pathlib.Path):
    """The official file taken apart: the blob's size is the size of its one section."""
    whole = folder / "official"
    digest = hashlib.sha256()
    with ipa.open(PLACE + "UmlArm64Aot") as f, whole.open("wb") as o:
        while block := f.read(1 << 24):
            digest.update(block)
            o.write(block)
    return whole, digest.hexdigest()


def main() -> int:
    if len(sys.argv) == 3 and sys.argv[2] == "--check":
        import tempfile
        with zipfile.ZipFile(sys.argv[1]) as ipa, tempfile.TemporaryDirectory() as t:
            whole, wanted = official_parts(ipa, pathlib.Path(t))
            data = whole.read_bytes()
            size = struct.unpack_from("<Q", data, 32 + 72 + 40)[0]
            uuid = data[data.index(struct.pack("<II", UUID, 24), 32) + 8:][:16]
            made = wrap(ipa, memoryview(data)[START:START + size], pathlib.Path(t) / "made", uuid)
            print("official", wanted, "\nmade    ", made)
            if made != wanted:
                other = (pathlib.Path(t) / "made").read_bytes()
                print("sizes", len(data), len(other), "first difference", next((i for i, (x, y) in enumerate(zip(data, other)) if x != y), None))
                return 1
            print("identical")
        return 0
    if len(sys.argv) != 4:
        raise SystemExit(__doc__)
    with zipfile.ZipFile(sys.argv[1]) as ipa, open(sys.argv[2], "rb") as f:
        with mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ) as blob:
            print(wrap(ipa, blob, pathlib.Path(sys.argv[3])), pathlib.Path(sys.argv[3]).stat().st_size)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
