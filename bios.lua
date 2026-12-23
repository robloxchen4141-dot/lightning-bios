-- LIGHTNING BIOS 1.1
-- Animated OpenComputers boot manager.
-- Safe test build: does not write or replace EEPROM firmware.

local component = require("component")
local computer = require("computer")
local event = require("event")
local unicode = require("unicode")
local term = require("term")

_G.component = component
_G.computer = computer
_G.unicode = unicode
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
  black = 0x080A10, panel = 0x111722, panel2 = 0x1A2433,
  red = 0xD7192D, red2 = 0x791020, gold = 0xFFC928,
  white = 0xF2F5FA, muted = 0x8E9BAD, green = 0x52D68A,
  line = 0x354153
}

local function color(fg, bg)
  if not gpu then return end
  pcall(gpu.setForeground, fg)
  pcall(gpu.setBackground, bg or C.black)
end

local function put(x, y, value, fg, bg)
  if not gpu then return end
  color(fg or C.white, bg or C.black)
  pcall(gpu.set, math.max(1, math.floor(x)), math.max(1, math.floor(y)), tostring(value))
end

local function fill(x, y, w, h, ch, fg, bg)
  if not gpu then return end
  color(fg or C.white, bg or C.black)
  pcall(gpu.fill, x, y, w, h, ch or " ")
end

local function center(y, value, fg, bg)
  local s = tostring(value)
  put(math.max(1, math.floor((W - unicode.len(s)) / 2) + 1), y, s, fg, bg)
end

local function setLabels()
  local eeprom = component.list("eeprom")()
  local graphics = component.list("gpu")()
  if eeprom and component.setLabel then
    pcall(component.setLabel, eeprom, "LIGHTNING BIOS")
  end
  if graphics and component.setLabel then
    pcall(component.setLabel, graphics, "LIGHTNING RTX PRO 670000")
  end
end

local function drawLogo(frame, y)
  local pulse = (frame % 2 == 0) and C.gold or 0xFFF08A
  local x = math.floor((W - 19) / 2) + 1
  put(x, y,       "      /------\      ", C.red, C.black)
  put(x, y + 1,   "     /        \     ", C.red, C.black)
  put(x, y + 2,   "    /    /\    \    ", C.red, C.black)
  put(x, y + 3,   "   |    /  \    |   ", C.red, C.black)
  put(x, y + 4,   "   |      /    |   ", pulse, C.black)
  put(x, y + 5,   "    \    /    /    ", C.red, C.black)
  put(x, y + 6,   "     \        /     ", C.red, C.black)
  put(x, y + 7,   "      \______/      ", C.red, C.black)
end

local function splash()
  if not gpu then
    term.clear()
    print("LIGHTNING BIOS 1.1 - Starting...")
    return
  end
  for frame = 1, 24 do
    fill(1, 1, W, H, " ", C.white, C.black)
    fill(2, 2, W - 2, H - 3, " ", C.white, C.panel)
    drawLogo(frame, 4)
    center(13, "LIGHTNING BIOS", C.white, C.panel)
    center(14, "ADVANCED BOOT FIRMWARE", C.muted, C.panel)
    local barW = math.min(W - 16, 44)
    local x = math.floor((W - barW) / 2) + 1
    fill(x, 18, barW, 1, "-", C.line, C.panel2)
    fill(x, 18, math.floor(barW * frame / 24), 1, "=", C.gold, C.panel2)
    center(20, "INITIALIZING SYSTEM", C.muted, C.panel)
    center(H - 2, "LIGHTNING SYSTEMS  |  OPENCOMPUTERS", C.muted, C.black)
    event.pull(0.045)
  end
end

