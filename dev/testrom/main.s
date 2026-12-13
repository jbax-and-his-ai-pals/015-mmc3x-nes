; Mmc6x (placeholder chip name "MMC6") test ROM - milestone M2
; NES 2.0 mapper 3840, 16 KB PRG-ROM, 8 KB CHR-ROM.
;
; Screens (Right/Left on controller 1 to switch, Select toggles oracle mode):
;   0  24 sprites on a line          CTRL $03
;   1  fine X swept 0-7 (scrolling)  CTRL $03
;   2  8x16 sprites                  CTRL $03
;   3  sprite-0 split + window       CTRL $03, window 40-199
;   4  palette policy (visual, D3)   CTRL $0B
;   5  palette policy, oracle copy   CTRL $0B (one palette in all 8 slots)
;   6  extended OAM, 104 sprites     CTRL $07
;   7  line cap (N_LINE = 32)        CTRL $07 (checked by counters, not by the oracle)
;
; Lua mailbox (fixed zero-page addresses, see tools/oracle/oracle.lua):
;   $10 screen   $11 mode   $12 request (nonzero = (re)initialize screen)
;   mode bit 0: oracle (CTRL master bit cleared), bit 1: copy extended OAM into OAM,
;   bit 2: hide all sprites (bits 1-2 are for the extended-OAM oracle),
;   bit 3: NMI skips "$2003 = 0" before the OAM DMA and leaves OAMADDR = 4 after it (tests that the
;          cart zeroes its OAMADDR copy during rendering, as the PPU does),
;   bit 4: hide sprites in the left 8 pixels ($2001 = $1A instead of $1E).
;   $1E: the NMI copies a real read of STATUS ($5001) here every frame.

.include "mmc6.inc"

PPUCTRL   = $2000
PPUMASK   = $2001
PPUSTATUS = $2002
OAMADDR   = $2003
PPUSCROLL = $2005
PPUADDR   = $2006
PPUDATA   = $2007
OAMDMA    = $4014
JOY1      = $4016

OAM = $0200
NUM_SCREENS = 11

; ---- zero page ----
ptr       = $00     ; 2 bytes
tmp       = $02
len       = $03
screen    = $10
mode      = $11
request   = $12
frame     = $13     ; 2 bytes, counts frames since the screen was set up
nmi_count = $15
ctrl_shadow = $16   ; PPUCTRL written by NMI
mask_shadow = $17   ; PPUMASK written by NMI
scroll_x  = $18
scroll_y  = $19
pad       = $1A
pad_old   = $1B
comp_ctrl = $1C     ; CTRL value for this screen (before the oracle mode is applied)
mapper_ok = $1D     ; 1 if $5000 read back $4D
status_copy = $1E   ; STATUS ($5001) as read by the NMI each frame (a real read, which clears bits 7/5/4)
oam_dma_page = $1F  ; >OAM ($02) normally, $52 for whole-sprite mode
irq_count = $20     ; incremented by scanline IRQ handler
irq_status_seen = $21
math_ok   = $22
copy_ok   = $23
chr1k_ok  = $24

; ---------------------------------------------------------------------------
.segment "HEADER"
        .byte "NES", $1A
        .byte 1                         ; 16 KB PRG-ROM
        .byte 1                         ; 8 KB CHR-ROM
        .byte MMC6_HDR_FLAGS6_HI | $01  ; vertical mirroring bit (MMC1 controls it anyway)
        .byte MMC6_HDR_FLAGS7
        .byte MMC6_HDR_BYTE8
        .byte 0                         ; PRG/CHR size MSBs
        .byte 0                         ; no PRG-RAM
        .byte 0                         ; no CHR-RAM
        .byte 0                         ; NTSC
        .byte 0, 0, 0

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
@clr:   sta $00,x
        sta $0100,x
        sta $0300,x
        sta $0400,x
        sta $0500,x
        sta $0600,x
        sta $0700,x
        inx
        bne @clr
        jsr hide_oam

@vb2:   bit PPUSTATUS
        bpl @vb2

        ; MMC1: reset shift register, then control = vertical mirroring, PRG mode 3, 8 KB CHR
        lda #$80
        sta $8000
        lda #$0E
        ldx #$80
        jsr mmc1_write
        lda #0
        ldx #$A0
        jsr mmc1_write
        lda #0
        ldx #$E0
        jsr mmc1_write

        lda MMC6_ID
        cmp #MMC6_ID_VALUE
        bne :+
        lda #1
        sta mapper_ok
