; Mmc3x Tier 1 + Tier 2 Feature Showcase
; NES 2.0 mapper 3840 ($F00), 16 KB PRG-ROM, 16 KB CHR-ROM.
;
; Controls:
;   Left/Right : cycle scene (0..5)
;     0: LINE RESCUE   - 24 sprites on shared lines (Tier 1)
;     1: WHOLE-SPRITE  - 6x 2x2 Dragons via $5200 OAM_OUT (Tier 1)
;     2: AUTO-WEATHER  - 64 zero-CPU particles via EXT_PHYS $5300 (Tier 2A)
;     3: PARALLAX      - camera-synced 1/2x & 1/4x EXT_OAM layers (Tier 2A)
;     4: METASPRITE    - PRG-to-OAM_OUT/EXT_OAM expander $5040 (Tier 2B)
;     5: MAX COMPLEX   - all Tier 1 + Tier 2 features together
;   A / Start  : toggle Mmc3x compositor ON / OFF
;   Select     : toggle PALREMAP ($3F bright vs $39 identity)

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
NUM_SCENES = 7

; ---- zero page ----
ptr       = $00     ; 2 bytes
tmp       = $02
tmp2      = $03
frame     = $04
nmi_flag  = $05
pad       = $06
pad_old   = $07
scene     = $08
comp_on   = $09
remap_hi  = $0A
hud_dirty = $0B
rows_lo   = $0C
rows_hi   = $0D
max_drop  = $0E
scroll_x  = $0F
scroll_nt = $10
dma_page  = $11
math_val  = $12
hud_scene_dirty = $13
irq_stage       = $14

; ---------------------------------------------------------------------------
.segment "HEADER"
        .byte "NES", $1A
        .byte 1                         ; 16 KB PRG-ROM
        .byte 2                         ; 16 KB CHR-ROM (16 x 1 KB)
        .byte MMC3X_HDR_FLAGS6_HI | $01  ; vertical mirroring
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
@clr:   sta $00,x
        sta $0300,x
        inx
        bne @clr

        lda #$FF
        ldx #0
@clroam:
        sta OAM,x
        sta MMC3X_EXT_OAM,x
        inx
        bne @clroam

@vb2:   bit PPUSTATUS
        bpl @vb2

        ; MMC3 init: vertical mirroring, 8 KB identity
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

        ; Mmc3x init
        mmc3x_defaults
        mmc3x_window 25, 239             ; protect top 3-row HUD
        lda #$01
        sta MMC3X_NT_CTRL                ; enable Cart Nametable RAM
        sta MMC3X_CHR_CTRL               ; enable 1 KB CHR banking
        sta comp_on
        lda #0
        sta remap_hi                    ; default to identity PALREMAP ($39) for true color preservation
        lda #$02
        sta dma_page

        ldx #0
@chr1k:
        txa
        sta MMC3X_CHR_BANK0,x
        inx
        cpx #8
        bne @chr1k

        ; Load palette ($3F00-$3F1F)
        bit PPUSTATUS
        lda #$3F
        sta PPUADDR
        lda #$00
        sta PPUADDR
        ldx #0
@pal:   lda palette_data,x
        sta PPUDATA
        inx
        cpx #32
        bne @pal

        ; Draw background into both nametables ($2000 and $2400)
        jsr draw_world

        ; Initialize scene 0
        jsr init_scene

        ; Enable NMI + rendering
        lda #$80
        sta PPUCTRL
        lda #$1E
        sta PPUMASK
        cli

mainloop:
        lda #0
        sta nmi_flag
@wait:  lda nmi_flag
        beq @wait

        jsr read_pad
        jsr handle_input
        jsr update_scene

        ; Read debug counters (latched at NMI)
        lda MMC3X_DBG_ROWS_LO
        sta rows_lo
        lda MMC3X_DBG_ROWS_HI
        sta rows_hi
        lda MMC3X_DBG_MAX_DROP
        sta max_drop

        ; Math unit demo: math_val = (frame * 3) & $FF
        lda frame
        sta MMC3X_MATH_A_LO
        lda #0
        sta MMC3X_MATH_A_HI
        lda #3
        sta MMC3X_MATH_B_LO
        lda #0
        sta MMC3X_MATH_B_HI
        lda MMC3X_MUL_R0
        sta math_val

        lda #1
        sta hud_dirty
        inc frame
        jmp mainloop

; ---------------------------------------------------------------------------
; Input handling
; ---------------------------------------------------------------------------
read_pad:
        lda pad
        sta pad_old
        lda #1
        sta JOY1
        lda #0
        sta JOY1
        ldx #8
