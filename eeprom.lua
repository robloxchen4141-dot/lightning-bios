-- LIGHTNING BIOS EEPROM BOOTSTRAP 1.11
-- Keep this small. The full firmware is stored at /lightning/bios.lua.
local function invoke(address, method, ...)
  local result = table.pack(pcall(component.invoke, address, method, ...))
  if not result[1] then return nil, result[2] end
  return table.unpack(result, 2, result.n)
end

local function readFirmware(address)
  local handle, reason = invoke(address, "open", "/lightning/bios.lua", "r")
  if not handle then return nil, reason end
  local chunks = {}
  while true do
    local data, err = invoke(address, "read", handle, 4096)
    if not data then
      invoke(address, "close", handle)
      if err then return nil, err end
      break
    end
    chunks[#chunks + 1] = data
  end
  invoke(address, "close", handle)
  return table.concat(chunks)
end

local firmware, lastError
for address in component.list("filesystem") do
  firmware, lastError = readFirmware(address)
  if firmware and #firmware > 0 then break end
  firmware = nil
end

if not firmware then
  error("LIGHTNING BIOS: /lightning/bios.lua not found. " .. tostring(lastError), 0)
end

local chunk, reason = load(firmware, "=LIGHTNING BIOS 1.11", "t", _G)
if not chunk then error("LIGHTNING BIOS firmware error: " .. tostring(reason), 0) end
return chunk()