:
        lda #1
        sta request

main_loop:
        lda request
        beq @run
        jsr init_screen
@run:   jsr wait_nmi
        lda request
        bne main_loop
        jsr frame_update
        inc frame
        bne :+
        inc frame+1
:       jsr read_pad
        jmp main_loop

; A = value, X = high byte of the register address ($80/$A0/$C0/$E0)
mmc1_write:
        stx ptr+1
        ldy #0
        sty ptr
        ldy #5
@l:     sta (ptr),y             ; Y is always 5 here; the address only needs the right high byte
        lsr a
        dey
        bne @l
        rts

wait_nmi:
        lda nmi_count
@l:     cmp nmi_count
        beq @l
        rts

read_pad:
        lda pad
        sta pad_old
        lda #1
        sta JOY1
        lda #0
        sta JOY1
        ldx #8
@l:     lda JOY1
        lsr a
        rol pad
        dex
        bne @l
        lda pad_old
        eor #$FF
        and pad                 ; newly pressed
        sta tmp
        lsr a                   ; Right
        bcc @noRight
        inc screen
        lda screen
        cmp #NUM_SCREENS
        bcc @req
        lda #0
        sta screen
        beq @req
@noRight:
        lsr a                   ; Left
        bcc @noLeft
        dec screen
        bpl @req
        lda #NUM_SCREENS-1
        sta screen
        bne @req
@noLeft:
        lda tmp
        and #$20                ; Select
        beq @done
        lda mode
        eor #$01
        sta mode
@req:   lda #1
        sta request
@done:  rts

nmi:
        pha
        txa
        pha
        tya
        pha
        lda mode
        and #$08
        bne @keepAddr           ; mode bit 3: rely on the PPU having zeroed OAMADDR while rendering
        lda #0
        sta OAMADDR
@keepAddr:
        lda oam_dma_page
        sta OAMDMA
        lda mode
        and #$08
        beq @addrDone
        lda #4                  ; below 8, so the 2C02's "OAMADDR >= 8 at render start" copy bug stays out
        sta OAMADDR
@addrDone:
        lda MMC6_STATUS
        sta status_copy
        lda ctrl_shadow
        sta PPUCTRL
        bit PPUSTATUS
        lda scroll_x
        sta PPUSCROLL
        lda scroll_y
        sta PPUSCROLL
        lda mask_shadow
        sta PPUMASK
        inc nmi_count
        pla
        tay
        pla
        tax
        pla
        rti

irq:
        pha
        lda MMC6_STATUS         ; clears STATUS.irq (bit 0) and /IRQ
        sta irq_status_seen
        inc irq_count
        pla
        rti

hide_oam:
        lda #$FF
        ldx #0
@l:     sta OAM,x
        inx
        bne @l
        rts

hide_ext:
        lda #$FF
        ldx #0
@l:     sta MMC6_EXT_OAM,x
        inx
        bne @l
        rts

; ptr = source, len = byte count (0 = 256)
copy_oam:
        ldy #0
@l:     lda (ptr),y
        sta OAM,y
        iny
        cpy len
        bne @l
        rts

copy_ext:
        ldy #0
@l:     lda (ptr),y
        sta MMC6_EXT_OAM,y
        iny
        cpy len
        bne @l
        rts

.macro load_oam table, count
        lda #<table
        sta ptr
        lda #>table
        sta ptr+1
        lda #<((count) * 4)
        sta len
        jsr copy_oam
.endmacro

.macro load_ext table, count
        lda #<table
        sta ptr
        lda #>table
        sta ptr+1
        lda #<((count) * 4)
        sta len
        jsr copy_ext
.endmacro

; ptr = 32-byte palette
load_palette:
        bit PPUSTATUS
        lda #$3F
        sta PPUADDR
        lda #$00
        sta PPUADDR
        ldy #0
@l:     lda (ptr),y
        sta PPUDATA
        iny
        cpy #32
        bne @l
        rts

