# Prompts for Local AI (Qwen4)

Setup puts these files in `Documents\AI\prompts`. Copy the whole text of a file into a new chat in Unsloth. Replace the text in [brackets] at the top. Turn **Tools** on and leave the other settings as they are.

| File | Result | Needs |
| --- | --- | --- |
| [essay.txt](essay.txt) | A high school essay with facts from Wikipedia, a list of sources and a natural style | The `@humanizer` skill, which setup installs |
| [website.txt](website.txt) | A website with separate pages: start, services, one page for each service, prices, about, tips and contact | Node.js and the folder `Websites\my-website`, which setup installs |

The essay prompt does not make an AI text undetectable and does not check facts for the student. It lists what to check. Follow the rules of the school.

## Website

1. In Unsloth, select **Choose project**, then **Open folder**, and open `Websites\my-website` in your user folder.
2. Paste the prompt. When the AI asks for permission, select **Always allow**.
3. Double-click `start-preview.bat` in the folder. It loads the photos, which takes one to three minutes the first time, and opens the website in the browser. If Windows Security asks about Node.js, select **Cancel**: the preview only runs on this PC.

The folder holds the design: [website](website). The AI writes only `src\site.json`, which holds all texts, prices, icons and search words for the photos. Keep a copy of the untouched folder if you want to make a second website.

- **Style:** `workshop`, `poster`, `editorial` or `night`. After a change of style, close the preview and start it again.
- **Photos:** they come from Wikimedia Commons, and only pictures that people there marked as featured or quality. The page **Photo credits** names the photographers, as the licenses ask. Look at every photo before you publish the website: a search can choose a wrong one, or one with a brand. For an own photo, put the file in `src\photos` and write its name, for example `shop.jpg`, instead of the search words.
- **Form:** without a free [Web3Forms](https://web3forms.com/) key, it says that nothing was sent.
- **Publish:** `build-website.bat` makes the finished website in `dist`. A web address needs a hosting service.
