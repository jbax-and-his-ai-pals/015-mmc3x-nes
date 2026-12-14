; mmc3x.inc - register names and macros for the cartridge sprite compositor (spec v0.2)
; MMC3x register definitions. Mesen class: Mmc3x, NES 2.0 mapper 3840.

; ---- NES 2.0 header bytes for mapper 3840 ($F00), submapper 0 ----
MMC3X_HDR_FLAGS6_HI = $00        ; mapper bits 0-3 (byte 6 high nibble)
MMC3X_HDR_FLAGS7    = $08        ; mapper bits 4-7 = 0, NES 2.0 identifier
MMC3X_HDR_BYTE8     = $0F        ; mapper bits 8-11 = $F, submapper 0

; ---- Registers ($5000-$51FF) ----
MMC3X_ID         = $5000         ; R: $4D
MMC3X_ID_VALUE   = $4D
MMC3X_CTRL       = $5000         ; W
MMC3X_STATUS     = $5001         ; R (bits 7, 5, 4 clear on read)
MMC3X_WIN_TOP    = $5002         ; W: first composited line (default 0)
MMC3X_WIN_BOTTOM = $5003         ; W: last composited line (default 239)
MMC3X_PALMAP     = $5004         ; W: $5004-$5007, PALMAP0-3
MMC3X_PALREMAP   = $5008         ; W: $5008-$500B, PALREMAP0-3
MMC3X_SHADOW_PAGE = $500C        ; W: internal RAM page for whole-sprite snoop (default $02)
MMC3X_IRQ_LINE   = $500D         ; W: scanline IRQ target line
MMC3X_IRQ_CTRL   = $500E         ; W: bit 7 = IRQ enable

MMC3X_NT_CTRL    = $5010         ; W: bit 0 = cart NT RAM enable, bit 1 = 4-screen
MMC3X_COPY_SRC_LO = $5011        ; W: copy source low
MMC3X_COPY_SRC_HI = $5012        ; W: copy source high ($6000-$FFFF)
MMC3X_COPY_DST_LO = $5013        ; W: copy dest low
MMC3X_COPY_DST_HI = $5014        ; W: copy dest high ($0000-$2FFF)
MMC3X_COPY_LEN_LO = $5015        ; W: copy length low
MMC3X_COPY_LEN_HI = $5016        ; W: copy length high
MMC3X_COPY_CMD   = $5017         ; W: bit 0 = immediate, bit 1 = defer to V-blank; R: status

MMC3X_MATH_A_LO  = $5020         ; W: 16-bit operand A
MMC3X_MATH_A_HI  = $5021
MMC3X_MATH_B_LO  = $5022         ; W: 16-bit operand B
MMC3X_MATH_B_HI  = $5023
MMC3X_MUL_R0     = $5024         ; R: 32-bit product R0..R3 ($5024-$5027)
MMC3X_MUL_R1     = $5025
MMC3X_MUL_R2     = $5026
MMC3X_MUL_R3     = $5027
MMC3X_DIV_Q_LO   = $5028         ; R: 16-bit quotient A / B_LO
MMC3X_DIV_Q_HI   = $5029
MMC3X_DIV_REM    = $502A         ; R: 8-bit remainder A % B_LO

MMC3X_CHR_CTRL   = $5030         ; W: bit 0 = 1KB CHR enable, bit 1 = defer to V-blank
MMC3X_CHR_BANK0  = $5031         ; W: $5031-$5038, 1KB CHR banks 0-7

MMC3X_DBG_ROWS_LO  = $50F0       ; R: (sprite, line) pairs composited last frame
MMC3X_DBG_ROWS_HI  = $50F1
MMC3X_DBG_MAX_DROP = $50F2       ; R: most sprites dropped on one line last frame
MMC3X_DBG_CAP_LINES = $50F3      ; R: lines that hit N_LINE (32) last frame
MMC3X_EXT_OAM    = $5100         ; R/W: 64 extra sprites, always composited ([B])
MMC3X_OAM_OUT    = $5200         ; R: cart-built OAM page for whole-sprite mode ([Opt])
MMC3X_EXT_CTRL   = $500F         ; R/W: Tier 2A particle/parallax control (bit0=step, bit1=parallax, bit2=flutter)
MMC3X_META_CURSOR = $5040        ; R/W: Tier 2B metasprite cursor (0..252)
MMC3X_META_SRC_LO = $5041        ; W: metasprite source PRG lo
MMC3X_META_SRC_HI = $5042        ; W: metasprite source PRG hi
MMC3X_META_X     = $5043         ; W: metasprite base X
MMC3X_META_Y     = $5044         ; W: metasprite base Y
MMC3X_META_ATTR  = $5045         ; W: metasprite attr/flip modifier
MMC3X_META_CMD   = $5046         ; W: metasprite expand trigger
MMC3X_EXT_PHYS   = $5300         ; R/W: 64 x 4-byte particle physics (vx, vy, flags, sub)

; ---- CTRL bits ----
MMC3X_CTRL_MASTER     = $01      ; compositor master enable (0 = plain MMC1 + snooping)
MMC3X_CTRL_RESCUE     = $02      ; line rescue of dropped sprites
MMC3X_CTRL_EXTOAM     = $04      ; extended OAM page
MMC3X_CTRL_PALOVERRIDE = $08     ; attribute (palette) override
MMC3X_CTRL_WHOLESPRITE = $10     ; whole-sprite mode ([Opt])

; ---- STATUS bits ----
MMC3X_STATUS_VBLANK   = $80      ; V-blank seen (NMI vector fetch)
MMC3X_STATUS_INFRAME  = $40      ; PPU is rendering (live)
MMC3X_STATUS_LINECAP  = $20      ; a line hit N_LINE this frame
MMC3X_STATUS_OAMBAD   = $10      ; $2004 written while in-frame; compositing off this frame
MMC3X_STATUS_IRQ      = $01      ; scanline IRQ pending ([Opt])

; ---- PALMAP / PALREMAP values ----
MMC3X_PALMAP_ON       = $80      ; | target BG palette (0-3)
MMC3X_REMAP_IDENTITY  = $39      ; color 1->1, 2->2, 3->3

; ---- Macros ----

; Set CTRL (A is clobbered)
.macro mmc3x_ctrl value
        lda #value
        sta MMC3X_CTRL
.endmacro

; Set the no-draw window: compositing happens only on lines top..bottom (inclusive)
.macro mmc3x_window top, bottom
        lda #top
        sta MMC3X_WIN_TOP
        lda #bottom
        sta MMC3X_WIN_BOTTOM
.endmacro

; PALMAP for sprite palette s: override to BG palette target (use mmc3x_palmap_off to disable)
.macro mmc3x_palmap s, target
        lda #MMC3X_PALMAP_ON | (target)
        sta MMC3X_PALMAP + (s)
.endmacro

.macro mmc3x_palmap_off s
        lda #0
        sta MMC3X_PALMAP + (s)
.endmacro

; PALREMAP for sprite palette s: sprite colors 1, 2, 3 become BG colors c1, c2, c3
.macro mmc3x_palremap s, c1, c2, c3
        lda #((c1) | ((c2) << 2) | ((c3) << 4))
        sta MMC3X_PALREMAP + (s)
.endmacro

; Reset window, palette maps and remaps to power-on defaults (CTRL unchanged)
.macro mmc3x_defaults
        .local loop
        mmc3x_window 0, 239
        ldx #3
loop:   lda #0
        sta MMC3X_PALMAP,x
        lda #MMC3X_REMAP_IDENTITY
        sta MMC3X_PALREMAP,x
        dex
        bpl loop
.endmacro
