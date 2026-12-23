-- LIGHTNING BIOS 1.11
-- Animated four-edge frame, shield emblem, hardware labels.
-- EEPROM stage-2 firmware; loaded by the compact EEPROM bootstrap.

-- Minimal firmware compatibility layer (no OpenOS libraries required).
local component = component
local computer = computer
local rawInvoke = component.invoke
local function proxy(address)
  return setmetatable({}, {__index = function(_, method)
    return function(...) return rawInvoke(address, method, ...) end
  end})
end
component.proxy = component.proxy or proxy
component.isAvailable = component.isAvailable or function(kind)
  return component.list(kind)() ~= nil
end

local unicode = {
  len = function(s) return #tostring(s) end,
  sub = function(s, a, b) return string.sub(s, a, b) end
}
local function pull(timeout, filter)
  if type(timeout) == "string" then filter, timeout = timeout, nil end
  local deadline = timeout and (computer.uptime() + timeout) or nil
  while true do
    local wait = deadline and math.max(0, deadline - computer.uptime()) or nil
    local signal = {computer.pullSignal(wait)}
    if signal[1] == nil then return nil end
    if not filter or signal[1] == filter then return table.unpack(signal) end
    if deadline and computer.uptime() >= deadline then return nil end
  end
end
local event = {pull = pull}
local term = {
  clear = function()
    local ga = component.list("gpu")()
    local sa = component.list("screen")()
    if ga and sa then
      local g = component.proxy(ga)
      pcall(g.bind, sa)
      local w, h = g.maxResolution()
      pcall(g.setResolution, w, h)
      pcall(g.setBackground, 0x000000)
      pcall(g.fill, 1, 1, w, h, " ")
    end
  end
}
_G.component, _G.computer, _G.unicode = component, computer, unicode
_G.event, _G.term = event, term

local gpuAddress = component.list("gpu")()
local gpu = gpuAddress and component.proxy(gpuAddress)
local W, H = 80, 25
if gpu then
  local ok, w, h = pcall(gpu.getResolution)
  if ok and w and h then W, H = w, h end
end

local VERSION = "BIOS 1.11"
local C = {
  black=0x07090E, panel=0x101722, panel2=0x182333,
  red=0xD7192D, darkRed=0x650D1B, gold=0xFFC928,
  pale=0xFFF0A0, white=0xF2F5FA, muted=0x91A0B4,
  line=0x3B485B, green=0x55D995
}

local function colors(fg, bg)
  if not gpu then return end
  pcall(gpu.setForeground, fg or C.white)
  pcall(gpu.setBackground, bg or C.black)
end

local function put(x, y, value, fg, bg)
  if not gpu or y < 1 or y > H then return end
  local s = tostring(value)
  if x < 1 then s = unicode.sub(s, 2 - x); x = 1 end
  if x > W or unicode.len(s) == 0 then return end
  local room = W - x + 1
  if unicode.len(s) > room then s = unicode.sub(s, 1, room) end
  colors(fg, bg)
  pcall(gpu.set, math.floor(x), math.floor(y), s)
end

local function fill(x, y, w, h, ch, fg, bg)
  if not gpu or w < 1 or h < 1 then return end
  colors(fg, bg)
  pcall(gpu.fill, math.floor(x), math.floor(y), math.floor(w), math.floor(h), ch or " ")
end

local function center(y, value, fg, bg)
  local s = tostring(value)
  put(math.floor((W - unicode.len(s)) / 2) + 1, y, s, fg, bg)
end

local function setHardwareLabels()
  local eepromAddress = component.list("eeprom")()
  if eepromAddress then
    local chip = component.proxy(eepromAddress)
    if chip and type(chip.setLabel) == "function" then
      pcall(chip.setLabel, "LIGHTNING BIOS")
    end
  end
  if gpu and type(gpu.setLabel) == "function" then
    pcall(gpu.setLabel, "LIGHTNING RTX PRO 670000")
  end
