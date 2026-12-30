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
        xor a
        out (0xFE), a            ; border black (also after NEX loader)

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
        ld hl, bg_rle_data
        ld a, 0x12               ; starting page (bank 9)
        call decompress_l2
        nextreg 0x56, 0          ; restore MMU slots 6/7 to bank 0
        nextreg 0x57, 1

        ; ---- decompress stage map background into banks 12,13,14 ----
        ; map.rle lives in bank 0 (0xC000); copy it to free bank 5 RAM
        ; at 0x6A00 before remapping slots 6/7 for the decompression.
        ld hl, map_rle_data
        ld de, 0x6A00
        ld bc, map_rle_len
        ldir
        ld hl, 0x6A00
        ld a, 0x18               ; starting page (bank 12)
        call decompress_l2
        nextreg 0x56, 0
        nextreg 0x57, 1

        ; ---- decompress ranking background into banks 15,16,17 ----
        ld hl, rank_rle_data
        ld de, 0x6A00
        ld bc, rank_rle_len
        ldir
        ld hl, 0x6A00
        ld a, 0x1E               ; starting page (bank 15)
        call decompress_l2
        nextreg 0x56, 0
        nextreg 0x57, 1

        ; ---- upload sprite patterns (11 slots x 256 bytes) ----
        ld bc, 0x303B
        xor a
        out (c), a               ; select sprite 0 / pattern slot 0
        ld hl, spr_pat_data
        ld bc, spr_pat_len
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
        call set_clip_top

        ; ---- copper upload (base program with straight road) ----
        xor a
        nextreg 0x62, a          ; mode 0 stop
        nextreg 0x61, a          ; copper address low = 0
        ld hl, copper_data
        ld bc, COPPER_LEN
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
        cp 2
        jr z, do_finish
        cp 3
        jr z, do_map
        call ranking_update
        jr main_loop
do_title:
        call title_update
        jr main_loop
do_race:
        call race_update
        jr main_loop
do_finish:
        call finish_update
        jr main_loop
do_map:
        call map_update
        jr main_loop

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

; ----------------------------------------------------------------------------
; Road curves (copper scroll in rows 96..127 + sprite offsets)
; ----------------------------------------------------------------------------
; A = screen y (0..255) -> A = signed horizontal road offset (0 if y outside)
curve_at_y:
        sub 96
        jr c, curve_at_y_zero
        cp 32
        jr nc, curve_at_y_zero
        ld hl, curve_off
        ld e, a
        ld d, 0
        add hl, de
        ld a, (hl)
        ret
curve_at_y_zero:
        xor a
        ret

; curve_off[t] = (curve_now * curve_shape[t]) >> 8, t=0..31
curve_compute_offsets:
        ld iy, curve_shape_data
        ld ix, curve_off
        ld b, 32
cco_loop:
        ld a, (curve_now)
        or a
        jr z, cco_zero
        jp m, cco_neg
        ld d, a
        ld e, (iy+0)
        mul d, e
        ld a, d
        jr cco_store
cco_neg:
        neg
        ld d, a
        ld e, (iy+0)
        mul d, e
        ld a, d
        neg
        jr cco_store
cco_zero:
        xor a
cco_store:
        ld (ix+0), a
        inc iy
        inc ix
        djnz cco_loop
        ret

; Update only the 104 dynamic scroll bytes (X and Y) directly in copper
; memory, in ascending address order. Each entry: kind (0=X curve_off,
; 1=Y vert_off), source index, copper offset (LE word). The high address
; byte (0x62) is only rewritten when it changes; 0x60/0x61 form the upload
; address and do not affect the running copper program counter.
update_copper_dynamic:
        ld iy, copper_dyn
        ld b, 104
        ld c, 0xFF               ; last address high bits
ucd_loop:
        ld a, (iy+0)
        or a
        jr nz, ucd_y
        ld a, (iy+1)
        ld e, a
        ld d, 0
        ld hl, curve_off
        add hl, de
        ld a, (hl)
        neg
        jr ucd_val_ready
ucd_y:
        ld a, (iy+1)
        ld e, a
        ld d, 0
        ld hl, vert_off
        add hl, de
        ld a, (hl)
        or a
        jp m, ucd_y_neg
        jr ucd_val_ready
