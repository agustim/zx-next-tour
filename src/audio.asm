; ----------------------------------------------------------------------------
; AY audio: ay_write (D=register, E=value); simple 4-byte note sequencer
; ----------------------------------------------------------------------------
ay_init:
        ld d, 7
        ld e, 0x3F               ; all tone/noise off
        call ay_write
        ld d, 8
        ld e, 0
        call ay_write
        ld d, 9
        ld e, 0
        call ay_write
        ld d, 10
        ld e, 0
        call ay_write
        ret

ay_write:
        ld bc, 0xFFFD
        ld a, d
        out (c), a
        ld bc, 0xBFFD
        ld a, e
        out (c), a
        ret

sfx_play:                       ; HL = sequence table
        ld (sfx_ptr), hl
        ld a, 1
        ld (sfx_timer), a
        ld (sfx_active), a
        ret

sfx_crash:
        ld d, 6
        ld e, 0x18
        call ay_write
        ld d, 7
        ld e, 0x37               ; noise A on, tones off
        call ay_write
        ld d, 8
        ld e, 12
        call ay_write
        ld a, 15
        ld (noise_timer), a
        xor a
        ld (sfx_active), a
        ret

sfx_tick:
        ; noise effect countdown
        ld a, (noise_timer)
        or a
        jr z, sfx_no_noise
        dec a
        ld (noise_timer), a
        or a
        jr nz, sfx_no_noise
        ld d, 8
        ld e, 0
        call ay_write
        ld d, 7
        ld e, 0x3F
        call ay_write
sfx_no_noise:
        ld a, (sfx_active)
        or a
        ret z
        ld a, (sfx_timer)
        dec a
        ld (sfx_timer), a
        ret nz
        ; next note: lo, hi, vol, dur; 0xFF terminates
        ld hl, (sfx_ptr)
        ld a, (hl)
        cp 0xFF
        jr z, sfx_end
        ld d, 7
        ld e, 0x3E               ; tone A on only
        call ay_write
        ld d, 0
        ld e, (hl)
        call ay_write
        inc hl
        ld d, 1
        ld e, (hl)
        call ay_write
        inc hl
        ld d, 8
        ld e, (hl)
        call ay_write
        inc hl
        ld a, (hl)
        ld (sfx_timer), a
        inc hl
        ld (sfx_ptr), hl
        ret
sfx_end:
        ld d, 8
        ld e, 0
        call ay_write
        xor a
        ld (sfx_active), a
        ret

