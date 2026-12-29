; ============================================================================
; TOUR — ZX Spectrum Next cycling game (view from behind, Tour de France)
; ----------------------------------------------------------------------------
; Hardware used:
;   - Layer 2 256x192x8bpp background with 9-bit palette (256 colours)
;   - 128 hardware sprites (8-bit 16x16 patterns, 1x/2x/4x scaling, palette offset)
;   - Hardware tilemap in text mode as HUD (clip window 0x1B, force top)
;   - Copper per-scanline palette gradient for the sunset sun
;   - Z80N (NEXTREG, SWAPNIB, MUL, BSRL) + 28 MHz turbo (NextReg 0x07=3)
;   - AY-3Y8910 sound effects (tone + noise)
;   - Direct-boot IM 2 interrupt handler (no NextZXOS ROM ISR)
;
; Memory:
;   code+assets: 0x8000.. (~11 KiB, bank 2)
;   stack:       0x7F00 (bank 5, transparent to our tilemap data)
;   bank 5:      0x4000 tilemap defs at 0x0800, map at 0x2000
;   Layer 2:     banks 9,10,11 (pages 0x12..0x17), decompressed at boot
; ============================================================================

        ORG 0x8000

start:
        jp init

; ----------------------------------------------------------------------------
; IM 2 handler: one tick per video frame (50 Hz)
; ----------------------------------------------------------------------------
isr:
        push af
        push hl
        ld hl,(frame_ctr)
        inc hl
        ld (frame_ctr),hl
        pop hl
        pop af
        ei
        reti

; ----------------------------------------------------------------------------
; Initialisation
; ----------------------------------------------------------------------------
init:
        di
        ld sp, 0x7F00

        nextreg 0x07, 1          ; 7 MHz turbo (plenty of headroom; faster emulator)

        ; ---- video basics ----
        nextreg 0x12, 9          ; Layer 2 active bank 9 (pages 0x12..0x17)
        nextreg 0x13, 12         ; Layer 2 shadow bank
        nextreg 0x69, 0x80       ; Layer 2 visible
        nextreg 0x70, 0x00       ; 256x192x8bpp, palette offset 0
        nextreg 0x68, 0x80       ; hide ULA (only tilemap HUD + Layer 2)
        nextreg 0x15, 0x11       ; priority USL (U top, S, L) + sprites on
        nextreg 0x14, 0xE3       ; global transparency colour (default)
        nextreg 0x4B, 0x00       ; sprite transparency index 0
        nextreg 0x16, 0          ; Layer 2 scroll X LSB
        nextreg 0x17, 0          ; Layer 2 scroll Y
        nextreg 0x71, 0          ; Layer 2 scroll X MSB
        nextreg 0x15, 0x11       ; (re-assert)

        ; ---- upload Layer 2 palette (bank 1, 256 entries, 9-bit) ----
        ld a, 0x10               ; palette bank 1 = Layer 2 first
        nextreg 0x43, a
        xor a
        nextreg 0x40, a
        ld hl, l2_pal_data
        ld b, 0
l2pal_loop:
        ld a, (hl)
        nextreg 0x44, a
        inc hl
        ld a, (hl)
        nextreg 0x44, a
        inc hl
        djnz l2pal_loop

        ; ---- upload sprite palette (bank 2, 256 entries) ----
        ld a, 0x20
        nextreg 0x43, a
        xor a
        nextreg 0x40, a
        ld hl, spr_pal_data
        ld b, 0
sprpal_loop:
        ld a, (hl)
        nextreg 0x44, a
        inc hl
        ld a, (hl)
        nextreg 0x44, a
        inc hl
        djnz sprpal_loop

        ; ---- upload tilemap palette (bank 3, 32 entries) ----
        ld a, 0x30
        nextreg 0x43, a
        xor a
        nextreg 0x40, a
        ld hl, tile_pal_data
        ld b, 32
tilepal_loop:
        ld a, (hl)
        nextreg 0x44, a
        inc hl
        ld a, (hl)
        nextreg 0x44, a
        inc hl
        djnz tilepal_loop
        ld a, 0x10               ; select Layer 2 palette for copper writes
        nextreg 0x43, a

        ; ---- decompress Layer 2 background into banks 9,10,11 ----
        call decompress_bg
        nextreg 0x56, 0          ; restore MMU slots 6/7 to bank 0
        nextreg 0x57, 1

        ; ---- upload sprite patterns (8 slots x 256 bytes) ----
        ld bc, 0x303B
        xor a
        out (c), a               ; select sprite 0 / pattern slot 0
        ld hl, spr_pat_data
        ld bc, 2048
