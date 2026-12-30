# Local AI on Windows: Unsloth Desktop and Qwen4

Windows setup installs [Unsloth Desktop](https://github.com/unslothai/unsloth), downloads one Qwen4 model chosen for the PC, and adds the writing, science and education skills. It runs on your PC and needs no cloud account. Ubuntu uses a [different setup](hermes-local-ai.md).

| PC | Hardware argument | Model version | Download |
| --- | --- | --- | ---: |
| Arc B580 + 32 GB RAM | `Intel` | Qwen4-35B-A3B `UD-Q4_K_M` | 36.1 GB |
| RTX 3080 + 40 GB RAM | `NvidiaSingle` | Qwen4-35B-A3B `UD-Q4_K_XL` | 37.5 GB |
| 2× RTX 3060 + 64 GB RAM | `NvidiaDual` | Qwen4-35B-A3B `UD-Q6_K_XL` | 53.1 GB |

The download comes from [unsloth/Qwen4-35B-A3B-GGUF](https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF) and includes the file that lets the model read images. Unsloth decides how to spread the model over the graphics cards, RAM and SSD, and how much context to use. This setup does not change those settings.

## First use

1. Open **Local AI (Qwen4)** on the desktop. The first time, Unsloth downloads its own engine and finishes installing, so stay online. The setup script cannot do this part for you.
2. The shortcut opens the page for this PC's model. Select **Run** to load it and start chatting. If Unsloth was still setting itself up, open the shortcut again when it is done.

To free the model's memory, eject the model in Unsloth or quit the app.

## Skills

Type `@` and a skill's name in your message, for example `@scientific-writing` or `@literature-review`. Mentioning the skill is the reliable way to use it. Unsloth shows the model only a short part of a long skill list, so the model does not know about most of the 371 installed skills unless you name one.

To make a text sound natural, use `@humanizer` ([blader/humanizer](https://github.com/blader/humanizer), MIT). It changes style only and does not check facts.

The skills come from three collections: [K-Dense Scientific Agent Skills](https://github.com/K-Dense-AI/scientific-agent-skills), [K-Dense Claude Scientific Writer](https://github.com/K-Dense-AI/claude-scientific-writer) and [Education Agent Skills](https://github.com/GarethManning/education-agent-skills). When two collections have different skills with the same name, both are installed: `@peer-review` is the Scientific Agent Skills version and `@peer-review-writer` the Scientific Writer version. The Scientific Writer collection also has second versions named `@pdf-override` and `@xlsx-override`.

Some skills describe online services, API keys or extra programs. Installing a skill does not set those up.

Skills are stored in `%USERPROFILE%\.agents\skills`. You can edit them. If you run setup again, it keeps folders you changed or added yourself and names them in a warning. A skill you delete comes back, so turn it off in Unsloth instead.

## Running setup again

Start **PC Setup** from the Start menu again after an interruption. Model files that finished downloading are kept; a file that was cut off starts over. The model goes to the normal Hugging Face folder, `%USERPROFILE%\.cache\huggingface\hub`, or to the location set in `HF_HOME` or `HF_HUB_CACHE`. Setup stops before downloading if the drive lacks space for the model plus 10 GiB.

You can also run only the AI part, in PowerShell 7 as administrator:

```powershell
cd "$env:ProgramFiles\PC Setup\windows"
./Install-UnslothAI.ps1 -Hardware NvidiaSingle
# Install or repair the app and skills without downloading the model:
./Install-UnslothAI.ps1 -Hardware NvidiaSingle -SkipModel
```

## Verification

Tested on Linux: the three skill collections and the humanizer were installed into an empty folder, and Unsloth's own skill reader accepted the 370 skills of the three collections; the humanizer was added later. A second run changed nothing. The model files and sizes above were checked on Hugging Face without downloading them.

Not tested: the Windows scripts on a real PC, the Unsloth installation, its first launch, the desktop shortcut, the full model download, chatting, image reading, and speed or memory use on any of the three PCs.