@loop:  lda JOY1
        lsr a
        rol pad
        dex
        bne @loop
        rts

handle_input:
        lda pad
        eor pad_old
        and pad
        sta tmp                 ; newly pressed bits

        ; Right: next scene
        lda tmp
        and #$01
        beq @chk_left
        inc scene
        lda scene
        cmp #NUM_SCENES
        bcc @sc_chg
        lda #0
        sta scene
@sc_chg:
        jsr init_scene
        rts

@chk_left:
        lda tmp
        and #$02
        beq @chk_toggle
        dec scene
        bpl @sc_chg
        lda #NUM_SCENES - 1
        sta scene
        jmp @sc_chg

@chk_toggle:
        ; A ($80) or Start ($10): toggle compositor
        lda tmp
        and #$90
        beq @chk_sel
        lda comp_on
        eor #$01
        sta comp_on
        jsr apply_ctrl
        rts

@chk_sel:
        ; Select ($20): toggle PALREMAP
        lda tmp
        and #$20
        beq @done
        lda remap_hi
        eor #$01
        sta remap_hi
        ; Enable PALMAP color preservation by default across all scenes
        mmc3x_palmap 0, 3        ; SP0 -> BG3 (red/orange)
        mmc3x_palmap 1, 1        ; SP1 -> BG1 (green)
        mmc3x_palmap 2, 0        ; SP2 -> BG0 (blue/white)
        mmc3x_palmap 3, 3        ; SP3 -> BG3 (red/orange)

        jsr apply_palremap
@done:  rts

; ---------------------------------------------------------------------------
; Apply CTRL and PALREMAP for current scene
; ---------------------------------------------------------------------------
apply_palremap:
        lda remap_hi
        beq @id
        mmc3x_palremap 0, 3, 3, 3
        mmc3x_palremap 1, 2, 3, 3
        mmc3x_palremap 2, 1, 2, 3
        mmc3x_palremap 3, 2, 3, 3
        rts
@id:    mmc3x_palremap 0, 1, 2, 3
        mmc3x_palremap 1, 1, 2, 3
        mmc3x_palremap 2, 1, 2, 3
        mmc3x_palremap 3, 1, 2, 3
        rts

apply_ctrl:
        lda comp_on
        bne @on
        lda #0
        sta MMC3X_CTRL
        rts
@on:    ldx scene
        lda scene_ctrl,x
        sta MMC3X_CTRL
        rts

; ---------------------------------------------------------------------------
; Initialize scene
; ---------------------------------------------------------------------------
init_scene:
        ; Disable IRQ and auto-particles first
        lda #0
        sta MMC3X_IRQ_CTRL
        sta MMC3X_EXT_CTRL
        sta MMC3X_CHR_BANK0
        sta scroll_x
        sta scroll_nt

        ; Clear OAM, EXT_OAM, EXT_PHYS
        lda #$FF
        ldx #0
@clr:   sta OAM,x
        sta MMC3X_EXT_OAM,x
        lda #0
        sta MMC3X_EXT_PHYS,x
        lda #$FF
        inx
        bne @clr

        ; Enable PALMAP color preservation by default across all scenes
        mmc3x_palmap 0, 3        ; SP0 -> BG3 (red/orange)
        mmc3x_palmap 1, 1        ; SP1 -> BG1 (green)
        mmc3x_palmap 2, 0        ; SP2 -> BG0 (blue/white)
        mmc3x_palmap 3, 3        ; SP3 -> BG3 (red/orange)

        jsr apply_palremap
        jsr apply_ctrl

        ; Default DMA page $02; scenes 1, 5, 6 use $52 (OAM_OUT)
        lda #$02
        sta dma_page
        ldx scene
        cpx #1
        beq @use52
        cpx #5
        beq @use52
        cpx #6
        bne @not52
@use52: lda #$52
        sta dma_page
@not52:

        lda #1
        sta hud_scene_dirty

        lda scene
        beq @s0
        cmp #1
        beq @s1
        cmp #2
        beq @s2
        cmp #3
        beq @s3
        cmp #4
        beq @s4
        cmp #5
        beq @s5
        jmp init_s6

@s0:    rts
@s1:    jmp init_s1
@s2:    jmp init_s2
@s3:    jmp init_s3
@s4:    jmp init_s4
@s5:    rts
@s6:    jmp init_s6

; Scene 1: Whole-Sprite (uses global PALMAP color preservation)
init_s1:
        rts

