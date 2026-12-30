# AX206 mini display

Shows the time, CPU and GPU temperature and load, and memory use on the AX206 USB display (`1908:0102`) of the RTX 3080 PC. The display is mounted with its original right edge at the top. Based on [win-ax206-display](https://github.com/mechcow/win-ax206-display) at commit `11280756789f1d61b80b49383b255acde62a9c60`, GPL-2.0-or-later; see `LICENSE`.

## Install

`PC-3080-Setup.exe` does all of this by itself, through `windows/Install-MiniDisplay.ps1`: it installs the USB driver from `usb-driver`, PawnIO and the display program.

To install by hand instead, set up two drivers first. `AX206Panel-Setup.exe` never installs or changes them.

1. **USB driver:** plug in the display and run [Zadig](https://zadig.akeo.ie/). Choose **Options → List All Devices**, select **USB-Display** and check that its USB ID is `1908 0102`. Choose **libusb-win32** (not WinUSB), then **Install Driver** or **Replace Driver**. Do not replace the driver of any other device.
2. **PawnIO, for CPU temperatures:** run `winget install --exact --id namazso.PawnIO` in administrator PowerShell, or use the installer from [pawnio.eu](https://pawnio.eu).

Then double-click **`AX206Panel-Setup.exe`** and approve the Windows prompt. It needs no Python or other software. Windows may warn that the publisher is unknown, because the file is not signed.

To upgrade, run the newer setup file. It keeps your theme and rotation, and puts the previous version back if the new one does not start.

To remove it, use **Settings → Apps → Installed apps → AX206 Display Panel**. Your theme and rotation stay in the folder below; the drivers are not touched.

`usb-driver` holds the libusb-win32 1.4.0.0 driver ([source](https://github.com/mcuee/libusb-win32), LGPL/GPL) as Zadig created it for this display. Zadig signs each driver with a new certificate and then discards the key; `Install-MiniDisplay.ps1` trusts that one certificate, as Zadig itself does.

## Settings

Everything is in `C:\Program Files\AX206Panel`:

| File | Purpose |
|---|---|
| `portrait.yaml` | What the display shows |
| `service.json` | Rotation: 0, 90, 180 or 270 |
| `logs\service.log` | Log of the display service |

Edit the first two as administrator, then restart the service:

```powershell
Restart-Service AX206Panel
```

Themes can use text, gauge, bar and sparkline widgets with the built-in Windows fonts. Themes with images, other files or network content are refused, because the service runs with full system rights.

## How it works

`AX206Panel.exe` runs as an automatic Windows service, before anyone signs in. It turns the backlight off before sleep and shutdown, and reconnects after waking. If the display is missing it tries again every five seconds. Windows restarts the service if it fails. A USB port that keeps its power while the PC is off can still light the display.

## Diagnostics

In administrator PowerShell:

```powershell
$panel = "$env:ProgramFiles\AX206Panel\bin\AX206Panel.exe"
& $panel sensors                      # every sensor and its value
& $panel preview "$env:TEMP\ax206.png" # draw the theme with sample values
Stop-Service AX206Panel
& $panel info                         # display size
& $panel test-pattern                 # colour bars
Start-Service AX206Panel
```

## Build

On 64-bit Windows with [uv](https://docs.astral.sh/uv/getting-started/installation/) and Inno Setup 6 (`winget install --exact --id JRSoftware.InnoSetup`):

```powershell
.\windows\aida64_display\build.ps1
```

The result is `dist\AX206Panel-Setup.exe`. The build works in a temporary folder and does not install or start the service.