ucd_y_neg:
        add a, 192
ucd_val_ready:
        ld e, a
        ld a, (iy+3)
        and 7
        cp c
        jr z, ucd_no_high
        ld c, a
        or 0xC0
        nextreg 0x62, a          ; mode 3 + high bits (same mode -> no cpc reset)
ucd_no_high:
        ld a, (iy+2)
        nextreg 0x61, a
        ld a, e
        nextreg 0x60, a
        ld de, 4
        add iy, de
        djnz ucd_loop
        ret

; Straight road: zero curve and elevation, patch and upload copper
curve_zero:
        xor a
        ld (curve_now), a
        ld (curve_target), a
        ld (elev_now), a
        ld (elev_target), a
        call curve_compute_offsets
        call compute_vert_offsets
        call update_copper_dynamic
        ret

; HL = signed pattern table, A = index, B = amplitude -> A = (v*amp)>>6
pattern_scaled:
        ld e, a
        ld d, 0
        add hl, de
        ld a, (hl)
        or a
        ret z
        jp m, ps_neg
        ld d, a
        ld e, b
        mul d, e
        ld b, 6
        bsrl de, b
        ld a, e
        ret
ps_neg:
        neg
        ld d, a
        ld e, b
        mul d, e
        ld b, 6
        bsrl de, b
        ld a, e
        neg
        ret

; vert_off[i] = (elev_now * profile[i]) >> 8, i = 0..71 (even rows 48..190)
; Positive elevation uses the hill profile (crest can rise above the
; horizon), negative uses the valley profile (road dips, never samples sky).
compute_vert_offsets:
        ld a, (elev_now)
        or a
        jp m, cvo_valley
        ld iy, elev_hill_data
        jr cvo_begin
cvo_valley:
        ld iy, elev_valley_data
cvo_begin:
        ld ix, vert_off
        ld b, 72
cvo_loop:
        ld a, (elev_now)
        or a
        jr z, cvo_zero
        jp m, cvo_neg
        ld d, a
        ld e, (iy+0)
        mul d, e
        ld a, d
        jr cvo_store
cvo_neg:
        neg
        ld d, a
        ld e, (iy+0)
        mul d, e
        ld a, d
        neg
        jr cvo_store
cvo_zero:
        xor a
cvo_store:
        ld (ix+0), a
        inc iy
        inc ix
        djnz cvo_loop
        ret

; Advance curve/elevation segments every 40 m, ease curve_now and elev_now
; toward their targets, recompute offsets and push the copper list.
curve_update:
        ld hl, (dist_m)
        ld de, (curve_next_dist)
        or a
        sbc hl, de
        jr c, cu_no_seg
        ld hl, (curve_next_dist)
        ld de, 40
        add hl, de
        ld (curve_next_dist), hl
        ; curve target
        ld a, (curve_idx)
        inc a
        and 15
        ld (curve_idx), a
        ld c, a
        ld a, (stage_curve)
        ld b, a
        ld a, c
        ld hl, curve_pattern
        call pattern_scaled
        ld (curve_target), a
        ; elevation target
        ld a, (elev_idx)
        inc a
        and 15
        ld (elev_idx), a
        ld c, a
        ld a, (stage_hills)
        ld b, a
        ld a, c
        ld hl, elev_pattern
        call pattern_scaled
        ld (elev_target), a
cu_no_seg:
        ; ease curve_now toward curve_target (1 px/frame, signed diff)
        ld a, (curve_now)
        ld c, a
        ld a, (curve_target)
        sub c
        jr z, cu_ease_elev
        jp m, cu_curve_less
        ld a, c
        inc a
        ld (curve_now), a
        jr cu_ease_elev
cu_curve_less:
        ld a, c
        dec a
        ld (curve_now), a
cu_ease_elev:
        ; ease elev_now toward elev_target
        ld a, (elev_now)
        ld c, a
        ld a, (elev_target)
        sub c
        jr z, cu_do_offsets
        jp m, cu_elev_less
        ld a, c
        inc a
        ld (elev_now), a
        jr cu_do_offsets