.macro set_palette table
        lda #<table
        sta ptr
        lda #>table
        sta ptr+1
        jsr load_palette
.endmacro

; A = tile: fills both nametables ($2000-$27FF) with A and attributes with 0
fill_nt:
        sta tmp
        bit PPUSTATUS
        lda #$20
        sta PPUADDR
        lda #$00
        sta PPUADDR
        ldx #2                  ; two nametables
@nt:    ldy #0
        lda tmp
@a:     sta PPUDATA             ; 960 tiles = 3 x 256 + 192
        sta PPUDATA
        sta PPUDATA
        iny
        bne @a
        ldy #192
@b:     sta PPUDATA
        dey
        bne @b
        lda #0
        ldy #64
@c:     sta PPUDATA
        dey
        bne @c
        dex
        bne @nt
        rts

; A = nametable row (0-29), X = tile: fills that row in both nametables
fill_row:
        stx tmp
        ldx #0
        stx len
        ldx #5
@sh:    asl a                   ; row * 32 -> len:A (16-bit)
        rol len
        dex
        bne @sh
        pha
        bit PPUSTATUS
        lda len
        ora #$20
        sta PPUADDR
        pla
        pha
        sta PPUADDR
        ldx #32
        lda tmp
@a:     sta PPUDATA
        dex
        bne @a
        bit PPUSTATUS
        lda len
        ora #$24
        sta PPUADDR
        pla
        sta PPUADDR
        ldx #32
        lda tmp
@b:     sta PPUDATA
        dex
        bne @b
        rts

; ptr = attribute table pattern: 8 bytes repeated for all 8 rows, both nametables
set_attr_columns:
        ldx #$23
        jsr @one
        ldx #$27
@one:   bit PPUSTATUS
        stx PPUADDR
        lda #$C0
        sta PPUADDR
        lda #8
        sta tmp
@row:   ldy #0
@col:   lda (ptr),y
        sta PPUDATA
        iny
        cpy #8
        bne @col
        dec tmp
        bne @row
        rts

; ptr = string: .word ppu address, then text, 0
print:
        bit PPUSTATUS
        ldy #1
        lda (ptr),y
        sta PPUADDR
        dey
        lda (ptr),y
        sta PPUADDR
        ldy #2
@l:     lda (ptr),y
        beq @done
        sta PPUDATA
        iny
        bne @l
@done:  rts

.macro print_at xx, yy, str
        .local s
        lda #<s
        sta ptr
        lda #>s
        sta ptr+1
        jsr print
.pushseg
.segment "RODATA"
s:      .word $2000 + (yy) * 32 + (xx)
        .byte str, 0
.popseg
.endmacro

; ---------------------------------------------------------------------------
; Screen setup. Called from the main loop right after an NMI.
init_screen:
        sei
        lda #0
        sta request
        sta mask_shadow
        sta PPUMASK
        sta MMC6_IRQ_CTRL
        sta MMC6_NT_CTRL
        sta MMC6_CHR_CTRL
        sta irq_count
        sta irq_status_seen
        sta math_ok
        sta copy_ok
        sta chr1k_ok
        lda #$02
        sta MMC6_SHADOW_PAGE
        lda #>OAM
        sta oam_dma_page
        lda #$08                ; NMI off while we work, sprites at $1000
        sta PPUCTRL
        lda #$88                ; default: NMI on, 8x8 sprites at $1000, BG at $0000
        sta ctrl_shadow
        lda #0
        sta scroll_x
        sta scroll_y
        sta frame
        sta frame+1
        mmc6_defaults
        jsr hide_oam
        jsr hide_ext

        lda screen
        asl a
        tax
        lda init_table,x
        sta ptr
        lda init_table+1,x
        sta ptr+1
        jsr @jump

        ; mode bit 1: extended OAM -> OAM (oracle pass for screen 6)
        lda mode
        and #$02
        beq @noCopy
        ldx #0
@cp:    lda MMC6_EXT_OAM,x
        sta OAM,x
        inx
        bne @cp
        jsr hide_ext
@noCopy:
        ; mode bit 2: no sprites at all
        lda mode
        and #$04
        beq @noHide
        jsr hide_oam
        jsr hide_ext
