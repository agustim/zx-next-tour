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
stage_goals:    dw 400, 550, 700, 800
stage_goal5:    dw 1000           ; stage_goals[4] (label for tests)
stage_curves:   db 16, 30, 44, 48, 34
bit_tbl:        db 1, 2, 4, 8, 16

; Rider profiles (order = rival slots 0..5: LEBLANC, MOREAU, DURAND,
; LEROY, SIMON, BERNARD). Base speed (km/h) + per-stage bonus:
; sprinters win flat stages, climbers win mountains, rouleurs rolling ones.
rider_base:     db 38, 38, 39, 37, 39, 38
rider_bonus:
        ; PLA: sprinters
        db  4, -2,  2, -3,  3,  2
        ; COSTES: rolling, rouleurs
        db  2,  0,  3, -1,  2,  4
        ; PIRINEUS: mountain, climbers
        db -3,  5,  1,  6, -4,  0
        ; ALPS: high mountain, climbers
        db -4,  5,  0,  6, -5, -1
        ; RIVIERA: hilly, rouleurs
        db  1,  2,  4,  1,  2,  5

; Ranking screen text
rank_title:     db "     CLASSIFICACIO GENERAL      ", 0
rank_header:    db "POS CORREDOR  TIPUS  TEMPS      ", 0
rank_line:      db "--------------------------------", 0
rank_note:      db "  TEMPS ACUMULAT DE LES ETAPES  ", 0
rank_prompt:    db "      SPACE TORNAR AL MAPA      ", 0
rank_prompt_end: db "       SPACE: PODI FINAL!       ", 0

pod_title:      db "        CAMPIO DEL TOUR!        ", 0
pod_prompt:     db "     SPACE: NOVA TEMPORADA      ", 0

rider_names:
        db "TU        ", 0
        db "LEBLANC   ", 0
        db "MOREAU    ", 0
        db "DURAND    ", 0
        db "LEROY     ", 0
        db "SIMON     ", 0
        db "BERNARD   ", 0

rider_roles:
        db "COMPLE", 0
        db "SPRINT", 0
        db "ESCALA", 0
        db "ROULEU", 0
        db "ESCALA", 0
        db "SPRINT", 0
        db "ROULEU", 0

stage_hills_tbl: db 16, 26, 40, 44, 30
; signed elevation targets every 40 m, in units of 1/64 of stage_hills
elev_pattern:   db 0, 30, 52, 34, 0, -34, -54, -36, 0, 26, 56, 40, -22, -46, -26, 0

; signed curve targets every 40 m, in units of 1/64 of stage amplitude
curve_pattern:  db 0, 36, 52, 30, 0, -40, -56, -34, 0, 50, 64, 38, -30, -52, -24, 0

init_opps_data:
        ; gap_lo, gap_hi, base speed, lane, pal, x
        ; initial gaps: signed metres ahead of player (+ ahead, - behind)
        db 0x00, 0xEE, 38, 1, 2, 0      ; LEBLANC  -18 m
        db 0x00, 0xF6, 38, 3, 3, 0      ; MOREAU   -10 m
        db 0x00, 0xFC, 39, 0, 4, 0      ; DURAND    -4 m
        db 0x00, 0x06, 37, 4, 5, 0      ; LEROY     +6 m
        db 0x00, 0x0E, 39, 2, 6, 0      ; SIMON    +14 m
        db 0x00, 0x18, 38, 1, 7, 0      ; BERNARD  +24 m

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

