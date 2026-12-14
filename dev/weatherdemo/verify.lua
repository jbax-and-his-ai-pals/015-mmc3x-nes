local outDir = "C:/jbax-and-his-ai-pals/015-mmc3x-nes/build/shots"
local frame = 0
local stage = 0
local ok = true
local report = {}
local holdUntil = -1

local function saveRgb(name)
  local buf = emu.getScreenBuffer()
  local parts = {}
  for i = 1, #buf do
    parts[i] = string.pack(">I3", buf[i])
  end
  local f = assert(io.open(outDir .. "/" .. name .. ".rgb", "wb"))
  f:write(table.concat(parts))
  f:close()
end

emu.addEventCallback(function()
  if frame <= holdUntil then
    emu.setInput({ right = true }, 0)
  end
end, emu.eventType.inputPolled)

emu.addEventCallback(function()
  frame = frame + 1
  if stage == 0 and frame == 25 then
    local rows = emu.read(0x50F0, emu.memType.nesDebug) | (emu.read(0x50F1, emu.memType.nesDebug) << 8)
    report[#report + 1] = string.format("snow rows=%d", rows)
    if rows == 0 then ok = false end
    saveRgb("weather_snow")
    holdUntil = frame + 2
    stage = 1
  elseif stage == 1 and frame == 50 then
    local rows = emu.read(0x50F0, emu.memType.nesDebug) | (emu.read(0x50F1, emu.memType.nesDebug) << 8)
    report[#report + 1] = string.format("rain rows=%d", rows)
    if rows == 0 then ok = false end
    saveRgb("weather_rain")
    holdUntil = frame + 2
    stage = 2
  elseif stage == 2 and frame == 75 then
    local rows = emu.read(0x50F0, emu.memType.nesDebug) | (emu.read(0x50F1, emu.memType.nesDebug) << 8)
    report[#report + 1] = string.format("ember rows=%d", rows)
    if rows == 0 then ok = false end
    saveRgb("weather_ember")
    holdUntil = frame + 2
    stage = 3
  elseif stage == 3 and frame == 100 then
    local rows = emu.read(0x50F0, emu.memType.nesDebug) | (emu.read(0x50F1, emu.memType.nesDebug) << 8)
    report[#report + 1] = string.format("meteor rows=%d", rows)
    if rows == 0 then ok = false end
    saveRgb("weather_meteor")
    local lf = assert(io.open(outDir .. "/weather_verify.txt", "w"))
    lf:write((ok and "PASS\n" or "FAIL\n") .. table.concat(report, "\n") .. "\n")
    lf:close()
    emu.stop(ok and 0 or 1)
  end
end, emu.eventType.endFrame)
