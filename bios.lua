-- LIGHTNING BIOS 1.2
-- Animated frame edition for OpenComputers.
-- Safe test build: does not overwrite EEPROM firmware.

local component = require("component")
local computer = require("computer")
local event = require("event")
local unicode = require("unicode")
local term = require("term")

_G.component, _G.computer, _G.unicode = component, computer, unicode
local okBit, bitLib = pcall(require, "bit32")
if okBit then _G.bit32 = bitLib end

local gpuAddress = component.list("gpu")()
local gpu = gpuAddress and component.proxy(gpuAddress)
local W, H = 80, 25
if gpu then
  local ok, w, h = pcall(gpu.getResolution)
  if ok then W, H = w, h end
end

local C = {
  black = 0x07090E, panel = 0x101722, panel2 = 0x182333,
  red = 0xD7192D, deepRed = 0x650D1B, gold = 0xFFC928,
  paleGold = 0xFFF0A0, white = 0xF2F5FA, muted = 0x91A0B4,
  line = 0x3B485B, green = 0x55D995
}
local VERSION = "BIOS 1.2"

local function setColors(fg, bg)
  if gpu then
    pcall(gpu.setForeground, fg or C.white)
    pcall(gpu.setBackground, bg or C.black)
  end
end

local function put(x, y, value, fg, bg)
  if not gpu then return end
  if x < 1 or y < 1 or x > W or y > H then return end
  setColors(fg, bg)
  pcall(gpu.set, math.floor(x), math.floor(y), tostring(value))
end

local function fill(x, y, w, h, ch, fg, bg)
  if not gpu or w < 1 or h < 1 then return end
  setColors(fg, bg)
  pcall(gpu.fill, x, y, w, h, ch or " ")
end

local function center(y, value, fg, bg)
  local s = tostring(value)
  put(math.max(1, math.floor((W - unicode.len(s)) / 2) + 1), y, s, fg, bg)
end

local function setLabels()
  local eeprom = component.list("eeprom")()
  local graphics = component.list("gpu")()
  if eeprom and component.setLabel then pcall(component.setLabel, eeprom, "LIGHTNING BIOS") end
  if graphics and component.setLabel then pcall(component.setLabel, graphics, "LIGHTNING RTX PRO 670000") end
end

-- Full perimeter animation: a moving gold highlight travels clockwise.
local function drawFrame(tick)
  fill(1, 1, W, H, " ", C.white, C.black)
  local perimeter = math.max(1, (W - 2) * 2 + (H - 2) * 2)
  local head = tick % perimeter
  local function edgeColor(pos)
    local d = (pos - head) % perimeter
    if d == 0 then return C.paleGold end
    if d <= 2 then return C.gold end
    if d <= 5 then return C.red end
    return C.deepRed
  end

  -- Top and bottom rails
  for x = 1, W do
    local pTop = x - 1
    local pBottom = (W - 1) + (H - 2) + (W - x)
    put(x, 1, (x == 1 or x == W) and "+" or "=", edgeColor(pTop), C.black)
    put(x, H, (x == 1 or x == W) and "+" or "=", edgeColor(pBottom), C.black)
  end

  -- Left and right rails
  for y = 2, H - 1 do
    local pLeft = (W - 1) + (H - 1) + (W - 1) + (H - y)
    local pRight = (W - 1) + (y - 1)
    put(1, y, "|", edgeColor(pLeft), C.black)
    put(W, y, "|", edgeColor(pRight), C.black)
  end

  -- Side branding, vertically oriented, kept within the border.
  local leftText = "LIGHTNING"
  local rightText = VERSION
  local ly = math.max(3, math.floor((H - unicode.len(leftText)) / 2))
  for i = 1, unicode.len(leftText) do
    local ch = unicode.sub(leftText, i, i)
    local col = ((tick + i) % 4 == 0) and C.gold or C.red
    put(2, ly + i - 1, ch, col, C.black)
  end
  local ry = math.max(3, math.floor((H - unicode.len(rightText)) / 2))
  for i = 1, unicode.len(rightText) do
    local ch = unicode.sub(rightText, i, i)
    local col = ((tick + i + 2) % 4 == 0) and C.paleGold or C.red
    put(W - 1, ry + i - 1, ch, col, C.black)
  end

  -- Inner frame and title rail
  fill(4, 3, W - 6, H - 5, " ", C.white, C.panel)
  fill(4, 3, W - 6, 1, " ", C.white, C.deepRed)
  put(6, 3, "LIGHTNING SYSTEMS", C.white, C.deepRed)
  local rightLabel = VERSION .. "  |  BOOT MANAGER"
  put(W - 5 - unicode.len(rightLabel), 3, rightLabel, C.gold, C.deepRed)
end

local function drawLogo(tick)
  local pulse = (tick % 2 == 0) and C.gold or C.paleGold
  center(5, "       /------\\       ", C.red, C.panel)
  center(6, "      /        \\      ", C.red, C.panel)
  center(7, "     |    /\\    |     ", C.red, C.panel)
  center(8, "     |   /  \\   |     ", pulse, C.panel)
  center(9, "      \\  \\/  /      ", C.red, C.panel)
  center(10, "       \\____/       ", C.red, C.panel)
  center(11, "LIGHTNING BIOS", C.white, C.panel)
  center(12, "ADVANCED BOOT FIRMWARE", C.muted, C.panel)