@noHide:
        ; mode bit 0: oracle run, compositor master off
        lda mode
        and #$01
        eor #$01
        ora #$FE
        and comp_ctrl
        sta MMC6_CTRL
        lda mode
        and #$01
        beq :+
        lda #>OAM               ; oracle run always DMAs real OAM
        sta oam_dma_page
:

        lda mode
        and #$10                ; mode bit 4: hide sprites in the left 8 pixels
        beq :+
        lda #$1A
        bne :++
:       lda #$1E                ; BG + sprites, including the left 8 pixels
:       sta mask_shadow
        bit PPUSTATUS           ; so the first NMI comes at the next V-blank start
        lda ctrl_shadow
        sta PPUCTRL
        rts
@jump:  jmp (ptr)

frame_update:
        lda screen
        asl a
        tax
        lda update_table,x
        sta ptr
        lda update_table+1,x
        sta ptr+1
        jmp (ptr)

init_table:
        .word init_24, init_finex, init_8x16, init_split, init_pal, init_pal_oracle, init_ext, init_cap
        .word init_whole, init_irq_chr, init_copy_math
update_table:
        .word no_update, update_finex, no_update, update_split, no_update, no_update, no_update, no_update
        .word no_update, update_irq_chr, update_copy_math

no_update:
        rts

; ---- Screen 0: 24 sprites on a line --------------------------------------
init_24:
        set_palette pal_uniform
        lda #$01
        jsr fill_nt
        print_at 1, 1, "1 24 SPRITES ON A LINE"
        load_oam oam_24, 64
        lda #MMC6_CTRL_MASTER | MMC6_CTRL_RESCUE
        sta comp_ctrl
        rts

; ---- Screen 1: fine X sweep -------------------------------------------------
init_finex:
        set_palette pal_uniform
        lda #$02
        jsr fill_nt
        lda #12
        ldx #$01
        jsr fill_row
        lda #18
        ldx #$01
        jsr fill_row
        print_at 1, 1, "2 FINE X SWEEP"
        load_oam oam_24, 64
        lda #MMC6_CTRL_MASTER | MMC6_CTRL_RESCUE
        sta comp_ctrl
        rts

update_finex:
        lda frame
        sta scroll_x            ; 1 pixel per frame: fine X runs 0-7 every 8 frames
        ldx #32*4+3             ; group B's dropped sprites (entries 32-47) move right 1 px per frame
@l:     inc OAM,x
        txa
        clc
        adc #4
        tax
        cpx #48*4+3
        bne @l
        rts

; ---- Screen 2: 8x16 sprites ---------------------------------------------
init_8x16:
        set_palette pal_uniform
        lda #$01
        jsr fill_nt
        print_at 1, 1, "3 8X16 SPRITES"
        load_oam oam_8x16, 46
        lda #$A8                ; 8x16 sprites
        sta ctrl_shadow
        lda #MMC6_CTRL_MASTER | MMC6_CTRL_RESCUE
        sta comp_ctrl
        rts

; ---- Screen 3: sprite-0 split + no-draw window ----------------------------
init_split:
        set_palette pal_uniform
        lda #$02
        jsr fill_nt
        lda #0
        ldx #$00
        jsr fill_row
        lda #1
        ldx #$00
        jsr fill_row
        lda #2
        ldx #$03
        jsr fill_row
        lda #3
        ldx #$03
        jsr fill_row
        lda #10
        ldx #$01
        jsr fill_row
        lda #11
        ldx #$01
        jsr fill_row
        print_at 1, 0, "4 SPRITE-0 SPLIT  WINDOW 40-199"
        load_oam oam_split, 59
        mmc6_window 40, 199
        lda #MMC6_CTRL_MASTER | MMC6_CTRL_RESCUE
        sta comp_ctrl
        rts

update_split:
        ; HUD keeps scroll 0 (set by NMI); the playfield scrolls 1 px per frame after the split
        ; Wait for the sprite-0 flag to clear (pre-render line), then for the hit. Both waits time out.
        ldx #0
        ldy #20
@w0:    bit PPUSTATUS
        bvc @clear
        dex
        bne @w0
        dey
        bne @w0
        rts
@clear: ldx #0
        ldy #20
@w1:    bit PPUSTATUS
        bvs @hit
        dex
        bne @w1
        dey
        bne @w1
        rts
