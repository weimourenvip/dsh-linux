#!/usr/bin/env python3
"""把 ISO 的 ISO9660 卷标改成 config.env 里的 ISO_LABEL。

grub-mkrescue 2.06 没有 --volid（--help 里没有，传了也会被忽略），
导致卷标永远是默认的 ISOIMAGE。这里直接改主卷描述符（PVD）和补充卷描述符（SVD）
的卷标字段（偏移 40，32 字节空格填充）——这是卷标的唯一权威位置，
不动 El Torito / MBR / GPT，引导结构完全不受影响。

用法: iso-volid.py <iso文件> <卷标>
"""
import sys


def patch(path, label):
    if not (1 <= len(label) <= 32):
        raise SystemExit("卷标长度必须 1..32: %r" % label)
    field = label.encode("ascii").ljust(32, b" ")
    changed = 0
    with open(path, "r+b") as f:
        lba = 16
        while lba < 16 + 32:
            f.seek(lba * 2048)
            sec = f.read(2048)
            if len(sec) < 2048 or sec[1:6] != b"CD001":
                break
            kind = sec[0]
            if kind in (1, 2):          # 1=Primary, 2=Supplementary(Joliet)
                old = sec[40:72].decode("ascii", "replace").strip()
                if old != label:
                    f.seek(lba * 2048 + 40)
                    f.write(field)
                    changed += 1
                    print("  volid: LBA %d type %d  %r -> %r" % (lba, kind, old, label))
            if kind == 255:
                break
            lba += 1
    return changed


if __name__ == "__main__":
    if len(sys.argv) != 3:
        raise SystemExit("usage: iso-volid.py <iso> <label>")
    n = patch(sys.argv[1], sys.argv[2])
    print("  volid: %d descriptor(s) patched" % n)
