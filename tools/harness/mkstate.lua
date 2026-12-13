-- Run the input script from power-on and write a savestate (.mss-compatible) at a given frame.
-- env: HARNESS_INPUT, STATE_FRAME, STATE_OUT
local INPUT = os.getenv("HARNESS_INPUT"); local AT = tonumber(os.getenv("STATE_FRAME")); local OUT = os.getenv("STATE_OUT")
local inputs = {}
for line in io.lines(INPUT) do
  local fr, b = line:match("^%s*(%d+)%s*(%S*)")
  if fr then local t = {}; if b ~= "" and b ~= "-" then for x in b:gmatch("[^+]+") do t[x] = true end end; inputs[#inputs+1] = {tonumber(fr), t} end
end
table.sort(inputs, function(a,b) return a[1] < b[1] end)
local frame, idx, cur = 0, 0, {}
emu.addEventCallback(function()
  while idx < #inputs and inputs[idx+1][1] <= frame do idx = idx + 1; cur = inputs[idx][2] end
  emu.setInput(cur, 0)
end, emu.eventType.inputPolled)
-- createSavestate is only allowed inside a CPU exec callback, so save at the first NMI entry at/after the target frame
local NMI = (emu.read(0xCFF0, emu.memType.nesDebug) == 0x48 and emu.read(0xC08E, emu.memType.nesDebug) == 0xA5) and 0xCFF0 or 0xC07B
emu.addMemoryCallback(function()
  if frame >= AT then
    local f = io.open(OUT, "wb"); f:write(emu.createSavestate()); f:close(); emu.stop(0)
  end
end, emu.callbackType.exec, NMI)
emu.addEventCallback(function() frame = frame + 1 end, emu.eventType.endFrame)