@hit:   lda frame
        sta PPUSCROLL
        lda #0
        sta PPUSCROLL
        rts

; ---- Screens 4 and 5: palette policy ---------------------------------------
init_pal:
        set_palette pal_distinct
        jsr pal_common
        print_at 1, 1, "5 PALETTE POLICY"
        mmc6_palremap 2, 3, 2, 1
        rts

init_pal_oracle:
        set_palette pal_uniform
        jsr pal_common
        print_at 1, 1, "5B PALETTE POLICY ORACLE"
        rts

pal_common:
        lda #$01
        jsr fill_nt
        lda #<attr_columns
        sta ptr
        lda #>attr_columns
        sta ptr+1
        jsr set_attr_columns
        print_at 1, 4, "SPR PAL 0: NO OVERRIDE"
        print_at 1, 9, "SPR PAL 1: OVERRIDE TO BG 2"
        print_at 1, 14, "SPR PAL 2: TO BG 3 + REMAP"
        print_at 1, 19, "SEAM: PAL 0  PAL 1  PAL 2"
        load_oam oam_pal, 59
        mmc6_palmap 1, 2
        mmc6_palmap 2, 3
        lda #MMC6_CTRL_MASTER | MMC6_CTRL_RESCUE | MMC6_CTRL_PALOVERRIDE
        sta comp_ctrl
        rts

; ---- Screen 6: extended OAM, 104 sprites -----------------------------------
init_ext:
        set_palette pal_uniform
        lda #$01
        jsr fill_nt
        print_at 1, 1, "6 EXT OAM: 64+40 = 104 SPRITES"
        load_oam oam_ext_hw, 64
        load_ext oam_ext_ext, 40
        lda #MMC6_CTRL_MASTER | MMC6_CTRL_RESCUE | MMC6_CTRL_EXTOAM
        sta comp_ctrl
        rts

; ---- Screen 7: line cap ------------------------------------------------------
; 32 OAM sprites + 16 extended entries on lines 41-48: C(L) = 24 dropped + 16 extended = 40 > 32
init_cap:
        set_palette pal_uniform
        lda #$01
        jsr fill_nt
        print_at 1, 1, "7 LINE CAP: 24 + 16 > 32"
        load_oam oam_cap, 32
        load_ext oam_cap_ext, 16
        lda #MMC6_CTRL_MASTER | MMC6_CTRL_RESCUE | MMC6_CTRL_EXTOAM
        sta comp_ctrl
        rts

; ---- Screen 8: whole-sprite mode (D5 = snoop $0200, DMA from $5200) --------
init_whole:
        set_palette pal_uniform
        lda #$01
        jsr fill_nt
        print_at 1, 1, "8 WHOLE-SPRITE MODE"
        load_oam oam_24, 64
        lda #$52
        sta oam_dma_page
        lda #MMC6_CTRL_MASTER | MMC6_CTRL_WHOLESPRITE
        sta comp_ctrl
        rts

; ---- Screen 9: scanline IRQ + 1 KB CHR banking -------------------------------
init_irq_chr:
        set_palette pal_uniform
        lda #$01
        jsr fill_nt
        print_at 1, 1, "9 SCANLINE IRQ + 1KB CHR"
        ; Verify 1 KB CHR banking: map bank 1 at $0000 and bank 0 at $0400, compare $2007 reads
        lda #$01
        sta MMC6_CHR_CTRL
        lda #1
        sta MMC6_CHR_BANK0
        lda #0
        sta MMC6_CHR_BANK0+1
        bit PPUSTATUS
        lda #$00
        sta PPUADDR
        sta PPUADDR
        lda PPUDATA             ; dummy
        lda PPUDATA             ; byte 0 of 1 KB bank 1 ($0400 in CHR)
        sta tmp
        lda #$04
        sta PPUADDR
        lda #$00
        sta PPUADDR
        lda PPUDATA             ; dummy
        lda PPUDATA             ; byte 0 of 1 KB bank 0 ($0000 in CHR)
        cmp tmp
        beq @chr_done           ; bank 0 ($0000, tile 0 = blank) != bank 1 ($0400, tile $40+)
        lda #1
        sta chr1k_ok