; Scene 2: BLIZZARD 128 (64 zero-CPU EXT_PHYS + 64 foreground OAM snowflakes)
init_s2:
        ; Map all snow palettes to shared color 3 ($30 white) with palOverride OFF (no attribute clash)
        mmc3x_palremap 0, 3, 3, 3
        mmc3x_palremap 1, 3, 3, 3
        mmc3x_palremap 2, 3, 3, 3
        mmc3x_palremap 3, 3, 3, 3
        ldx #0
        ldy #0                  ; Y = entry * 4
@loop:  txa
        asl a
        asl a
        asl a
        clc
        adc #$20
        sta MMC3X_EXT_OAM+0,y    ; Y
        lda #$18                ; snowflake
        sta MMC3X_EXT_OAM+1,y
        txa
        and #$03
        sta MMC3X_EXT_OAM+2,y    ; attr
        txa
        asl a
        asl a
        eor #$5A
        sta MMC3X_EXT_OAM+3,y    ; X

        ; Foreground 64 snowflakes in $0200 OAM
        txa
        asl a
        asl a
        clc
        adc #$28
        cmp #230
        bcc :+
        sbc #180
:       sta OAM+0,y
        lda #$18
        sta OAM+1,y
        lda #$02                ; SP2 (white/blue)
        sta OAM+2,y
        txa
        asl a
        asl a
        asl a
        eor #$A3
        sta OAM+3,y

        ; EXT_PHYS: vx = 4..11, vy = 10..25, flags = $49 (step + flutter + wrap)
        txa
        and #$07
        clc
        adc #4
        sta MMC3X_EXT_PHYS+0,y
        txa
        and #$0F
        clc
        adc #10
        sta MMC3X_EXT_PHYS+1,y
        lda #$49                ; bit0=step, bit3=flutter, bit6=wrapY
        sta MMC3X_EXT_PHYS+2,y
        lda #0
        sta MMC3X_EXT_PHYS+3,y

        iny
        iny
        iny
        iny
        inx
        cpx #64
        bne @loop

        lda #$05                ; autoStep + autoFlutter
        sta MMC3X_EXT_CTRL
        rts

; Scene 3: RAINSTORM 64 (64 fast diagonal rain streaks via EXT_PHYS)
init_s3:
        mmc3x_palremap 2, 3, 3, 3
        ldx #0
        ldy #0
@loop:  txa
        asl a
        asl a
        clc
        adc #28
        cmp #230
        bcc :+
        sbc #180
:       sta MMC3X_EXT_OAM+0,y
        lda #$19                ; rain streak
        sta MMC3X_EXT_OAM+1,y
        lda #$02
        sta MMC3X_EXT_OAM+2,y
        txa
        asl a
        asl a
        eor #$37
        sta MMC3X_EXT_OAM+3,y

        lda #$E8                ; vx = -1.5 px/frame (-24)
        sta MMC3X_EXT_PHYS+0,y
        txa
        and #$0F
        clc
        adc #40                 ; vy = +2.5..+3.4 px/frame
        sta MMC3X_EXT_PHYS+1,y
        lda #$41                ; step + wrapY
        sta MMC3X_EXT_PHYS+2,y
        lda #0
        sta MMC3X_EXT_PHYS+3,y

        iny
        iny
        iny
        iny
        inx
        cpx #64
        bne @loop

        lda #$01                ; autoStep
        sta MMC3X_EXT_CTRL
        rts

; Scene 4: Camera-synced parallax (16 clouds at 1/2x, 48 falling snow at 1/4x)
init_s4:
        mmc3x_palremap 2, 3, 3, 3
        ldx #0
        ldy #0
@loop:  cpx #16
        bcs @star
        ; Cloud
        txa
        and #$03
        asl a
        asl a
        asl a
        asl a
        clc
        adc #40
        sta MMC3X_EXT_OAM+0,y
        lda #$1B
        sta MMC3X_EXT_OAM+1,y
        lda #$01
        sta MMC3X_EXT_OAM+2,y
        txa
        asl a
        asl a
        asl a
        asl a
        sta MMC3X_EXT_OAM+3,y
        lda #0
        sta MMC3X_EXT_PHYS+0,y
        sta MMC3X_EXT_PHYS+1,y
        lda #$03                ; step + parallaxX (shift 0 = 1/2x)
        sta MMC3X_EXT_PHYS+2,y
        jmp @next
@star:
        txa
        asl a
        asl a
        clc
        adc #32
        cmp #230
        bcc @yok
        sbc #180
