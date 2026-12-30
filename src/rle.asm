; ----------------------------------------------------------------------------
; Layer 2 RLE decompressor. Each 16384-byte chunk is PackBits-compressed
; independently by tools/gen_assets.py, so no packet crosses an MMU page
; boundary and the hot loops need no wrap checks.
;   ctrl<0x80: literal, len = ctrl+1
;   ctrl>=0x80: repeat, len = (ctrl&0x7f)+1
; HL = source, A = starting MMU page (0x12 banks 9-11, 0x18 banks 12-14).
; ----------------------------------------------------------------------------
decompress_l2:
        ld (rle_src), hl
        ld (rle_base_page), a
        ld hl, (rle_src)
        xor a
        ld (l2_chunk), a
        ld a, (rle_base_page)
        nextreg 0x56, a
        inc a
        nextreg 0x57, a
dcl_chunk_loop:
        ld de, 0xC000
        xor a
        ld (rle_left), a
        ld a, 0x40               ; 16384 output bytes per chunk
        ld (rle_left+1), a
        call rle_decode_chunk
        ld a, (l2_chunk)
        inc a
        cp 3
        ret z
        ld (l2_chunk), a
        add a, a
        ld b, a
        ld a, (rle_base_page)
        add a, b
        nextreg 0x56, a
        inc a
        nextreg 0x57, a
        jr dcl_chunk_loop

; Decode one 16384-byte chunk from (HL) to 0xC000-0xFFFF.
rle_decode_chunk:
        ld a, (hl)
        inc hl
        bit 7, a
        jr nz, rle_run
        ; literal packet
        inc a
        ld c, a
        ld b, a
rle_lit:
        ld a, (hl)
        inc hl
        ld (de), a
        inc de
        djnz rle_lit
        jr rle_packet_done
rle_run:
        and 0x7f
        inc a
        ld c, a
        ld b, a
        ld a, (hl)
        inc hl
rle_run_loop:
        ld (de), a
        inc de
        djnz rle_run_loop
rle_packet_done:
        ; rle_left -= C (16-bit)
        ld a, (rle_left)
        sub c
        ld (rle_left), a
        ld a, (rle_left+1)
        sbc a, 0
        ld (rle_left+1), a
        ld a, (rle_left)
        or a
        jr nz, rle_decode_chunk
        ld a, (rle_left+1)
        or a
        jr nz, rle_decode_chunk
        ret

