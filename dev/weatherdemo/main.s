; Mmc6x Particle & Weather Engine Demo
; NES 2.0 mapper 3840, 16 KB PRG-ROM, 8 KB CHR-ROM.
; Controls:
;   Left/Right : cycle weather mode (0=SNOW, 1=RAIN, 2=EMBERS, 3=METEORS)
;   Start / A  : toggle Mmc6x compositor ON/OFF
;   Select     : toggle PALREMAP ($3F bright highlight vs $39 identity)

.include "../testrom/mmc6.inc"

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
NUM_MODES = 4

; ---- zero page ----
ptr         = $00     ; 2 bytes
tmp         = $02
tmp2        = $03
frame       = $04
nmi_count   = $05
pad         = $06
pad_old     = $07
weather     = $08     ; 0..3
comp_on     = $09     ; 1 = ON, 0 = OFF
remap_hi    = $0A     ; 1 = $3F, 0 = $39
seed        = $0B
hud_dirty   = $0C
rows_lo     = $0D
rows_hi     = $0E
max_drop    = $0F

; ---- RAM ($0300-$04FF): 64 particle velocities & phases ----
ptcl_vx     = $0300   ; 64 bytes (signed or speed)
ptcl_vy     = $0340   ; 64 bytes
ptcl_phase  = $0380   ; 64 bytes

; ---------------------------------------------------------------------------
.segment "HEADER"
        .byte "NES", $1A
        .byte 1                         ; 16 KB PRG-ROM
        .byte 1                         ; 8 KB CHR-ROM
        .byte MMC6_HDR_FLAGS6_HI | $01
        .byte MMC6_HDR_FLAGS7
        .byte MMC6_HDR_BYTE8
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
@clr:   sta $00,x
        sta $0300,x
        sta $0400,x
        inx
        bne @clr

        lda #$FF
        ldx #0
@clroam:
        sta OAM,x
        sta MMC6_EXT_OAM,x
        inx
        bne @clroam

@vb2:   bit PPUSTATUS
        bpl @vb2

        ; MMC1 init: vertical mirroring, PRG mode 3, 8 KB CHR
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

        ; Mmc6x init
        mmc6_defaults
        mmc6_window 24, 239             ; protect top 3-row HUD
        lda #$01
        sta MMC6_NT_CTRL                ; enable Cart Nametable RAM
        sta comp_on
        sta remap_hi
        lda #$29
        sta seed

        ; Initialize 1 KB CHR banking (banks 0..7 = 0..7)
        lda #$01
        sta MMC6_CHR_CTRL
        ldx #0
@chr:   txa
        sta MMC6_CHR_BANK0,x
        inx
        cpx #8
        bne @chr

        ; Copy scenic nametable into Cart NT $2000 using Copy Engine
        lda #<scene_nt
        sta MMC6_COPY_SRC_LO
        lda #>scene_nt
        sta MMC6_COPY_SRC_HI
        lda #$00
        sta MMC6_COPY_DST_LO
        lda #$20
        sta MMC6_COPY_DST_HI
        lda #<1024
        sta MMC6_COPY_LEN_LO
        lda #>1024
        sta MMC6_COPY_LEN_HI
        lda #$01                        ; immediate copy
        sta MMC6_COPY_CMD

        ; Place 2 hardware sprites (traveler + lantern) on the ground at Y=184
        lda #184
        sta OAM+0
        lda #$85
        sta OAM+1
        lda #$00
        sta OAM+2
        lda #120
        sta OAM+3

        lda #0
        sta weather
        jsr setup_weather

        lda #$88                        ; NMI on, BG $0000, SPR $1000
        sta PPUCTRL
        lda #$1E                        ; BG + SPR
        sta PPUMASK

main_loop:
        jsr wait_nmi
        inc frame
        jsr read_pad
        jsr update_particles
        jsr animate_water
        jmp main_loop

; A = value, X = high byte ($80/$A0/$C0/$E0)
mmc1_write:
        stx ptr+1
        ldy #0
        sty ptr
        ldy #5
@l:     sta (ptr),y
        lsr a
        dey
        bne @l
        rts

wait_nmi:
        lda nmi_count
@l:     cmp nmi_count
        beq @l
        rts

; Simple LFSR PRNG -> A
rng:
        lda seed
        asl a
        bcc :+
        eor #$1D
:       sta seed
        rts

