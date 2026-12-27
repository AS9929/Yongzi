"""写一个不压缩的 RAR5 压缩包，用来测试 RAR 的读取路径。仓库里不放任何现成的压缩包。"""

import struct
import zlib
from pathlib import Path


def vint(value):
    """RAR5 的变长整数：每字节 7 位，最高位表示后面还有。"""
    out = bytearray()
    while True:
        byte = value & 0x7F
        value >>= 7
        out.append(byte | (0x80 if value else 0))
        if not value:
            return bytes(out)


def block(kind, flags, body, data=b""):
    fields = vint(kind) + vint(flags) + (vint(len(data)) if flags & 2 else b"") + body
    header = vint(len(fields)) + fields
    return struct.pack("<I", zlib.crc32(header)) + header + data


def write(path, root):
    """把 root 目录下的所有文件原样存进 path，路径以 root 的名称开头。"""
    out = bytearray(b"Rar!\x1a\x07\x01\x00")
    out += block(1, 0, vint(0))
    for file in sorted(p for p in root.rglob("*") if p.is_file()):
        data = file.read_bytes()
        name = (Path(root.name) / file.relative_to(root)).as_posix().encode()
        # 文件标志 4 表示带数据的 CRC32，压缩信息 0 表示原样存储，系统 1 是 Unix。
        body = vint(4) + vint(len(data)) + vint(0o100644) + struct.pack("<I", zlib.crc32(data))
        body += vint(0) + vint(1) + vint(len(name)) + name
        out += block(2, 2, body, data)
    out += block(5, 0, vint(0))
    path.write_bytes(out)
