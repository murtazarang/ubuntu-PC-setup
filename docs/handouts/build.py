#!/usr/bin/env python3
"""Write the one-page handout of each PC as HTML. Text: Simplified Technical English (ASD-STE100).

Usage: python3 docs/handouts/build.py FOLDER
Then print each page to PDF with Edge or Chrome:
    msedge --headless --no-pdf-header-footer --print-to-pdf=PC-3080.pdf PC-3080.html
"""
import sys
from pathlib import Path

PCS = {
    "PC-3080": {
        "ready": [("Small display", "The small display on the PC shows the time and the temperatures.")],
        "expect": ["The small display goes off when the PC is off or in sleep mode."],
        "problems": [("The small display is dark", "Restart the PC. If the display stays dark, do the setup again.")],
    },
    "PC-B580": {
        "ready": [("ZEUS CAST", "This program changes the picture on the display in the PC. Click <b>Yes</b> when Windows asks.")],
        "expect": ["ZEUS CAST can show an update. Do not install it. The new version does not start on this PC."],
        "problems": [("ZEUS CAST does not open", "Restart the PC. If ZEUS CAST does not open, call your helper.")],
    },
    "PC-3060": {
        "ready": [("Data drive", "Drive <b>H:</b> has much space. Keep your photos, videos and large files there.")],
        "expect": ["The setup does not erase the files on drive H:."],
        "problems": [("You do not see drive H:", "Restart the PC. If you do not see drive H:, do the setup again.")],
    },
}

STYLE = """
@page { size: Letter; margin: 10mm 15mm; }
* { box-sizing: border-box; }
body { font: 11.1pt/1.36 "Segoe UI", "Noto Sans", Arial, sans-serif; color: #111; margin: 0; }
h1 { font-size: 21pt; line-height: 1.1; margin: 0 0 1mm; }
h2 { font-size: 12.5pt; margin: 4mm 0 1.2mm; border-bottom: 0.4mm solid #111; padding-bottom: 0.6mm; }
p { margin: 0 0 1.4mm; }
ol, ul { margin: 0; padding-left: 6.5mm; }
li { margin: 0 0 0.5mm; }
table { width: 100%; border-collapse: collapse; }
td { vertical-align: top; padding: 0.7mm 0; border-bottom: 0.15mm solid #bbb; }
td:first-child { width: 52mm; font-weight: 600; padding-right: 3mm; }
.warning { border: 0.5mm solid #111; padding: 1.6mm 3mm; margin: 0 0 2mm; }
.help { margin-top: 3.6mm; }
.line { display: inline-block; width: 98mm; border-bottom: 0.3mm solid #111; }
"""


def rows(items):
    return "".join(f"<tr><td>{name}</td><td>{text}</td></tr>" for name, text in items)


def bullets(items):
    return "".join(f"<li>{text}</li>" for text in items)


def page(name, pc):
    ready = [
        ("Internet", "Use <b>Firefox</b> or <b>Chrome</b>. They block most advertisements."),
        ("Music", "Open <b>Spotify</b>. Sign in with your account."),
        ("AI assistant", "Double-click <b>Local AI (Qwen4)</b> on the desktop. Type your question. Your chats stay on this PC."),
        ("Lights", "The lights show a slow blue and pink wave. Open <b>SignalRGB</b> to change them."),
        ("Search", "Push the <b>Windows</b> key and <b>F2</b>. Type the name of a file or a program."),
        *pc["ready"],
    ]
    expect = [
        "The lights start a short time after you sign in.",
        "The AI assistant needs some time for its first answer.",
        "The AI assistant can make mistakes. Do a check of important answers.",
        *pc["expect"],
    ]
    problems = [
        ("Something does not operate", "Restart the PC. This corrects most problems."),
        ("The lights stay off", "Open <b>SignalRGB</b> and wait one minute."),
        *pc["problems"],
        ("The problem stays", "Install the PC again. Use the steps below."),
    ]
    return f"""<!doctype html>
<html lang="en"><head><meta charset="utf-8"><title>{name}</title><style>{STYLE}</style></head><body>
<h1>Welcome to your PC</h1>
<p>Your PC is ready to use. The name of this PC is <b>{name}</b>.</p>

<h2>What is on your PC</h2>
<table>{rows(ready)}</table>

<h2>What you can expect</h2>
<ul>{bullets(expect)}</ul>

<h2>If you have a problem</h2>
<table>{rows(problems)}</table>

<h2>How to install the PC again</h2>
<p class="warning"><b>Warning:</b> These steps erase your files and programs on the PC. Copy your files to a different drive first.</p>
<ol>
<li>Open <b>Settings</b>. Click <b>System</b>, then <b>Recovery</b>, then <b>Reset PC</b>.</li>
<li>Click <b>Remove everything</b>. Follow the steps on the screen.</li>
<li>When Windows starts again, connect the PC to the internet.</li>
<li>Connect the USB stick that came with the PC. Double-click <b>{name}-Setup</b>.</li>
<li>If Windows shows a blue warning, click <b>More info</b>, then <b>Run anyway</b>.</li>
<li>When Windows asks for permission, click <b>Yes</b>.</li>
<li>Let the PC operate. The setup can continue through the night.</li>
<li>When the PC restarts, sign in again. The setup continues.</li>
<li>When the setup is complete, follow the last steps on the screen.</li>
</ol>

<p class="help"><b>If you need help, call:</b> <span class="line">&nbsp;</span></p>
</body></html>
"""


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    folder = Path(sys.argv[1])
    folder.mkdir(parents=True, exist_ok=True)
    for name, pc in PCS.items():
        (folder / f"{name}.html").write_text(page(name, pc), encoding="utf-8")
        print(folder / f"{name}.html")