; ---------------------------------------------------------------------------
; NMI: OAM DMA + HUD text + palette update
nmi:
        pha
        txa
        pha
        tya
        pha

        lda #0
        sta OAMADDR
        lda #>OAM
        sta OAMDMA

        ; Latch debug counters
        lda MMC6_DBG_ROWS_LO
        sta rows_lo
        lda MMC6_DBG_ROWS_HI
        sta rows_hi
        lda MMC6_DBG_MAX_DROP
        sta max_drop

        ; Apply CTRL & PALREMAP
        lda comp_on
        beq @off
        lda #MMC6_CTRL_MASTER | MMC6_CTRL_EXTOAM
        bne @setc
@off:   lda #0
@setc:  sta MMC6_CTRL

        lda remap_hi
        beq @id
        lda #$3F                        ; all particle colors -> BG color 3 (crisp white/gold, zero clash)
        bne @setr
@id:    lda #MMC6_REMAP_IDENTITY
@setr:  ldx #3
@rl:    sta MMC6_PALREMAP,x
        dex
        bpl @rl

        ; Update HUD status line if needed or every 8 frames for counters
        lda hud_dirty
        bne @do_hud
        lda frame
        and #$07
        bne @scroll
@do_hud:
        jsr draw_hud
        lda #0
        sta hud_dirty

@scroll:
        bit PPUSTATUS
        lda #0
        sta PPUSCROLL
        sta PPUSCROLL
        lda #$88
        sta PPUCTRL
        lda #$1E
        sta PPUMASK

        inc nmi_count
        pla
        tay
        pla
        tax
        pla
irq:    rti

; ---------------------------------------------------------------------------
; Read controller 1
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
        and pad
        sta tmp

        ; Right: next weather mode
        lsr a
        bcc @no_r
        inc weather
        lda weather
        cmp #NUM_MODES
        bcc :+
        lda #0
        sta weather
:       jmp setup_weather
@no_r:
        ; Left: prev weather mode
        lsr a
        bcc @no_l
        dec weather
        bpl :+
        lda #NUM_MODES-1
        sta weather
:       jmp setup_weather
@no_l:
        ; Select: toggle PALREMAP
        lda tmp
        and #$20
        beq @no_sel
        lda remap_hi
        eor #$01
        sta remap_hi
        lda #1
        sta hud_dirty
@no_sel:
        ; Start or A: toggle compositor
        lda tmp
        and #$90
        beq @done
        lda comp_on
        eor #$01
        sta comp_on
        lda #1
        sta hud_dirty
@done:  rts

; ---------------------------------------------------------------------------
; Setup weather mode: palette + 64 particles in EXT_OAM
setup_weather:
        ; Turn off rendering briefly to load palette cleanly
        lda #0
        sta PPUMASK
        bit PPUSTATUS
        lda #$3F
        sta PPUADDR
        lda #$00
        sta PPUADDR

        lda weather
        asl a
        tax
        lda pal_table,x
        sta ptr
        lda pal_table+1,x
        sta ptr+1
        ldy #0
@pl:    lda (ptr),y
        sta PPUDATA
        iny
        cpy #32
        bne @pl

        ; Init 64 particles in MMC6_EXT_OAM
        ldx #0
        ldy #0
@pt:    jsr rng
        and #$BF                        ; Y: 24..215
        clc
        adc #24
        sta MMC6_EXT_OAM,y              ; Y

        ; Tile per weather mode
        lda weather
        beq @t_snow
        cmp #1
        beq @t_rain
        cmp #2
        beq @t_ember
        lda #$84                        ; meteor
        bne @set_t
@t_snow:
        txa
        and #$01
        clc
        adc #$80                        ; $80 or $81
        bne @set_t
@t_rain:
        lda #$82
        bne @set_t
@t_ember:
        lda #$83
@set_t: sta MMC6_EXT_OAM+1,y            ; tile
        lda #$00
        sta MMC6_EXT_OAM+2,y            ; attr
        jsr rng
        sta MMC6_EXT_OAM+3,y            ; X

        ; Depth layer (1..3) -> speed via Math Unit
        txa
        and #$03
        clc
        adc #1
        sta MMC6_MATH_A_LO
        lda #0
        sta MMC6_MATH_A_HI
        lda #1
        sta MMC6_MATH_B_LO
        lda #0
        sta MMC6_MATH_B_HI
        lda MMC6_MUL_R0
        sta ptcl_vy,x
        sta ptcl_vx,x
        jsr rng
        sta ptcl_phase,x

        iny
        iny
        iny
        iny
        inx
        cpx #64
        bne @pt

        lda #1
        sta hud_dirty
        jsr draw_hud
        bit PPUSTATUS
        lda #0
        sta PPUSCROLL
        sta PPUSCROLL
        lda #$1E
        sta PPUMASK
        rts