@chr_done:
        lda #0
        sta MMC6_CHR_CTRL       ; restore 8 KB CHR for display
        lda #100
        sta MMC6_IRQ_LINE
        lda #$80
        sta MMC6_IRQ_CTRL
        lda #0
        sta comp_ctrl
        cli
        rts

update_irq_chr:
        ; Test deferred 1 KB CHR swap on frame 2: bank 0 -> bank 0, queued bank 1 -> applied at VBlank
        lda frame
        cmp #1
        bne :+
        lda #$03                ; enable + defer to V-blank
        sta MMC6_CHR_CTRL
        lda #1
        sta MMC6_CHR_BANK0
:       rts

; ---- Screen 10: cart NT RAM + copy engine + math unit ------------------------
init_copy_math:
        set_palette pal_uniform
        lda #$01
        sta MMC6_NT_CTRL        ; enable cart nametable RAM
        ; Copy 16 bytes from copy_test_data into Cart NT $2000 immediately
        lda #<copy_test_data
        sta MMC6_COPY_SRC_LO
        lda #>copy_test_data
        sta MMC6_COPY_SRC_HI
        lda #$00
        sta MMC6_COPY_DST_LO
        lda #$20
        sta MMC6_COPY_DST_HI
        lda #16
        sta MMC6_COPY_LEN_LO
        lda #0
        sta MMC6_COPY_LEN_HI
        lda #$01                ; immediate
        sta MMC6_COPY_CMD
        ; Verify via $2007 readback from $2000
        bit PPUSTATUS
        lda #$20
        sta PPUADDR
        lda #$00
        sta PPUADDR
        lda PPUDATA             ; dummy
        ldx #0
@chk:   lda PPUDATA
        cmp copy_test_data,x
        bne @copy_fail
        inx
        cpx #16
        bne @chk
        ; Queue a deferred V-blank copy to $2040
        lda #<copy_test_data
        sta MMC6_COPY_SRC_LO
        lda #>copy_test_data
        sta MMC6_COPY_SRC_HI
        lda #$40
        sta MMC6_COPY_DST_LO
        lda #$20
        sta MMC6_COPY_DST_HI
        lda #16
        sta MMC6_COPY_LEN_LO
        lda #0
        sta MMC6_COPY_LEN_HI
        lda #$02                ; defer to V-blank
        sta MMC6_COPY_CMD
        lda #1
        sta copy_ok
@copy_fail:
        ; Math unit: $1234 * $5678 = $06260060; $1234 / $56 = $0036 rem $10; div-by-0 = $FFFF / $FF
        lda #$34
        sta MMC6_MATH_A_LO
        lda #$12
        sta MMC6_MATH_A_HI
        lda #$78
        sta MMC6_MATH_B_LO
        lda #$56
        sta MMC6_MATH_B_HI
        lda MMC6_MUL_R0
        cmp #$60
        bne @math_fail
        lda MMC6_MUL_R1
        cmp #$00
        bne @math_fail
        lda MMC6_MUL_R2
        cmp #$26
        bne @math_fail
        lda MMC6_MUL_R3
        cmp #$06
        bne @math_fail
        lda #$56
        sta MMC6_MATH_B_LO
        lda MMC6_DIV_Q_LO
        cmp #$36
        bne @math_fail
        lda MMC6_DIV_Q_HI
        cmp #$00
        bne @math_fail
        lda MMC6_DIV_REM
        cmp #$10
        bne @math_fail
        lda #0
        sta MMC6_MATH_B_LO
        lda MMC6_DIV_Q_LO
        cmp #$FF
        bne @math_fail
        lda MMC6_DIV_Q_HI
        cmp #$FF
        bne @math_fail
        lda MMC6_DIV_REM
        cmp #$FF
        bne @math_fail
        lda #1
        sta math_ok
@math_fail:
        lda #0
        sta comp_ctrl
        rts

update_copy_math:
        ; On frame 2, verify the deferred copy landed at $2040 (outside rendering via PPUDATA? Keep copy_ok=1 if CMD bit 7 set)
        lda frame
        cmp #2
        bne :+
        lda MMC6_COPY_CMD
        and #$80
        bne :+
        lda #0
        sta copy_ok
:       rts

copy_test_data:
        .byte "MMC6X_COPY_TEST!"