@yok:   sta MMC3X_EXT_OAM+0,y
        lda #$18
        sta MMC3X_EXT_OAM+1,y
        lda #$02                ; SP2, in front of BG
        sta MMC3X_EXT_OAM+2,y
        txa
        asl a
        asl a
        asl a
        eor #$33
        sta MMC3X_EXT_OAM+3,y
        lda #0
        sta MMC3X_EXT_PHYS+0,y
        txa
        and #$0F
        clc
        adc #10
        sta MMC3X_EXT_PHYS+1,y   ; falling snow (vy = 10..25)
        lda #$5B                ; step + parallaxX(1/4x) + flutter + wrapY
        sta MMC3X_EXT_PHYS+2,y
@next:  lda #0
        sta MMC3X_EXT_PHYS+3,y
        iny
        iny
        iny
        iny
        inx
        cpx #64
        bne @loop

        lda #$07                ; autoStep + autoParallax + autoFlutter
        sta MMC3X_EXT_CTRL
        ; Enable Scanline IRQ at line 24 so HUD stays static while playfield scrolls
        lda #24
        sta MMC3X_IRQ_LINE
        lda #$80
        sta MMC3X_IRQ_CTRL
        rts

; Scene 6: MAX COMPLEXITY (All Tier 1 + Tier 2 features)
init_s6:
        ; Selective PALMAP: Dragons (SP1) green on black sky; Knights/Embers in OAM_OUT; Snow (SP2) shared $30 white
        mmc3x_palmap_off 0
        mmc3x_palmap 1, 1
        mmc3x_palmap_off 2
        mmc3x_palmap_off 3
        mmc3x_palremap 2, 3, 3, 3

        ; Copy-engine demo: copy a small banner into Cart NT RAM ($22C0)
        lda #<copy_banner
        sta MMC3X_COPY_SRC_LO
        lda #>copy_banner
        sta MMC3X_COPY_SRC_HI
        lda #$C2
        sta MMC3X_COPY_DST_LO
        lda #$22
        sta MMC3X_COPY_DST_HI
        lda #28
        sta MMC3X_COPY_LEN_LO
        lda #0
        sta MMC3X_COPY_LEN_HI
        lda #$02                ; defer to V-blank
        sta MMC3X_COPY_CMD

        ; Setup 32 auto-snowflakes in EXT_OAM slots 32..63 (bytes $80..$FF)
        ldx #32
        ldy #$80
@loop:  txa
        asl a
        asl a
        asl a
        clc
        adc #36
        cmp #230
        bcc @yok
        sbc #180
@yok:   sta MMC3X_EXT_OAM+0,y
        lda #$18                ; snowflake
        sta MMC3X_EXT_OAM+1,y
        lda #$02                ; SP2 (shared $30 white, no override)
        sta MMC3X_EXT_OAM+2,y
        txa
        asl a
        asl a
        asl a
        eor #$A5
        sta MMC3X_EXT_OAM+3,y

        lda #0                  ; vx = 0
        sta MMC3X_EXT_PHYS+0,y
        txa
        and #$0F
        clc
        adc #10                 ; vy = 10..25 (falling snow)
        sta MMC3X_EXT_PHYS+1,y
        lda #$5B                ; step + parallaxX(1/4x) + flutter + wrapY
        sta MMC3X_EXT_PHYS+2,y
        lda #0
        sta MMC3X_EXT_PHYS+3,y

        iny
        iny
        iny
        iny
        inx
        cpx #64
        bne @loop

        lda #$07                ; autoStep + autoParallax + autoFlutter
        sta MMC3X_EXT_CTRL

        ; Enable Scanline IRQ at line 24 for HUD split
        lda #24
        sta MMC3X_IRQ_LINE
        lda #$80
        sta MMC3X_IRQ_CTRL
        rts

; ---------------------------------------------------------------------------
; Per-frame scene updates
; ---------------------------------------------------------------------------
update_scene:
        lda scene
        beq upd_s0
        cmp #1
        bne :+
        jmp upd_s1
:       cmp #2
        bne :+
        jmp upd_s2
:       cmp #3
        bne :+
        jmp upd_s3
:       cmp #4
        bne :+
        jmp upd_s4
:       cmp #5
        bne :+
        jmp upd_s5
:       jmp upd_s6

; Scene 0: 32 orbiting orbs on shared scanlines (CPU writes $0200 OAM)
upd_s0:
        ldx #0
        ldy #0
@loop:  stx tmp
        txa
        asl a
        asl a
        clc
        adc frame
        and #$3F
        tax
        lda sine_y,x
        lsr a
        lsr a
        lsr a
        clc
        adc #100                ; tight Y band so 32 orbs overlap on shared scanlines
        sta OAM+0,y
        lda #$1C                ; orb
        sta OAM+1,y
        lda tmp
        and #$03
        sta OAM+2,y
        lda tmp
        asl a
        asl a
        asl a
        clc
        adc #4
        sta OAM+3,y
        iny
        iny
        iny
        iny
        ldx tmp
        inx
        cpx #32
        bne @loop
        rts