; ---------------------------------------------------------------------------
; Update 64 EXT_OAM particles per frame
update_particles:
        ldx #0
        ldy #0
@loop:
        lda weather
        beq @snow
        cmp #1
        beq @rain
        cmp #2
        beq @ember

        ; Mode 3: Meteors (fast diagonal down-left)
        lda MMC6_EXT_OAM,y
        clc
        adc ptcl_vy,x
        adc #2
        cmp #224
        bcc :+
        lda #24
:       sta MMC6_EXT_OAM,y
        lda MMC6_EXT_OAM+3,y
        sec
        sbc ptcl_vx,x
        sbc #2
        sta MMC6_EXT_OAM+3,y
        jmp @next

@snow:
        ; Mode 0: Snow (gentle fall + sine-ish sway)
        lda MMC6_EXT_OAM,y
        clc
        adc ptcl_vy,x
        cmp #224
        bcc :+
        lda #24
:       sta MMC6_EXT_OAM,y
        inc ptcl_phase,x
        lda ptcl_phase,x
        and #$1F
        cmp #$10
        bcc @sw_r
        lda MMC6_EXT_OAM+3,y
        sec
        sbc #1
        sta MMC6_EXT_OAM+3,y
        jmp @next
@sw_r:  lda MMC6_EXT_OAM+3,y
        clc
        adc #1
        sta MMC6_EXT_OAM+3,y
        jmp @next

@rain:
        ; Mode 1: Rain (fast fall + slight wind left)
        lda MMC6_EXT_OAM,y
        clc
        adc ptcl_vy,x
        adc #3
        cmp #224
        bcc :+
        lda #24
:       sta MMC6_EXT_OAM,y
        lda MMC6_EXT_OAM+3,y
        sec
        sbc #1
        sta MMC6_EXT_OAM+3,y
        jmp @next

@ember:
        ; Mode 2: Embers (rise up + flicker sway)
        lda MMC6_EXT_OAM,y
        sec
        sbc ptcl_vy,x
        cmp #24
        bcs :+
        lda #220
:       sta MMC6_EXT_OAM,y
        inc ptcl_phase,x
        lda ptcl_phase,x
        and #$0F
        cmp #$08
        bcc :+
        lda MMC6_EXT_OAM+3,y
        clc
        adc #1
        sta MMC6_EXT_OAM+3,y
        jmp @next
:       lda MMC6_EXT_OAM+3,y
        sec
        sbc #1
        sta MMC6_EXT_OAM+3,y

@next:
        iny
        iny
        iny
        iny
        inx
        cpx #64
        beq :+
        jmp @loop
:

        ; Gentle traveler pacing back and forth on ground
        lda frame
        and #$01
        bne :+
        lda frame
        and #$40
        beq @tr_r
        dec OAM+3
        rts
@tr_r:  inc OAM+3
:       rts

; ---------------------------------------------------------------------------
; Animate water tiles using V-blank-deferred 1 KB CHR banking ($5030/$5031)
animate_water:
        lda frame
        and #$0F
        bne @done
        lda #$03                        ; 1 KB CHR enable + defer to V-blank
        sta MMC6_CHR_CTRL
        lda frame
        and #$10
        beq @b0
        lda #2
        bne @setb
@b0:    lda #0
@setb:  sta MMC6_CHR_BANK0
@done:  rts

; ---------------------------------------------------------------------------
; Draw HUD in top 2 rows ($2021 and $2041)
draw_hud:
        bit PPUSTATUS
        lda #$20
        sta PPUADDR
        lda #$21
        sta PPUADDR
        lda weather
        asl a
        tax
        lda mode_names,x
        sta ptr
        lda mode_names+1,x
        sta ptr+1
        ldy #0
@hl:    lda (ptr),y
        beq @hud2
        sta PPUDATA
        iny
        bne @hl
@hud2:
        lda #$20
        sta PPUADDR
        lda #$41
        sta PPUADDR
        ldx #0
@h2:    lda hud_line2,x
        beq @comp_str
        sta PPUDATA
        inx
        bne @h2
@comp_str:
        lda comp_on
        beq @c_off
        lda #'O'
        sta PPUDATA
        lda #'N'
        sta PPUDATA
        lda #' '
        sta PPUDATA
        jmp @rows_num
@c_off: lda #'O'
        sta PPUDATA
        lda #'F'
        sta PPUDATA
        lda #'F'
        sta PPUDATA
@rows_num:
        lda #' '
        sta PPUDATA
        lda #'R'
        sta PPUDATA
        lda #':'
        sta PPUDATA
        lda rows_hi
        jsr print_hex
        lda rows_lo
        jsr print_hex
        rts