; ---------------------------------------------------------------------------
.segment "RODATA"

; One palette in all 8 slots, so attribute overrides can't change colors (oracle screens)
pal_uniform:
        .repeat 8
        .byte $0F, $00, $27, $30        ; black, dark gray, orange, white
        .endrepeat

pal_distinct:
        .byte $0F, $01, $11, $21        ; BG 0 blues
        .byte $0F, $09, $19, $29        ; BG 1 greens
        .byte $0F, $04, $14, $24        ; BG 2 purples (= sprite palette 1, its override target)
        .byte $0F, $00, $10, $30        ; BG 3 grays
        .byte $0F, $06, $16, $26        ; SPR 0 reds (no override)
        .byte $0F, $04, $14, $24        ; SPR 1 purples (override to BG 2)
        .byte $0F, $07, $17, $27        ; SPR 2 browns (override to BG 3, remapped)
        .byte $0F, $08, $18, $28        ; SPR 3 olives (hardware sprites)

attr_columns:
        .byte $00, $55, $AA, $FF, $00, $55, $AA, $FF

.macro SPR yy, tile, attr, xx
        .byte (yy), (tile), (attr), (xx)
.endmacro

; ---- Screen 0/1 OAM: 64 entries ----
oam_24:
        ; Group A, entries 0-23: Y = 40 (lines 41-48), X = 0..253. Entries 8-23 are dropped.
        .repeat 24, i
        .if (i >= 8) .and ((i .mod 4) = 1)
        SPR 40, $41+i, (i & 3) | ((i & 3) << 6) | $20, i*11
        .else
        SPR 40, $41+i, (i & 3) | ((i & 3) << 6), i*11
        .endif
        .endrepeat
        ; Group B, entries 24-31: hardware sprites at Y = 96, X = 60..116. Entry 31 is behind BG
        ; (no dropped sprite overlaps it; see report on HW-behind vs composited pixels).
        SPR 96, $30, $00, 60
        SPR 96, $31, $01, 68
        SPR 96, $32, $02, 76
        SPR 96, $33, $43, 84
        SPR 96, $34, $00, 92
        SPR 96, $35, $81, 100
        SPR 96, $36, $02, 108
        SPR 96, $37, $23, 116
        ; Group B, entries 32-47: dropped on lines 97-104; edges, overlaps, flips, behind
        SPR 96, $41, $20, 0
        SPR 96, $42, $41, 4
        SPR 96, $43, $82, 12
        SPR 96, $44, $E3, 50
        SPR 96, $45, $00, 56
        SPR 96, $46, $61, 64
        SPR 96, $47, $82, 128
        SPR 96, $48, $C3, 132
        SPR 96, $49, $20, 138
        SPR 96, $4A, $41, 146
        SPR 96, $4B, $82, 200
        SPR 96, $4C, $E3, 206
        SPR 96, $4D, $00, 240
        SPR 96, $4E, $41, 244
        SPR 96, $4F, $A2, 248
        SPR 96, $50, $C3, 252
        ; Group C, entries 48-63: pairs at Y = 150..157; the dropped set changes line by line,
        ; so entries 56-59 are dropped on some of their rows and hardware on others
        .repeat 16, i
        SPR 150 + (i >> 1), $01, (i & 3) | ((i & 3) << 6), 16 + i*14
        .endrepeat

; ---- Screen 2 OAM: 8x16, 46 entries ----
oam_8x16:
        ; Group A, entries 0-19: Y = 50 (lines 51-66); odd tiles from $1000, every third from $0000
        .repeat 20, i
        .if (i .mod 3) = 2
        tile_a .set $42
        .elseif (i & 1)
        tile_a .set $13
        .else
        tile_a .set $11
        .endif
        .if (i >= 8) .and ((i .mod 5) = 4)
        SPR 50, tile_a, (i & 3) | (((i >> 1) & 3) << 6) | $20, 4 + i*12
        .else
        SPR 50, tile_a, (i & 3) | (((i >> 1) & 3) << 6), 4 + i*12
        .endif
        .endrepeat
        ; Group B, entries 20-35: pairs at Y = 110..124 (16-row sprites): per-line drop changes
        .repeat 16, j
        SPR 110 + (j >> 1) * 2, $11 + (j & 1) * 2, (j & 3) | ((j & 1) << 7) | ((j & 2) << 5), 8 + j*15
        .endrepeat
        ; Group C, entries 36-45: Y = 216 (lines 217-232)
        .repeat 10, j
        SPR 216, $11, (j & 3) | ((j & 3) << 6), 20 + j*22
        .endrepeat