cu_elev_less:
        ld a, c
        dec a
        ld (elev_now), a
cu_do_offsets:
        call curve_compute_offsets
        call compute_vert_offsets
        call update_copper_dynamic
        ret

; ----------------------------------------------------------------------------
; Stage map screen (game_state = 3)
; ----------------------------------------------------------------------------
enter_map:
        ld a, 3
        ld (game_state), a
        ld a, 12                 ; map background banks 12,13,14
        nextreg 0x12, a
        xor a
        nextreg 0x16, a
        nextreg 0x17, a
        nextreg 0x71, a
        call curve_zero          ; straight map (no scroll split)
        call set_clip_full
        call clear_full_hud
        ld a, 1
        ld (pending_draw), a
        ret

map_update:
        ld a, (pending_draw)
        or a
        jr z, map_proc
        xor a
        ld (pending_draw), a
        call map_redraw
        call map_sprites
        call upload_sprites
        ret
map_proc:
        ld a, (in_rank_edge)
        or a
        jr z, map_no_rank
        xor a
        ld (rank_after_finish), a
        call enter_ranking
        ret
map_no_rank:
        ld a, (in_left_edge)
        or a
        jr z, map_no_left
        ld a, (stage_sel)
        or a
        jr z, map_no_left
        dec a
        ld (stage_sel), a
        call map_redraw
map_no_left:
        ld a, (in_right_edge)
        or a
        jr z, map_no_right
        ld a, (stage_sel)
        cp 4
        jr nc, map_no_right
        inc a
        ld (stage_sel), a
        call map_redraw
map_no_right:
        ld a, (in_fire_edge)
        or a
        jr z, map_draw
        call start_race
        ret
map_draw:
        call map_sprites
        call upload_sprites
        ret

map_redraw:
        ld hl, ROW4
        ld de, map_row4
        ld c, 2                  ; yellow title
        call put_str
        ; row5: ETAPA n: NAME        DDDDM
        ld hl, ROW5
        ld de, blank_row
        ld c, 0
        call put_str
        ld hl, ROW5
        ld de, map_etapa
        ld c, 0
        call put_str
        ld a, (stage_sel)
        inc a
        ld hl, ROW5 + 12         ; relative col 6
        ld e, 2
        call w1
        ld hl, ROW5 + 14         ; relative col 7
        ld de, map_colon
        ld c, 0
        call put_str
        ; name (padded to 10 chars), stride 11 in stage_names
        ld a, (stage_sel)
        ld d, a
        ld e, 11
        mul d, e
        ld hl, stage_names
        add hl, de
        ld d, h
        ld e, l
        ld hl, ROW5 + 18         ; relative col 9
        ld c, 0
        call put_str
        ; distance from stage_goals[stage_sel]
        ld a, (stage_sel)
        add a, a
        ld e, a
        ld d, 0
        ld hl, stage_goals
        add hl, de
        ld c, (hl)
        inc hl
        ld b, (hl)
        ld hl, ROW5 + 48         ; relative col 24
        ld e, 2
        call w4
        ld hl, ROW5 + 56         ; relative col 28
        ld de, map_m
        ld c, 0
        call put_str
        ; row6: controls
        ld hl, ROW6
        ld de, map_row6
        ld c, 0
        call put_str
        call map_draw_numbers
        ret

; Write stage numbers 1..5 centred on their map markers; colours:
; cyan = completed, yellow = selected, white = pending.
map_draw_numbers:
        ld iy, map_markers
        xor a
        ld (map_idx), a
mdn_loop:
        ; choose attr
        ld hl, bit_tbl
        ld a, (map_idx)
        ld e, a
        ld d, 0
        add hl, de
        ld a, (hl)
        ld b, a
        ld a, (stage_done)
        and b
        jr nz, mdn_col_done
        ld a, (stage_sel)
        ld b, a
        ld a, (map_idx)
        cp b
        jr z, mdn_col_sel
        ld a, 0                  ; white
        jr mdn_set_attr
mdn_col_done:
        ld a, 8                  ; cyan (colour 4)
        jr mdn_set_attr
mdn_col_sel:
        ld a, 2                  ; yellow (colour 1)
