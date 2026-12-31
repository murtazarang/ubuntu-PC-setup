# Windows PC setup

One file sets up the whole PC: Windows updates, the apps, the lights and the local AI. You choose nothing and type nothing. Each PC has its own file:

| Your PC has | Double-click this file |
| --- | --- |
| one NVIDIA RTX 3080 | [PC-3080-Setup.exe](https://github.com/murtazarang/ubuntu-PC-setup/releases/latest/download/PC-3080-Setup.exe) |
| an Intel Arc B580 | [PC-B580-Setup.exe](https://github.com/murtazarang/ubuntu-PC-setup/releases/latest/download/PC-B580-Setup.exe) |
| two NVIDIA RTX 3060 cards | [PC-3060-Setup.exe](https://github.com/murtazarang/ubuntu-PC-setup/releases/latest/download/PC-3060-Setup.exe) |

Not sure which one? Try one. On the wrong PC it changes nothing and tells you which file to use.

## After you reinstalled Windows 11

1. Sign in to Windows and connect to the internet.
2. Double-click the file for your PC: from the link above, or from the USB stick.
3. If Windows shows a blue window **Windows protected your PC**, select **More info**, then **Run anyway**. It appears because the file has no paid signature.
4. Windows asks whether the app may make changes. Select **Yes**.

A window opens and shows each step, for example `Step 4 of 13: Apps`. Leave it open. This takes several hours, mostly for the local AI: a download of 36 to 53 GB. You can leave the PC alone; it does not go to sleep during setup.

**The PC may restart a few times.** It warns you a minute before. Sign in again afterwards; setup continues by itself.

At the end a message tells you what is ready. Then do this yourself:

- Open **SignalRGB** once and choose **Continue as Guest**.
- Open **Local AI (Qwen4)** on the desktop. Click **Select model**, the cloud symbol and the model there, then turn on **Search** and **Tools**. Unsloth remembers this. The **Unsloth** icon is for Unsloth's own models.
- If you like, open **NVIDIA App** or **Intel Driver & Support Assistant** and install the newest graphics driver.

### If something goes wrong

- **The message says that something did not work:** double-click the file again, or open **PC Setup** from the Start menu. It tries again and leaves alone what is ready.
- **You closed the window, or the power went out:** sign in again, or double-click the file again. Setup continues where it stopped.
- **It keeps failing:** send your helper the newest folder in `C:\ProgramData\PC-Setup\Logs`. To open it, press the Windows key and R, paste that address and press Enter.

## What setup changes

It installs Firefox, Chrome, Spotify, VS Code, PowerToys, Everything, 7-Zip, Git, SignalRGB, the graphics card maker's app, and Unsloth Desktop with a Qwen4 model. FanControl, Mailspring and ArtCraft are not installed. It never installs a graphics driver itself, but Windows Update may.

- **Shortcuts:** Win+F2 searches files and apps, Win+V shows what you copied before. The PowerToys tray menu can keep the PC awake.
- **Local AI:** it runs on the PC and needs no account. To use one of its writing, science and education skills, mention it in your message, for example `@scientific-writing`. See [Local AI on Windows](../docs/unsloth-local-ai.md).
- **Example texts:** `Documents\AI\prompts` holds a text for an essay and one for a website. The website text uses the folder `Websites\my-website` and Node.js, which setup also installs. See [Prompts](../docs/prompts/README.md).
- **Memory:** Windows memory (RAM) compression is turned on if it is off.

### Hard drive H: (two RTX 3060 cards only)

A hard drive that is already named `Data` gets the letter **H:** and keeps its files. Setup never erases a drive. If the drive would have to be erased first, setup leaves it alone and says so at the end. To erase and prepare it yourself, run this in PowerShell 7 as administrator; it shows what is on the drive and asks you to type a confirmation:

```powershell
& "$env:ProgramFiles\PC Setup\windows\Initialize-DataDrive.ps1"
```

### ZEUS CAST (Intel Arc B580 only)

Setup installs GAMDIAS ZEUS CAST 3.3.1.4 for the temperature display. The newer 3.4.1.2 crashes at every start on this PC, so do not update it until GAMDIAS releases a fix. The file for the USB stick contains the installer. Otherwise setup downloads the same file (345 MB) from a [driver archive](https://www.touslesdrivers.com/index.php?v_page=23&v_code=86728&v_langue=en), because GAMDIAS only offers the newest version. Setup runs only that exact file, which GAMDIAS signed. Windows asks for permission when you open ZEUS CAST.

### Firefox

Firefox gets uBlock Origin with extra filter lists, 7TV and TTV LOL PRO. Existing Firefox/uBlock settings are protected. Until you release them, uBlock's filter-list choices and **My filters** are reset each time Firefox starts. To release them, open Firefox once so that the extensions load, close it, and run this in PowerShell 7 as administrator:

```powershell
& "$env:ProgramFiles\PC Setup\windows\Configure-Firefox.ps1" -Release
```

Running setup again keeps them released.

An earlier version of this setup added a Twitch script and filter to uBlock. Setup removes both from the Firefox policy. If you had already used `-Release`, also delete the line `twitch.tv##+js(twitch-videoad)` from **My filters** yourself; setup does not edit your own filters.

### Chrome

Chrome gets uBlock Origin Lite from the Chrome Web Store, with its default lists plus the lists for malware, cookie notices, overlays, social and chat widgets, notifications and other annoyances. These preset lists are locked on by a policy, so you cannot switch them off one by one; you can add other lists or turn the whole extension off. Because of the policy, Chrome shows that it is managed by your organization. Setup does not change Chrome's policies if it finds different settings for this extension.

### SignalRGB

Setup adds its own effects, places the PC's fans on SignalRGB's **Layout** page and selects the **Dual Wave** effect. A layout you made yourself is kept. SignalRGB starts by itself when you sign in.

## For the maintainer

| PC | Hardware name | Model | Download |
| --- | --- | --- | ---: |
| RTX 3080 | `NvidiaSingle` | Qwen4-35B-A3B `UD-Q4_K_XL` | 37.5 GB |
| Intel Arc B580 | `Intel` | Qwen4-35B-A3B `UD-Q4_K_M` | 36.1 GB |
| Two RTX 3060s | `NvidiaDual` | Qwen4-35B-A3B `UD-Q6_K_XL` | 53.1 GB |

`Start-Setup.ps1` checks the PC, continues after restarts and gets PowerShell 7. `Setup.ps1` runs the steps; each step is a script of its own that can also be run alone. An installed setup is in `C:\Program Files\PC Setup`. Uninstalling **PC Setup** removes those files and its sign-in task, but none of the apps.

### Build

On Windows with Inno Setup 6 (`winget install --exact --id JRSoftware.InnoSetup`):

```powershell
.\windows\aida64_display\build.ps1            # once: the mini display installer for the RTX 3080 PC
.\windows\installer\build.ps1                 # the three files, in windows\installer\dist
.\windows\installer\build.ps1 -Only 3080      # only one of them
.\windows\installer\build.ps1 -Only B580 -IncludeZeusCast   # for the USB stick, in dist\usb
```

`-IncludeZeusCast` needs `assets\B580\ZEUS CAST - 3.3.1.4.exe`. Never publish the file in `dist\usb`: ZEUS CAST belongs to GAMDIAS.

### Publish

Create a GitHub release and attach the three files from `windows\installer\dist` with their names unchanged. The links above and this command always use the latest release, so they work only once there is one. The command recognises the PC, downloads its file and starts it:

```powershell
irm https://raw.githubusercontent.com/murtazarang/ubuntu-PC-setup/main/windows/run.ps1 | iex
```

### Handouts

`docs/handouts` has a one-page PDF for the owner of each PC. `docs/handouts/build.py` holds the text.

### Existing PCs

To replace the old AI software of an earlier version, use the [separate migration](MIGRATE-AI.md) instead of this setup. Existing image-generation software is not converted.

### Verification

All three files ran completely on their PCs with Windows 11 Pro, where the apps were already installed. The wrong file refused to run, and a second run repeated what had failed. Not tried on a real PC yet: continuing after a restart, and a newly installed Windows. Erasing a hard drive has only been tested with stand-ins. See [Local AI on Windows](../docs/unsloth-local-ai.md#verification) for the AI part.