local function findMineOS()
  for address in component.list("filesystem") do
    local proxy = component.proxy(address)
    if proxy then
      local ok, label = pcall(proxy.getLabel)
      if ok and label == "MineOS HDD" and proxy.exists("/OS.lua") then
        return address, proxy
      end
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
    fill(1, 1, W, H, " ", C.white, C.black)
    fill(3, 3, W - 4, H - 5, " ", C.white, C.panel)
    center(5, title, C.gold, C.panel)
    for i, line in ipairs(lines) do
      put(5, 7 + i, line, C.white, C.panel)
    end
    center(H - 3, "Press any key to return", C.muted, C.panel)
  else
    term.clear()
    print(title)
    for _, line in ipairs(lines) do print(line) end
    print("Press any key to return.")
  end
  event.pull("key_down")
end

local function startMineOS()
  local address, drive = findMineOS()
  if not drive then
    messageScreen("MINEOS NOT FOUND", {"No filesystem labelled MineOS HDD", "with /OS.lua was found."})
    return
  end
  local source, readError = readFile(drive, "/OS.lua")
  if not source then
    messageScreen("MINEOS READ ERROR", {tostring(readError)})
    return
  end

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
  if loaded and chunk then
    ok, runError = xpcall(chunk, debug.traceback)
  else
    ok, runError = false, chunk
  end

  if eeprom and oldData ~= nil then pcall(eeprom.setData, oldData) end
  if not ok then
    messageScreen("MINEOS BOOT ERROR", {tostring(runError):sub(1, math.max(20, W - 10))})
  end
end

local function startNexus()
  local ok, result = pcall(dofile, "/home/nexus-os/system/desktop.lua")
  if not ok then
    messageScreen("NEXUS START ERROR", {tostring(result):sub(1, math.max(20, W - 10)), "Check /home/nexus-os/system/desktop.lua"})
  end
end

local options = {
  {label = "START NEXUS OS", detail = "Launch the NEXUS desktop", action = startNexus},
  {label = "START MINEOS", detail = "Boot MineOS from its dedicated HDD", action = startMineOS},
  {label = "RESTART COMPUTER", detail = "Restart this OpenComputers machine", action = function() computer.shutdown(true) end}
}

local function drawMenu(selected, tick)
  if not gpu then
    term.clear()
    print("LIGHTNING BIOS 1.1")
    for i, option in ipairs(options) do
      print((i == selected and "> " or "  ") .. i .. ". " .. option.label)
    end
    print("Use W/S and ENTER, or press 1-3.")
    return
  end

  fill(1, 1, W, H, " ", C.white, C.black)
  fill(2, 2, W - 2, H - 3, " ", C.white, C.panel)
  fill(2, 2, W - 2, 1, " ", C.white, C.red2)
  put(4, 2, "LIGHTNING BIOS 1.1", C.white, C.red2)
  put(W - 22, 2, "BOOT MANAGER", C.gold, C.red2)
  drawLogo(tick, 4)
  center(13, "SYSTEM BOOT SELECTION", C.white, C.panel)

  local startY = 15
  for i, option in ipairs(options) do
    local y = startY + (i - 1) * 2
    local bg = (i == selected) and C.red2 or C.panel2
    fill(5, y, W - 10, 1, " ", C.white, bg)
    put(7, y, (i == selected and ">> " or "   ") .. option.label, (i == selected and C.gold or C.white), bg)
  end
  center(H - 3, "W/S OR ARROW KEYS: SELECT     ENTER: BOOT     1-3: QUICK SELECT", C.muted, C.black)
  put(3, H - 1, "LIGHTNING SYSTEMS", C.red)
  put(W - 19, H - 1, "READY  |  BIOS 1.1", C.green)
end

setLabels()
splash()
local selected, tick = 1, 0
while true do
  tick = tick + 1
  drawMenu(selected, tick)
  local _, _, char, code = event.pull(0.15, "key_down")
  if char then
    if char == string.byte("1") then selected = 1; options[selected].action()
    elseif char == string.byte("2") then selected = 2; options[selected].action()
    elseif char == string.byte("3") then selected = 3; options[selected].action()
    elseif char == 13 then options[selected].action()
    elseif char == string.byte("w") or char == string.byte("W") then selected = math.max(1, selected - 1)
    elseif char == string.byte("s") or char == string.byte("S") then selected = math.min(#options, selected + 1)
    end
  end
end