mdn_set_attr:
        ld (map_attr), a
        ; col = (mx - 4 + 32) >> 3
        ld a, (iy+0)
        sub 4
        add a, 32
        srl a
        srl a
        srl a
        ld c, a
        ; row = (my - 4 + 32) >> 3
        ld a, (iy+1)
        sub 4
        add a, 32
        srl a
        srl a
        srl a
        ld d, a
        ld e, 80
        mul d, e                 ; DE = row * 80
        ex de, hl
        ld a, c
        add a, a                 ; col * 2
        ld e, a
        ld d, 0
        add hl, de
        ld de, 0x6000
        add hl, de
        ld a, (map_idx)
        add a, 0x31              ; '1'..'5'
        ld (hl), a
        inc hl
        ld a, (map_attr)
        ld (hl), a
        ld de, 2
        add iy, de
        ld a, (map_idx)
        inc a
        ld (map_idx), a
        cp 5
        jr nz, mdn_loop
        ret

; Flag cursor sprite over selected stage marker
map_sprites:
        call clear_spr_buf
        ld iy, map_markers
        ld a, (stage_sel)
        add a, a
        ld e, a
        ld d, 0
        add iy, de
        ld a, (iy+0)
        sub 2                    ; pole base at marker centre
        ld h, a
        ld a, (iy+1)
        sub 15
        ld l, a
        ld b, 0                  ; palette scheme 0
        ld c, 7                  ; flag pattern
        ld e, 0                  ; 1x
        ld d, 0
        call emit_sprite
        ret

; ----------------------------------------------------------------------------
; Ranking / general classification screen (game_state = 4)
; ----------------------------------------------------------------------------
clear_full_hud:
        ld hl, ROW4
        ld b, 24
cfh_loop:
        ld de, blank_row
        ld c, 0
        call put_str
        ld de, 16
        add hl, de
        djnz cfh_loop
        ret

enter_ranking:
        ld a, 4
        ld (game_state), a
        ld a, 15                 ; ranking background banks 15,16,17
        nextreg 0x12, a
        xor a
        nextreg 0x16, a
        nextreg 0x17, a
        nextreg 0x71, a
        call curve_zero
        call set_clip_full
        call clear_full_hud
        call clear_spr_buf
        call upload_sprites
        ld a, 2
        ld (pending_draw), a
        ret

ranking_update:
        ld a, (pending_draw)
        or a
        jr z, rank_input
        xor a
        ld (pending_draw), a
        call ranking_redraw
        ret
rank_input:
        ld a, (in_fire_edge)
        or a
        jr nz, rank_exit
        ld a, (in_rank_edge)
        or a
        ret z
rank_exit:
        ld a, (rank_after_finish)
        or a
        jr z, rank_no_adv
        xor a
        ld (rank_after_finish), a
        ld a, (stage_sel)
        cp 4
        jr nc, rank_no_adv
        inc a
        ld (stage_sel), a
rank_no_adv:
        call enter_map
        ret

ranking_redraw:
        ld hl, ROW4
        ld de, rank_title
        ld c, 2
        call put_str
        ld hl, ROW4 + 160        ; rel row 2
        ld de, rank_header
        ld c, 8
        call put_str
        ld hl, ROW4 + 240        ; rel row 3
        ld de, rank_line
        ld c, 12
        call put_str
        call compute_ranks
        call ranking_rows
        ld hl, ROW4 + 960        ; rel row 12
        ld de, rank_note
        ld c, 0
        call put_str
        ld hl, ROW4 + 1120       ; rel row 14
        ld de, rank_prompt
        ld c, 2
        call put_str
        ret

ranking_rows:
        ld a, 1
        ld (rank_pos), a
rr_pos_loop:
        xor a
        ld (rank_r2), a
rr_find_loop:
        ld a, (rank_r2)
        ld e, a
        ld d, 0
        ld hl, rank_of
        add hl, de
        ld a, (hl)
        ld b, a
        ld a, (rank_pos)
        cp b
        jr z, rr_found
        ld a, (rank_r2)
        inc a
        ld (rank_r2), a
        cp 7
        jr nz, rr_find_loop
        jr rr_pos_next
