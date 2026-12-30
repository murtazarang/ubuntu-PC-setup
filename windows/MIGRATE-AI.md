# Existing Windows PC: move to Unsloth Desktop

Use this on a PC that already has an older version of this setup. It replaces the old local text AI with Unsloth Desktop and Qwen4-35B-A3B, and offers to delete the old Hermes setup, its models and offline Wikipedia. A clean Windows installation uses the [normal setup](README.md) instead.

Close Hermes and any old Strata, XeStrata, Paseo or OMP windows first. If you have used Open WebUI since Windows started, restart Windows, because it keeps running in the background. Then open PowerShell as administrator, under your usual account, and run:

```powershell
irm https://raw.githubusercontent.com/murtazarang/ubuntu-PC-setup/main/windows/migrate-ai.ps1 | iex
```

Choose your PC when asked. The PC needs PowerShell 7, uv, Git and WinGet from the earlier setup. `migrate-ai.ps1` downloads the current files and runs `Migrate-ExistingAI.ps1`. It does not run Windows Update or change drivers, other desktop apps or Firefox.

## What happens

1. **Older AI apps.** Strata, XeStrata, Paseo, OMP and the old skill folders are listed and deleted after you confirm each step. This includes their settings, history and your changes inside those folders. Declining one of these steps stops the migration. If a Wikipedia archive is found inside one of these folders, the migration stops so that you can move or delete it yourself.
2. **Unsloth Desktop and the skills.** The app and the writing, science and education skills are installed. The model is not downloaded yet.
3. **Old Hermes setup and Wikipedia.** The script lists each folder and file with its size, then asks you to type `DELETE HERMES AND WIKIPEDIA`. Anything else keeps all of it, and the migration continues.
4. **The model.** It is downloaded after the old files are gone, so their disk space can be used. If you kept the old files, you may need to free space yourself.
5. **Old Colibri text shortcut.** Type `RETIRE TEXT` to archive the **Colibri Serve** shortcut and stop its text model, or press Enter to keep it.

Unsloth finishes its own setup the first time you open it, so stay online for that.

**If a step fails, the older apps may already be deleted.** Nothing is restored automatically. Fix the reported problem and run the same command again.

## What deleting Hermes and Wikipedia removes

- `%LOCALAPPDATA%\PCSetup\local-ai`: Hermes with **all its chats and settings**, its engine, downloaded models and skill copies
- `%LOCALAPPDATA%\OpenZIM`: the Wikipedia tool and everything in its `archives` folder
- If you chose another folder for Wikipedia: only the setup's own archive there, with its partial download and checksum files. Your other files in that folder stay.
- The **Start Local AI** and **Stop Local AI** desktop shortcuts, if this setup created them

This is permanent. Skill folders that this setup did not install are first copied to `Documents\Hermes skills backup`; skills that came with Hermes itself can be among them. A Hermes you installed yourself in `%USERPROFILE%\.hermes` is not touched.

The script stops the old model for you. If another program from the old setup is still running, nothing is deleted and the program is named. Close it or restart Windows, then run the migration again.

To see the list without deleting anything, run this in PowerShell 7 from a downloaded copy of this repository:

```powershell
.\windows\Remove-HermesStack.ps1 -InventoryOnly
```

## What stays

Colibri, its image models, **Colibri Serve Image**, **Stop Colibri Model** and Open WebUI with its chats and settings stay. Do not run a Colibri model and Unsloth at the same time if they need the same graphics card.

After Wikipedia is deleted, Open WebUI no longer starts the Wikipedia tool. It may still show an unused **Offline Wikipedia** tool connection; you can delete it in the Open WebUI settings. The **Finish Open WebUI Setup** shortcut needs Wikipedia and no longer works afterwards. Skills it already imported stay in Open WebUI.

Chats from Hermes and Open WebUI are not copied to Unsloth. The files downloaded for the migration stay in `%LOCALAPPDATA%\PC-Setup\AI-Migration`.

## What has been tested

The automated tests use stand-in programs and temporary folders. They cover the order of the steps, declining, failed installs, and which files are deleted or kept. They do not uninstall real apps, download the model or use a graphics card, so check a chat in Unsloth on your PC afterwards.