; Scene 1: 12x 2x2 Dragons (48 tiles) at shared Y band so whole dragons demote cleanly
upd_s1:
        ldx #0
        ldy #0
@loop:  stx tmp
        lda frame
        and #$3F
        tax
        lda sine_y,x
        lsr a
        lsr a
        clc
        adc #76
        sta tmp2                ; shared base Y in sky
        ldx tmp
        lda dragon_x,x
        sta ptr                 ; base X

        ; Top-left
        lda tmp2
        sta OAM+0,y
        lda #$14
        sta OAM+1,y
        lda tmp
        and #$03
        sta OAM+2,y
        lda ptr
        sta OAM+3,y
        ; Top-right
        lda tmp2
        sta OAM+4,y
        lda #$15
        sta OAM+5,y
        lda tmp
        and #$03
        sta OAM+6,y
        lda ptr
        clc
        adc #8
        sta OAM+7,y
        ; Bot-left
        lda tmp2
        clc
        adc #8
        sta OAM+8,y
        lda #$16
        sta OAM+9,y
        lda tmp
        and #$03
        sta OAM+10,y
        lda ptr
        sta OAM+11,y
        ; Bot-right
        lda tmp2
        clc
        adc #8
        sta OAM+12,y
        lda #$17
        sta OAM+13,y
        lda tmp
        and #$03
        sta OAM+14,y
        lda ptr
        clc
        adc #8
        sta OAM+15,y

        tya
        clc
        adc #16
        tay
        ldx tmp
        inx
        cpx #12
        beq :+
        jmp @loop
:       rts

; Scene 2: BLIZZARD 128 - step 64 foreground OAM snowflakes (EXT_PHYS steps the other 64!)
upd_s2:
        ldx #0
        ldy #0
@loop:  lda OAM+0,y
        clc
        adc #1
        cmp #238
        bcc :+
        lda #26
:       sta OAM+0,y
        lda OAM+3,y
        clc
        adc #1
        sta OAM+3,y
        iny
        iny
        iny
        iny
        inx
        cpx #64
        bne @loop
        rts

; Scene 3: RAINSTORM 64 - zero CPU! EXT_PHYS drives all 64 fast diagonal rain streaks
upd_s3:
        rts

; Scene 4: PARALLAX STORM - auto-scroll camera; EXT_PHYS handles 16 clouds + 48 falling snow
upd_s4:
        inc scroll_x
        bne @done
        lda scroll_nt
        eor #$01
        sta scroll_nt
@done:  rts

; Scene 5: METASPRITE 128 - 16 Knights (OAM_OUT) + 16 Dragons (EXT_OAM) = 128 sprites!
upd_s5:
        lda #<meta_knight
        sta MMC3X_META_SRC_LO
        lda #>meta_knight
        sta MMC3X_META_SRC_HI
        lda #0
        sta MMC3X_META_CURSOR

        ldx #0
@knights:
        txa
        and #$07
        asl a
        asl a
        asl a
        asl a
        asl a
        clc
        adc #12
        sta MMC3X_META_X
        txa
        asl a
        asl a
        clc
        adc frame
        and #$3F
        tay
        lda sine_y,y
        lsr a
        lsr a
        clc
        cpx #8
        bcc @krow0
        adc #76
        bne @ksety
@krow0: adc #40
@ksety: sta MMC3X_META_Y
        lda frame
        and #$20
        asl a                   ; H-flip toggle every 32 frames
        sta MMC3X_META_ATTR
        lda #$20                ; target OAM_OUT ($5200)
        sta MMC3X_META_CMD
        inx
        cpx #16
        bne @knights

        ; Expand 16 Dragons into EXT_OAM ($5100)
        lda #<meta_dragon
        sta MMC3X_META_SRC_LO
        lda #>meta_dragon
        sta MMC3X_META_SRC_HI
        lda #0
        sta MMC3X_META_CURSOR
        ldx #0
@dragons:
        txa
        and #$07
        asl a
        asl a
        asl a
        asl a
        asl a
        clc
        adc #20
        sta MMC3X_META_X
        cpx #8
        bcc @drow0
        lda #160
        bne @dsety
@drow0: lda #124
@dsety: sta MMC3X_META_Y
        lda #$04 | 1            ; green dragon (SP1 -> BG1)
        cpx #8
        bcc :+
        lda #$44 | 2            ; bottom row flipped blue dragon (SP2 -> BG0)
