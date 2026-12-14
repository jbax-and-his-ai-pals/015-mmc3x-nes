; MMC3x 128-Critter Maze Tech Demo
; NES 2.0 mapper 3840, 16 KB PRG-ROM, 8 KB CHR-ROM.
;
; Controls:
;   Start / A  : toggle MMC3x compositor ON/OFF (compare 128 sprites vs stock 64/8-per-line)
;   Select     : toggle PALOVERRIDE ON/OFF
;   Up / Down  : cycle active critter count (32, 64, 96, 128)

.include "../testrom/mmc3x.inc"

PPUCTRL   = $2000
PPUMASK   = $2001
PPUSTATUS = $2002
OAMADDR   = $2003
PPUSCROLL = $2005
PPUADDR   = $2006
PPUDATA   = $2007
OAMDMA    = $4014
JOY1      = $4016

OAM       = $0200
EXTOAM    = $0300

; ---- Zero page ----
ptr       = $00     ; 2 bytes
oam_ptr   = $02     ; 2 bytes
tmp       = $04
tmp2      = $05
frame     = $06
nmi_flag  = $07
pad       = $08
pad_old   = $09
comp_on   = $0A     ; 1 = ON, 0 = OFF
pal_on    = $0B     ; 1 = ON, 0 = OFF
cnt_idx   = $0C     ; 0=32, 1=64, 2=96, 3=128
active_n  = $0D     ; 32, 64, 96, 128
rng       = $0E     ; 8-bit LFSR
hud_dirty = $0F
max_drop  = $10
cur_tx    = $11
cur_ty    = $12
valid_m   = $13
opp_bit   = $14
oam_y     = $15

; ---- BSS ($0400-$07FF): per-critter state for 128 critters ----
.segment "BSS"
crit_tx:   .res 128
crit_ty:   .res 128
crit_dir:  .res 128
crit_step: .res 128
crit_wait: .res 128
crit_spd:  .res 128

; ---------------------------------------------------------------------------
.segment "HEADER"
        .byte "NES", $1A
        .byte 1                         ; 16 KB PRG-ROM
        .byte 1                         ; 8 KB CHR-ROM
        .byte MMC3X_HDR_FLAGS6_HI | $01 ; vertical mirroring
        .byte MMC3X_HDR_FLAGS7
        .byte MMC3X_HDR_BYTE8
        .byte 0, 0, 0, 0, 0, 0, 0

.segment "CHARS"
        .incbin "build/chr.bin"

; ---------------------------------------------------------------------------
.segment "CODE"

reset:
        sei
        cld
        ldx #$40
        stx $4017
        ldx #$FF
        txs
        inx
        stx PPUCTRL
        stx PPUMASK
        stx $4010
        bit PPUSTATUS
@vb1:   bit PPUSTATUS
        bpl @vb1

        lda #0
        tax
@clr_zp:
        sta $00,x
        sta $0400,x
        sta $0500,x
        sta $0600,x
        inx
        bne @clr_zp

        lda #$FF
        ldx #0
@clr_oam:
        sta OAM,x
        sta EXTOAM,x
        sta MMC3X_EXT_OAM,x
        inx
        bne @clr_oam

@vb2:   bit PPUSTATUS
        bpl @vb2

        ; MMC3 init: vertical mirroring, IRQ off, 8 KB CHR identity
        lda #0
        sta $A000
        sta $E000
        ldx #0
@mmc3_chr:
        stx $8000
        lda mmc3_chr_init,x
        sta $8001
        inx
        cpx #6
        bne @mmc3_chr

        ; Configure MMC3x
        mmc3x_window 16, 239            ; rows 0..1 (16px) are HUD
        mmc3x_palmap 0, 1
        mmc3x_palmap 1, 2
        mmc3x_palmap 2, 3
        mmc3x_palmap 3, 1
        mmc3x_palremap 0, 1, 2, 3
        mmc3x_palremap 1, 1, 2, 3
        mmc3x_palremap 2, 1, 2, 3
        mmc3x_palremap 3, 1, 2, 3

        lda #1
        sta comp_on
        sta pal_on
        lda #3
        sta cnt_idx
        lda #128
        sta active_n
        lda #$A7
        sta rng
        jsr apply_ctrl

        ; Load palettes ($3F00-$3F1F)
        bit PPUSTATUS
        lda #$3F
        sta PPUADDR
        lda #$00
        sta PPUADDR
        ldx #0
