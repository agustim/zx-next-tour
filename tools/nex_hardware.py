#!/usr/bin/env python3
"""Prepara el NEX per a maquinari real (Next de 1 MB / N-Go).

`zxs build --nex` genera build/main.nex amb el header V1.2 estàndard, però
demana 1792 KB de RAM (ramRequired=1) i posa el border a 7 (blanc) per
defecte. Aquest joc només fa servir els bancs 0, 2, 5 i 9..17 (288 KB), així
que pot funcionar en un Next de 768 KB útils (1 MB físic): aquest script
copia build/main.nex a build/tour.nex i ajusta només dos bytes del header:

  offset 8  RAM required -> 0 (768 KB)
  offset 11 border       -> 0 (negre)

No toca cap bank ni el codi. Els bytes del header són little-endian segons
el format NEX V1.2.
"""
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SRC = ROOT / "build" / "main.nex"
DST = ROOT / "build" / "tour.nex"


def main() -> int:
    if not SRC.exists():
        print(f"No existeix {SRC}. Executa abans: zxs build --nex --json", file=sys.stderr)
        return 1
    data = bytearray(SRC.read_bytes())
    if data[:4] != b"Next" or data[4:8] != b"V1.2":
        print("Avis: el fitxer no sembla un NEX V1.2 estàndard", file=sys.stderr)
        return 1
    old_ram, old_border = data[8], data[11]
    data[8] = 0      # 768 KB RAM requerits (0=768K, 1=1792K)
    data[11] = 0     # border negre durant la càrrega
    DST.write_bytes(data)
    banks = [i for i in range(112) if data[18 + i]]
    print(f"{DST} escrit ({len(data)} bytes)")
    print(f"  RAM required: {old_ram} -> {data[8]} (768 KB), border: {old_border} -> {data[11]}")
    print(f"  banks presents: {banks}; entry bank {data[139]}; PC {int.from_bytes(data[14:16], 'little'):#06x}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