:       sta MMC3X_META_ATTR
        lda #$00                ; target EXT_OAM ($5100)
        sta MMC3X_META_CMD
        inx
        cpx #16
        bne @dragons
        rts

; Scene 6: MAX COMPLEXITY (8 Knights + 8 Dragons + 32 Embers + IRQ + 1KB CHR + Copy + Math)
upd_s6:
        ; Scroll playfield
        inc scroll_x
        bne @no_nt
        lda scroll_nt
        eor #$01
        sta scroll_nt
@no_nt:
        ; Animate 1 KB CHR slot 0 every 16 frames (deferred to V-blank!)
        lda #$03                ; 1KB enable + defer V-blank
        sta MMC3X_CHR_CTRL
        lda frame
        and #$10
        beq @b0
        lda #8
        bne @setb
@b0:    lda #0
@setb:  sta MMC3X_CHR_BANK0

        ; Expand 12 Knights (48 sprites) into OAM_OUT ($5200) across 3 non-overlapping scanline bands
        lda #<meta_knight
        sta MMC3X_META_SRC_LO
        lda #>meta_knight
        sta MMC3X_META_SRC_HI
        lda #0
        sta MMC3X_META_CURSOR
        ldx #0
@k:     lda s6_knight_x,x
        sta MMC3X_META_X
        txa
        asl a
        asl a
        clc
        adc frame
        and #$3F
        tay
        lda sine_y,y
        lsr a
        lsr a
        lsr a
        clc
        adc s6_knight_y,x
        sta MMC3X_META_Y
        lda frame
        and #$20
        asl a
        sta MMC3X_META_ATTR
        lda #$20
        sta MMC3X_META_CMD
        inx
        cpx #12
        bne @k

        ; Expand 16 Embers (16 sprites) into remaining OAM_OUT slots 48..63 in open scanline gaps
        lda #<meta_ember
        sta MMC3X_META_SRC_LO
        lda #>meta_ember
        sta MMC3X_META_SRC_HI
        ldx #0
@em:    txa
        asl a
        asl a
        asl a
        asl a
        clc
        adc #8
        adc frame
        sta MMC3X_META_X
        txa
        and #$07
        asl a
        clc
        adc s6_ember_y,x
        sta MMC3X_META_Y
        lda #0
        sta MMC3X_META_ATTR
        lda #$20
        cpx #15
        bne @enoclr
        ora #$80
@enoclr: sta MMC3X_META_CMD
        inx
        cpx #16
        bne @em

        ; Expand 8 Dragons into EXT_OAM slots 0..31 (leaving slots 32..63 for auto-snowflakes!)
        lda #<meta_dragon
        sta MMC3X_META_SRC_LO
        lda #>meta_dragon
        sta MMC3X_META_SRC_HI
        lda #0
        sta MMC3X_META_CURSOR
        ldx #0
@d:     txa
        asl a
        asl a
        asl a
        asl a
        asl a
        clc
        adc #12
        sta MMC3X_META_X
        txa
        asl a
        asl a
        asl a
        clc
        adc frame
        and #$3F
        tay
        lda sine_y,y
        lsr a
        lsr a
        lsr a
        lsr a
        clc
        adc #42
        sta MMC3X_META_Y
        lda #$04 | 1
        sta MMC3X_META_ATTR
        lda #$00
        sta MMC3X_META_CMD
        inx
        cpx #8
        bne @d
        rts

; ---------------------------------------------------------------------------
; NMI & IRQ handlers
; ---------------------------------------------------------------------------
nmi:
        pha
        txa
        pha
        tya
        pha

        lda #0
        sta OAMADDR
        lda dma_page
        sta OAMDMA

        lda hud_scene_dirty
        beq @chk_hud
        lda #0
        sta hud_scene_dirty
        jsr draw_hud_title

@chk_hud:
        lda hud_dirty
        beq @scroll
        lda #0
        sta hud_dirty
        jsr draw_hud_stats

@scroll:
        bit PPUSTATUS
        lda scene
        cmp #4
        beq @s5_hud
        cmp #6
        beq @s5_hud
        ; Normal scenes: apply scroll_x and scroll_nt
        lda #$80
        ora scroll_nt
        sta PPUCTRL
        lda scroll_x
        sta PPUSCROLL
        lda #0
        sta PPUSCROLL
        jmp @done

@s5_hud:
        ; Scene 4/6: top HUD is static at (0,0) on NT0; IRQ at line 24 switches to playfield scroll
        lda #0
        sta irq_stage
        lda #24
        sta MMC3X_IRQ_LINE
        lda #$80
        sta PPUCTRL
        lda #0
        sta PPUSCROLL
        sta PPUSCROLL