sprpat_loop:
        ld a, (hl)
        out (0x5B), a
        inc hl
        dec bc
        ld a, b
        or c
        jr nz, sprpat_loop

        ; ---- copy font to tilemap defs (bank 5 offset 0x0900) ----
        ld hl, font_data
        ld de, 0x4900
        ld bc, 512
        ldir

        ; ---- tilemap setup ----
        nextreg 0x6E, 0x20       ; map base bank 5 offset 0x2000
        nextreg 0x6F, 0x08       ; defs base bank 5 offset 0x0800
        nextreg 0x30, 0          ; scroll X LSB
        nextreg 0x2F, 0          ; scroll X MSB
        nextreg 0x31, 0          ; scroll Y
        ld a, 0x08               ; reset tilemap clip pointer (bit 3)
        nextreg 0x1C, a
        ld a, 16                 ; clip X1 (global x 32)
        nextreg 0x1B, a
        ld a, 143                ; clip X2 (global x 287)
        nextreg 0x1B, a
        ld a, 32                 ; clip Y1 (global y 32)
        nextreg 0x1B, a
        ld a, 55                 ; clip Y2 (global y 55: 3 rows)
        nextreg 0x1B, a

        ; ---- copper upload ----
        xor a
        nextreg 0x62, a          ; mode 0 stop
        nextreg 0x61, a          ; copper address low = 0
        ld hl, copper_data
        ld bc, copper_len
copper_loop:
        ld a, (hl)
        nextreg 0x60, a
        inc hl
        dec bc
        ld a, b
        or c
        jr nz, copper_loop
        ld a, 0xC0               ; mode 3: start + reset each frame
        nextreg 0x62, a

        ; ---- enable tilemap text mode, force on top ----
        nextreg 0x6B, 0x89       ; enable | text mode | force top

        ; ---- audio init ----
        nextreg 0x84, 0x01       ; AY ports enabled
        call ay_init

        ; ---- initial state: title screen ----
        xor a
        ld (game_state), a
        ld (blink_state), a
        ld (blink_tick), a
        ld (fire_prev), a
        ld (overtakes), a
        ld (crash_timer), a
        ld (noise_timer), a
        ld (sfx_active), a
        ld (sfx_timer), a
        ld a, 0x5A
        ld (rnd_seed), a
        ld a, 40
        ld (speed), a
        ld a, 128
        ld (px), a
        ld a, 100
        ld (stamina), a
        call show_title

        ; ---- IM 2 (direct boot: map RAM page 0x20 at 0x0000) ----
        nextreg 0x50, 0x20
        ld hl, isr
        ld (0x00FF), hl
        xor a
        ld i, a
        im 2
        ld a, 0x5A
        ld (booted), a
        ei

; ----------------------------------------------------------------------------
; Main loop
; ----------------------------------------------------------------------------
main_loop:
        halt
        call anim_update
        call read_input
        call sfx_tick
        ld a, (game_state)
        or a
        jr z, do_title
        cp 1
        jr z, do_race
        call finish_update
        jr main_loop
do_title:
        call title_update
        jr main_loop
do_race:
        call race_update
        jr main_loop

; ----------------------------------------------------------------------------
; Background RLE decompressor (PackBits: ctrl<0x80 literal len=ctrl+1,
; ctrl>=0x80 repeat len=(ctrl&0x7f)+1). Outputs 49152 bytes across 3 Layer 2
; banks mapped at 0xC000.
; ----------------------------------------------------------------------------
decompress_bg:
        ld hl, bg_rle_data
        ld de, 0xC000
        xor a
        ld (l2_chunk), a
        ld a, 0x12
        nextreg 0x56, a
        inc a
        nextreg 0x57, a
rle_loop:
        ld a, (hl)
        inc hl
        bit 7, a
        jr nz, rle_run
        ; literal packet
        inc a                    ; count = ctrl+1
        ld b, a
rle_lit:
        ld a, (hl)
        inc hl
        ld (de), a
        inc de
        ld a, d
        or e
        jr nz, rle_lit_nowrap
        call rle_next_chunk
        ret z                    ; done (Z set)
rle_lit_nowrap:
        djnz rle_lit
        jr rle_loop