rr_found:
        ; row base = ROW4 + (pos+3)*80
        ld a, (rank_pos)
        add a, 3
        ld d, a
        ld e, 80
        mul d, e
        ld hl, ROW4
        add hl, de
        push hl
        ld de, 2
        add hl, de
        ld a, (rank_pos)
        ld e, 2
        call w1
        pop hl
        push hl
        ld de, 8
        add hl, de
        ld a, (rank_r2)
        ld d, a
        ld e, 11
        mul d, e
        ld ix, rider_names
        add ix, de
        push ix
        pop de
        ld c, 0
        call put_str
        pop hl
        ld de, 40
        add hl, de
        push hl
        ld a, (rank_r2)
        add a, a
        ld e, a
        ld d, 0
        ld hl, gc_secs
        add hl, de
        ld c, (hl)
        inc hl
        ld b, (hl)
        pop hl
        ld e, 0
        call write_time_mmss
rr_pos_next:
        ld a, (rank_pos)
        inc a
        ld (rank_pos), a
        cp 8
        jr nz, rr_pos_loop
        ret

; Compute rank_of[r] = 1 + riders with a lower cumulative time (ties: lower
; rider index first).
compute_ranks:
        xor a
        ld (rank_r), a
cr_r_loop:
        xor a
        ld (rank_cnt), a
        xor a
        ld (rank_k), a
cr_k_loop:
        ld a, (rank_k)
        ld b, a
        ld a, (rank_r)
        cp b
        jr z, cr_k_next
        ld a, (rank_r)
        add a, a
        ld e, a
        ld d, 0
        ld hl, gc_secs
        add hl, de
        ld a, (hl)
        ld (time_r), a
        inc hl
        ld a, (hl)
        ld (time_r+1), a
        ld a, (rank_k)
        add a, a
        ld e, a
        ld d, 0
        ld hl, gc_secs
        add hl, de
        ld e, (hl)
        inc hl
        ld d, (hl)
        ld hl, (time_r)
        or a
        sbc hl, de
        jr c, cr_k_next
        jr nz, cr_k_ahead
        ld a, (rank_k)
        ld b, a
        ld a, (rank_r)
        cp b
        jr c, cr_k_next
cr_k_ahead:
        ld a, (rank_cnt)
        inc a
        ld (rank_cnt), a
cr_k_next:
        ld a, (rank_k)
        inc a
        ld (rank_k), a
        cp 7
        jr nz, cr_k_loop
        ld a, (rank_cnt)
        inc a
        ld c, a
        ld a, (rank_r)
        ld e, a
        ld d, 0
        ld hl, rank_of
        add hl, de
        ld (hl), c
        ld a, (rank_r)
        inc a
        ld (rank_r), a
        cp 7
        jr nz, cr_r_loop
        ret

; Write mm:ss for BC total seconds at map cell HL with attr E
write_time_mmss:
        ld d, 0
wt_div:
        ld a, b
        or a
        jr nz, wt_sub
        ld a, c
        cp 60
        jr c, wt_div_done
wt_sub:
        ld a, c
        sub 60
        ld c, a
        ld a, b
        sbc a, 0
        ld b, a
        inc d
        jr wt_div
wt_div_done:
        ld a, c
        ld (tm_secs), a
        ld a, d
        call w2
        ld (hl), 0x3A            ; ':'
        inc hl
        ld (hl), e
        inc hl
        ld a, (tm_secs)
        call w2
        ret

; Accumulate the stage times into gc_secs[0..6] (0=player, 1..6=rivals).
; Rival stage time derives from their gap at the moment the player finishes:
; ahead by gap_hi metres -> gap_hi/6 seconds faster, behind -> slower.
gc_update:
        ld a, (mins)
        ld d, a
        ld e, 60
        mul d, e
        ld a, (secs)
        ld l, a
        ld h, 0
        add hl, de               ; HL = player stage seconds
        ld a, h
        or l
        jr nz, gu_player_nonzero
        ld hl, 1                 ; minimum 1 second
gu_player_nonzero:
        ld (stage_secs_w), hl
        ld de, (gc_secs)
        add hl, de
        ld (gc_secs), hl
        xor a
        ld (gc_i), a
