; ----------------------------------------------------------------------------
; Input: keyboard rows + Kempston joystick, plus fire edge
; ----------------------------------------------------------------------------
read_input:
        xor a
        ld (in_left), a
        ld (in_right), a
        ld (in_fire), a
        ld a, 0xFE
        in a, (0xFE)
        ld b, a                  ; row0: Z bit1, X bit2
        ld a, 0xDF
        in a, (0xFE)
        ld c, a                  ; row5: O bit1, P bit0
        ld a, 0x7F
        in a, (0xFE)
        ld d, a                  ; row7: SPACE bit0
        in a, (0x1F)
        ld e, a                  ; Kempston: R bit0 L bit1 F bit4
        ; LEFT: keyboard bits active-low, Kempston active-high
        bit 1, b
        jr z, in_left_on
        bit 1, c
        jr z, in_left_on
        bit 1, e
        jr nz, in_left_on
        jr in_no_left
in_left_on:
        ld a, 1
        ld (in_left), a
in_no_left:
        ; RIGHT
        bit 2, b
        jr z, in_right_on
        bit 0, c
        jr z, in_right_on
        bit 0, e
        jr nz, in_right_on
        jr in_no_right
in_right_on:
        ld a, 1
        ld (in_right), a
in_no_right:
        ; FIRE
        bit 0, d
        jr z, in_fire_on
        bit 4, e
        jr nz, in_fire_on
        jr in_no_fire
in_fire_on:
        ld a, 1
        ld (in_fire), a
in_no_fire:
        ; left edge = in_left & !prev_left
        xor a
        ld (in_left_edge), a
        ld (in_right_edge), a
        ld a, (in_left)
        ld b, a
        ld a, (prev_left)
        ld c, a
        ld a, b
        or a
        jr z, in_le_done
        ld a, c
        or a
        jr nz, in_le_done
        ld a, 1
        ld (in_left_edge), a
in_le_done:
        ld a, b
        ld (prev_left), a
        ; right edge = in_right & !prev_right
        ld a, (in_right)
        ld b, a
        ld a, (prev_right)
        ld c, a
        ld a, b
        or a
        jr z, in_re_done
        ld a, c
        or a
        jr nz, in_re_done
        ld a, 1
        ld (in_right_edge), a
in_re_done:
        ld a, b
        ld (prev_right), a
        ; M key (row7 bit2, active low) -> ranking toggle edge
        xor a
        ld (in_rank_edge), a
        bit 2, d
        jr nz, in_rank_up
        ld a, (prev_rank)
        or a
        jr nz, in_rank_up
        ld a, 1
        ld (in_rank_edge), a
in_rank_up:
        xor a
        bit 2, d
        jr nz, in_rank_prev0
        inc a
in_rank_prev0:
        ld (prev_rank), a
        ; edge = in_fire & !fire_prev
        ld a, (in_fire)
        ld b, a
        ld a, (fire_prev)
        ld c, a
        xor a
        ld (in_fire_edge), a
        ld a, b
        or a
        jr z, in_edge_done
        ld a, c
        or a
        jr nz, in_edge_done
        ld a, 1
        ld (in_fire_edge), a
in_edge_done:
        ld a, b
        ld (fire_prev), a
        ret

; ----------------------------------------------------------------------------
; Pedal animation frame
; ----------------------------------------------------------------------------
anim_update:
        ld a, (speed)
        ld b, 3
        cp 50
        jr c, anim_thr
        ld b, 2
anim_thr:
        ld a, (pedal_cnt)
        inc a
        ld (pedal_cnt), a
        cp b
        jr c, anim_done
        xor a
        ld (pedal_cnt), a
        ld a, (pedal_frame)
        xor 1
        ld (pedal_frame), a
anim_done:
        ret

