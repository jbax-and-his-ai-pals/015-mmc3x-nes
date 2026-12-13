-- Per-frame measurement harness for the stock-Mesen baseline (M0).
-- Run headless:  emu-stock\Mesen.exe --testRunner --doNotSaveSettings --debug.scriptWindow.allowIoOsAccess=true --timeout=300 tools\harness\baseline.lua roms\mm2.nes
-- (or load in the Script window with I/O access enabled). Configured by environment variables:
--   HARNESS_OUT     csv path (default build/harness.csv)
--   HARNESS_FRAMES  video frames to record after start (default 3600 = 60 s)
--   HARNESS_STATE   optional .mss savestate to load before frame 0
--   HARNESS_INPUT   optional input script: lines "<frame> <buttons>", buttons joined by + (e.g. "30 right+b"), "-" or empty = release all
-- One CSV row per video frame (sampled at the endFrame event, scanline 240, so OAM is what the PPU just drew).
-- Game is detected from the code bytes at the NMI entry.

local MEM = emu.memType
local function ram(a)   return emu.read(a, MEM.nesInternalRam) end
local function oam(a)   return emu.read(a, MEM.nesSpriteRam) end
local function cpu(a)   return emu.read(a, MEM.nesDebug) end

local OUT    = os.getenv("HARNESS_OUT") or "build/harness.csv"
local NFRAME = tonumber(os.getenv("HARNESS_FRAMES") or "3600")
local STATE  = os.getenv("HARNESS_STATE")
local INPUT  = os.getenv("HARNESS_INPUT")

-- ---- game detection -------------------------------------------------------
local game
if cpu(0xCFF0) == 0x48 and cpu(0xCFF1) == 0x08 and cpu(0xC08E) == 0xA5 and cpu(0xC08F) == 0x1D then game = "mm2"
elseif cpu(0xC07B) == 0x08 and cpu(0xC07C) == 0x2C and cpu(0xC07D) == 0x00 and cpu(0xC07E) == 0x01 then game = "z2" end
local f = assert(io.open(OUT, "w"))
if not game then f:write("unknown game\n") f:close() emu.stop(2) return end

