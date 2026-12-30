# Local AI on Windows: Unsloth Desktop and Qwen4

Windows setup installs [Unsloth Desktop](https://github.com/unslothai/unsloth), downloads one Qwen4 model chosen for the PC, and adds the writing, science and education skills. It runs on your PC and needs no cloud account. Ubuntu uses a [different setup](hermes-local-ai.md).

| PC | Hardware argument | Model version | Download |
| --- | --- | --- | ---: |
| Arc B580 + 32 GB RAM | `Intel` | Qwen4-35B-A3B `UD-Q4_K_M` | 36.1 GB |
| RTX 3080 + 40 GB RAM | `NvidiaSingle` | Qwen4-35B-A3B `UD-Q4_K_XL` | 37.5 GB |
| 2× RTX 3060 + 64 GB RAM | `NvidiaDual` | Qwen4-35B-A3B `UD-Q6_K_XL` | 53.1 GB |

The download comes from [unsloth/Qwen4-35B-A3B-GGUF](https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF) and includes the file that lets the model read images. Unsloth decides how to spread the model over the graphics cards, RAM and SSD.

Setup also saves these start settings for the model in Unsloth. Settings that somebody saved before are kept. To change them, open the run settings of the model.

| PC | Context | Chat memory | Other settings |
| --- | ---: | --- | --- |
| RTX 3080 | 262,144 | 8-bit | Experts in RAM, 1,172 MiB expert cache on the card, 75% of the misses computed by the processor |
| 2× RTX 3060 | 131,072 | 8-bit | Experts in RAM, expert cache in the free card memory |
| Arc B580 | 131,072 | 8-bit | No expert cache, which was slower on this card |

They follow the [llama.cpp guide for models larger than the card](https://github.com/ggml-org/llama.cpp/blob/master/docs/moe-cache.md). Images are read by the processor, and MTP is off, so that the card memory is free for the model.

### Arc B580: inferzero

On this PC, **Local AI (Qwen4)** starts the model in [inferzero](https://github.com/rizagp/inferzero) and opens Unsloth as its window. Closing Unsloth also stops the model and frees the graphics card. Setup adds inferzero to Unsloth as the connection **Qwen4 on this PC**. The table above applies only if you load the model in Unsloth's own engine.

| | inferzero, 131,072 | inferzero, 262,144 | Unsloth, 262,144 |
| --- | ---: | ---: | ---: |
| Writing, tokens per second | 24 | 13 | 20 to 24 |
| Reading, tokens per second | 1,305 (long text) | 989 (long text) | 59 (first message) |

The context is set in `%LOCALAPPDATA%\PCSetup\inferzero\Start-LocalAI.ps1`. inferzero marks its Qwen4 support as experimental.

## First use

1. Open **Local AI (Qwen4)** on the desktop. Setup already opened it once so that Unsloth could download its own engine. If it is still installing, let it finish and stay online.
2. On the Arc B580 PC, click **Select model**, the cloud symbol and **qwen4-35b-a3b**, then turn on **Search** and **Tools**. Unsloth remembers this. The model needs about 16 seconds to start.
3. On the other two PCs, the shortcut opens the page for this PC's model. Select **Run** to load it and start chatting. If Unsloth was still setting itself up, open the shortcut again when it is done.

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

Tested on the three PCs: the model starts in Unsloth with the settings above and answers. It wrote about 38 tokens per second on the RTX 3080 and 53 to 56 on the 2× RTX 3060. With 262,144, the Arc B580 wrote 20 to 24. On the Arc B580, the shortcut with inferzero answered in Unsloth, with web search.

Not tested: a complete run of this version on a newly installed Windows, where setup opens Unsloth for the first time, and image reading.
