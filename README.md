# LIGHTNING BIOS

A separate OpenComputers BIOS project. The existing NEXUS repository is not modified.

## Identity
- BIOS chip label: LIGHTNING BIOS
- Graphics card label: LIGHTNING RTX PRO 670000 (applied only if the component supports renaming)
- Boot manager: LIGHTNING BOOT MANAGER

## Logo
Red shield with a golden lightning bolt. See `assets/logo.txt` for the text emblem.

## Boot options
- Start NEXUS OS
- Start MineOS
- Restart computer

## Important
The BIOS is initially supplied as a Lua file for testing from OpenOS. It does not automatically overwrite EEPROM firmware. Back up EEPROM contents before any firmware installation.
