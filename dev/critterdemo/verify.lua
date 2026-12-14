-- Verify critterdemo in Mesen2 headless (--testrunner)
local outDir = "C:/jbax-and-his-ai-pals/015-mmc3x-nes/build/shots"
local frame = 0
local holdUntil = -1
local oam_x0 = {}
local ext_x0 = {}
local oam_y0 = {}
local ext_y0 = {}
local report = {}

local function snapshot(tbl_x, tbl_y, base)
  for i = 0, 63 do
    tbl_y[i] = emu.read(base + i * 4, emu.memType.nesMemory)
    tbl_x[i] = emu.read(base + i * 4 + 3, emu.memType.nesMemory)
  end
end

local function count_moved(tbl_x, tbl_y, base)
  local moved = 0
  for i = 0, 63 do
    local y = emu.read(base + i * 4, emu.memType.nesMemory)
    local x = emu.read(base + i * 4 + 3, emu.memType.nesMemory)
    if x ~= tbl_x[i] or y ~= tbl_y[i] then
      moved = moved + 1
    end
  end
  return moved
end

emu.addEventCallback(function()
  if frame <= holdUntil then
    emu.setInput({ start = true }, 0)
  end
end, emu.eventType.inputPolled)

emu.addEventCallback(function()
  frame = frame + 1
  if frame == 5 then
    snapshot(oam_x0, oam_y0, 0x0200)
    snapshot(ext_x0, ext_y0, 0x0300)
  elseif frame == 65 then
    local oam_moved = count_moved(oam_x0, oam_y0, 0x0200)
    local ext_moved = count_moved(ext_x0, ext_y0, 0x0300)
    local rows = emu.read(0x50F0, emu.memType.nesDebug) | (emu.read(0x50F1, emu.memType.nesDebug) << 8)
    local max_drop = emu.read(0x50F2, emu.memType.nesDebug)
    local cap_lines = emu.read(0x50F3, emu.memType.nesDebug)
    local comp_on = emu.read(0x0A, emu.memType.nesMemory)
    local active_n = emu.read(0x0D, emu.memType.nesMemory)
    report[#report + 1] = string.format(
      "FRAME65 comp=%d active=%d oam_moved=%d/64 ext_moved=%d/64 rows=%d max_drop=%d cap_lines=%d",
      comp_on, active_n, oam_moved, ext_moved, rows, max_drop, cap_lines
    )
    local png = emu.takeScreenshot()
    local f = assert(io.open(outDir .. "/critter_on.png", "wb"))
    f:write(png)
    f:close()
    holdUntil = frame + 2
  elseif frame == 75 then
    local comp_on = emu.read(0x0A, emu.memType.nesMemory)
    report[#report + 1] = string.format("FRAME75 comp=%d", comp_on)
    local png = emu.takeScreenshot()
    local f = assert(io.open(outDir .. "/critter_off.png", "wb"))
    f:write(png)
    f:close()
    local ok = (comp_on == 0)
    local lf = assert(io.open(outDir .. "/critter_verify.txt", "w"))
    lf:write((ok and "PASS\n" or "FAIL\n") .. table.concat(report, "\n") .. "\n")
    lf:close()
    emu.stop(ok and 0 or 1)
  end
end, emu.eventType.endFrame)
