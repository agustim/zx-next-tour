; ----------------------------------------------------------------------------
; Sprite helpers
; spr_buf: 48 sprites x 5 attribute bytes, streamed through port 0x57
; emit_sprite inputs: B=palette offset (0..15), C=pattern slot,
;                     E=scale code (0=1x,1=2x,2=4x,3=8x),
;                     H=x screen top-left (0..255), L=y screen top-left
; ----------------------------------------------------------------------------
clear_spr_buf:
        ld hl, spr_buf
        ld de, spr_buf+1
        ld bc, 239
        ld (hl), 0
        ldir
        ld hl, spr_buf
        ld (spr_ptr), hl
        ret

emit_sprite:
        ld ix, (spr_ptr)
        ; byte 0: global X low (screen + 32)
        ld a, h
        add a, 32
        ld (ix+0), a
        ld a, 0
        adc a, 0
        ld (emit_x8), a
        ; byte 1: global Y low
        ld a, l
        add a, 32
        ld (ix+1), a
        ld a, 0
        adc a, 0
        ld (emit_y8), a
        ; byte 3: visible | E=1 | pattern slot
        ld a, c
        or 0xC0
        ld (ix+3), a
        ; byte 2: palette offset << 4 | X8
        ld a, b
        swapnib                  ; B <= 15 so this is B << 4
        ld c, a
        ld a, (emit_x8)
        or c
        ld (ix+2), a
        ; byte 4: X scale (D)<<3 | Y scale (E)<<1 | Y8  (bit7=0 -> 8-bit)
        ld a, d
        and 3
        add a, a
        add a, a
        add a, a                 ; 8*D
        ld b, a
        ld a, e
        and 3
        add a, a                 ; 2*E
        or b
        ld b, a
        ld a, (emit_y8)
        or b
        ld (ix+4), a
        ; advance spr_ptr by 5
        ld de, 5
        add ix, de
        ld (spr_ptr), ix
        ret

upload_sprites:
        ld bc, 0x303B
        xor a
        out (c), a               ; select sprite 0, reset stream
        ld hl, spr_buf
        ld b, 240
up_sprites:
        ld a, (hl)
        out (0x57), a
        inc hl
        djnz up_sprites
        ret

; ----------------------------------------------------------------------------
; HUD update (race)
; ----------------------------------------------------------------------------
hud_update:
        ; distance (4 digits)
        ld hl, (dist_m)
        ld b, h
        ld c, l
        ld hl, DIST_ADDR
        ld e, 2
        call w4
        ; position = ahead + 1
        ld a, (ahead)
        inc a
        ld hl, POS_ADDR
        ld e, 2
        call w1
        ; minutes / seconds
        ld a, (mins)
        ld hl, MIN_ADDR
        ld e, 2
        call w2
        ld a, (secs)
        ld hl, SEC_ADDR
        ld e, 2
        call w2
        ; speed
        ld a, (speed)
        ld hl, SPD_ADDR
        ld e, 2
        call w2
        ; stamina bar (10 cells)
        ld a, (stamina)
        ld c, a
        ld b, 0
bar_div:
        ld a, c
        cp 10
        jr c, bar_div_done
        sub 10
        ld c, a
        inc b
        jr bar_div
bar_div_done:
        ld a, (stamina)
        cp 40
        jr c, bar_red
        ld d, 4                  ; green (colour 2)
        jr bar_attr
bar_red:
        ld d, 6                  ; red (colour 3)
bar_attr:
        ld hl, BAR_ADDR
        ld e, 10
bar_loop:
        ld a, b
        or a
        jr z, bar_empty
        ld a, '#'
        dec b
        jr bar_put
bar_empty:
        ld a, '-'
bar_put:
        ld (hl), a
        inc hl
        ld (hl), d
        inc hl
        dec e
        jr nz, bar_loop
        ret