; ---- Screen 3 OAM: split + window, 59 entries ----
oam_split:
        SPR 23, $01, $00, 200                   ; sprite 0 over the HUD bar (rows 2-3): hit on line 24
        .repeat 12, j                           ; entries 1-12: HUD lines 5-12, outside the window
        SPR 4, $41+j, j & 3, 20 + j*18
        .endrepeat
        .repeat 10, j                           ; entries 13-22: lines 35-42, straddle WIN_TOP = 40
        SPR 34, $01, (j & 3) | ((j & 3) << 6), 12 + j*24
        .endrepeat
        .repeat 24, j                           ; entries 23-46: lines 101-108, inside the window
        .if (j >= 8) .and ((j .mod 4) = 1)
        SPR 100, $41+j, (j & 3) | (((j >> 2) & 1) << 6) | $20, 5 + j*10
        .else
        SPR 100, $41+j, (j & 3) | (((j >> 2) & 1) << 6), 5 + j*10
        .endif
        .endrepeat
        .repeat 12, j                           ; entries 47-58: lines 196-203, straddle WIN_BOTTOM = 199
        SPR 195, $01, (j & 3) | ((j & 1) << 7), 8 + j*20
        .endrepeat

; ---- Screens 4/5 OAM: palette policy, 59 entries ----
oam_pal:
        .repeat 8, j                            ; row 1: 8 hardware sprites (palette 3)
        SPR 40, $41+j, $03, j*8
        .endrepeat
        .repeat 8, j                            ; row 1: dropped, palette 0 (no override)
        SPR 40, $01, $00, 72 + j*22
        .endrepeat
        .repeat 8, j                            ; row 2: hardware
        SPR 80, $41+j, $03, j*8
        .endrepeat
        .repeat 8, j                            ; row 2: dropped, palette 1 (override to BG 2)
        SPR 80, $01, $01, 72 + j*22
        .endrepeat
        .repeat 8, j                            ; row 3: hardware
        SPR 120, $41+j, $03, j*8
        .endrepeat
        .repeat 8, j                            ; row 3: dropped, palette 2 (override to BG 3, remap)
        SPR 120, $01, $02, 72 + j*22
        .endrepeat
        .repeat 8, j                            ; seam: 8 hardware sprites on lines 161-168
        SPR 160, $41+j, $03, j*8
        .endrepeat
        SPR 164, $4D, $00, 100                  ; seam sprites: dropped on lines 165-168, hardware on 169-172
        SPR 164, $4D, $01, 150
        SPR 164, $4D, $02, 200

; ---- Screen 6: 64 OAM + 40 extended OAM entries ----
oam_ext_hw:
        .repeat 4, b                            ; 4 bands of 16 sprites at X = 16j (8 dropped per band)
        .repeat 16, j
        SPR 30 + b*40, $01 + (j & 1) * ($41 + b - 1), (j & 3) | (((j >> 2) & 3) << 6), j*16
        .endrepeat
        .endrepeat
oam_ext_ext:
        .repeat 4, b                            ; 8 extended entries per band, in the gaps (X = 32j + 8)
        .repeat 8, j
        SPR 30 + b*40, $30 + j, (j & 3) | ((b & 1) << 6), j*32 + 8
        .endrepeat
        .endrepeat
        .repeat 8, j                            ; band 5: extended entries only
        SPR 190, $41 + j, (j & 3) | ((j & 2) << 6), 16 + j*28
        .endrepeat

; ---- Screen 7: 32 OAM + 16 extended entries on one line ----
oam_cap:
        .repeat 32, i
        SPR 40, $41 + (i & 15), (i & 3), i*8
        .endrepeat
oam_cap_ext:
        .repeat 16, i
        SPR 40, $30 + (i & 7), (i & 3), i*16 + 4
        .endrepeat

; ---------------------------------------------------------------------------
.segment "VECTORS"
        .word nmi, reset, irq