end

local function frameColor(distance)
  if distance == 0 then return C.pale end
  if distance <= 2 then return C.gold end
  if distance <= 6 then return C.red end
  return C.darkRed
end

local function drawStaticLayout()
  -- Paint the background and panels once. Never clear the whole display per frame.
  fill(1, 1, W, H, " ", C.white, C.black)
  fill(4, 3, W - 6, H - 5, " ", C.white, C.panel)
  fill(4, 3, W - 6, 1, " ", C.white, C.darkRed)
  put(6, 3, "LIGHTNING SYSTEMS", C.white, C.darkRed)
  local label = VERSION .. "  |  BOOT MANAGER"
  put(W - unicode.len(label) - 5, 3, label, C.gold, C.darkRed)

  local left, right = "LIGHTNING", VERSION
  local startL = math.max(3, math.floor((H - unicode.len(left)) / 2))
  local startR = math.max(3, math.floor((H - unicode.len(right)) / 2))
  for i = 1, unicode.len(left) do
    put(2, startL + i - 1, unicode.sub(left, i, i), C.red, C.black)
  end
  for i = 1, unicode.len(right) do
    put(W - 1, startR + i - 1, unicode.sub(right, i, i), C.gold, C.black)
  end
end

local borderReady = false
local lastHead = nil
local trailLength = 7
local function edgePoint(pos)
  local perimeter = math.max(1, 2 * W + 2 * H - 4)
  pos = pos % perimeter
  if pos < W then
    local x = pos + 1
    return x, 1, (x == 1 or x == W) and "+" or "="
  end
  pos = pos - W
  if pos < H - 1 then
    local y = pos + 2
    return W, y, (y == H) and "+" or "|"
  end
  pos = pos - (H - 1)
  if pos < W - 1 then
    local x = W - 1 - pos
    return x, H, (x == 1) and "+" or "="
  end
  pos = pos - (W - 1)
  local y = H - 1 - pos
  return 1, y, (y == 1) and "+" or "|"
end

local function paintEdge(pos, fg)
  local x, y, ch = edgePoint(pos)
  put(x, y, ch, fg, C.black)
end

local function drawFrame(tick)
  local perimeter = 2 * W + 2 * H - 4
  if not borderReady then
    for pos = 0, perimeter - 1 do paintEdge(pos, C.darkRed) end
    borderReady = true
  end
  -- Update only the animated border trail; all inner UI stays untouched.
  if lastHead ~= nil then
    for i = 0, trailLength do paintEdge((lastHead - i) % perimeter, C.darkRed) end
  end
  local head = (tick * 2) % perimeter
  for i = trailLength, 0, -1 do
    local distance = trailLength - i
    local fg = distance == 0 and C.pale or distance <= 2 and C.gold
      or distance <= 4 and C.red or C.darkRed
    paintEdge((head - i) % perimeter, fg)
  end
  lastHead = head
end

local function drawLogo(tick)
  local gold = C.gold
  center(5, "       .--------.       ", C.red, C.panel)
  center(6, "      /          \\      ", C.red, C.panel)
  center(7, "     /    /\\     \\     ", C.red, C.panel)
  center(8, "    |    /  \\     |    ", gold, C.panel)
  center(9, "    |     \\/      |    ", gold, C.panel)
  center(10, "     \\            /     ", C.red, C.panel)
  center(11, "      '----------'      ", C.red, C.panel)
  center(12, "LIGHTNING BIOS", C.white, C.panel)
  center(13, "ADVANCED BOOT FIRMWARE", C.muted, C.panel)
end

local function drawSplash()
  if not gpu then term.clear(); print("LIGHTNING BIOS 1.3"); return end
  drawStaticLayout()
  drawLogo(0)
  for tick = 1, 28 do
    center(16, "INITIALIZING HARDWARE", C.white, C.panel)
    local bw = math.max(8, math.min(W - 22, 36))
    local bx = math.floor((W - bw) / 2) + 1
    fill(bx, 18, bw, 1, "-", C.line, C.panel2)
    fill(bx, 18, math.floor(bw * tick / 28), 1, "=", C.gold, C.panel2)
    center(H - 3, "LIGHTNING FIRMWARE INTERFACE", C.muted, C.panel)
    event.pull(1 / 60)
  end
