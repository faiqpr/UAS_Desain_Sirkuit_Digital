#!/usr/bin/env python3
"""makehex.py - ubah file biner firmware menjadi file hex untuk $readmemh
(satu word 32-bit little-endian per baris, diisi nol sampai jumlah word ROM).
Pemakaian: python makehex.py firmware.bin 1024 > firmware.hex
"""
import sys

def main():
    binfile, nwords = sys.argv[1], int(sys.argv[2])
    with open(binfile, "rb") as f:
        data = f.read()
    if len(data) > nwords * 4:
        sys.exit("ERROR: firmware %d byte > ROM %d byte" % (len(data), nwords * 4))
    data += b"\0" * (nwords * 4 - len(data))
    for i in range(nwords):
        w = data[4 * i: 4 * i + 4]
        print("%08x" % int.from_bytes(w, "little"))

if __name__ == "__main__":
    main()