@pal:   lda palettes,x
        sta PPUDATA
        inx
        cpx #32
        bne @pal

        ; Draw HUD (rows 0..1) + Maze (rows 2..29) to Nametable 0 ($2000)
        lda #$20
        sta PPUADDR
        lda #$00
        sta PPUADDR

        ldx #0
@hud0:  lda hud_row0,x
        sta PPUDATA
        inx
        cpx #32
        bne @hud0

        ldx #0
@hud1:  lda hud_row1,x
        sta PPUDATA
        inx
        cpx #32
        bne @hud1

        ; Copy 28 rows (896 bytes) of maze_nt_rows
        lda #<maze_nt_rows
        sta ptr
        lda #>maze_nt_rows
        sta ptr+1
        ldx #28
@nt_row:
        ldy #0
@nt_col:
        lda (ptr),y
        sta PPUDATA
        iny
        cpy #32
        bne @nt_col
        lda ptr
        clc
        adc #32
        sta ptr
        bcc :+
        inc ptr+1
:       dex
        bne @nt_row

        ; Clear attribute table ($23C0-$23FF) to BG palette 0
        lda #$23
        sta PPUADDR
        lda #$C0
        sta PPUADDR
        lda #0
        ldx #64
@attr:  sta PPUDATA
        dex
        bne @attr

        ; Initialize 128 critters from ROM spawn tables
        jsr init_critters
        lda #1
        sta hud_dirty

        ; Enable rendering & NMI
        lda #$00
        sta PPUSCROLL
        sta PPUSCROLL
        lda #%10001000                  ; NMI on, sprites at $1000, BG at $0000
        sta PPUCTRL
        lda #%00011110                  ; show BG + sprites + left 8px
        sta PPUMASK

; ---------------------------------------------------------------------------
main_loop:
@wait_nmi:
        lda nmi_flag
        beq @wait_nmi
        lda #0
        sta nmi_flag

        ; Sync EXTOAM ($0300-$03FF) to MMC3X_EXT_OAM ($5100-$51FF)
        ; Finishes well before scanline 16 (WIN_TOP)
        ldx #0
@sync_ext:
        lda EXTOAM,x
        sta MMC3X_EXT_OAM,x
        lda EXTOAM+64,x
        sta MMC3X_EXT_OAM+64,x
        lda EXTOAM+128,x
        sta MMC3X_EXT_OAM+128,x
        lda EXTOAM+192,x
        sta MMC3X_EXT_OAM+192,x
        inx
        cpx #64
        bne @sync_ext

        inc frame
        jsr read_pad
        jsr handle_input
        jsr update_all_critters

        ; Refresh DROP counter on HUD every 8 frames
        lda frame
        and #$07
        bne main_loop
        lda #1
        sta hud_dirty
        jmp main_loop

; ---------------------------------------------------------------------------
nmi:
        pha
        txa
        pha
        tya
        pha

        lda #$00
        sta OAMADDR
        lda #>OAM
        sta OAMDMA

        lda MMC3X_DBG_MAX_DROP
        sta max_drop

        lda hud_dirty
        beq @no_hud
        lda #0
        sta hud_dirty
        jsr update_hud
@no_hud:
        lda #$00
        sta PPUSCROLL
        sta PPUSCROLL

        lda #1
        sta nmi_flag

        pla
        tay
        pla
        tax
        pla
        rti

irq:
        rti

; ---------------------------------------------------------------------------
apply_ctrl:
        lda comp_on
        beq @off
        lda #(MMC3X_CTRL_MASTER | MMC3X_CTRL_RESCUE | MMC3X_CTRL_EXTOAM)
        ldx pal_on
        beq @write
        ora #MMC3X_CTRL_PALOVERRIDE
        jmp @write
@off:
        lda #0
@write:
        sta MMC3X_CTRL
        rts