end

local function showMessage(title, lines)
  if gpu then
    drawStaticLayout()
    drawFrame(0)
    center(7, title, C.gold, C.panel)
    for i, line in ipairs(lines) do put(7, 9 + i, tostring(line), C.white, C.panel) end
    center(H - 3, "PRESS ANY KEY TO RETURN", C.muted, C.panel)
  else
    term.clear(); print(title)
    for _, line in ipairs(lines) do print(line) end
  end
  event.pull("key_down")
end

local MINEOS_DRIVE_ID = "068d8604-cbd9-4da4-bb64-a35fb5b9cdd0"

local function findMineOS()
  for address in component.list("filesystem") do
    local drive = component.proxy(address)
    if drive then
      local okLabel, label = pcall(drive.getLabel)
      local okOS, hasOS = pcall(drive.exists, "/OS.lua")
      if (address == MINEOS_DRIVE_ID or (okLabel and label == "MineOS HDD"))
        and okOS and hasOS then
        return address, drive
      end
    end
  end
end

local function runPOST()
  local function statusLine(y, name, ok, detail)
    local mark = ok and "[ OK ]" or "[ -- ]"
    local color = ok and C.green or C.gold
    fill(7, y, W - 12, 1, " ", C.white, C.panel)
    put(9, y, mark, color, C.panel)
    put(17, y, name, C.white, C.panel)
    put(39, y, detail or (ok and "READY" or "NOT FOUND"), ok and C.muted or C.gold, C.panel)
  end

  -- POST is read-only: it checks components and the MineOS HDD without modifying files.
  fill(6, 15, W - 10, 10, " ", C.white, C.panel)
  center(15, "POWER-ON SELF TEST", C.gold, C.panel)

  local hasGPU = component.isAvailable("gpu")
  local hasScreen = component.isAvailable("screen")
  local hasKeyboard = component.isAvailable("keyboard")
  local hasEEPROM = component.isAvailable("eeprom")
  statusLine(17, "GRAPHICS / GPU", hasGPU, hasGPU and (W .. " x " .. H) or "NOT FOUND")
  statusLine(18, "DISPLAY", hasScreen, hasScreen and "CONNECTED" or "NOT FOUND")
  statusLine(19, "KEYBOARD", hasKeyboard, hasKeyboard and "CONNECTED" or "NOT FOUND")
  statusLine(20, "BIOS EEPROM", hasEEPROM, hasEEPROM and "CONNECTED" or "NOT FOUND")

  local driveAddress, drive = findMineOS()
  statusLine(21, "MINEOS HDD", drive ~= nil, drive and "DETECTED" or "NOT FOUND")
  statusLine(22, "MINEOS /OS.lua", drive ~= nil, drive and driveAddress:sub(1, 18) or "CHECK DRIVE")
  center(24, drive and "MINEOS DRIVE READY" or "MINEOS DRIVE NOT READY", drive and C.green or C.gold, C.panel)
  event.pull(1.5)
  -- Remove only the temporary POST panel before drawing the boot menu.
  fill(6, 15, W - 10, 10, " ", C.white, C.panel)
end