rle_run:
        and 0x7f
        inc a
        ld b, a
        ld c, (hl)
        inc hl
rle_run_loop:
        ld a, c
        ld (de), a
        inc de
        ld a, d
        or e
        jr nz, rle_run_nowrap
        call rle_next_chunk
        ret z
rle_run_nowrap:
        djnz rle_run_loop
        jr rle_loop

; Called when DE wraps from 0xFFFF to 0. Maps the next pair of pages and
; sets DE=0xC000. Returns Z if all 3 chunks done (NZ otherwise).
rle_next_chunk:
        ld a, (l2_chunk)
        inc a
        cp 3
        jr z, rle_chunk_done
        ld (l2_chunk), a
        add a, a
        add a, 0x12
        nextreg 0x56, a
        inc a
        nextreg 0x57, a
        ld de, 0xC000
        xor a                    ; NZ (A != 0? set A=1)
        inc a                    ; A=1 -> NZ
        ret
rle_chunk_done:
        xor a                    ; Z
        ret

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
; Title / finish scene
; ----------------------------------------------------------------------------
show_title:
        ld hl, ROW4
        ld de, title_row4
        ld c, 2                  ; yellow
        call put_str
        ld hl, ROW5
        ld de, title_row5
        ld c, 0                  ; white
        call put_str
        ld hl, ROW6
        ld de, title_row6
        ld c, 0
        call put_str
        ret

title_update:
        ld a, (in_fire_edge)
        or a
        jr z, title_go
        call start_race
        ret
title_go:
        call scene_sprites
        call upload_sprites_27
        call blink_row5
        ret

; Build 5 decorative sprites (three riders + two trees) into spr_buf
scene_sprites:
        call clear_spr_buf
        ; centre rider (player colours)
        ld a, (pedal_frame)
        ld c, a
        ld b, 1
        ld e, 1
        ld h, 112
        ld l, 128
        ld d, e
        call emit_sprite
        ; left rider
        ld a, (pedal_frame)
        ld c, a
        ld b, 3
        ld e, 1
        ld h, 72
        ld l, 112
        ld d, e
        call emit_sprite
        ; right rider
        ld a, (pedal_frame)
        ld c, a
        ld b, 4
        ld e, 1
        ld h, 144
        ld l, 112
        ld d, e
        call emit_sprite
        ; tree left
        ld c, 2
        ld b, 0
        ld e, 0
        ld h, 16
        ld l, 104
        ld d, e
        call emit_sprite
        ; tree right
        ld c, 3
        ld b, 0
        ld e, 1
        ld h, 208
        ld l, 128
        ld d, e
        call emit_sprite
        ret

; Blink row 5 between the current message (title_row5) and blanks
blink_row5:
        ld a, (blink_tick)
        inc a
        ld (blink_tick), a
        cp 30
        jr c, blink_done
        xor a
        ld (blink_tick), a
        ld a, (blink_state)
        xor 1
        ld (blink_state), a
        ld hl, ROW5
        ld c, 0
        or a
        jr nz, blink_blank
        ld de, title_row5
        ld a, (game_state)
        cp 2
        jr nz, blink_write
        ld de, finish_row5
        jr blink_write
blink_blank:
        ld de, blank_row
blink_write:
        call put_str
blink_done:
        ret

finish_enter:
        ld a, 2
        ld (game_state), a
        xor a
        ld (blink_tick), a
        ld (blink_state), a
        ld hl, ROW4
        ld de, finish_row4
        ld c, 2
        call put_str
        ld hl, ROW5
        ld de, finish_row5
        ld c, 0
        call put_str
        ld hl, ROW6
        ld de, finish_row6
        ld c, 0
        call put_str
        ld hl, seq_finish
        call sfx_play
        ret

finish_update:
        ld a, (in_fire_edge)
        or a
        jr z, finish_go
        call start_race
        ret
finish_go:
        call scene_sprites
        call upload_sprites_27
        call blink_row5
        ret

