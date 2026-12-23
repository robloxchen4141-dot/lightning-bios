-- LIGHTNING BIOS 1.0
-- OpenComputers / OpenOS test build
-- This is a standalone Lua boot manager. It does not flash EEPROM firmware.

local component = require("component")
local computer = require("computer")
local filesystem = require("filesystem")
local unicode = require("unicode")
local event = require("event")

_G.component = component
_G.computer = computer
_G.unicode = unicode
_G.bit32 = _G.bit32 or (pcall(require, "bit32") and require("bit32") or nil)

local function labelComponent(address, label)
  local proxy = component.proxy(address)
  if proxy and type(proxy.setLabel) == "function" then
    local ok = pcall(proxy.setLabel, label)
    return ok
  end
  return false
end

local function applyLabels()
  local eepromAddress = component.list("eeprom")()
  local gpuAddress = component.list("gpu")()
  local eepromOK, gpuOK = false, false

  if eepromAddress then
    eepromOK = labelComponent(eepromAddress, "LIGHTNING BIOS")
  end
  if gpuAddress then
    gpuOK = labelComponent(gpuAddress, "LIGHTNING RTX PRO 670000")
  end
  return eepromOK, gpuOK
end

local function draw()
  local term = require("term")
  term.clear()
  term.setCursor(1, 1)
  print("========================================")
  print("       LIGHTNING BIOS 1.0")
  print("       [ RED SHIELD  /  GOLD BOLT ]")
  print("========================================")
  print("")
  print("  1. Start NEXUS OS")
  print("  2. Start MineOS")
  print("  3. Restart computer")
  print("")
  print("  Choose 1, 2 or 3:")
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

local function startMineOS()
  local address, drive = findMineOS()
  if not drive then
    print("MineOS HDD or /OS.lua was not found.")
    return
  end

  local file = drive.open("/OS.lua", "r")
  if not file then
    print("Could not open /OS.lua.")
    return
  end
  local chunks = {}
  while true do
    local chunk = drive.read(file, math.huge)
    if not chunk then break end
    chunks[#chunks + 1] = chunk
  end
  drive.close(file)
  local source = table.concat(chunks)

  local eepromAddress = component.list("eeprom")()
  local eeprom = eepromAddress and component.proxy(eepromAddress)
  local oldData
  if eeprom and type(eeprom.getData) == "function" then
    oldData = eeprom.getData()
    pcall(eeprom.setData, address)
  end

  _G.component, _G.computer, _G.unicode = component, computer, unicode
  local chunk, loadError = load(source, "=/OS.lua", "t", _G)
  if not chunk then
    print("MineOS load error: " .. tostring(loadError))
  else
    local ok, runError = xpcall(chunk, debug.traceback)
    if not ok then
      print("MineOS boot error:")
      print(tostring(runError))
    end
  end

  if eeprom and oldData ~= nil then
    pcall(eeprom.setData, oldData)
  end
  print("")
  print("Press any key to return to LIGHTNING BIOS.")
  event.pull("key_down")
end

local function startNexus()
  local ok, result = pcall(dofile, "/home/nexus-os/system/desktop.lua")
  if not ok then
    print("NEXUS start error: " .. tostring(result))
    print("Check that NEXUS OS is installed at /home/nexus-os.")
    event.pull("key_down")
  end
end

applyLabels()
while true do
  draw()
  local _, _, char = event.pull("key_down")
  if char == string.byte("1") then
    startNexus()
  elseif char == string.byte("2") then
    startMineOS()
  elseif char == string.byte("3") then
    computer.shutdown(true)
  end
end
