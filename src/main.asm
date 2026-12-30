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

        ; ---- decompress podium background into banks 18,19,20 ----
        ld hl, podium_rle_data
        ld de, 0x6A00
        ld bc, podium_rle_len
        ldir
        ld hl, 0x6A00
        ld a, 0x24               ; starting page (bank 18)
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
        cp 4
        jr z, do_ranking
        call podium_update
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
do_ranking:
        call ranking_update
        jr main_loop


; ----------------------------------------------------------------------------
; Program modules (included in memory order, ORG 0x8000)
; ----------------------------------------------------------------------------
        INCLUDE "rle.asm"
        INCLUDE "input.asm"
        INCLUDE "hud.asm"
        INCLUDE "road.asm"
        INCLUDE "screens.asm"
        INCLUDE "race.asm"
        INCLUDE "render.asm"
        INCLUDE "audio.asm"
        INCLUDE "data.asm"
        INCLUDE "vars.asm"
        INCLUDE "bank0.asm"