; ----------------------------------------------------------------------------
; Start a new race
; ----------------------------------------------------------------------------
start_race:
        ld a, 1
        ld (game_state), a
        xor a
        ld (dist_acc), a
        ld (dist_m), a
        ld (dist_m+1), a
        ld (crash_timer), a
        ld (overtakes), a
        ld (ahead), a
        ld (secs), a
        ld (mins), a
        ld (sec_frac), a
        ld (blink_tick), a
        ld (blink_state), a
        ld a, 100
        ld (stamina), a
        ld a, 40
        ld (speed), a
        ld a, 128
        ld (px), a
        ; opponents
        ld hl, init_opps_data
        ld de, opps
        ld bc, 36
        ldir
        ; props + dashes
        call init_props
        ; HUD templates
        ld hl, ROW4
        ld de, race_row4
        ld c, 0
        call put_str
        ld hl, ROW5
        ld de, race_row5
        ld c, 0
        call put_str
        ld hl, ROW6
        ld de, blank_row
        ld c, 0
        call put_str
        ld hl, seq_start
        call sfx_play
        ret

init_props:
        ld hl, init_props_data
        ld de, props
        ld bc, 48
        ldir
        ld hl, init_dash_data
        ld de, dash_y
        ld bc, 8
        ldir
        ret

; ----------------------------------------------------------------------------
; Race update
; ----------------------------------------------------------------------------
race_update:
        ; ---- timer ----
        ld a, (sec_frac)
        inc a
        cp 50
        jr c, timer_store
        xor a
        ld (sec_frac), a
        ld a, (secs)
        inc a
        cp 60
        jr c, timer_store_sec
        xor a
        ld (secs), a
        ld a, (mins)
        inc a
        ld (mins), a
        jr timer_done
timer_store_sec:
        ld (secs), a
        jr timer_done
timer_store:
        ld (sec_frac), a
timer_done:

        ; ---- steering ----
        ld a, (in_left)
        or a
        jr z, no_steer_l
        ld a, (px)
        cp 88
        jr c, no_steer_l
        sub 2
        ld (px), a
no_steer_l:
        ld a, (in_right)
        or a
        jr z, no_steer_r
        ld a, (px)
        cp 169
        jr nc, no_steer_r
        add a, 2
        ld (px), a
no_steer_r:

        ; ---- speed target ----
        ld b, 40
        ld a, (crash_timer)
        or a
        jr z, no_crash_dec
        dec a
        ld (crash_timer), a
        ld b, 24
        jr speed_target
no_crash_dec:
        ld a, (in_fire)
        or a
        jr z, not_sprint
        ld a, (stamina)
        or a
        jr z, not_sprint
        dec a
        ld (stamina), a
        ld b, 58
        jr speed_target
not_sprint:
        ; slow stamina recovery: +1 every 4 frames
        ld a, (frame_ctr)
        and 3
        jr nz, speed_target
        ld a, (stamina)
        cp 100
        jr nc, speed_target
        inc a
        ld (stamina), a
speed_target:
        ld a, (speed)
        cp b
        jr z, speed_done
        jr nc, speed_dec
        inc a
        ld (speed), a
        jr speed_done
speed_dec:
        dec a
        ld (speed), a
speed_done:

        ; ---- distance (dist_acc += speed; on carry dist_m += 4) ----
        ld a, (speed)
        ld b, a
        ld a, (dist_acc)
        add a, b
        ld (dist_acc), a
        jr nc, no_dist_inc
        ld hl, (dist_m)
        ld de, 4
        add hl, de
        ld (dist_m), hl
no_dist_inc:
        ; goal distance (goal_m, default 1000 m; tests may override)
        ld hl, (dist_m)
        ld de, (goal_m)
        or a
        sbc hl, de
        jr c, not_finished
        call finish_enter
        ret
not_finished:

        ; ---- sprites + gameplay ----
        call clear_spr_buf
        call update_opps
        call update_props
        call update_dashes
        ; player sprite (topmost)
        ld a, (px)
        sub 16
        ld h, a
        ld l, 140
        ld b, 1                  ; yellow jersey palette
        ld a, (pedal_frame)
        ld c, a
        ld e, 1                  ; 2x
        ld d, e
        call emit_sprite
        call upload_sprites_27
        call hud_update
        ret

; ----------------------------------------------------------------------------
; Opponents (6 x 6-byte struct: gap_lo, gap_hi, speed, lane, pal, x)
; ----------------------------------------------------------------------------
update_opps:
        ld iy, opps
        ld a, 6
        ld (opp_cnt), a
        xor a
        ld (ahead), a
opp_loop:
        ; old hi
        ld a, (iy+1)
        ld (old_hi), a
        ; delta = (opp_speed - player_speed) * 4, signed 16-bit
        ld a, (speed)
        ld c, a
        ld a, (iy+2)
        sub c
        ld l, a
        ld a, 0
        bit 7, l
        jr z, opp_se_pos
        ld a, 0xFF