-- ---- input script ----------------------------------------------------------
local inputs = {}   -- sorted list of {frame, table}
if INPUT then
  for line in io.lines(INPUT) do
    local fr, btns = line:match("^%s*(%d+)%s*(%S*)")
    if fr then
      local t = {}
      if btns ~= "" and btns ~= "-" then for b in btns:gmatch("[^+]+") do t[b] = true end end
      inputs[#inputs + 1] = { tonumber(fr), t }
    end
  end
  table.sort(inputs, function(a, b) return a[1] < b[1] end)
end
local frame, inputIdx, curInput = 0, 0, {}

-- ---- per-frame counters (reset after each row) -----------------------------
local c = {}
local function resetCounters()
  c = { nmiCycles = 0, nmiStart = nil, nmi = 0, nmiLag = 0, logicNmi = 0, sprites = 0, water = 0, drawMax = 0, sprCount = -1, s0line = -1 }
end
resetCounters()

if game == "mm2" then
  -- NMI entry: lag if the main loop has not cleared znmi_wait ($1D)
  emu.addMemoryCallback(function()
    c.nmi = c.nmi + 1
    if ram(0x1D) ~= 0 then c.nmiLag = c.nmiLag + 1 end
  end, emu.callbackType.exec, 0xCFF0)
  emu.addMemoryCallback(function() c.sprites = c.sprites + 1 end, emu.callbackType.exec, 0xCC77)       -- _sprites: only the gameplay main loop calls it
  emu.addMemoryCallback(function() c.water = c.water + 1 end, emu.callbackType.exec, 0xC0ED)          -- _nmi_wait_water spin (extra wait, not a lag)
  emu.addMemoryCallback(function() c.sprCount = ram(0x06) // 4 end, emu.callbackType.exec, 0xCCE5)    -- _draw_sprites_done: z06/4 sprites placed
  emu.addMemoryCallback(function() c.drawMax = c.drawMax + 1 end, emu.callbackType.exec, 0xCEF7)      -- _draw_max: 64th sprite stored
else
  emu.addMemoryCallback(function() c.nmi = c.nmi + 1 end, emu.callbackType.exec, 0xC07B)              -- gameplay NMI handler entry (all three $0100 paths pass here)
end

-- NMI duration in CPU cycles: entry to its RTI (MM2 $CFF0 -> $D0D6, Z2 $C07B -> $C1B5)
local nmiIn, nmiOut = (game == "mm2") and 0xCFF0 or 0xC07B, (game == "mm2") and 0xD0D6 or 0xC1B5
emu.addMemoryCallback(function() c.nmiStart = emu.getState()["cpu.cycleCount"] end, emu.callbackType.exec, nmiIn)
emu.addMemoryCallback(function()
  if c.nmiStart then c.nmiCycles = c.nmiCycles + emu.getState()["cpu.cycleCount"] - c.nmiStart; c.nmiStart = nil end
end, emu.callbackType.exec, nmiOut)

-- first read of $2002 that sees bit 6 set = sprite-0 hit line the game observed
emu.addMemoryCallback(function(addr, value)
  if c.s0line < 0 and value and (value & 0x40) ~= 0 then
    local sl = emu.getState()["ppu.scanline"]
    if sl >= 0 and sl < 240 then c.s0line = sl end   -- reads in vblank/pre-render see the previous frame's flag
  end
end, emu.callbackType.read, 0x2002, 0x2002)

-- ---- OAM analysis ----------------------------------------------------------
local function analyseOam()
  local h = emu.getState()["ppu.control.largeSprites"] and 16 or 8
  local line = {}
  for i = 0, 239 do line[i] = 0 end
  local total, dropUnique = 0, 0
  local ys = {}
  for i = 0, 63 do
    local y = oam(i * 4)
    if y < 0xEF then
      total = total + 1
      ys[#ys + 1] = { i, y + 1, y + h }
    end
  end
  local dropped = {}
  for _, s in ipairs(ys) do
    for l = s[2], math.min(s[3], 239) do
      line[l] = line[l] + 1
      if line[l] > 8 then dropped[s[1]] = true end   -- OAM order: the 9th+ sprite on a line is the one lost
    end
  end
  local maxl, over, droppedLines = 0, 0, 0
  for l = 0, 239 do
    if line[l] > maxl then maxl = line[l] end
    if line[l] > 8 then over = over + 1; droppedLines = droppedLines + line[l] - 8 end
  end
  for _ in pairs(dropped) do dropUnique = dropUnique + 1 end
  return h, total, maxl, over, droppedLines, dropUnique
end

-- ---- CSV -------------------------------------------------------------------
local header = "frame,sprite_h,oam_visible,max_per_line,lines_over8,dropped_line_slots,dropped_sprites,s0_line,nmi_count,nmi_cycles,lag"
if game == "mm2" then
  header = header .. ",nmi_lag_count,gameplay,water_wait,objs_active,objs_visible,sprites_drawn,draw_max,frame_ctr"
else
  header = header .. ",ctx_0100,mode_0736,v073D,v0740,v0722,v0726,enemies,projectiles,sprites_visible_oam"
end
f:write(header .. "\n")

local function row()
  local h, total, maxl, over, dl, du = analyseOam()
  local r = { frame, h, total, maxl, over, dl, du, c.s0line, c.nmi, c.nmiCycles }
  if game == "mm2" then
    local gameplay = (c.sprites > 0) and 1 or 0
    -- lag only counts inside the gameplay loop; other loops hold $1D nonzero on purpose
    local lag = (gameplay == 1 and c.nmiLag > 0) and 1 or 0
    local active, visible = 0, 0
    for i = 0, 31 do
      local fl = ram(0x420 + i)
      if (fl & 0x80) ~= 0 then active = active + 1; if (fl & 0x20) == 0 then visible = visible + 1 end end
    end
    for _, v in ipairs({ lag, c.nmiLag, gameplay, (c.water > 0) and 1 or 0, active, visible, c.sprCount, c.drawMax, ram(0x1C) }) do r[#r + 1] = v end
  else
    local en, pr = 0, 0
    for i = 0, 5 do
      if ram(0xB6 + i) ~= 0 then en = en + 1 end
      if ram(0x87 + i) ~= 0 then pr = pr + 1 end
    end
    for _, v in ipairs({ (c.nmi == 0) and 1 or 0, ram(0x100), ram(0x736), ram(0x73D), ram(0x740), ram(0x722), ram(0x726), en, pr, total }) do r[#r + 1] = v end
  end
  f:write(table.concat(r, ",") .. "\n")
end

-- ---- driving ---------------------------------------------------------------
local started = (STATE == nil)
local loaded = false
if STATE then
  -- loadSavestate is only allowed inside a CPU exec callback: do it on the first NMI entry, start recording on the next frame
  local nmiAddr = (game == "mm2") and 0xCFF0 or 0xC07B
  local ref
  ref = emu.addMemoryCallback(function()
    if loaded then return end
    loaded = true
    local sf = assert(io.open(STATE, "rb")); local data = sf:read("*a"); sf:close()
    if not emu.loadSavestate(data) then f:write("savestate load failed\n") f:close() emu.stop(3) end
  end, emu.callbackType.exec, nmiAddr)
  emu.addEventCallback(function()
    if loaded and not started then started = true; resetCounters() end
  end, emu.eventType.startFrame)
end

emu.addEventCallback(function()
  if not started then return end
  curInput = {}
  while inputIdx < #inputs and inputs[inputIdx + 1][1] <= frame do inputIdx = inputIdx + 1; curInput = inputs[inputIdx][2] end
  if inputIdx > 0 then curInput = inputs[inputIdx][2] end
  emu.setInput(curInput, 0)
end, emu.eventType.inputPolled)

emu.addEventCallback(function()
  if not started then return end
  row()
  resetCounters()
  frame = frame + 1
  if frame % 600 == 0 then f:flush() end
  if frame >= NFRAME then f:close() emu.stop(0) end
end, emu.eventType.endFrame)
