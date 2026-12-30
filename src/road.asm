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