opp_se_pos:
        ld h, a
        add hl, hl
        add hl, hl
        ld e, (iy+0)
        ld d, (iy+1)
        add hl, de
        ld (iy+0), l
        ld (iy+1), h
        ; overtake: old_hi >= 0 and new hi < 0
        ld a, (old_hi)
        bit 7, a
        jr nz, opp_no_ov
        bit 7, h
        jr z, opp_no_ov
        ld a, (overtakes)
        inc a
        ld (overtakes), a
        ld hl, seq_overtake
        call sfx_play
opp_no_ov:
        ; respawn when hi <= -10 (0x80..0xF6)
        ld a, (iy+1)
        bit 7, a
        jr z, opp_no_respawn
        cp 0xF7
        jr nc, opp_no_respawn
        call rand8
        and 0x1F
        add a, 90
        ld (iy+1), a
        call rand8
        ld (iy+0), a
        call rand8
        and 0x0F
        add a, 32
        ld (iy+2), a
        call rand8
        and 7
        ld hl, lane_tbl
        ld e, a
        ld d, 0
        add hl, de
        ld a, (hl)
        ld (iy+3), a
        call rand8
        and 7
        add a, 2
        ld (iy+4), a
opp_no_respawn:
        ; ahead count
        ld a, (iy+1)
        bit 7, a
        jr nz, opp_not_ahead
        ld a, (ahead)
        inc a
        ld (ahead), a
opp_not_ahead:
        ; screen y from gap_hi
        ld a, (iy+1)
        bit 7, a
        jr nz, opp_gap_neg
        ld hl, gap_y_data
        ld e, a
        ld d, 0
        add hl, de
        ld a, (hl)
        jr opp_y_done
opp_gap_neg:
        neg
        ld b, a
        add a, a
        add a, b
        add a, a
        add a, 140
opp_y_done:
        ld (opp_y), a
        ; scale by y
        cp 118
        jr c, opp_s1
        ld a, 1
        ld (opp_scale), a
        ld a, 32
        ld (opp_size), a
        jr opp_scale_done
opp_s1:
        xor a
        ld (opp_scale), a
        ld a, 16
        ld (opp_size), a
opp_scale_done:
        ; hw from y
        ld a, (opp_y)
        sub 96
        jr nc, opp_t_ok
        xor a
opp_t_ok:
        ld b, a
        srl a
        srl a
        srl a
        add a, b
        add a, 4
        ld b, a                  ; B = hw
        ; lane -> offset: lanes at -3/4, -3/8, 0, +3/8, +3/4 of road half-width
        ld a, b
        srl a
        ld c, a                  ; hw/2
        ld a, b
        srl a
        srl a
        add a, c
        ld c, a                  ; C = 3/4 hw
        ld a, b
        srl a
        srl a
        ld d, a                  ; hw/4
        ld a, b
        srl a
        srl a
        srl a
        add a, d
        ld d, a                  ; D = 3/8 hw
        ld a, (iy+3)
        cp 2
        jr z, lane_center
        jr c, lane_left
        cp 3
        jr z, lane_38
        jr lane_signed_ready     ; lane 4: +3/4 (C already)
lane_38:
        ld c, d                  ; lane 3: +3/8
        jr lane_signed_ready
lane_left:
        or a
        jr nz, lane_neg_38
        ld a, c                  ; lane 0: -3/4
        neg
        ld c, a
        jr lane_signed_ready
lane_neg_38:
        ld a, d                  ; lane 1: -3/8
        neg
        ld c, a
        jr lane_signed_ready
lane_center:
        ld c, 0
lane_signed_ready:
        ld a, 128
        add a, c
        ld (iy+5), a             ; center x
        ; top-left x = cx - size/2
        ld a, (opp_size)
        srl a
        ld b, a
        ld a, (iy+5)
        sub b
        jr nc, opp_x_ok
        xor a
opp_x_ok:
        ; emit sprite
        ld h, a
        ld a, (opp_y)
        ld l, a
        ld a, (pedal_frame)
        ld c, a
        ld b, (iy+4)
        ld a, (opp_scale)
        ld e, a
        ld d, a
        call emit_sprite

        ; collision: gap_hi == 0 or -1, crash_timer == 0, |oppx - px| < 20
        ld a, (iy+1)
        or a
        jr z, opp_coll_test
        cp 0xFF
        jr nz, opp_no_coll