; ---------------------------------------------------------------------------
read_pad:
        lda pad
        sta pad_old
        lda #1
        sta JOY1
        lda #0
        sta JOY1
        ldx #8
@rloop: lda JOY1
        lsr a
        rol pad
        dex
        bne @rloop
        rts

handle_input:
        ; Newly pressed buttons = pad & ~pad_old
        lda pad_old
        eor #$FF
        and pad
        sta tmp

        ; Start ($10) or A ($80): toggle compositor
        and #$90
        beq @chk_sel
        lda comp_on
        eor #1
        sta comp_on
        jsr apply_ctrl
        lda #1
        sta hud_dirty

@chk_sel:
        lda tmp
        and #$20                        ; Select
        beq @chk_up
        lda pal_on
        eor #1
        sta pal_on
        jsr apply_ctrl
        lda #1
        sta hud_dirty

@chk_up:
        lda tmp
        and #$08                        ; Up
        beq @chk_dn
        lda cnt_idx
        cmp #3
        beq @chk_dn
        inc cnt_idx
        jsr apply_count
        jmp @done_in

@chk_dn:
        lda tmp
        and #$04                        ; Down
        beq @done_in
        lda cnt_idx
        beq @done_in
        dec cnt_idx
        jsr apply_count

@done_in:
        rts

apply_count:
        ldx cnt_idx
        lda count_table,x
        sta active_n
        ; Show/hide sprites based on active_n
        ldx #0
@loop:
        cpx active_n
        bcc @show
        ; Hide sprite X
        cpx #64
        bcs @hide_ext
        txa
        asl a
        asl a
        tay
        lda #$FF
        sta OAM,y
        jmp @next
@hide_ext:
        txa
        and #$3F
        asl a
        asl a
        tay
        lda #$FF
        sta EXTOAM,y
        jmp @next
@show:
        ; Restore Y from crit_ty * 8 - 1 (approx; exact alignment restored on next step)
        lda crit_ty,x
        asl a
        asl a
        asl a
        sec
        sbc #1
        sta tmp2
        cpx #64
        bcs @show_ext
        txa
        asl a
        asl a
        tay
        lda OAM,y
        cmp #$FF
        bne @next
        lda tmp2
        sta OAM,y
        jmp @next
@show_ext:
        txa
        and #$3F
        asl a
        asl a
        tay
        lda EXTOAM,y
        cmp #$FF
        bne @next
        lda tmp2
        sta EXTOAM,y
@next:
        inx
        cpx #128
        bne @loop
        lda #1
        sta hud_dirty
        rts

; ---------------------------------------------------------------------------
init_critters:
        ldx #0
@loop:
        lda init_tx,x
        sta crit_tx,x
        asl a
        asl a
        asl a
        sta tmp                         ; pixel X

        lda init_ty,x
        sta crit_ty,x
        asl a
        asl a
        asl a
        sec
        sbc #1
        sta tmp2                        ; pixel Y (NES sprite Y is +1)

        lda init_dir,x
        sta crit_dir,x
        lda #0
        sta crit_step,x
        lda init_wait,x
        sta crit_wait,x
        lda init_spd,x
        sta crit_spd,x

        ; Critter visual type = (x & 3) -> tile $10/$12/$14/$16, palette = x & 3
        txa
        and #$03
        asl a
        clc
        adc #$10
        sta valid_m                     ; sprite tile

        txa
        and #$03
        sta opp_bit                     ; sprite palette (0..3)

        cpx #64
        bcs @ext
        txa
        asl a
        asl a
        tay
        lda tmp2
        sta OAM,y
        lda valid_m
        sta OAM+1,y
        lda opp_bit
        sta OAM+2,y
        lda tmp
        sta OAM+3,y
        jmp @next
@ext:
        txa
        and #$3F
        asl a
        asl a
        tay
        lda tmp2
        sta EXTOAM,y
        lda valid_m
        sta EXTOAM+1,y
        lda opp_bit
        sta EXTOAM+2,y
        lda tmp
        sta EXTOAM+3,y
@next:
        inx
        cpx #128
        bne @loop
        rts

; ---------------------------------------------------------------------------
; Update all active critters (0 .. active_n - 1)
update_all_critters:
        ldx #0
