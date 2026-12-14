-- Behavior checks for the Mmc3x mapper that no oracle screen exercises (milestone M2).
-- Uses screen 0 (24 sprites on a line, compositor on) and screen 7 (line cap).
-- CPU-bus writes are injected with emu.write on the CPU address space: Mesen routes them to the
-- registered write handler, which for $2000-$3FFF is the mapper's snoop (then forwarded to the PPU),
-- so the cart sees them exactly like a game's write.
--   A. baseline: debug counters for a normal frame
--   B. a $2004 write while rendering -> STATUS bit 4, compositing off for the rest of that frame,
--      back to normal the frame after (the next OAM DMA and V-blank)
--   C. rendering switched off and on mid-frame (no NMI in between) -> compositing off for the rest
--      of the frame, back to normal the frame after
--   D. STATUS peeks have no side effects
--   E. line cap: screen 7 puts 40 entries in C(L) on 8 lines
--   F. the snoop hooks survive a soft reset
--   G. the ID register answers a real CPU read (the ROM's own check at reset)
-- Environment: MMC3X_OUT, MMC3X_WAIT (address of the wait_nmi loop's CMP, decimal).

local outDir = os.getenv("MMC3X_OUT") or "."
local waitAddr = tonumber(os.getenv("MMC3X_WAIT"))
local ram = emu.memType.nesInternalRam
local cpu = emu.memType.nesMemory

local results = {}
local allOk = true
local function check(name, ok, detail)
  results[#results + 1] = string.format("%s %s: %s", ok and "PASS" or "FAIL", name, detail)
  if not ok then allOk = false end
end

local function counters()
  return {
    status = emu.read(0x5001, cpu),
    rows = emu.read(0x50F0, cpu) | (emu.read(0x50F1, cpu) << 8),
    maxDrop = emu.read(0x50F2, cpu),
    capLines = emu.read(0x50F3, cpu),
  }
end

local frameNo = 0
local iter = 0
local step = "boot"
local stepFrame = 0
local base = nil
local inject = nil -- function called from the wait loop at a given iteration

emu.addMemoryCallback(function()
  iter = iter + 1
  if inject then inject(iter) end
end, emu.callbackType.exec, waitAddr, waitAddr)

local function request(screen)
  emu.write(0x10, screen, ram)
  emu.write(0x11, 0, ram)
  emu.write(0x12, 1, ram)
end

emu.addEventCallback(function()
  frameNo = frameNo + 1
  stepFrame = stepFrame + 1
  iter = 0
  -- The $50F0-$50F3 counters latch "last frame" at the NMI vector fetch, which comes after this
  -- event; so at endFrame of frame N they describe frame N-1.

  if step == "boot" then
    if frameNo == 4 then request(0) end
    if frameNo == 16 then step = "baseline"; stepFrame = 0 end

  elseif step == "baseline" then
    if stepFrame == 2 then
      base = counters()
      check("A baseline", base.rows > 0 and base.maxDrop == 16 and base.capLines == 0,
        string.format("rows %d, max drop %d, cap lines %d, STATUS $%02X", base.rows, base.maxDrop, base.capLines, base.status))
      -- The ROM's NMI reads STATUS ($5001) every frame and stores it at $1E; that real read clears bit 7.
      local s1, s2 = emu.read(0x5001, cpu), emu.read(0x5001, cpu)
      local copy = emu.read(0x1E, ram)
      check("D STATUS: a real read returns and clears bit 7, peeks have no side effects",
        (copy & 0x80) ~= 0 and (s1 & 0x80) == 0 and s1 == s2,
        string.format("NMI's read $%02X (bit 7 set); peeks after it $%02X, $%02X (bit 7 clear, equal)", copy, s1, s2))
      local ok = emu.read(0x1D, ram)
      check("G ID register by a real CPU read", ok == 1, string.format("ROM's $5000 == $4D check: %d", ok))
      -- B: inject a $2004 write around scanline 99 in the next frame
      step = "oam"; stepFrame = 0
      inject = function(i)
        if i == 2110 then emu.write(0x2004, 0xFF, cpu); inject = nil end
      end
    end

  elseif step == "oam" then
    if stepFrame == 1 then
      local st = emu.read(0x5001, cpu)
      check("B1 STATUS.oamUntrusted after an in-frame $2004 write", (st & 0x10) ~= 0, string.format("STATUS $%02X", st))
    elseif stepFrame == 2 then
      local c = counters()
      check("B2 compositing stops for the rest of that frame", c.rows < base.rows and c.rows > 0,
        string.format("rows %d (normal %d)", c.rows, base.rows))
    elseif stepFrame == 3 then
      local c = counters()
      check("B3 next frame back to normal", c.rows == base.rows, string.format("rows %d", c.rows))
      -- C: rendering off around scanline 56 (after group A, lines 41-48), back on ~10 loop iterations (60 CPU cycles) later
      step = "toggle"; stepFrame = 0
      inject = function(i)
        if i == 1300 then emu.write(0x2001, 0x00, cpu)
        elseif i == 1310 then emu.write(0x2001, 0x1E, cpu); inject = nil end
      end
    end

  elseif step == "toggle" then
    if stepFrame == 2 then
      local c = counters()
      check("C1 rendering re-enabled mid-frame: compositing off for the rest of the frame",
        c.rows < base.rows and c.rows > 0, string.format("rows %d (normal %d)", c.rows, base.rows))
    elseif stepFrame == 3 then
      local c = counters()
      check("C2 next frame back to normal", c.rows == base.rows, string.format("rows %d", c.rows))
      request(7)
      step = "cap"; stepFrame = 0
    end

  elseif step == "cap" then
    if stepFrame == 10 then
      local c = counters()
      check("E line cap", c.capLines == 8 and c.rows == 32 * 8 and c.maxDrop == 24 and (c.status & 0x20) ~= 0,
        string.format("cap lines %d (want 8), rows %d (want 256), max drop %d (want 24), STATUS $%02X (want bit 5)",
          c.capLines, c.rows, c.maxDrop, c.status))
      -- F: soft reset. The cart has no reset pin; the hooks are re-registered by OnAfterResetPowerOn.
      -- The ROM's reset code clears its RAM and boots into screen 0 with the compositor on.
      emu.reset()
      step = "reset"; stepFrame = 0
    end

  elseif step == "reset" then
    if stepFrame == 20 then
      local c = counters()
      check("F compositor works after a soft reset", c.rows == base.rows and c.maxDrop == 16,
        string.format("rows %d (want %d), max drop %d", c.rows, base.rows, c.maxDrop))
      request(8)
      step = "whole"; stepFrame = 0
    end

  elseif step == "whole" then
    if stepFrame == 10 then
      local y0 = emu.read(0x5200, cpu)
      local y8 = emu.read(0x5220, cpu)
      check("H whole-sprite mode OAM_OUT ($5200): entry 0 kept, entry 8 demoted",
        y0 == 40 and y8 == 0xFF, string.format("y0=%d (want 40), y8=$%02X (want $FF)", y0, y8))
      request(9)
      step = "irq_chr"; stepFrame = 0
    end

  elseif step == "irq_chr" then
    if stepFrame == 10 then
      local irqCnt = emu.read(0x20, ram)
      local irqSt = emu.read(0x21, ram)
      local chrOk = emu.read(0x24, ram)
      check("I1 scanline IRQ fires once per frame and clears on STATUS read",
        irqCnt >= 8 and irqCnt <= 12 and (irqSt & 0x01) ~= 0,
        string.format("irq_count=%d, status_seen=$%02X", irqCnt, irqSt))
      check("I2 1 KB CHR banking reads distinct bank data", chrOk == 1, string.format("chr1k_ok=%d", chrOk))
      request(10)
      step = "copy_math"; stepFrame = 0
    end

  elseif step == "copy_math" then
    if stepFrame == 10 then
      local mathOk = emu.read(0x22, ram)
      local copyOk = emu.read(0x23, ram)
      local copyCmd = emu.read(0x5017, cpu)
      check("J1 math unit 16x16 mul, 16/8 div, div-by-zero", mathOk == 1, string.format("math_ok=%d", mathOk))
      check("J2 cart NT RAM + immediate and V-blank copy engine", copyOk == 1 and (copyCmd & 0x80) ~= 0,
        string.format("copy_ok=%d, COPY_CMD=$%02X", copyOk, copyCmd))
      local f = io.open(outDir .. "/behavior.txt", "w")
      f:write((allOk and "PASS" or "FAIL") .. "\n" .. table.concat(results, "\n") .. "\n")
      f:close()
      emu.stop(0)
    end
  end
end, emu.eventType.endFrame)