opp_coll_test:
        ld a, (crash_timer)
        or a
        jr nz, opp_no_coll
        ld a, (iy+5)
        ld b, a
        ld a, (px)
        sub b
        jr nc, opp_abs_ok
        neg
opp_abs_ok:
        cp 20
        jr nc, opp_no_coll
        ; crash!
        ld a, 25
        ld (crash_timer), a
        ld a, 18
        ld (speed), a
        ld a, (stamina)
        sub 25
        jr nc, opp_st_ok
        xor a
opp_st_ok:
        ld (stamina), a
        ld a, (iy+1)
        sub 8
        ld (iy+1), a
        ; push player away from opponent
        ld a, (iy+5)
        ld b, a
        ld a, (px)
        cp b
        jr c, opp_push_left
        cp 170
        jr nc, opp_after_push
        add a, 6
        cp 171
        jr c, opp_store_px
        ld a, 170
        jr opp_store_px
opp_push_left:
        sub 6
        cp 86
        jr nc, opp_store_px
        ld a, 86
opp_store_px:
        ld (px), a
opp_after_push:
        call sfx_crash
opp_no_coll:
        ; next opponent
        ld de, 6
        add iy, de
        ld a, (opp_cnt)
        dec a
        ld (opp_cnt), a
        jp nz, opp_loop
        ret

; ----------------------------------------------------------------------------
; Roadside props (12 x 4-byte struct: y, type, side, pad)
; ----------------------------------------------------------------------------
update_props:
        ld iy, props
        ld a, 12
        ld (prop_cnt), a
        xor a
        ld (prop_idx), a
prop_loop:
        ; dy = ((speed * (y-96+16)) + 128) >> 9, via Z80N MUL + BSRL
        ld a, (iy+0)
        sub 96
        jr nc, prop_t_ok
        xor a
prop_t_ok:
        ld b, a
        add a, 16
        ld e, a
        ld a, (speed)
        ld d, a
        mul d, e                 ; DE = speed * (t+16)
        ld a, e
        add a, 128
        ld e, a
        ld a, d
        adc a, 0
        ld d, a
        ld b, 9
        bsrl de, b               ; DE >>= 9 -> E = dy
        ld a, e
        or a
        jr nz, prop_dy_ok
        inc e                    ; at least 1 px/frame near the horizon
prop_dy_ok:
        ld a, (iy+0)
        add a, e
        ld (iy+0), a
        cp 198
        jr c, prop_on_screen
        ld a, (prop_idx)
        and 7
        add a, 96
        ld (iy+0), a
prop_on_screen:
        ; hw from y
        ld a, (iy+0)
        sub 96
        jr nc, prop_y_ok
        xor a
prop_y_ok:
        ld b, a
        srl a
        srl a
        srl a
        add a, b
        add a, 4
        ld b, a                  ; B = hw
        ; offset = hw + 12
        ld a, b
        add a, 12
        ld b, a
        ; center x
        ld a, (iy+2)             ; side
        or a
        jr nz, prop_right
        ld a, 128
        sub b
        jr prop_cx_ok
prop_right:
        ld a, 128
        add a, b
prop_cx_ok:
        ld c, a                  ; C = cx
        ; scale & size by type/y
        ld a, (iy+1)
        cp 5
        jr nc, prop_other_scale
        ; tree
        ld a, (iy+0)
        cp 120
        jr c, prop_s1
        cp 152
        jr c, prop_s2
        ld e, 2
        ld d, 64
        jr prop_scale_done
prop_other_scale:
        ld a, (iy+0)
        cp 130
        jr c, prop_s1
        ld e, 1
        ld d, 32
        jr prop_scale_done
prop_s1:
        ld e, 0
        ld d, 16
        jr prop_scale_done
prop_s2:
        ld e, 1
        ld d, 32
prop_scale_done:
        ; x top-left = cx - size/2
        ld a, d
        srl a
        ld b, a
        ld a, c
        sub b
        jr nc, prop_x_ok
        xor a
prop_x_ok:
        ; clamp x <= 256 - size
        ld b, a                  ; x
        xor a
        sub d                    ; max x
        cp b
        jr nc, prop_x_clamped
        ld b, a