@loop:
        cpx active_n
        bcc :+
        rts
:

        ; Set oam_ptr = OAM ($0200) or EXTOAM ($0300) and Y = (x & 63) * 4
        cpx #64
        bcs @use_ext
        lda #>OAM
        jmp @set_ptr
@use_ext:
        lda #>EXTOAM
@set_ptr:
        sta oam_ptr+1
        lda #0
        sta oam_ptr
        txa
        and #$3F
        asl a
        asl a
        tay
        sty oam_y

        lda crit_step,x
        bne @walking

        ; --- Resting on tile: tick wait timer ---
        dec crit_wait,x
        bne @next_crit

        ; Time to pick an adjacent passable tile!
        jsr pick_next_tile
        jmp @next_crit

@walking:
        ; Check speed mask
        lda frame
        and crit_spd,x
        bne @next_crit

        ; Move 1 pixel in crit_dir[x]
        lda crit_dir,x
        beq @mv_r
        cmp #1
        beq @mv_l
        cmp #2
        beq @mv_d
        ; Up (dir == 3)
        lda (oam_ptr),y
        sec
        sbc #1
        sta (oam_ptr),y
        jmp @moved
@mv_r:
        iny
        iny
        iny
        lda (oam_ptr),y
        clc
        adc #1
        sta (oam_ptr),y
        jmp @moved
@mv_l:
        iny
        iny
        iny
        lda (oam_ptr),y
        sec
        sbc #1
        sta (oam_ptr),y
        jmp @moved
@mv_d:
        lda (oam_ptr),y
        clc
        adc #1
        sta (oam_ptr),y

@moved:
        ; Toggle animation frame every 4 steps
        dec crit_step,x
        lda crit_step,x
        and #$03
        bne @chk_arrived
        ldy oam_y
        iny
        lda (oam_ptr),y
        eor #$01
        sta (oam_ptr),y

@chk_arrived:
        lda crit_step,x
        bne @next_crit
        ; Arrived at new tile center: schedule next pause (2..17 frames)
        jsr next_rng
        and #$0F
        clc
        adc #2
        sta crit_wait,x

@next_crit:
        inx
        jmp @loop
@done:
        rts

; ---------------------------------------------------------------------------
; Pick an adjacent passable tile for critter X
pick_next_tile:
        lda crit_tx,x
        sta cur_tx
        lda crit_ty,x
        sta cur_ty

        lda #0
        sta valid_m

        ; Dir 0: Right (tx+1, ty)
        ldy cur_ty
        lda row_lo,y
        sta ptr
        lda row_hi,y
        sta ptr+1
        ldy cur_tx
        iny
        lda (ptr),y
        bne @chk_l
        lda valid_m
        ora #$01
        sta valid_m
@chk_l:
        ; Dir 1: Left (tx-1, ty)
        ldy cur_tx
        dey
        lda (ptr),y
        bne @chk_d
        lda valid_m
        ora #$02
        sta valid_m
@chk_d:
        ; Dir 2: Down (tx, ty+1)
        ldy cur_ty
        iny
        lda row_lo,y
        sta ptr
        lda row_hi,y
        sta ptr+1
        ldy cur_tx
        lda (ptr),y
        bne @chk_u
        lda valid_m
        ora #$04
        sta valid_m
@chk_u:
        ; Dir 3: Up (tx, ty-1)
        ldy cur_ty
        dey
        lda row_lo,y
        sta ptr
        lda row_hi,y
        sta ptr+1
        ldy cur_tx
        lda (ptr),y
        bne @choose
        lda valid_m
        ora #$08
        sta valid_m

@choose:
        lda valid_m
        bne @has_exit
        ; No exit (should never happen): wait 8 frames
        lda #8
        sta crit_wait,x
        rts

@has_exit:
        ; Avoid immediate 180 reversal unless it's the only option
        lda crit_dir,x
        eor #$01                        ; opposite direction (0<->1, 2<->3)
        tay
        lda bit_mask,y
        eor #$FF
        and valid_m
        beq @pick_from_valid            ; dead end: keep opposite direction
        sta valid_m