gu_loop:
        ld a, (gc_i)
        ld d, a
        ld e, 6
        mul d, e
        ld hl, opps
        add hl, de
        inc hl
        ld a, (hl)               ; signed gap_hi of rival i
        or a
        jp m, gu_neg
        ld c, a
        ld b, 0
gu_p_div:
        ld a, c
        cp 6
        jr c, gu_p_done
        sub 6
        ld c, a
        inc b
        jr gu_p_div
gu_p_done:
        ld hl, (stage_secs_w)
        ld d, 0
        ld e, b
        or a
        sbc hl, de
        jr gu_time_ready
gu_neg:
        neg
        ld c, a
        ld b, 0
gu_n_div:
        ld a, c
        cp 6
        jr c, gu_n_done
        sub 6
        ld c, a
        inc b
        jr gu_n_div
gu_n_done:
        ld hl, (stage_secs_w)
        ld d, 0
        ld e, b
        add hl, de
gu_time_ready:
        ld a, h
        and 0x80
        jr nz, gu_do_clamp       ; negative -> clamp
        ld a, h
        or a
        jr nz, gu_no_clamp
        ld a, l
        cp 5
        jr nc, gu_no_clamp
gu_do_clamp:
        ld hl, 5
gu_no_clamp:
        push hl
        ld a, (gc_i)
        inc a
        add a, a
        ld e, a
        ld d, 0
        ld hl, gc_secs
        add hl, de
        pop de
        ld a, (hl)
        add a, e
        ld (hl), a
        inc hl
        ld a, (hl)
        adc a, d
        ld (hl), a
        ld a, (gc_i)
        inc a
        ld (gc_i), a
        cp 6
        jp nz, gu_loop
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
        call enter_map
        ret
title_go:
        call scene_sprites
        call upload_sprites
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
        ; mark current stage as completed
        ld a, (stage_sel)
        ld e, a
        ld d, 0
        ld hl, bit_tbl
        add hl, de
        ld a, (hl)
        ld b, a
        ld a, (stage_done)
        or b
        ld (stage_done), a
        ; accumulate stage times in the general classification
        call gc_update
        ; straighten the road for the finish screen
        call curve_zero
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
        ; show the general classification after the stage
        ld a, 1
        ld (rank_after_finish), a
        call enter_ranking
        ret
finish_go:
        call scene_sprites
        call upload_sprites
        call blink_row5
        ret

; ----------------------------------------------------------------------------
; Start a new race
; ----------------------------------------------------------------------------
start_race:
        ld a, 1
        ld (game_state), a
        ; race background banks 9,10,11 and top-3-row HUD clip
        ld a, 9
        nextreg 0x12, a
        nextreg 0x16, 0
        nextreg 0x17, 0
        nextreg 0x71, 0
        call set_clip_top
        ; load stage parameters (stage_sel)
        ld a, (stage_sel)
        add a, a
        ld e, a
        ld d, 0
        ld hl, stage_goals
        add hl, de
        ld e, (hl)
        inc hl
        ld d, (hl)
        ld (goal_m), de
        ld a, (stage_sel)
        ld e, a
        ld d, 0
        ld hl, stage_curves
        add hl, de
        ld a, (hl)
        ld (stage_curve), a
        ld hl, stage_bonus_tbl
        add hl, de
        ld a, (hl)
        ld (stage_bonus), a
        ld hl, stage_hills_tbl
        add hl, de
        ld a, (hl)
        ld (stage_hills), a
        ; reset curve/elevation state (straight for the first 40 m)
        xor a
        ld (curve_now), a
        ld (curve_target), a
        ld a, (stage_sel)
        ld b, a
        add a, a
        add a, b
        and 15
        ld (curve_idx), a
        ld a, (stage_sel)
        ld b, a
        add a, a
        add a, a
        add a, b
        and 15
        ld (elev_idx), a
        ld hl, 40
        ld (curve_next_dist), hl
        call curve_zero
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
        ; opponents (with stage speed bonus)
        ld hl, init_opps_data
        ld de, opps
        ld bc, 36
        ldir
        ld iy, opps
        ld b, 6
        ld a, (stage_bonus)
        ld c, a