prop_x_clamped:
        ld h, b
        ld a, (iy+0)
        ld l, a
        xor a
        ld b, a                  ; palette offset 0
        ld c, (iy+1)             ; pattern type
        ld d, e                  ; same scale X/Y
        call emit_sprite
        ld de, 4
        add iy, de
        ld a, (prop_idx)
        inc a
        ld (prop_idx), a
        ld a, (prop_cnt)
        dec a
        ld (prop_cnt), a
        jp nz, prop_loop
        ret

; ----------------------------------------------------------------------------
; Road centre dashes (8 bytes of y)
; ----------------------------------------------------------------------------
update_dashes:
        ld iy, dash_y
        ld a, 6
        ld (dash_cnt), a
        xor a
        ld (dash_idx), a
dash_loop:
        ld a, (iy+0)
        cp 196
        jr c, dash_move
        ; recycle near the horizon with a small stagger
        ld a, (dash_idx)
        and 3
        add a, 96
        ld (iy+0), a
dash_move:
        ld a, (iy+0)
        sub 96
        jr nc, dash_t_ok
        xor a
dash_t_ok:
        add a, 16
        ld e, a
        ld a, (speed)
        ld d, a
        mul d, e
        ld a, e
        add a, 128
        ld e, a
        ld a, d
        adc a, 0
        ld d, a
        ld b, 9
        bsrl de, b
        ld a, e
        or a
        jr nz, dash_dy_ok
        inc e
dash_dy_ok:
        ld a, (iy+0)
        add a, e
        ld (iy+0), a
        ; scale: far 4x4px, mid 8x8px, near 8x16px
        ld a, (iy+0)
        cp 124
        jr c, dash_s1
        cp 160
        jr c, dash_s2
        ld e, 2                  ; X 4x
        ld d, 2                  ; Y 4x
        jr dash_s_done
dash_s2:
        ld e, 2                  ; X 4x
        ld d, 1                  ; Y 2x
        jr dash_s_done
dash_s1:
        ld e, 1                  ; X 2x
        ld d, 0                  ; Y 1x
dash_s_done:
        ld a, d
        ld (dash_yscale), a
        ld a, e
        ld (dash_scale), a
        ld d, 0
        ld hl, dash_x_tbl
        add hl, de
        ld a, (hl)
        ld h, a
        ld a, (iy+0)
        ld l, a
        ld a, (dash_scale)
        ld e, a
        ld a, (dash_yscale)
        ld d, a
        xor a
        ld b, a
        ld c, 4                  ; dash pattern
        call emit_sprite
        inc iy
        ld a, (dash_idx)
        inc a
        ld (dash_idx), a
        ld a, (dash_cnt)
        dec a
        ld (dash_cnt), a
        jp nz, dash_loop
        ret

; ----------------------------------------------------------------------------
; Sprite helpers
; spr_buf: 27 sprites x 5 attribute bytes, streamed through port 0x57
; emit_sprite inputs: B=palette offset (0..15), C=pattern slot,
;                     E=scale code (0=1x,1=2x,2=4x,3=8x),
;                     H=x screen top-left (0..255), L=y screen top-left
; ----------------------------------------------------------------------------
clear_spr_buf:
        ld hl, spr_buf
        ld de, spr_buf+1
        ld bc, 134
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

upload_sprites_27:
        ld bc, 0x303B
        xor a
        out (c), a               ; select sprite 0, reset stream
        ld hl, spr_buf
        ld b, 135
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

; ----------------------------------------------------------------------------
; Random 8-bit LFSR (returns A)
; ----------------------------------------------------------------------------
rand8:
        ld a, (rnd_seed)
        ld b, a
        add a, a
        jr nc, rand_no_xor
        xor 0x1D
rand_no_xor:
        ld (rnd_seed), a
        ret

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

; ----------------------------------------------------------------------------
; Data
; ----------------------------------------------------------------------------
ROW4      EQU 0x6148
ROW5      EQU 0x6198
ROW6      EQU 0x61E8
DIST_ADDR EQU 0x6152
POS_ADDR  EQU 0x6166
MIN_ADDR  EQU 0x6178
SEC_ADDR  EQU 0x617E
SPD_ADDR  EQU 0x61A0
BAR_ADDR  EQU 0x61B4

title_row4:    db "         TOUR DE FRANCE         ", 0
title_row5:    db "      PRESS SPACE TO START      ", 0
title_row6:    db "  Z/X STEER   SPACE SPRINT      ", 0
blank_row:     db "                                ", 0
race_row4:     db "DIST 0000M POS 7/7 TIME 00:00   ", 0
race_row5:     db "SPD 00KMH STM ----------        ", 0
finish_row4:   db "          FINISH!               ", 0
finish_row5:   db "      PRESS SPACE TO RACE       ", 0
finish_row6:   db "  Z/X STEER   SPACE SPRINT      ", 0

