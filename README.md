# YKYC NESTA: Legacy

A Windows script that checks your internet connection, fixes the most common network problems and can undo all of its changes.

Run it when the connection is slow, sites don't open, games lag or voice chat cuts out.

## Versions

This branch (`main`) is the Legacy version. The intro and the console output use an old-school green terminal style.

- `main`: Legacy, green phosphor style (tag `legacy-v1`)
- `new`: standard version, colour intro and output (tag `new-v1`)


## What it checks and fixes

- Ping, packet loss, speed and open ports, measured before and after the changes
- Network adapters: state, bindings, link speed, power saving
- DNS: fake redirects for non-existent domains, slow servers (it picks the fastest one)
- TCP/IP and MTU, with a check of the result and rollback if it got worse
- VPN: tunnel, MTU, DNS, services and leak protection
- Wi-Fi: channel, driver, power mode, WMM priority
- NAT type, double NAT, CGNAT and UPnP (games, lobbies, voice)
- IPv6 hangs when opening sites
- Windows network services and startup type
- Discord and Roblox access (blocks and DPI filtering)
- Time and TLS settings (SSL errors in the browser)
- Proxy settings, environment variables and the hosts file

## Requirements

- Windows 10 or 11
- Administrator rights (the script asks for them through UAC)
- PowerShell 5.1, which comes with Windows

## How to run

1. Download `YKYC_NESTA.bat`.
2. Double-click it, or right-click and choose "Run as administrator".
3. Wait for the intro and the report. The rest runs on its own.

Launch options:

- `undo` rolls back all changes using the saved logs
- `crimea` turns on the Crimea mode, useful when a VPN hides your real region

Set `YKYC_NOANIM=1` to skip the intro.

## Rolling back

```bat
YKYC_NESTA.bat undo
```

The logs (`undo_*.json`) are stored in a `YKYC_NESTA` folder on the desktop. Restart the PC after the rollback.

## Intro

The intro is an eye drawn with the script's own code characters. It opens in a full-screen window and lasts about 13 seconds. Press any key or click to skip it. If the window can't open, the same intro is shown in the console, and the error goes to `%TEMP%\ykyc_intro_error.txt`.

## Reports and backups

Each run writes a `report_*.txt` file and backups (`backup_*.txt`, `hosts_backup_*.txt`) into the same `YKYC_NESTA` folder. The script keeps the last eight files of each kind.

## Before you run it

The script changes network settings and some Windows options, including parts of Windows Defender. It saves a backup and a change log first, so everything can be reverted with `undo`. Read the script before running it, and don't run it on someone else's computer without their permission.

## License

Not specified. Use it at your own risk.
