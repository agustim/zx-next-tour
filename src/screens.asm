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
        jr nc, rank_tour_done
        inc a
        ld (stage_sel), a
rank_no_adv:
        call enter_map
        ret
rank_tour_done:
        call enter_podium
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
        ld a, (stage_sel)
        cp 4
        jr nz, ranking_redraw_done
        ld a, (rank_after_finish)
        or a
        jr z, ranking_redraw_done
        ld hl, ROW4 + 1120
        ld de, rank_prompt_end
        ld c, 2
        call put_str
ranking_redraw_done:
        ret

ranking_rows:
        ld a, 1
        ld (rank_pos), a
rr_pos_loop:
        call find_rank_rider
        ld a, (rank_r2)
        cp 7
        jr z, rr_pos_next
        ; row base = ROW4 + (pos+3)*80
        ld a, (rank_pos)
        add a, 3
        ld d, a
        ld e, 80
        mul d, e
        ld hl, ROW4
        add hl, de
        call draw_rank_data_row
rr_pos_next:
        ld a, (rank_pos)
        inc a
        ld (rank_pos), a
        cp 8
        jp nz, rr_pos_loop
        ret

; Find rider index with rank_of[i] == rank_pos; store in rank_r2 (7 if none)
find_rank_rider:
        xor a
        ld (rank_r2), a
frr_loop:
        ld a, (rank_r2)
        ld e, a
        ld d, 0
        ld hl, rank_of
        add hl, de
        ld a, (hl)
        ld b, a
        ld a, (rank_pos)
        cp b
        ret z
        ld a, (rank_r2)
        inc a
        ld (rank_r2), a
        cp 7
        jr nz, frr_loop
        ret

; HL = row base; uses rank_pos and rank_r2 to write POS/NAME/ROLE/TIME
draw_rank_data_row:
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
        push hl
        ld de, 28
        add hl, de
        ld a, (rank_r2)
        ld d, a
        ld e, 7
        mul d, e
        ld ix, rider_roles
        add ix, de
        push ix
        pop de
        ld c, 8
        call put_str
        pop hl
        ld de, 42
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
        ret

; A = rank position (1..7) -> A = rider index 0..6 (7 if none)
rank_rider_index:
        ld c, a
        xor a
        ld b, a
rri_loop:
        ld e, b
        ld d, 0
        ld hl, rank_of
        add hl, de
        ld a, (hl)
        cp c
        jr z, rri_found
        inc b
        ld a, b
        cp 7
        jr nz, rri_loop
rri_found:
        ld a, b
        ret

; ----------------------------------------------------------------------------
; Final podium screen (game_state = 5)
; ----------------------------------------------------------------------------
enter_podium:
        ld a, 5
        ld (game_state), a
        ld a, 18                 ; podium background banks 18,19,20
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
        ld a, 1
        ld (pending_draw), a
        ret

podium_update:
        ld a, (pending_draw)
        or a
        jr z, pod_input
        xor a
        ld (pending_draw), a
        call podium_redraw
        call podium_sprites
        call upload_sprites
        ret
pod_input:
        ld a, (in_fire_edge)
        or a
        ret z
        ; start a new tour: reset stages and general classification
        xor a
        ld (stage_done), a
        ld (stage_sel), a
        ld hl, gc_secs
        ld (hl), 0
        ld de, gc_secs + 1
        ld bc, 13
        ldir
        ; back to the title screen
        xor a
        ld (game_state), a
        ld (blink_tick), a
        ld (blink_state), a
        ld a, 9                  ; race/title background banks 9,10,11
        nextreg 0x12, a
        xor a
        nextreg 0x16, a
        nextreg 0x17, a
        nextreg 0x71, a
        call curve_zero
        call set_clip_top
        call show_title
        ret

podium_redraw:
        ld hl, ROW4
        ld de, pod_title
        ld c, 2
        call put_str
        call compute_ranks
        call podium_rows
        ld hl, ROW4 + 400        ; rel row 5 (after title + 3 lines)
        ld de, pod_prompt
        ld c, 2
        call put_str
        ret

podium_rows:
        ld a, 1
        ld (rank_pos), a
pr_pos_loop:
        call find_rank_rider
        ld a, (rank_r2)
        cp 7
        jr z, pr_pos_next
        ; row base = ROW4 + pos*80 (rows 5,6,7)
        ld a, (rank_pos)
        ld d, a
        ld e, 80
        mul d, e
        ld hl, ROW4
        add hl, de
        call draw_rank_data_row
pr_pos_next:
        ld a, (rank_pos)
        inc a
        ld (rank_pos), a
        cp 4
        jr nz, pr_pos_loop
        ret

podium_sprites:
        call clear_spr_buf
        ; 2nd place: left block, original jersey
        ld a, 2
        call rank_rider_index
        add a, 2
        ld b, a
        ld c, 0
        ld e, 1
        ld d, 1
        ld h, 40
        ld l, 96
        call emit_sprite
        ; 3rd place: right block, original jersey
        ld a, 3
        call rank_rider_index
        add a, 2
        ld b, a
        ld c, 0
        ld e, 1
        ld d, 1
        ld h, 184
        ld l, 112
        call emit_sprite
        ; champion: centre block, yellow jersey (palette offset 1)
        ld b, 1
        ld c, 0
        ld e, 1
        ld d, 1
        ld h, 112
        ld l, 80
        call emit_sprite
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
; ahead by gap_hi metres -> gap_hi/32 seconds faster, behind -> slower.
; (32 m/s matches the game's distance rate at 50 Hz.)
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
        srl a
        srl a
        srl a
        srl a
        srl a                    ; gap / 32 seconds
        ld b, a
        ld hl, (stage_secs_w)
        ld d, 0
        ld e, b
        or a
        sbc hl, de
        jr gu_time_ready
gu_neg:
        neg
        srl a
        srl a
        srl a
        srl a
        srl a
        ld b, a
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
        cp 1
        jr nc, gu_no_clamp
gu_do_clamp:
        ld hl, 1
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

