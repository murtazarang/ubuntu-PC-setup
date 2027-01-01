# Local AI on Windows: Unsloth Desktop and Qwen4

Windows setup installs [Unsloth Desktop](https://github.com/unslothai/unsloth), downloads one Qwen4 model chosen for the PC, and adds the writing, science and education skills. It runs on your PC and needs no cloud account. Ubuntu uses a [different setup](hermes-local-ai.md).

| PC | Hardware argument | Model version | Download |
| --- | --- | --- | ---: |
| Arc B580 + 32 GB RAM | `Intel` | Qwen4-35B-A3B `UD-Q4_K_M` | 36.1 GB |
| RTX 3080 + 40 GB RAM | `NvidiaSingle` | Qwen4-35B-A3B `UD-Q4_K_XL` | 37.5 GB |
| 2× RTX 3060 + 64 GB RAM | `NvidiaDual` | Qwen4-35B-A3B `UD-Q6_K_XL` | 53.1 GB |

The download comes from [unsloth/Qwen4-35B-A3B-GGUF](https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF) and includes the file that lets the model read images. Unsloth decides how to spread the model over the graphics cards, RAM and SSD.

Setup also saves these start settings for Unsloth's own engine. Settings that somebody saved before are kept. To change them, open the run settings of the model.

| PC | Context | Chat memory | Other settings |
| --- | ---: | --- | --- |
| RTX 3080 | 262,144 | 8-bit | Experts in RAM, 1,172 MiB expert cache on the card, 75% of the misses computed by the processor |
| 2× RTX 3060 | 524,288 | 8-bit | Experts in RAM, expert cache in the free card memory |
| Arc B580 | 131,072 | 8-bit | No expert cache, which was slower on this card |

They follow the [llama.cpp guide for models larger than the card](https://github.com/ggml-org/llama.cpp/blob/master/docs/moe-cache.md). Images are read by the processor, and MTP is off, so that the card memory is free for the model.

## Faster engines

**Local AI (Qwen4)** runs the model in a faster engine and opens Unsloth as its window. Unsloth's own engine and models stay installed.

| PC | Engine | Model file | Context | Writing, short | Writing, after 214,000 tokens | Reading |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| RTX 3080 | [Basalt-Ampere](https://github.com/dunkman/Basalt-Ampere) 0.12.0-ampere.2 | `Qwen4-35B-A3B-NVFP4.basalt`, 34.4 GB more to download | 262,144 | 120 to 128 | 76 | 5,568 |
| 2× RTX 3060 | [Strata](https://github.com/Niko1221/Strata) 0.2.47 | `UD-Q6_K_XL`, as for Unsloth | 524,288 | 87 to 93 | 68 | 1,691 |
| Arc B580 | [Strata](https://github.com/Niko1221/Strata) 0.2.47 | `UD-Q4_K_M`, as for Unsloth | 262,144 | 45 to 53 | 43 | 1,100 |

Speeds are tokens per second, measured once on each PC. Unsloth's own engine wrote 36 to 40 on the NVIDIA PCs and 20 to 24 on the Arc B580.

- **Local AI (Qwen4)** starts the engine, shows a small window while it loads, and then opens Unsloth. Closing Unsloth stops the engine and frees the graphics card.
- **Unsloth** stops the engine first, so that Unsloth's own models have the graphics card for themselves.
- In Unsloth's model list, the cloud symbol shows the fast engine and the download symbol shows Unsloth's own models.

The engine listens only on this PC, at `http://127.0.0.1:8090/v1`. Setup adds it to Unsloth as the connection **Qwen4 on this PC**. The scripts and logs are in `%LOCALAPPDATA%\PCSetup\local-ai`. Strata does not update itself here.

Strata stays at engine 0.1.99: on two RTX 3060s, engine 0.1.100 [writes wrong text](https://github.com/Niko1221/Strata/issues/12845).

On the Arc B580 PC, the RAM holds only the part of the model that is not on the graphics card (`--resident-experts`, with `STRATA_RESIDENT_PIN=0`). About 6.5 GB of the 32 GB stay free with Unsloth open, also after 213,000 tokens; without this setting it was less than 3 GB, and writing was faster (71 instead of 53). For a few seconds during the start, almost no RAM is free.

Known limit: on the RTX 3080, the DFlash 2 drafter is not used, because it [froze a similar PC](https://github.com/dunkman/Basalt-Ampere/issues/98).

## First use

1. Open **Local AI (Qwen4)** on the desktop. If Unsloth is still installing itself, let it finish and stay online.
2. Click **Select model**, the cloud symbol and the model there. Then turn on **Search** and **Tools**. Unsloth remembers this.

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

Tested on the three PCs: both icons, a web search in Unsloth with the fast engine, and a 214,000-token text with a hidden fact, which all three found.

Not tested: a complete run of this version on a newly installed Windows, where setup opens Unsloth for the first time, and image reading.
