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
        ; opponents: initial gaps/lanes/colours, then each rider's stage
        ; speed = rider_base[r] + rider_bonus[stage_sel][r]
        ld hl, init_opps_data
        ld de, opps
        ld bc, 36
        ldir
        ld a, (stage_sel)
        ld d, a
        ld e, 6
        mul d, e                 ; DE = stage_sel * 6
        ld hl, rider_bonus
        add hl, de               ; HL = bonus row for this stage
        ld iy, opps
        ld ix, rider_base
        ld b, 6
opp_speed_loop:
        ld a, (ix+0)
        ld c, a
        ld a, (hl)
        add a, c
        ld (iy+2), a
        inc hl
        inc ix
        ld de, 6
        add iy, de
        djnz opp_speed_loop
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
; gap is signed metres ahead of the player in 1/256 m units; riders are
; simulated continuously for the whole stage (no teleport respawn).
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
        ; clamp gap_hi to [-120, +120] m so the signed byte never wraps
        ld a, h
        bit 7, a
        jr z, opp_clamp_pos
        cp 0x88                  ; -120
        jr c, opp_clamp_neg
        jr opp_clamp_done
opp_clamp_pos:
        cp 121
        jr c, opp_clamp_done
        ld h, 120
        ld l, 0
        ld (iy+0), l
        ld (iy+1), h
        jr opp_clamp_done
opp_clamp_neg:
        ld h, 0x88
        ld l, 0
        ld (iy+0), l
        ld (iy+1), h
opp_clamp_done:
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
        ; ahead count
        ld a, (iy+1)
        bit 7, a
        jr nz, opp_not_ahead
        ld a, (ahead)
        inc a
        ld (ahead), a
opp_not_ahead:
        ; screen y from gap_hi; riders over 8 m behind are off-screen
        ld a, (iy+1)
        bit 7, a
        jr z, opp_gap_pos
        neg
        cp 9
        jp nc, opp_next
        ld b, a
        add a, a
        add a, b
        add a, a
        add a, 140
        jr opp_y_done
opp_gap_pos:
        ld hl, gap_y_data
        ld e, a
        ld d, 0
        add hl, de
        ld a, (hl)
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
opp_next:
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