stage_bonus_loop:
        ld a, (iy+2)
        add a, c
        ld (iy+2), a
        ld de, 6
        add iy, de
        djnz stage_bonus_loop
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
        call curve_update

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
        call upload_sprites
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
        ld b, a
        ld a, (stage_bonus)
        add a, b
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
        ld (tmp_x), a
        ld a, (opp_y)
        call curve_at_y
        ld b, a
        ld a, (tmp_x)
        add a, b
        ld (iy+5), a             ; center x (with road curve offset)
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
; Roadside props (28 x 4-byte struct: y, type, side, palette offset)
;   0..7 trees, 8..11 signs/flags, 12..27 animated crowd
; ----------------------------------------------------------------------------
update_props:
        ld iy, props
        ld a, 28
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
        ; follow the road curve in the distance
        ld a, (iy+0)
        call curve_at_y
        add a, c
        ld c, a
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
        ; pattern slot: crowd (type>=8) cycles 8,9,10 while cheering
        ld a, (iy+1)
        cp 8
        jr c, prop_pat_ready
        ld a, (frame_ctr)
        srl a
        srl a
        ld c, a
        ld a, (prop_idx)
        add a, c
        and 7
        push de
        ld e, a
        ld d, 0
        ld hl, crowd_cycle
        add hl, de
        ld a, (hl)
        pop de
        add a, 8
        ld c, a
        jr prop_emit
prop_pat_ready:
        ld c, a                  ; pattern type
prop_emit:
        ld b, (iy+3)             ; palette offset (crowd colours; 0 for props)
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
        ld (tmp_x), a
        ld a, (iy+0)
        call curve_at_y
        ld b, a
        ld a, (tmp_x)
        add a, b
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
COPPER_LEN EQU 764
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
finish_row5:   db "    PRESS SPACE FOR RANKING    ", 0
finish_row6:   db "  Z/X STEER   SPACE SPRINT      ", 0
map_row4:      db "         MAPA D'ETAPES          ", 0
map_row6:      db " Z/X TRIAR  SPACE    M RANKING  ", 0
map_etapa:     db "ETAPA ", 0
map_colon:     db ": ", 0
map_m:         db "M", 0

; Stage table (index = stage_sel 0..4)
stage_names:
        db "PLA       ", 0
        db "COSTES    ", 0
        db "PIRINEUS  ", 0
        db "ALPS      ", 0
        db "RIVIERA   ", 0
stage_goals:    dw 400, 550, 700, 800, 1000
stage_curves:   db 16, 30, 44, 48, 34
stage_bonus_tbl: db 0, 1, 2, 3, 4
bit_tbl:        db 1, 2, 4, 8, 16

; Ranking screen text
rank_title:     db "     CLASSIFICACIO GENERAL      ", 0
rank_header:    db "POS CORREDOR        TEMPS       ", 0
rank_line:      db "--------------------------------", 0
rank_note:      db "  TEMPS ACUMULAT DE LES ETAPES  ", 0
rank_prompt:    db "      SPACE TORNAR AL MAPA      ", 0

rider_names:
        db "TU        ", 0
        db "LEBLANC   ", 0
        db "MOREAU    ", 0
        db "DURAND    ", 0
        db "LEROY     ", 0
        db "SIMON     ", 0
        db "BERNARD   ", 0

stage_hills_tbl: db 16, 26, 40, 44, 30
; signed elevation targets every 40 m, in units of 1/64 of stage_hills
elev_pattern:   db 0, 30, 52, 34, 0, -34, -54, -36, 0, 26, 56, 40, -22, -46, -26, 0

; signed curve targets every 40 m, in units of 1/64 of stage amplitude
curve_pattern:  db 0, 36, 52, 30, 0, -40, -56, -34, 0, 50, 64, 38, -30, -52, -24, 0

init_opps_data:
        ; gap_lo, gap_hi, speed, lane, pal, x
        db 0x00, 90, 36, 1, 2, 0
        db 0x40, 58, 44, 3, 3, 0
        db 0x80, 36, 34, 0, 4, 0
        db 0xC0, 21, 40, 4, 5, 0
        db 0x20, 10, 38, 2, 6, 0
        db 0x60, 3, 42, 1, 7, 0

