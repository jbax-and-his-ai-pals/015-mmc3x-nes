; mmc6.inc - register names and macros for the cartridge sprite compositor (spec v0.2)
; The chip name "MMC6" is a placeholder (spec decision D1). Mesen class: Mmc6x, NES 2.0 mapper 3840.

; ---- NES 2.0 header bytes for mapper 3840 ($F00), submapper 0 ----
MMC6_HDR_FLAGS6_HI = $00        ; mapper bits 0-3 (byte 6 high nibble)
MMC6_HDR_FLAGS7    = $08        ; mapper bits 4-7 = 0, NES 2.0 identifier
MMC6_HDR_BYTE8     = $0F        ; mapper bits 8-11 = $F, submapper 0

; ---- Registers ($5000-$51FF) ----
MMC6_ID         = $5000         ; R: $4D
MMC6_ID_VALUE   = $4D
MMC6_CTRL       = $5000         ; W
MMC6_STATUS     = $5001         ; R (bits 7, 5, 4 clear on read)
MMC6_WIN_TOP    = $5002         ; W: first composited line (default 0)
MMC6_WIN_BOTTOM = $5003         ; W: last composited line (default 239)
MMC6_PALMAP     = $5004         ; W: $5004-$5007, PALMAP0-3
MMC6_PALREMAP   = $5008         ; W: $5008-$500B, PALREMAP0-3
MMC6_SHADOW_PAGE = $500C        ; W: internal RAM page for whole-sprite snoop (default $02)
MMC6_IRQ_LINE   = $500D         ; W: scanline IRQ target line
MMC6_IRQ_CTRL   = $500E         ; W: bit 7 = IRQ enable

MMC6_NT_CTRL    = $5010         ; W: bit 0 = cart NT RAM enable, bit 1 = 4-screen
MMC6_COPY_SRC_LO = $5011        ; W: copy source low
MMC6_COPY_SRC_HI = $5012        ; W: copy source high ($6000-$FFFF)
MMC6_COPY_DST_LO = $5013        ; W: copy dest low
MMC6_COPY_DST_HI = $5014        ; W: copy dest high ($0000-$2FFF)
MMC6_COPY_LEN_LO = $5015        ; W: copy length low
MMC6_COPY_LEN_HI = $5016        ; W: copy length high
MMC6_COPY_CMD   = $5017         ; W: bit 0 = immediate, bit 1 = defer to V-blank; R: status

MMC6_MATH_A_LO  = $5020         ; W: 16-bit operand A
MMC6_MATH_A_HI  = $5021
MMC6_MATH_B_LO  = $5022         ; W: 16-bit operand B
MMC6_MATH_B_HI  = $5023
MMC6_MUL_R0     = $5024         ; R: 32-bit product R0..R3 ($5024-$5027)
MMC6_MUL_R1     = $5025
MMC6_MUL_R2     = $5026
MMC6_MUL_R3     = $5027
MMC6_DIV_Q_LO   = $5028         ; R: 16-bit quotient A / B_LO
MMC6_DIV_Q_HI   = $5029
MMC6_DIV_REM    = $502A         ; R: 8-bit remainder A % B_LO

MMC6_CHR_CTRL   = $5030         ; W: bit 0 = 1KB CHR enable, bit 1 = defer to V-blank
MMC6_CHR_BANK0  = $5031         ; W: $5031-$5038, 1KB CHR banks 0-7

MMC6_DBG_ROWS_LO  = $50F0       ; R: (sprite, line) pairs composited last frame
MMC6_DBG_ROWS_HI  = $50F1
MMC6_DBG_MAX_DROP = $50F2       ; R: most sprites dropped on one line last frame
MMC6_DBG_CAP_LINES = $50F3      ; R: lines that hit N_LINE (32) last frame
MMC6_EXT_OAM    = $5100         ; R/W: 64 extra sprites, always composited ([B])
MMC6_OAM_OUT    = $5200         ; R: cart-built OAM page for whole-sprite mode ([Opt])

; ---- CTRL bits ----
MMC6_CTRL_MASTER     = $01      ; compositor master enable (0 = plain MMC1 + snooping)
MMC6_CTRL_RESCUE     = $02      ; line rescue of dropped sprites
MMC6_CTRL_EXTOAM     = $04      ; extended OAM page
MMC6_CTRL_PALOVERRIDE = $08     ; attribute (palette) override
MMC6_CTRL_WHOLESPRITE = $10     ; whole-sprite mode ([Opt])

; ---- STATUS bits ----
MMC6_STATUS_VBLANK   = $80      ; V-blank seen (NMI vector fetch)
MMC6_STATUS_INFRAME  = $40      ; PPU is rendering (live)
MMC6_STATUS_LINECAP  = $20      ; a line hit N_LINE this frame
MMC6_STATUS_OAMBAD   = $10      ; $2004 written while in-frame; compositing off this frame
MMC6_STATUS_IRQ      = $01      ; scanline IRQ pending ([Opt])

; ---- PALMAP / PALREMAP values ----
MMC6_PALMAP_ON       = $80      ; | target BG palette (0-3)
MMC6_REMAP_IDENTITY  = $39      ; color 1->1, 2->2, 3->3

; ---- Macros ----

; Set CTRL (A is clobbered)
.macro mmc6_ctrl value
        lda #value
        sta MMC6_CTRL
.endmacro

; Set the no-draw window: compositing happens only on lines top..bottom (inclusive)
.macro mmc6_window top, bottom
        lda #top
        sta MMC6_WIN_TOP
        lda #bottom
        sta MMC6_WIN_BOTTOM
.endmacro

; PALMAP for sprite palette s: override to BG palette target (use mmc6_palmap_off to disable)
.macro mmc6_palmap s, target
        lda #MMC6_PALMAP_ON | (target)
        sta MMC6_PALMAP + (s)
.endmacro

.macro mmc6_palmap_off s
        lda #0
        sta MMC6_PALMAP + (s)
.endmacro

; PALREMAP for sprite palette s: sprite colors 1, 2, 3 become BG colors c1, c2, c3
.macro mmc6_palremap s, c1, c2, c3
        lda #((c1) | ((c2) << 2) | ((c3) << 4))
        sta MMC6_PALREMAP + (s)
.endmacro

; Reset window, palette maps and remaps to power-on defaults (CTRL unchanged)
.macro mmc6_defaults
        .local loop
        mmc6_window 0, 239
        ldx #3
loop:   lda #0
        sta MMC6_PALMAP,x
        lda #MMC6_REMAP_IDENTITY
        sta MMC6_PALREMAP,x
        dex
        bpl loop
.endmacro