@done:  lda #1
        sta nmi_flag

        pla
        tay
        pla
        tax
        pla
        rti

irq:
        pha
        lda MMC3X_STATUS         ; acknowledge scanline IRQ
        lda scene
        cmp #6
        beq @s6_irq
@s4_irq:
        lda #$80
        ora scroll_nt
        sta PPUCTRL
        lda scroll_x
        sta PPUSCROLL
        lda #0
        sta PPUSCROLL
        pla
        rti

@s6_irq:
        lda irq_stage
        bne @s6_chk1
        ; Stage 0 (line 24): Sky at 0.5x parallax scroll, arm next IRQ at line 143
        lda #1
        sta irq_stage
        lda #143
        sta MMC3X_IRQ_LINE
        lda #$80
        sta PPUCTRL
        lda scroll_nt
        lsr a                   ; C = scroll_nt & 1
        lda scroll_x
        ror a                   ; A = (scroll_nt << 7) | (scroll_x >> 1)
        sta PPUSCROLL
        lda #0
        sta PPUSCROLL
        pla
        rti

@s6_chk1:
        cmp #1
        bne @s6_stage2
        ; Stage 1 (line 143): Mountains + Grass + Copy Banner at 1x scroll, arm next IRQ at line 191
        lda #2
        sta irq_stage
        lda #191
        sta MMC3X_IRQ_LINE
        jmp @s4_irq

@s6_stage2:
        ; Stage 2 (line 191): Water at 2x parallax scroll, re-arm line 24 for next frame
        lda #0
        sta irq_stage
        lda #24
        sta MMC3X_IRQ_LINE
        lda scroll_x
        asl a                   ; C = bit 7 of scroll_x, A = scroll_x * 2
        pha
        lda #$80
        adc #0                  ; bit 0 = (scroll_x >> 7) & 1
        sta PPUCTRL
        pla
        sta PPUSCROLL
        lda #0
        sta PPUSCROLL
        pla
        rti

; ---------------------------------------------------------------------------
; HUD & World Drawing
; ---------------------------------------------------------------------------
draw_hud_title:
        bit PPUSTATUS
        lda #$20
        sta PPUADDR
        lda #$21
        sta PPUADDR
        lda scene
        asl a
        asl a
        asl a
        asl a
        tax
        ldy #16
@loop:  lda scene_names,x
        sta PPUDATA
        inx
        dey
        bne @loop
        rts

draw_hud_stats:
        bit PPUSTATUS
        lda #$20
        sta PPUADDR
        lda #$41
        sta PPUADDR

        ; "MMC3X:"
        ldx #0
@s1:    lda str_mmc3x,x
        sta PPUDATA
        inx
        cpx #5
        bne @s1
        lda comp_on
        beq @off
        lda #'O'
        sta PPUDATA
        lda #'N'
        sta PPUDATA
        lda #' '
        sta PPUDATA
        jmp @rows
@off:   lda #'O'
        sta PPUDATA
        lda #'F'
        sta PPUDATA
        lda #'F'
        sta PPUDATA

@rows:  lda #' '
        sta PPUDATA
        lda #'R'
        sta PPUDATA
        lda #':'
        sta PPUDATA
        lda rows_hi
        jsr put_hex
        lda rows_lo
        jsr put_hex

        lda #' '
        sta PPUDATA
        lda #'D'
        sta PPUDATA
        lda #':'
        sta PPUDATA
        lda max_drop
        jsr put_hex

        lda #' '
        sta PPUDATA
        lda #'M'
        sta PPUDATA
        lda #':'
        sta PPUDATA
        lda math_val
        jsr put_hex
        rts

put_hex:
        pha
        lsr a
        lsr a
        lsr a
        lsr a
        tax
        lda hex_chars,x
        sta PPUDATA
        pla
        and #$0F
        tax
        lda hex_chars,x
        sta PPUDATA
        rts

draw_world:
        ldx #0
        jsr fill_nt
        ldx #1
        jsr fill_nt
        rts

fill_nt:
        bit PPUSTATUS
        txa
        beq @nt0
        lda #$24
        bne @set
@nt0:   lda #$20
@set:   sta PPUADDR
        lda #$00
        sta PPUADDR

        ; 30 rows x 32 cols
        ldy #0                  ; row 0..29
@row:   ldx #0
@col:   cpy #3
        bcc @hud_blank
        cpy #22
        bcs @water_or_ground
        cpy #18
        bcs @hills
        lda #$07                ; starry sky
        jmp @write