local function readFile(proxy, path)
  local handle, reason = proxy.open(path, "r")
  if not handle then return nil, reason end
  local chunks = {}
  while true do
    local data, err = proxy.read(handle, 4096)
    if not data then
      if err then pcall(proxy.close, handle); return nil, err end
      break
    end
    chunks[#chunks + 1] = data
  end
  pcall(proxy.close, handle)
  return table.concat(chunks)
end

local function startMineOS()
  local address, drive = findMineOS()
  if not drive then showMessage("MINEOS NOT FOUND", {"MineOS HDD or /OS.lua was not found."}); return end
  local source, reason = readFile(drive, "/OS.lua")
  if not source then showMessage("MINEOS READ ERROR", {tostring(reason)}); return end

  _G.component, _G.computer, _G.unicode = component, computer, unicode

  -- Give MineOS a small library loader rooted on its own HDD.
  local loaded = {
    component = component, computer = computer,
    unicode = unicode, event = event, term = term
  }
  local packageCompat = {loaded = loaded, path = "/Libraries/?.lua"}
  _G.package = packageCompat
  _G.require = function(name)
    if loaded[name] ~= nil then return loaded[name] end
    if name == "filesystem" then
      name = "Filesystem"
      if loaded[name] ~= nil then return loaded[name] end
    end
    if type(name) ~= "string" or name:find("%.%.", 1, true) then
      error("invalid library name: " .. tostring(name), 2)
    end
    local path = "/Libraries/" .. name .. ".lua"
    local librarySource, libraryError = readFile(drive, path)
    if not librarySource then error("unable to locate library " .. name .. ": " .. tostring(libraryError), 2) end
    local libraryChunk, loadError = load(librarySource, "=" .. path, "t", _G)
    if not libraryChunk then error(loadError, 2) end
    local result = libraryChunk()
    if result == nil then result = true end
    loaded[name] = result
    return result
  end

  local okLoad, chunk = pcall(load, source, "=/OS.lua", "t", _G)
  if not okLoad or type(chunk) ~= "function" then
    showMessage("MINEOS LOAD ERROR", {tostring(chunk)})
    return
  end
  local okRun, runError = xpcall(chunk, function(err) return tostring(err) end)
  if not okRun then showMessage("MINEOS BOOT ERROR", {tostring(runError)}) end
end

local function startNexus()
  local ok, reason = pcall(dofile, "/home/nexus-os/system/desktop.lua")
  if not ok then showMessage("NEXUS START ERROR", {tostring(reason)}) end
end

local choices = {
  {name="START NEXUS OS", hint="Launch the NEXUS desktop", run=startNexus},
  {name="START MINEOS", hint="Start MineOS from its HDD", run=startMineOS},
  {name="RESTART COMPUTER", hint="Restart this computer", run=function() computer.shutdown(true) end}
}

local function drawMenu(selected)
  center(15, "SYSTEM BOOT SELECTION", C.white, C.panel)
  for i, item in ipairs(choices) do
    local y = 17 + (i - 1) * 2
    local bg = (i == selected) and C.red or C.panel2
    fill(7, y, W - 12, 1, " ", C.white, bg)
    put(9, y, (i == selected and ">> " or "   ") .. item.name, C.white, bg)
  end
  center(H - 4, "W/S OR ARROWS: SELECT     ENTER: BOOT     1-3: QUICK SELECT", C.muted, C.panel)
  center(H - 2, VERSION .. "  |  SYSTEM READY", C.green, C.black)
end

setHardwareLabels()
drawStaticLayout()
drawSplash()
runPOST()
drawLogo(0)
local selected, tick = 1, 0
drawMenu(selected)

while true do
  tick = tick + 1
  drawFrame(tick)
  local _, _, char, code = event.pull(1 / 60, "key_down")
  local previous = selected
  if char then
    if char == string.byte("1") then selected = 1; choices[selected].run()
    elseif char == string.byte("2") then selected = 2; choices[selected].run()
    elseif char == string.byte("3") then selected = 3; choices[selected].run()
    elseif char == 13 then choices[selected].run()
    elseif char == string.byte("w") or char == string.byte("W") or code == 200 then selected = math.max(1, selected - 1)
    elseif char == string.byte("s") or char == string.byte("S") or code == 208 then selected = math.min(#choices, selected + 1)
    end
  end
  if selected ~= previous then drawMenu(selected) end
end
