; ----------------------------------------------------------------------------
; HUD helpers (tilemap map cells in bank 5 at CPU 0x6000)
; ----------------------------------------------------------------------------
; put_str: HL=dest map cell, DE=0-terminated string, C=attr
put_str:
        ld a, (de)
        or a
        ret z
        ld (hl), a
        inc hl
        ld (hl), c
        inc hl
        inc de
        jr put_str

; w1: A=0..9, HL=addr, E=attr
w1:
        add a, 0x30
        ld (hl), a
        inc hl
        ld (hl), e
        ret

; w2: A=0..99, HL=addr, E=attr
w2:
        ld c, a
        ld b, 0
w2_sub:
        ld a, c
        cp 10
        jr c, w2_done
        sub 10
        ld c, a
        inc b
        jr w2_sub
w2_done:
        ld a, b
        add a, 0x30
        ld (hl), a
        inc hl
        ld (hl), e
        inc hl
        ld a, c
        add a, 0x30
        ld (hl), a
        inc hl
        ld (hl), e
        inc hl                   ; advance past the second cell
        ret

; w4: BC=0..9999, HL=addr, E=attr
w4:
        ; thousands (1000 = 0x03E8)
        ld d, 0
w4_th:
        ld a, b
        cp 0x03
        jr c, w4_th_done
        jr nz, w4_th_sub
        ld a, c
        cp 0xE8
        jr c, w4_th_done
w4_th_sub:
        ld a, c
        sub 0xE8
        ld c, a
        ld a, b
        sbc a, 0x03
        ld b, a
        inc d
        jr w4_th
w4_th_done:
        ld a, d
        add a, 0x30
        ld (hl), a
        inc hl
        ld (hl), e
        inc hl
        ; hundreds (100)
        ld d, 0
w4_h:
        ld a, b
        or a
        jr nz, w4_h_sub
        ld a, c
        cp 100
        jr c, w4_h_done
w4_h_sub:
        ld a, c
        sub 100
        ld c, a
        ld a, b
        sbc a, 0
        ld b, a
        inc d
        jr w4_h
w4_h_done:
        ld a, d
        add a, 0x30
        ld (hl), a
        inc hl
        ld (hl), e
        inc hl
        ; tens + units
        ld a, c
        call w2
        ret

; ----------------------------------------------------------------------------
; Tilemap clip windows
; ----------------------------------------------------------------------------
set_clip_top:
        ld a, 0x08               ; reset tilemap clip pointer (bit 3)
        nextreg 0x1C, a
        ld a, 16                 ; X1 (global x 32)
        nextreg 0x1B, a
        ld a, 143                ; X2 (global x 287)
        nextreg 0x1B, a
        ld a, 32                 ; Y1 (global y 32)
        nextreg 0x1B, a
        ld a, 55                 ; Y2 (3 rows: HUD)
        nextreg 0x1B, a
        ret

set_clip_full:
        ld a, 0x08
        nextreg 0x1C, a
        ld a, 16
        nextreg 0x1B, a
        ld a, 143
        nextreg 0x1B, a
        ld a, 32
        nextreg 0x1B, a
        ld a, 223                ; Y2 = full 192px display
        nextreg 0x1B, a
        ret