print_hex:
        pha
        lsr a
        lsr a
        lsr a
        lsr a
        jsr @nib
        pla
        and #$0F
@nib:   cmp #10
        bcc :+
        adc #6
:       adc #'0'
        sta PPUDATA
        rts

; ---------------------------------------------------------------------------
.segment "RODATA"

mode_names:
        .word str_snow, str_rain, str_ember, str_meteor
str_snow:   .byte "MODE 1: BLIZZARD SNOW   ", 0
str_rain:   .byte "MODE 2: DRIVING RAIN    ", 0
str_ember:  .byte "MODE 3: VOLCANIC EMBERS ", 0
str_meteor: .byte "MODE 4: METEOR SHOWER   ", 0
hud_line2:  .byte "MMC6:", 0

pal_table:
        .word pal_snow, pal_rain, pal_ember, pal_meteor

pal_snow:
        .byte $0F, $11, $21, $30        ; BG 0: night sky + white stars/text
        .byte $0F, $00, $10, $30        ; BG 1: mountains + snowcaps
        .byte $0F, $0B, $1B, $30        ; BG 2: pine/water + white highlight
        .byte $0F, $11, $21, $30        ; BG 3
        .byte $0F, $16, $27, $30        ; SPR 0: traveler lantern
        .byte $0F, $11, $21, $30
        .byte $0F, $11, $21, $30
        .byte $0F, $11, $21, $30

pal_rain:
        .byte $0F, $01, $11, $31        ; BG 0: storm sky + light blue highlight
        .byte $0F, $00, $10, $31        ; BG 1: wet rock
        .byte $0F, $0C, $1C, $31        ; BG 2: rain-lashed water
        .byte $0F, $01, $11, $31
        .byte $0F, $16, $27, $30
        .byte $0F, $01, $11, $31
        .byte $0F, $01, $11, $31
        .byte $0F, $01, $11, $31

pal_ember:
        .byte $0F, $06, $16, $37        ; BG 0: smoky sky + warm gold highlight
        .byte $0F, $07, $17, $37        ; BG 1: volcanic rock
        .byte $0F, $16, $27, $37        ; BG 2: glowing lava
        .byte $0F, $06, $16, $37
        .byte $0F, $16, $27, $30
        .byte $0F, $06, $16, $37
        .byte $0F, $06, $16, $37
        .byte $0F, $06, $16, $37

pal_meteor:
        .byte $0F, $02, $12, $30        ; BG 0: deep space + white stars
        .byte $0F, $03, $13, $30        ; BG 1: purple ridges
        .byte $0F, $01, $11, $30        ; BG 2: night lake
        .byte $0F, $02, $12, $30
        .byte $0F, $16, $27, $30
        .byte $0F, $02, $12, $30
        .byte $0F, $02, $12, $30
        .byte $0F, $02, $12, $30

; Scenic 32x30 nametable + 64-byte attribute table (1024 bytes)
scene_nt:
        ; Rows 0-2: HUD bar (blank)
        .repeat 3*32
        .byte $00
        .endrepeat
        ; Rows 3-13: Starry sky
        .repeat 11*32, i
        .if ((i * 7 + (i / 32) * 11) .mod 37) = 0
        .byte $07
        .else
        .byte $00
        .endif
        .endrepeat
        ; Rows 14-18: Mountains
        .repeat 5, r
        .repeat 32, c
        .if ((c + r) .mod 8) < (4 - r/2)
        .byte $00
        .elseif ((c + r) .mod 8) = (4 - r/2)
        .byte $03
        .else
        .byte $04
        .endif
        .endrepeat
        .endrepeat
        ; Rows 19-21: Pine treeline + castle bricks
        .repeat 3*32, i
        .if (i .mod 4) = 1
        .byte $05
        .elseif (i .mod 9) = 0
        .byte $08
        .else
        .byte $04
        .endif
        .endrepeat
        ; Row 22: Grass top
        .repeat 32
        .byte $02
        .endrepeat
        ; Rows 23-25: Solid ground
        .repeat 3*32
        .byte $01
        .endrepeat
        ; Rows 26-29: Animated water (tile $06)
        .repeat 4*32
        .byte $06
        .endrepeat
        ; Attributes (64 bytes): rows 0-11 pal 0, 12-19 pal 1, 20-29 pal 2
        .repeat 24
        .byte $00
        .endrepeat
        .repeat 16
        .byte $55
        .endrepeat
        .repeat 24
        .byte $AA
        .endrepeat

; ---------------------------------------------------------------------------
.segment "VECTORS"
        .word nmi, reset, irq