init_opps_data:
        ; gap_lo, gap_hi, speed, lane, pal, x
        db 0x00, 90, 36, 1, 2, 0
        db 0x40, 58, 44, 3, 3, 0
        db 0x80, 36, 34, 0, 4, 0
        db 0xC0, 21, 40, 4, 5, 0
        db 0x20, 10, 38, 2, 6, 0
        db 0x60, 3, 42, 1, 7, 0

init_props_data:
        ; y, type, side, pad
        db 98, 2, 0, 0
        db 106, 3, 1, 0
        db 114, 2, 0, 0
        db 122, 3, 1, 0
        db 132, 2, 0, 0
        db 143, 3, 1, 0
        db 156, 2, 0, 0
        db 171, 3, 1, 0
        db 110, 5, 0, 0
        db 126, 6, 1, 0
        db 146, 7, 0, 0
        db 168, 5, 1, 0

init_dash_data:
        db 100, 116, 134, 154, 176, 190

lane_tbl:      db 0, 1, 2, 3, 4, 0, 1, 2
dash_x_tbl:    db 120, 112, 96, 88   ; 128 - 8*scale (scale 1,2,4,8)

; sound sequences: lo, hi, vol, dur (frames), 0xFF
seq_start:
        db 0x20, 0x01, 10, 5
        db 0xE0, 0x00, 10, 5
        db 0xB0, 0x00, 10, 5
        db 0x80, 0x00, 11, 7
        db 0xFF
seq_overtake:
        db 0x80, 0x00, 8, 3
        db 0x60, 0x00, 9, 4
        db 0xFF
seq_finish:
        db 0x00, 0x01, 11, 4
        db 0xC0, 0x00, 11, 4
        db 0xA0, 0x00, 11, 4
        db 0x80, 0x00, 11, 4
        db 0x60, 0x00, 11, 4
        db 0x80, 0x00, 11, 4
        db 0xA0, 0x00, 12, 4
        db 0xC0, 0x00, 12, 8
        db 0xFF

; ----------------------------------------------------------------------------
; Binary assets
; ----------------------------------------------------------------------------
l2_pal_data:   INCBIN "../assets/l2_pal.bin"
spr_pal_data:  INCBIN "../assets/spr_pal.bin"
tile_pal_data: INCBIN "../assets/tile_pal.bin"
spr_pat_data:  INCBIN "../assets/spr_pat.bin"
font_data:     INCBIN "../assets/font.bin"
bg_rle_data:   INCBIN "../assets/bg.rle"
copper_data:   INCBIN "../assets/copper.bin"
copper_data_end:
copper_len     EQU copper_data_end - copper_data
gap_y_data:    INCBIN "../assets/gap_y.bin"

; ----------------------------------------------------------------------------
; RAM variables (inside the image; zero-initialised on load)
; ----------------------------------------------------------------------------
vars:
game_state:     db 0
booted:         db 0
frame_ctr:      dw 0
in_left:        db 0
in_right:       db 0
in_fire:        db 0
in_fire_edge:   db 0
fire_prev:      db 0
pedal_cnt:      db 0
pedal_frame:    db 0
speed:          db 40
px:             db 128
stamina:        db 100
dist_acc:       db 0
dist_m:         dw 0
goal_m:         dw 1000
crash_timer:    db 0
overtakes:      db 0
ahead:          db 0
sec_frac:       db 0
secs:           db 0
mins:           db 0
blink_tick:     db 0
blink_state:    db 0
rnd_seed:       db 0x5A
sfx_ptr:        dw 0
sfx_timer:      db 0
sfx_active:     db 0
noise_timer:    db 0
l2_chunk:       db 0
emit_x8:        db 0
emit_y8:        db 0
oppcnt_unused:  db 0
old_hi:         db 0
opp_y:          db 0
opp_scale:      db 0
opp_size:       db 0
opp_cnt:        db 0
prop_cnt:       db 0
prop_idx:       db 0
dash_cnt:       db 0
dash_idx:       db 0
dash_scale:     db 0
dash_yscale:    db 0
spr_ptr:        dw 0
opps:           ds 36
props:          ds 48
dash_y:         ds 8
spr_buf:        ds 135