init_props_data:
        ; y, type, side, palette offset
        ; 8 trees
        db 98, 2, 0, 0
        db 108, 3, 1, 0
        db 118, 2, 0, 0
        db 128, 3, 1, 0
        db 138, 2, 0, 0
        db 148, 3, 1, 0
        db 160, 2, 0, 0
        db 174, 3, 1, 0
        ; 4 signs/flags
        db 104, 5, 0, 0
        db 122, 7, 1, 0
        db 150, 5, 1, 0
        db 166, 7, 0, 0
        ; 16 animated crowd spectators (type 8..10, palette schemes 2..9)
        db 100, 8, 0, 2
        db 103, 8, 1, 3
        db 107, 8, 0, 4
        db 111, 8, 1, 5
        db 115, 8, 0, 6
        db 119, 8, 1, 7
        db 123, 8, 0, 8
        db 127, 8, 1, 9
        db 131, 8, 0, 2
        db 136, 8, 1, 3
        db 141, 8, 0, 4
        db 147, 8, 1, 5
        db 153, 8, 0, 6
        db 160, 8, 1, 7
        db 168, 8, 0, 8
        db 177, 8, 1, 9

init_dash_data:
        db 100, 116, 134, 154, 176, 190

lane_tbl:      db 0, 1, 2, 3, 4, 0, 1, 2
crowd_cycle:   db 0, 1, 2, 0, 1, 2, 0, 1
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
font_data:     INCBIN "../assets/font.bin"
bg_rle_data:   INCBIN "../assets/bg.rle"
copper_data:   INCBIN "../assets/copper.bin"
copper_data_end:
copper_len     EQU copper_data_end - copper_data
gap_y_data:    INCBIN "../assets/gap_y.bin"
map_markers:   INCBIN "../assets/map_markers.bin"
curve_shape_data: INCBIN "../assets/curve_shape.bin"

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
in_left_edge:   db 0
in_right_edge:  db 0
prev_left:      db 0
prev_right:     db 0
stage_sel:      db 0
stage_done:     db 0
stage_bonus:    db 0
stage_curve:    db 0
curve_now:      db 0
curve_target:   db 0
curve_idx:      db 0
curve_next_dist: dw 40
curve_off:      ds 32
tmp_x:          db 0
map_idx:        db 0
map_attr:       db 0
rle_src:        dw 0
rle_base_page:  db 0
rle_left:       dw 0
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
props:          ds 112
dash_y:         ds 8
spr_buf:        ds 240

; ---- elevation (hills/valleys) + ranking screen vars ----
elev_now:       db 0
elev_target:    db 0
elev_idx:       db 0
stage_hills:    db 0
vert_off:       ds 72
prev_rank:      db 0
in_rank_edge:   db 0
rank_after_finish: db 0
pending_draw:   db 0
gc_secs:        ds 14
rank_of:        ds 7
time_r:         dw 0
rank_r:         db 0
rank_k:         db 0
rank_cnt:       db 0
rank_pos:       db 0
rank_r2:        db 0
tm_secs:        db 0
gc_i:           db 0
stage_secs_w:   dw 0

; ----------------------------------------------------------------------------
; Extra data in bank 0 (mapped at 0xC000 after the init restores MMU)
; ----------------------------------------------------------------------------
        ORG 0xC000
map_rle_data:
        INCBIN "../assets/map.rle"
map_rle_end:
map_rle_len     EQU map_rle_end - map_rle_data
rank_rle_data:
        INCBIN "../assets/rank.rle"
rank_rle_end:
rank_rle_len    EQU rank_rle_end - rank_rle_data

        ORG 0xD200
copper_dyn:       INCBIN "../assets/copper_dyn.bin"
elev_hill_data:   INCBIN "../assets/elev_hill.bin"
elev_valley_data: INCBIN "../assets/elev_valley.bin"

        ORG 0xE000
spr_pat_data:
        INCBIN "../assets/spr_pat.bin"
spr_pat_end:
spr_pat_len     EQU spr_pat_end - spr_pat_data
