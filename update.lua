-- LIGHTNING BIOS 1.12 UPDATE MANAGER (download fix)
-- Run from OpenOS: lua /home/lightning-update.lua
-- Safe disk update: never flashes or erases the EEPROM.

local component = require("component")
local computer = require("computer")

local URL = "https://raw.githubusercontent.com/robloxchen4141-dot/lightning-bios/main/bios.lua"
local DRIVE_ID = "068d8604-cbd9-4da4-bb64-a35fb5b9cdd0"
local TARGET = "/lightning/bios.lua"
local TEMP = "/lightning/bios.lua.new"
local BACKUP = "/lightning/bios.lua.bak"
local EEPROM_BACKUP = "/home/lightning-eeprom-backup.lua"

local function stop(message)
  io.stderr:write("LIGHTNING UPDATE ERROR: " .. tostring(message) .. "\n")
  return false
end

local function findDrive()
  for address in component.list("filesystem") do
    local fs = component.proxy(address)
    if address == DRIVE_ID then return fs end
    local ok, label = pcall(fs.getLabel)
    if ok and label == "MineOS HDD" then return fs end
  end
end

local function writeAll(fs, path, data)
  local handle, reason = fs.open(path, "w")
  if not handle then return nil, reason end
  local ok, err = pcall(fs.write, handle, data)
  pcall(fs.close, handle)
  if not ok then return nil, err end
  return true
end

local function readAll(fs, path)
  local handle, reason = fs.open(path, "r")
  if not handle then return nil, reason end
  local chunks = {}
  while true do
    local data, err = fs.read(handle, 4096)
    if not data then
      pcall(fs.close, handle)
      if err then return nil, err end
      break
    end
    chunks[#chunks + 1] = data
  end
  pcall(fs.close, handle)
  return table.concat(chunks)
end

local function download()
  local internetAddress = component.list("internet")()
  if not internetAddress then return nil, "Internet card not found" end

  local internet = component.proxy(internetAddress)
  print("Connecting to GitHub...")
  local called, iterator, responseCode, responseMessage = pcall(internet.request, URL)
  if not called then
    return nil, "Internet request error: " .. tostring(iterator)
  end
  if not iterator then
    return nil, "GitHub request failed: " .. tostring(responseMessage or responseCode or "no response")
  end
  if type(responseCode) == "number" and responseCode ~= 200 then
    return nil, "GitHub HTTP status " .. tostring(responseCode) .. ": " .. tostring(responseMessage or "")
  end
  if type(iterator) ~= "function" then
    return nil, "Unexpected internet response type: " .. type(iterator)
  end

  local chunks = {}
  local total = 0
  while true do
    local readOK, chunk, readReason = pcall(iterator)
    if not readOK then
      return nil, "Download read error: " .. tostring(chunk)
    end
    if chunk == nil then
      if readReason then
        return nil, "Download stream error: " .. tostring(readReason)
      end
      break
    end
    if type(chunk) ~= "string" then
      return nil, "Invalid download chunk type: " .. type(chunk)
    end
    chunks[#chunks + 1] = chunk
    total = total + #chunk
    if total > 2000000 then
      return nil, "Download exceeds 2 MB safety limit"
    end
  end

  local result = table.concat(chunks)
  print("Downloaded bytes: " .. tostring(#result))
  return result
end

print("LIGHTNING BIOS 1.12 UPDATE")
print("[1/5] Checking target drive...")
local drive = findDrive()
if not drive then return stop("MineOS HDD not found") end
if not drive.exists("/lightning") then
  local ok, reason = drive.makeDirectory("/lightning")
  if not ok then return stop(reason or "Cannot create /lightning") end
end

print("[2/5] Backing up current EEPROM program...")
local eepromAddress = component.list("eeprom")()
if eepromAddress then
  local eeprom = component.proxy(eepromAddress)
  local oldCode = eeprom.get()
  if type(oldCode) == "string" and #oldCode > 0 then
    local file, reason = io.open(EEPROM_BACKUP, "w")
    if not file then return stop("EEPROM backup failed: " .. tostring(reason)) end
    file:write(oldCode)
    file:close()
    print("EEPROM backup saved: " .. EEPROM_BACKUP)
  else
    print("EEPROM contains no readable program; continuing without chip changes.")
  end
else
  print("EEPROM not detected; no chip changes will be made.")
end

print("[3/5] Downloading new BIOS to temporary file...")
local data, reason = download()
if not data or #data < 1000 then return stop(reason or "Download empty or unexpectedly small") end
local ok, writeError = writeAll(drive, TEMP, data)
if not ok then return stop(writeError or "Cannot write temporary BIOS") end

print("[4/5] Verifying Lua syntax...")
local verify, syntaxError = load(data, "=LIGHTNING BIOS 1.12")
if not verify then
  drive.remove(TEMP)
  return stop("Lua syntax check failed: " .. tostring(syntaxError))
end
if not drive.exists(TEMP) or drive.size(TEMP) ~= #data then
  drive.remove(TEMP)
  return stop("Downloaded file size verification failed")
end

print("[5/5] Replacing previous BIOS file...")
if drive.exists(BACKUP) then drive.remove(BACKUP) end
if drive.exists(TARGET) then
  local moved, moveError = drive.rename(TARGET, BACKUP)
  if not moved then return stop("Could not preserve old BIOS: " .. tostring(moveError)) end
end
local installed, installError = drive.rename(TEMP, TARGET)
if not installed then
  if drive.exists(BACKUP) then drive.rename(BACKUP, TARGET) end
  return stop("Install failed; previous BIOS restored: " .. tostring(installError))
end

print("Update installed. EEPROM was NOT modified.")
print("Starting updated BIOS...")
local finalCode, readError = readAll(drive, TARGET)
if not finalCode then
  if drive.exists(BACKUP) then
    drive.remove(TARGET)
    drive.rename(BACKUP, TARGET)
  end
  return stop("Cannot read installed BIOS: " .. tostring(readError))
end
local start, loadError = load(finalCode, "=LIGHTNING BIOS 1.12")
if not start then
  drive.remove(TARGET)
  if drive.exists(BACKUP) then drive.rename(BACKUP, TARGET) end
  return stop("Start verification failed; previous BIOS restored: " .. tostring(loadError))
end
start()
