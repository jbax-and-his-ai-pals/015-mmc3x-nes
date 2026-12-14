-- Oracle capture script for the Mmc3x test ROM (milestone M2).
-- Run headless through tools/oracle/run-oracle.py, which starts Mesen three times:
--   comp   : compositor on (mode 0), Mesen's sprite limit on (default)
--   oracle : CTRL bit 0 cleared (mode bit 0), --nes.removeSpriteLimit=true --nes.adaptiveSpriteLimit=false
--   stock  : CTRL bit 0 cleared, sprite limit on (reference for lines outside the no-draw window)
-- Environment: MMC3X_RUN = comp|oracle|stock, MMC3X_OUT = output folder.
-- Output per capture: <run>_s<screen>_m<mode>.rgb (raw 256x240 RGB frames), .png (first frame),
-- and <run>_counters.csv (debug registers peeked each captured frame).

local run = os.getenv("MMC3X_RUN") or "comp"
local outDir = os.getenv("MMC3X_OUT") or "."
local WARMUP = 6
local FRAMES = 16

-- Test ROM mailbox (testrom/main.s)
local SCREEN, MODE, REQUEST = 0x10, 0x11, 0x12
local ram = emu.memType.nesInternalRam
local cpu = emu.memType.nesMemory

local captures = {}
local function add(screen, mode, frames) captures[#captures + 1] = { screen = screen, mode = mode, frames = frames or FRAMES } end

if run == "comp" then
  for s = 0, 8 do add(s, 0) end
  add(0, 8)  -- OAMADDR left at 4 after DMA (cart must zero its copy during rendering, like the PPU)
  add(0, 16) -- sprites hidden in the left 8 pixels
else
  for s = 0, 6 do add(s, 1) end
  add(8, 1)
  add(0, 1 | 8)
  add(0, 1 | 16)
  if run == "oracle" then
    add(6, 1 | 2) -- extended OAM loaded into real OAM
    add(6, 1 | 4) -- no sprites (background only)
  end
end

local counters = io.open(outDir .. "/" .. run .. "_counters.csv", "w")
counters:write("screen,mode,frame,status,rows,max_drop,cap_lines\n")

local idx = 0
local phase = "start"
local wait = 4 -- let the ROM finish its reset code (it clears zero page) before the first request
local captured = 0
local rgbFile = nil

local function writeFrame(f)
  local buf = emu.getScreenBuffer()
  local parts = {}
  for i = 1, #buf do
    parts[i] = string.pack(">I3", buf[i])
  end
  f:write(table.concat(parts))
end

local function startCapture()
  idx = idx + 1
  local c = captures[idx]
  if not c then
    counters:close()
    emu.log("oracle.lua: done (" .. run .. ")")
    emu.stop(0)
    return
  end
  emu.write(SCREEN, c.screen, ram)
  emu.write(MODE, c.mode, ram)
  emu.write(REQUEST, 1, ram)
  wait = WARMUP
  captured = 0
  phase = "warmup"
end

emu.addEventCallback(function()
  if phase == "start" then
    wait = wait - 1
    if wait > 0 then return end
    -- Check the mapper answers at $5000 (peek, no side effects)
    local id = emu.read(0x5000, cpu)
    local f = io.open(outDir .. "/" .. run .. "_id.txt", "w")
    f:write(string.format("%02X\n", id))
    f:close()
    startCapture()
    return
  end

  local c = captures[idx]
  if phase == "warmup" then
    wait = wait - 1
    if wait <= 0 then
      phase = "capture"
      rgbFile = io.open(string.format("%s/%s_s%d_m%d.rgb", outDir, run, c.screen, c.mode), "wb")
    end
    return
  end

  if phase == "capture" then
    writeFrame(rgbFile)
    if captured == 0 then
      local png = emu.takeScreenshot()
      local pf = io.open(string.format("%s/%s_s%d_m%d.png", outDir, run, c.screen, c.mode), "wb")
      pf:write(png)
      pf:close()
    end
    counters:write(string.format("%d,%d,%d,%d,%d,%d,%d\n", c.screen, c.mode, captured,
      emu.read(0x5001, cpu), emu.read(0x50F0, cpu) | (emu.read(0x50F1, cpu) << 8),
      emu.read(0x50F2, cpu), emu.read(0x50F3, cpu)))
    captured = captured + 1
    if captured >= c.frames then
      rgbFile:close()
      startCapture()
    end
  end
end, emu.eventType.endFrame)