@hills: cpy #18
        bne @hill_fill
        txa
        and #$03
        cmp #0
        beq @tree
        lda #$03                ; slope
        jmp @write
@tree:  lda #$05
        jmp @write
@hill_fill:
        lda #$04
        jmp @write
@water_or_ground:
        cpy #24
        bcs @ground
        lda #$06                ; water
        jmp @write
@ground:
        cpy #24
        bne @solid
        lda #$02                ; grass
        jmp @write
@solid: lda #$01
        jmp @write
@hud_blank:
        lda #' '
@write: sta PPUDATA
        inx
        cpx #32
        bne @col
        iny
        cpy #30
        bne @row

        ; Attributes: 64 bytes
        ldx #0
        lda #$00
@attr:  cpx #8
        bcc @a_w
        cpx #40
        bcc @a_sky
        cpx #48
        bcc @a_hill
        lda #$AA                ; palette 2 (water)
        bne @a_w
@a_sky: lda #$00
        beq @a_w
@a_hill: lda #$55               ; palette 1 (green)
@a_w:   sta PPUDATA
        inx
        cpx #64
        bne @attr
        rts

; ---------------------------------------------------------------------------
.segment "RODATA"

mmc3_chr_init:
        .byte 0, 2, 4, 5, 6, 7

palette_data:
        ; BG palettes
        .byte $0F, $11, $21, $30  ; BG0: sky/text (white/blue)
        .byte $0F, $09, $1A, $30  ; BG1: grass/trees (green) + shared $30 white
        .byte $0F, $02, $12, $30  ; BG2: water (blue) + shared $30 white
        .byte $0F, $06, $16, $27  ; BG3: brick/fire (red/orange)
        ; Sprite palettes
        .byte $0F, $16, $27, $30  ; SP0: knight / highlight
        .byte $0F, $09, $1A, $2A  ; SP1: dragon
        .byte $0F, $12, $21, $30  ; SP2: ice / stars
        .byte $0F, $06, $16, $37  ; SP3: embers

scene_ctrl:
        .byte $0B               ; 0: master + rescue + palOverride
        .byte $19               ; 1: master + palOverride + whole-sprite
        .byte $07               ; 2: master + rescue + extOam (128 snow, shared $30 white)
        .byte $05               ; 3: master + extOam (rainstorm, shared $30 white)
        .byte $05               ; 4: master + extOam (parallax storm, shared $30 white)
        .byte $0F               ; 5: master + rescue + extOam + palOverride (128 metasprites)
        .byte $0F               ; 6: master + rescue + extOam + palOverride (max complexity)

scene_names:
        .byte "0:LINE RESCUE 32"
        .byte "1:WHOLE-SPRITE12"
        .byte "2:BLIZZARD 128  "
        .byte "3:RAINSTORM 64  "
        .byte "4:PARALLAX STORM"
        .byte "5:METASPRITE 128"
        .byte "6:MAX COMPLEXITY"

str_mmc3x:
        .byte "MMC3X:"

hex_chars:
        .byte "0123456789ABCDEF"

copy_banner:
        .byte "CART COPY ENGINE + 1KB CHR! "

; Metasprite tables: count, then (dy, dx, tile, attr)
meta_knight:
        .byte 4
        .byte $00, $00, $10, $00
        .byte $00, $08, $11, $00
        .byte $08, $00, $12, $00
        .byte $08, $08, $13, $00

meta_dragon:
        .byte 4
        .byte $00, $00, $14, $01
        .byte $00, $08, $15, $01
        .byte $08, $00, $16, $01
        .byte $08, $08, $17, $01

meta_ember:
        .byte 1
        .byte $00, $00, $1A, $03

s6_knight_x:
        .byte 16, 80, 144, 208, 32, 96, 160, 224, 48, 112, 176, 240
s6_knight_y:
        .byte 76, 76, 76, 76, 136, 136, 136, 136, 180, 180, 180, 180
s6_ember_y:
        .byte 28, 28, 28, 28, 28, 28, 28, 28, 116, 116, 116, 116, 116, 116, 116, 116

dragon_x:
        .byte 12, 32, 52, 72, 92, 112, 132, 152, 172, 192, 212, 232

sine_y:
        .byte 120,124,128,132,135,139,142,145,148,151,153,155,157,158,159,160
        .byte 160,160,159,158,157,155,153,151,148,145,142,139,135,132,128,124
        .byte 120,116,112,108,105,101, 98, 95, 92, 89, 87, 85, 83, 82, 81, 80
        .byte  80, 80, 81, 82, 83, 85, 87, 89, 92, 95, 98,101,105,108,112,116

.segment "VECTORS"
        .word nmi, reset, irq
