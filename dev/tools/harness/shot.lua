-- Dump raw screenshots (BGRA 256x240) at chosen frames, driven by the same input script as baseline.lua.
-- env: HARNESS_INPUT, SHOT_FRAMES="300,600,..." SHOT_DIR=dir ; convert with raw2png.py
local INPUT = os.getenv("HARNESS_INPUT"); local DIR = os.getenv("SHOT_DIR")
local want = {}; local last = 0
for n in os.getenv("SHOT_FRAMES"):gmatch("%d+") do want[tonumber(n)] = true; last = math.max(last, tonumber(n)) end
local inputs = {}
if INPUT then for line in io.lines(INPUT) do
  local fr, b = line:match("^%s*(%d+)%s*(%S*)")
  if fr then local t = {}; if b ~= "" and b ~= "-" then for x in b:gmatch("[^+]+") do t[x] = true end end; inputs[#inputs+1] = {tonumber(fr), t} end
end end
table.sort(inputs, function(a,b) return a[1] < b[1] end)
local frame, idx, cur = 0, 0, {}
emu.addEventCallback(function()
  while idx < #inputs and inputs[idx+1][1] <= frame do idx = idx + 1; cur = inputs[idx][2] end
  emu.setInput(cur, 0)
end, emu.eventType.inputPolled)
emu.addEventCallback(function()
  if want[frame] then
    local buf = emu.getScreenBuffer()
    local f = io.open(DIR .. "/f" .. frame .. ".raw", "wb")
    local parts = {}
    for i = 1, #buf do parts[#parts+1] = string.pack("<I4", buf[i] & 0xFFFFFFFF) end
    f:write(table.concat(parts)); f:close()
  end
  frame = frame + 1
  if frame > last then emu.stop(0) end
end, emu.eventType.endFrame)
