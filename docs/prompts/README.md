# Prompts for Local AI (Qwen4)

Copy the whole text of a file into a new chat in Unsloth. Replace the text in [brackets] at the top. Turn **Tools** on and leave the other settings as they are.

| File | Result | Needs |
| --- | --- | --- |
| [essay.txt](essay.txt) | A high school essay with facts from Wikipedia, a list of sources and a natural style | The `@humanizer` skill, which setup installs |
| [landing-page.txt](landing-page.txt) | A one-page website with details, questions and a form | For the Astro version: Node.js and the template, see below |

The essay prompt does not make an AI text undetectable and does not check facts for the student. It lists what to check. Follow the rules of the school.

## Website: prepare a PC once

1. Install Node.js: `winget install --exact --id OpenJS.NodeJS.LTS`.
2. Unpack [this version of the template](https://github.com/mhyfritz/astro-landing-page/archive/bef6ad5fedc3f3b6aef7e06d4d5ba5bd7538c9a3.zip) (mhyfritz/astro-landing-page, MIT) so that `%USERPROFILE%\Websites\my-website\package.json` exists.
3. Copy the two files from [website](website) into that folder. Double-click `start-preview.bat` once while online.

Then choose the `my-website` folder as the project of a new chat and paste the prompt. The chat shows a preview first. Write `Build it` to create the Astro files, then double-click `start-preview.bat`. `build-website.bat` makes the finished site in `dist`.

Without a free [Web3Forms](https://web3forms.com/) key, the form says that nothing was sent.

## Verification

The edits that the website prompt describes were made by hand in the template: it built without errors with Node.js 26.15.1 on Linux. Neither prompt has been run with Qwen4 on the PCs yet.
