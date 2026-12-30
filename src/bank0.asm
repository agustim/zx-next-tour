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

        ORG 0xD500
podium_rle_data:
        INCBIN "../assets/podium.rle"
podium_rle_end:
podium_rle_len  EQU podium_rle_end - podium_rle_data

        ORG 0xE000
spr_pat_data:
        INCBIN "../assets/spr_pat.bin"
spr_pat_end:
spr_pat_len     EQU spr_pat_end - spr_pat_data