@pick_from_valid:
        jsr next_rng
        and #$03
        tay
@try_dir:
        lda bit_mask,y
        and valid_m
        bne @found_dir
        iny
        tya
        and #$03
        tay
        jmp @try_dir

@found_dir:
        tya
        sta crit_dir,x
        lda #8
        sta crit_step,x

        ; Advance crit_tx / crit_ty immediately
        cmp_dir_r:
        tya
        bne @d_l
        inc crit_tx,x
        rts
@d_l:   cmp #1
        bne @d_d
        dec crit_tx,x
        rts
@d_d:   cmp #2
        bne @d_u
        inc crit_ty,x
        rts
@d_u:   dec crit_ty,x
        rts

; ---------------------------------------------------------------------------
next_rng:
        lda rng
        asl a
        bcc :+
        eor #$1D
:       sta rng
        rts

; ---------------------------------------------------------------------------
update_hud:
        ; Update count at $2005 (3 chars)
        lda #$20
        sta PPUADDR
        lda #$05
        sta PPUADDR
        ldx cnt_idx
        lda cnt_str_idx,x
        tax
        lda cnt_chars,x
        sta PPUDATA
        lda cnt_chars+1,x
        sta PPUDATA
        lda cnt_chars+2,x
        sta PPUDATA

        ; Update MMC3X:ON/OFF at $2010 (3 chars)
        lda #$20
        sta PPUADDR
        lda #$10
        sta PPUADDR
        lda comp_on
        beq @comp_off
        lda #'O'
        sta PPUDATA
        lda #'N'
        sta PPUDATA
        lda #' '
        sta PPUDATA
        jmp @hud_drop
@comp_off:
        lda #'O'
        sta PPUDATA
        lda #'F'
        sta PPUDATA
        sta PPUDATA

@hud_drop:
        ; Update DROP:xx at $201A (2 hex chars)
        lda #$20
        sta PPUADDR
        lda #$1A
        sta PPUADDR
        lda max_drop
        lsr a
        lsr a
        lsr a
        lsr a
        tax
        lda hex_chars,x
        sta PPUDATA
        lda max_drop
        and #$0F
        tax
        lda hex_chars,x
        sta PPUDATA

        ; Update PAL:ON/OFF on row 1 ($2030, 3 chars)
        lda #$20
        sta PPUADDR
        lda #$30
        sta PPUADDR
        lda pal_on
        beq @pal_off
        lda #'O'
        sta PPUDATA
        lda #'N'
        sta PPUDATA
        lda #' '
        sta PPUDATA
        rts
@pal_off:
        lda #'O'
        sta PPUDATA
        lda #'F'
        sta PPUDATA
        sta PPUDATA
        rts

; ---------------------------------------------------------------------------
.segment "RODATA"

mmc3_chr_init:
        .byte 0, 2, 4, 5, 6, 7

palettes:
        ; BG 0: Maze stone & HUD (black, dark gray, light gray, white)
        .byte $0F, $00, $10, $30
        ; BG 1: Critter Red/Orange
        .byte $0F, $06, $16, $30
        ; BG 2: Critter Cyan/Teal
        .byte $0F, $0C, $1C, $30
        ; BG 3: Critter Gold/Yellow
        .byte $0F, $08, $27, $38
        ; Sprite 0..3 (matched to BG 1..3)
        .byte $0F, $06, $16, $30
        .byte $0F, $0C, $1C, $30
        .byte $0F, $08, $27, $38
        .byte $0F, $06, $16, $30

hud_row0:
        .byte "CRIT:128  MMC3X:ON   DROP:00    "
hud_row1:
        .byte "ST:COMP  SEL:PALON   UD:COUNT   "

bit_mask:
        .byte $01, $02, $04, $08

count_table:
        .byte 32, 64, 96, 128

cnt_str_idx:
        .byte 0, 3, 6, 9

cnt_chars:
        .byte " 32", " 64", " 96", "128"

hex_chars:
        .byte "0123456789ABCDEF"

.include "build/maze.inc"

; ---------------------------------------------------------------------------
.segment "VECTORS"
        .word nmi
        .word reset
        .word irq