end

local function splash()
  if not gpu then
    term.clear()
    print("LIGHTNING BIOS 1.2 - Starting...")
    return
  end
  for tick = 1, 32 do
    drawFrame(tick)
    drawLogo(tick)
    center(15, "INITIALIZING HARDWARE", C.white, C.panel)
    local barW = math.max(10, math.min(W - 22, 38))
    local bx = math.floor((W - barW) / 2) + 1
    fill(bx, 17, barW, 1, "-", C.line, C.panel2)
    fill(bx, 17, math.floor(barW * tick / 32), 1, "=", C.gold, C.panel2)
    center(19, "PLEASE WAIT", C.muted, C.panel)
    center(H - 3, "SECURE FIRMWARE INTERFACE", C.muted, C.panel)
    event.pull(0.06)
  end
end

local function findMineOS()
  for address in component.list("filesystem") do
    local proxy = component.proxy(address)
    if proxy then
      local ok, label = pcall(proxy.getLabel)
      if ok and label == "MineOS HDD" and proxy.exists("/OS.lua") then return address, proxy end
    end
  end
end

local function readFile(proxy, path)
  local handle, reason = proxy.open(path, "r")
  if not handle then return nil, reason end
  local parts = {}
  while true do
    local data, err = proxy.read(handle, 4096)
    if not data then
      if err then pcall(proxy.close, handle); return nil, err end
      break
    end
    parts[#parts + 1] = data
  end
  proxy.close(handle)
  return table.concat(parts)
end

local function messageScreen(title, lines)
  if gpu then
    drawFrame(0)
    center(7, title, C.gold, C.panel)
    for i, line in ipairs(lines) do put(7, 9 + i, tostring(line):sub(1, W - 16), C.white, C.panel) end
    center(H - 4, "PRESS ANY KEY TO RETURN", C.muted, C.panel)
  else
    term.clear(); print(title)
    for _, line in ipairs(lines) do print(line) end
    print("Press any key to return.")
  end
  event.pull("key_down")
end

local function startMineOS()
  local address, drive = findMineOS()
  if not drive then
    messageScreen("MINEOS NOT FOUND", {"MineOS HDD or /OS.lua was not found."})
    return
  end
  local source, readError = readFile(drive, "/OS.lua")
  if not source then messageScreen("MINEOS READ ERROR", {tostring(readError)}); return end

  local eepromAddress = component.list("eeprom")()
  local eeprom = eepromAddress and component.proxy(eepromAddress)
  local oldData
  if eeprom and type(eeprom.getData) == "function" then
    local ok, value = pcall(eeprom.getData)
    if ok then oldData = value end
    pcall(eeprom.setData, address)
  end

  _G.component, _G.computer, _G.unicode = component, computer, unicode
  local loaded, chunk = pcall(load, source, "=/OS.lua", "t", _G)
  local ok, runError
  if loaded and chunk then ok, runError = xpcall(chunk, debug.traceback)
  else ok, runError = false, chunk end
  if eeprom and oldData ~= nil then pcall(eeprom.setData, oldData) end
  if not ok then messageScreen("MINEOS BOOT ERROR", {tostring(runError)}) end
end

local function startNexus()
  local ok, result = pcall(dofile, "/home/nexus-os/system/desktop.lua")
  if not ok then messageScreen("NEXUS START ERROR", {tostring(result), "Check the NEXUS installation path."}) end
end

local options = {
  {label = "START NEXUS OS", detail = "Launch the NEXUS desktop", action = startNexus},
  {label = "START MINEOS", detail = "Boot MineOS from its dedicated HDD", action = startMineOS},
  {label = "RESTART COMPUTER", detail = "Restart this OpenComputers machine", action = function() computer.shutdown(true) end}
}

local selected, tick = 1, 0
setLabels()
splash()
while true do
  tick = tick + 1
  drawFrame(tick)
  drawLogo(tick)
  center(14, "SYSTEM BOOT SELECTION", C.white, C.panel)
  for i, option in ipairs(options) do
    local y = 16 + (i - 1) * 2
    local bg = (i == selected) and C.red or C.panel2
    fill(7, y, W - 12, 1, " ", C.white, bg)
    put(9, y, (i == selected and ">> " or "   ") .. option.label, (i == selected and C.gold or C.white), bg)
  end
  center(H - 4, "W/S OR ARROWS: SELECT     ENTER: BOOT     1-3: QUICK SELECT", C.muted, C.panel)
  center(H - 2, "LIGHTNING BIOS 1.2  |  SYSTEM READY", C.green, C.black)

  local _, _, char, code = event.pull(0.12, "key_down")
  if char then
    if char == string.byte("1") then selected = 1; options[selected].action()
    elseif char == string.byte("2") then selected = 2; options[selected].action()
    elseif char == string.byte("3") then selected = 3; options[selected].action()
    elseif char == 13 then options[selected].action()
    elseif char == string.byte("w") or char == string.byte("W") or code == 200 then selected = math.max(1, selected - 1)
    elseif char == string.byte("s") or char == string.byte("S") or code == 208 then selected = math.min(#options, selected + 1)
    end
  end
end
