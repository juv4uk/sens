#!/usr/bin/env python3
# SPDX-License-Identifier: LicenseRef-Volnist
"""R-002: мінімальна програма «відкрити екран і намалювати прямокутник».

Без X, без Wayland, без компілятора — лише Python + ioctl + mmap.

Запуск (на машині, де є /dev/fb0):
    python3 fb_rect.py            # заливка екрана смугою
    python3 fb_rect.py --dry-run  # лише перевірка умов, без запису

Умови запуску перевіряються нижче й друкуються; програма не намагається
обійти права.
"""

import ctypes
import fcntl
import mmap
import os
import struct
import sys

FBIOGET_VSCREENINFO = 0x4600
FBIOGET_FSCREENINFO = 0x4602


class FbBitfield(ctypes.Structure):
    _fields_ = [
        ("offset", ctypes.c_uint32), ("length", ctypes.c_uint32),
        ("msb_right", ctypes.c_uint32),
    ]


class FbVarScreeninfo(ctypes.Structure):
    _fields_ = [
        ("xres", ctypes.c_uint32), ("yres", ctypes.c_uint32),
        ("xres_virtual", ctypes.c_uint32), ("yres_virtual", ctypes.c_uint32),
        ("xoffset", ctypes.c_uint32), ("yoffset", ctypes.c_uint32),
        ("bits_per_pixel", ctypes.c_uint32), ("grayscale", ctypes.c_uint32),
        ("red", FbBitfield), ("green", FbBitfield), ("blue", FbBitfield),
        ("transp", FbBitfield), ("nonstd", ctypes.c_uint32),
        ("activate", ctypes.c_uint32), ("height", ctypes.c_uint32),
        ("width", ctypes.c_uint32), ("accel_flags", ctypes.c_uint32),
        ("pixclock", ctypes.c_uint32), ("left_margin", ctypes.c_uint32),
        ("right_margin", ctypes.c_uint32), ("upper_margin", ctypes.c_uint32),
        ("lower_margin", ctypes.c_uint32), ("hsync_len", ctypes.c_uint32),
        ("vsync_len", ctypes.c_uint32), ("sync", ctypes.c_uint32),
        ("vmode", ctypes.c_uint32), ("rotate", ctypes.c_uint32),
        ("colorspace", ctypes.c_uint32),
    ]


class FbFixScreeninfo(ctypes.Structure):
    _fields_ = [
        ("id", ctypes.c_char * 16), ("smem_start", ctypes.c_ulong),
        ("smem_len", ctypes.c_uint32), ("type", ctypes.c_uint32),
        ("type_aux", ctypes.c_uint32), ("visual", ctypes.c_uint32),
        ("xpanstep", ctypes.c_uint16), ("ypanstep", ctypes.c_uint16),
        ("ywrapstep", ctypes.c_uint16), ("line_length", ctypes.c_uint32),
        ("mmio_start", ctypes.c_ulong), ("mmio_len", ctypes.c_uint32),
        ("accel", ctypes.c_uint32), ("capabilities", ctypes.c_uint16),
        ("reserved", ctypes.c_uint16 * 2),
    ]


def умови():
    """Точні умови запуску. Друкує й повертає True, якщо все гаразд."""
    шлях = "/dev/fb0"
    ок = True
    if not os.path.exists(шлях):
        print(f"  {шлях}: НЕМАЄ пристрою")
        return False
    print(f"  {шлях}: є")
    st = os.stat(шлях)
    print(f"  права: {oct(st.st_mode & 0o777)}  власник uid={st.st_uid} gid={st.st_gid}")
    if not os.access(шлях, os.R_OK | os.W_OK):
        print("  доступ: НЕМАЄ (потрібен root або членство в групі video)")
        ок = False
    else:
        print("  доступ: є")
    return ок


def намалювати(колір=0x1F, dry_run=False):
    fd = os.open("/dev/fb0", os.O_RDWR)
    try:
        vinfo = FbVarScreeninfo()
        finfo = FbFixScreeninfo()
        fcntl.ioctl(fd, FBIOGET_VSCREENINFO, vinfo)
        fcntl.ioctl(fd, FBIOGET_FSCREENINFO, finfo)

        bpp = vinfo.bits_per_pixel
        w, h = vinfo.xres, vinfo.yres
        stride = finfo.line_length
        print(f"  екран: {w}x{h}, {bpp} біт/піксель, рядок {stride} Б, "
              f"памʼять {finfo.smem_len} Б")

        if dry_run:
            print("  --dry-run: нічого не записано")
            return 0

        size = stride * h
        buf = mmap.mmap(fd, size, mmap.MAP_SHARED, mmap.PROT_READ | mmap.PROT_WRITE)

        # Прямокутник у 1/4 екрана, залитий кольором.
        x0, y0 = w // 4, h // 4
        x1, y1 = w // 2, h // 2
        рядок = bytes([колір]) * ((x1 - x0) * (bpp // 8))
        for y in range(y0, y1):
            buf[y * stride + x0 * (bpp // 8): y * stride + x1 * (bpp // 8)] = рядок
        buf.flush()
        buf.close()
        print(f"  намальовано прямокутник ({x0},{y0})-({x1},{y1})")
        return 0
    finally:
        os.close(fd)


if __name__ == "__main__":
    print("Умови запуску:")
    гаразд = умови()
    if "--dry-run" in sys.argv:
        sys.exit(0 if гаразд else 1)
    if not гаразд:
        print("\nЗапуск неможливий: пристрій недоступний.")
        sys.exit(1)
    print("\nМалюю:")
    sys.exit(намалювати())
