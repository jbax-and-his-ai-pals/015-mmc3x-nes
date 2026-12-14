-- Mid-frame save-state round trip for the Mmc3x mapper (milestone M2).
-- Screen 1 (fine X sweep: scrolling, and dropped sprites that move every frame), compositor on.
--  1. Save a state mid-frame (frame F, while the CPU idles in wait_nmi), then record frames F, F+1, F+2.
--  2. Three frames later, at a different scanline, load the state and record F, F+1, F+2 again.
--  3. Frames F+1 and F+2 must match exactly; frame F must match from the save point on: the rest of
--     the save line (from its dot, plus a 16-pixel margin for tiles fetched before the save) and every
--     later line. Pixels before the save point were drawn before the save.
-- Loading at a different scanline makes stale (unserialized) line/fetch counters show up.
-- Environment: MMC3X_OUT (output folder), MMC3X_WAIT (address of the wait_nmi loop's CMP, decimal).

local outDir = os.getenv("MMC3X_OUT") or "."
local waitAddr = tonumber(os.getenv("MMC3X_WAIT"))
local ram = emu.memType.nesInternalRam

local SAVE_AT = 2110 -- wait-loop iterations after the end of the previous frame (about 19 per scanline)
local LOAD_AT = 3600

local frameNo = 0
local iter = 0
local phase = "boot"
local state = nil
local saveScanline = -1
local saveCycle = -1
local loadScanline = -1
local first = {}
local second = {}
local framesAfter = 0

local function scanline()
  local s = emu.getState()
  return s["ppu.scanline"] or -1, s["ppu.cycle"] or 0
end

local function grab()
  local buf = emu.getScreenBuffer()
  local parts = {}
  for i = 1, #buf do parts[i] = string.pack(">I3", buf[i]) end
  return table.concat(parts)
end

local function finish(ok, msg)
  local f = io.open(outDir .. "/savestate.txt", "w")
  f:write((ok and "PASS" or "FAIL") .. "\n" .. msg .. "\n")
  f:close()
  emu.stop(0)
end

emu.addMemoryCallback(function()
  iter = iter + 1
  if phase == "armSave" and iter == SAVE_AT then
    state = emu.createSavestate()
    saveScanline, saveCycle = scanline()
    phase = "recordFirst"
    framesAfter = 0
  elseif phase == "armLoad" and iter == LOAD_AT then
    loadScanline = scanline()
    emu.loadSavestate(state)
    phase = "recordSecond"
    framesAfter = 0
  end
end, emu.callbackType.exec, waitAddr, waitAddr)

emu.addEventCallback(function()
  frameNo = frameNo + 1
  iter = 0
  if phase == "boot" then
    if frameNo == 4 then
      emu.write(0x10, 1, ram) -- screen 1
      emu.write(0x11, 0, ram) -- compositor on
      emu.write(0x12, 1, ram) -- request
    elseif frameNo == 20 then
      phase = "armSave"
    end
  elseif phase == "recordFirst" then
    framesAfter = framesAfter + 1
    first[framesAfter] = grab()
    if framesAfter == 3 then phase = "gap" ; framesAfter = 0 end
  elseif phase == "gap" then
    framesAfter = framesAfter + 1
    if framesAfter == 2 then phase = "armLoad" end
  elseif phase == "recordSecond" then
    framesAfter = framesAfter + 1
    second[framesAfter] = grab()
    if framesAfter == 3 then
      local rowBytes = 256 * 3
      local startX = math.min(saveCycle + 16, 256)
      local startRow = saveScanline
      local from = saveScanline * rowBytes + startX * 3 + 1
      local f0a = string.sub(first[1], from)
      local f0b = string.sub(second[1], from)
      local ok0 = f0a == f0b
      local ok1 = first[2] == second[2]
      local ok2 = first[3] == second[3]
      -- Also check the run actually moves (frames differ from each other), or the test is vacuous
      local moving = first[2] ~= first[3]
      local msg = string.format("saved at scanline %d dot %d, loaded at scanline %d; frame F from line %d x %d on %s, F+1 %s, F+2 %s; frames differ from each other: %s",
        saveScanline, saveCycle, loadScanline, startRow, startX, ok0 and "match" or "DIFFER", ok1 and "match" or "DIFFER", ok2 and "match" or "DIFFER", tostring(moving))
      finish(ok0 and ok1 and ok2 and moving and saveScanline > 0 and saveScanline ~= loadScanline, msg)
    end
  end
end, emu.eventType.endFrame)
