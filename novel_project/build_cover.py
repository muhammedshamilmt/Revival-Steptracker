#!/usr/bin/env python3
"""
Builds:
1. Full book cover spread HTML (`cover_spread.html`) -> `book_cover_spread.png`
2. Individual Front Cover & Back Cover HTML/PNGs for the PDF book (`front_cover_page.png`, `back_cover_page.png`)
3. Complete 100+ page Malayalam Novel PDF (`nilaavilozhukiya_chemparathippookkal.pdf`)
"""

import json
import os
import subprocess
from pathlib import Path

BASE_DIR = Path("/Users/apple/shamil/herald group/revivalstep-tracker/novel_project")
ARTIFACT_DIR = Path("/Users/apple/.gemini/antigravity/brain/40fc24e3-0740-4e96-8e4b-73a12257fd42")
CHROME_BIN = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"

FRONT_IMG = (BASE_DIR / "assets" / "front_cover_art.jpg").as_uri()
BACK_IMG = (BASE_DIR / "assets" / "back_cover_art.jpg").as_uri()
AUTHOR_IMG = (BASE_DIR / "assets" / "author_portrait.jpg").as_uri()

FONT_LINKS = """
<link rel="preconnect" href="https://fonts.googleapis.com">
<link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
<link href="https://fonts.googleapis.com/css2?family=Chilanka&family=Gayathri:wght@400;700&family=Manjari:wght@400;700&family=Noto+Serif+Malayalam:wght@400;600;700;900&display=swap" rel="stylesheet">
"""


def build_front_cover_block() -> str:
    return f"""
  <div class="front-cover">
    <div class="front-top-gradient"></div>
    <div class="front-bottom-gradient"></div>
    <div class="front-header">
      <div class="top-bar">
        <span class="genre-pill">നോവൽ</span>
        <span class="pub-top-logo">കൈരളി പബ്ലിക്കേഷൻസ്</span>
      </div>
      <div class="main-title-line1">നിലാവിലൊഴുകിയ</div>
      <div class="main-title-line2">ചെമ്പരത്തിപ്പൂക്കൾ</div>
      <div class="main-subtitle">പ്രണയത്തിന്റെയും വിരഹത്തിന്റെയും ഹൃദയസ്പന്ദനങ്ങൾ</div>
    </div>
    <div class="front-footer">
      <div>
        <div class="front-author-sub">വൈക്കം മുഹമ്മദ് ബഷീറിന്റെ ഓർമ്മകൾക്ക് മുമ്പിൽ</div>
        <div class="front-author">ഷാമിൽ മുഹമ്മദ്</div>
      </div>
    </div>
  </div>
"""


def build_back_cover_block() -> str:
    return f"""
  <div class="back-cover">
    <div class="back-overlay"></div>
    <div class="back-content">
      <div class="author-Header">
        <img class="author-photo" src="{AUTHOR_IMG}" alt="Author">
        <div class="mini-title-block">
          <div class="mini-title">നിലാവിലൊഴുകിയ<br>ചെമ്പരത്തിപ്പൂക്കൾ</div>
          <div class="mini-author">ഷാമിൽ മുഹമ്മദ്</div>
          <div class="mini-tag">ബഷീറിയൻ പ്രണയനോവൽ</div>
        </div>
      </div>
      <div class="blurb-box">
        <p class="blurb-text">
          പവിഴംതുരുത്തിലെ ഇലഞ്ഞിമരച്ചുവട്ടിൽ വെച്ചാണ് അമീർ ആദ്യമായി ലൈലയുടെ വെള്ളിത്തളയുടെ കിലുക്കം കേൾക്കുന്നത്. ബാല്യത്തിലെ കലഹങ്ങളിൽ തുടങ്ങി, പഴയ പുസ്തകത്താളുകൾക്കിടയിൽ ഒളിപ്പിച്ച മയിൽപ്പീലികളിലൂടെയും മഴവെള്ളത്തിൽ ഒഴുക്കിയ കടലാസുതോണികളിലൂടെയും വളർന്ന ആ പ്രണയം അവരുടെ ആത്മാവിന്റെ സ്പന്ദനമായി മാറുന്നു.
        </p>
        <p class="blurb-text">
          എന്നാൽ ജീവിതത്തിന്റെ ക്രൂരമായ അടിയൊഴുക്കുകൾ അമീറിനെ അജ്ഞാത നഗരങ്ങളിലേക്കും ലൈലയെ ഗ്രാമത്തിലെ ഏകാന്തമായ കാത്തിരിപ്പിലേക്കും വലിച്ചെറിയുന്നു. അയയ്ക്കാതെ സൂക്ഷിച്ച നൂറ്റിയെട്ടു കത്തുകളും ഉണങ്ങിയ ഒരു ചെമ്പരത്തിപ്പൂവുമായി അവൾ കാത്തിരുന്നു... വർഷങ്ങൾക്കിപ്പുറം നിലാവുള്ള ഒരു രാത്രിയിൽ ആ കടത്തുതോണി വീണ്ടും കരയ്ക്കടുക്കുമ്പോൾ അവിടെ ബാക്കിയായത് എന്തായിരുന്നു?
        </p>
        <div class="blurb-quote">
          "ജീവിതത്തിൽനിന്നു വലിച്ചു ചീന്തിയ ഒരേടുകൂടി...<br>വക്കിൽ ഇപ്പോഴും ചെമ്പരത്തിച്ചോര പൊടിഞ്ഞിരിക്കുന്നു!"
        </div>
      </div>
    </div>
    <div class="back-footer">
      <div class="barcode-card">
        <div class="pub-badge">
          <div class="pub-circle">KPB</div>
          <div class="pub-name">കൈരളി ബുക്സ്</div>
        </div>
        <div class="barcode-right">
          <div>MALAYALAM / NOVEL</div>
          <div>ISBN 978-81-965869-8-8</div>
          <div class="bars"></div>
          <div class="price-row">
            <span>9 788196 586988</span>
            <span>₹ 240.00</span>
          </div>
        </div>
      </div>
    </div>
  </div>
"""


SHARED_COVER_CSS = f"""
  * {{ box-sizing: border-box; margin: 0; padding: 0; }}
  .back-cover {{
    width: 765px;
    height: 1120px;
    position: relative;
    background-image: url('{BACK_IMG}');
    background-size: cover;
    background-position: center;
    padding: 65px 65px 55px 65px;
    display: flex;
    flex-direction: column;
    justify-content: space-between;
    color: #f9f4e8;
  }}
  .back-overlay {{
    position: absolute;
    inset: 0;
    background: linear-gradient(180deg, rgba(10,27,34,0.88) 0%, rgba(13,34,42,0.82) 58%, rgba(10,24,30,0.45) 100%);
    z-index: 1;
  }}
  .back-content {{
    position: relative;
    z-index: 2;
  }}
  .author-Header {{
    display: flex;
    align-items: center;
    gap: 28px;
    margin-bottom: 36px;
  }}
  .author-photo {{
    width: 155px;
    height: 175px;
    border-radius: 18px;
    object-fit: cover;
    border: 3px solid rgba(255, 214, 153, 0.75);
    box-shadow: 0 12px 28px rgba(0,0,0,0.45);
  }}
  .mini-title-block {{
    display: flex;
    flex-direction: column;
  }}
  .mini-title {{
    font-family: 'Gayathri', 'Noto Serif Malayalam', sans-serif;
    font-weight: 700;
    font-size: 38px;
    line-height: 1.25;
    color: #ffd27d;
    text-shadow: 0 3px 12px rgba(0,0,0,0.6);
  }}
  .mini-author {{
    margin-top: 8px;
    font-family: 'Manjari', sans-serif;
    font-size: 22px;
    color: #ffffff;
    letter-spacing: 0.5px;
  }}
  .mini-tag {{
    font-size: 15px;
    color: #e0b078;
    margin-top: 4px;
  }}
  .blurb-box {{
    background: rgba(11, 29, 36, 0.62);
    border-left: 4px solid #e65c4f;
    padding: 26px 28px;
    border-radius: 0 14px 14px 0;
    backdrop-filter: blur(4px);
    box-shadow: 0 8px 25px rgba(0,0,0,0.3);
  }}
  .blurb-text {{
    font-family: 'Manjari', 'Noto Serif Malayalam', sans-serif;
    font-size: 20.5px;
    line-height: 1.72;
    color: #f7f1e3;
    text-align: left;
    margin-bottom: 16px;
  }}
  .blurb-quote {{
    font-family: 'Chilanka', cursive;
    font-size: 22px;
    line-height: 1.55;
    color: #ffb899;
    margin-top: 12px;
    text-align: right;
  }}
  .back-footer {{
    position: relative;
    z-index: 2;
    display: flex;
    align-items: flex-end;
    justify-content: space-between;
    margin-top: auto;
  }}
  .barcode-card {{
    background: #ffffff;
    color: #111;
    padding: 12px 18px;
    border-radius: 10px;
    display: flex;
    align-items: center;
    gap: 18px;
    box-shadow: 0 8px 20px rgba(0,0,0,0.45);
  }}
  .pub-badge {{
    display: flex;
    flex-direction: column;
    align-items: center;
    border-right: 1.5px solid #ddd;
    padding-right: 14px;
  }}
  .pub-circle {{
    width: 46px;
    height: 46px;
    border-radius: 50%;
    border: 2.5px solid #111;
    display: flex;
    align-items: center;
    justify-content: center;
    font-weight: 900;
    font-size: 16px;
    letter-spacing: 0.5px;
  }}
  .pub-name {{
    font-size: 10px;
    font-weight: 700;
    margin-top: 5px;
    letter-spacing: 0.8px;
  }}
  .barcode-right {{
    font-family: monospace;
    font-size: 11px;
  }}
  .bars {{
    height: 42px;
    width: 155px;
    margin: 4px 0;
    background: repeating-linear-gradient(
      90deg,
      #000 0px, #000 2px,
      #fff 2px, #fff 4px,
      #000 4px, #000 8px,
      #fff 8px, #fff 10px,
      #000 10px, #000 11px,
      #fff 11px, #fff 14px,
      #000 14px, #000 18px,
      #fff 18px, #fff 20px
    );
  }}
  .price-row {{
    display: flex;
    justify-content: space-between;
    font-weight: 700;
    font-size: 12px;
  }}
  .spine {{
    width: 70px;
    height: 1120px;
    background: linear-gradient(180deg, #102a33 0%, #1b3d47 50%, #0e2229 100%);
    border-left: 2px solid rgba(255,255,255,0.14);
    border-right: 2px solid rgba(0,0,0,0.45);
    display: flex;
    flex-direction: column;
    align-items: center;
    justify-content: space-between;
    padding: 40px 0;
    color: #ffd27d;
    box-shadow: inset 0 0 18px rgba(0,0,0,0.6);
  }}
  .spine-text {{
    writing-mode: vertical-rl;
    text-orientation: mixed;
    font-family: 'Gayathri', sans-serif;
    font-weight: 700;
    font-size: 23px;
    letter-spacing: 1.5px;
    color: #ffe0a3;
    margin-top: 30px;
  }}
  .spine-author {{
    writing-mode: vertical-rl;
    font-family: 'Manjari', sans-serif;
    font-size: 18px;
    color: #ffffff;
  }}
  .spine-logo {{
    width: 42px;
    height: 42px;
    border-radius: 50%;
    border: 2px solid #ffd27d;
    display: flex;
    align-items: center;
    justify-content: center;
    font-weight: 800;
    font-size: 13px;
    color: #ffd27d;
  }}
  .front-cover {{
    width: 765px;
    height: 1120px;
    position: relative;
    background-image: url('{FRONT_IMG}');
    background-size: cover;
    background-position: center;
    padding: 55px 60px;
    display: flex;
    flex-direction: column;
    justify-content: space-between;
  }}
  .front-top-gradient {{
    position: absolute;
    top: 0; left: 0; right: 0;
    height: 490px;
    background: linear-gradient(180deg, rgba(9, 25, 34, 0.78) 0%, rgba(12, 33, 43, 0.42) 65%, rgba(12,33,43,0) 100%);
    z-index: 1;
  }}
  .front-bottom-gradient {{
    position: absolute;
    bottom: 0; left: 0; right: 0;
    height: 140px;
    background: linear-gradient(0deg, rgba(6, 16, 22, 0.85) 0%, rgba(6, 16, 22, 0) 100%);
    z-index: 1;
  }}
  .front-header {{
    position: relative;
    z-index: 2;
    display: flex;
    flex-direction: column;
    align-items: flex-start;
  }}
  .top-bar {{
    width: 100%;
    display: flex;
    justify-content: space-between;
    align-items: center;
    margin-bottom: 18px;
  }}
  .genre-pill {{
    background: rgba(230, 92, 79, 0.88);
    color: #fff;
    padding: 6px 18px;
    border-radius: 30px;
    font-family: 'Manjari', sans-serif;
    font-weight: 700;
    font-size: 16px;
    letter-spacing: 1px;
  }}
  .pub-top-logo {{
    font-family: 'Manjari', sans-serif;
    font-weight: 700;
    font-size: 17px;
    color: #ffe6b3;
    border: 1.5px solid rgba(255,230,179,0.6);
    padding: 5px 14px;
    border-radius: 20px;
  }}
  .main-title-line1 {{
    font-family: 'Gayathri', 'Noto Serif Malayalam', sans-serif;
    font-weight: 700;
    font-size: 62px;
    line-height: 1.18;
    color: #fff8e7;
    text-shadow: 0 6px 22px rgba(0, 0, 0, 0.75);
    margin-top: 10px;
  }}
  .main-title-line2 {{
    font-family: 'Gayathri', 'Noto Serif Malayalam', sans-serif;
    font-weight: 700;
    font-size: 70px;
    line-height: 1.15;
    color: #ff6f61;
    text-shadow: 0 6px 24px rgba(0, 0, 0, 0.85), 0 0 18px rgba(255, 111, 97, 0.35);
  }}
  .main-subtitle {{
    font-family: 'Chilanka', cursive;
    font-size: 25px;
    color: #ffe299;
    margin-top: 10px;
    text-shadow: 0 2px 10px rgba(0,0,0,0.8);
  }}
  .front-footer {{
    position: relative;
    z-index: 2;
    display: flex;
    justify-content: space-between;
    align-items: flex-end;
    width: 100%;
  }}
  .front-author {{
    font-family: 'Noto Serif Malayalam', serif;
    font-weight: 700;
    font-size: 32px;
    color: #fff6df;
    text-shadow: 0 4px 14px rgba(0,0,0,0.9);
  }}
  .front-author-sub {{
    font-family: 'Manjari', sans-serif;
    font-size: 16px;
    color: #ffd27d;
  }}
"""


def generate_cover_files():
    spread_html = f"""<!DOCTYPE html><html lang="ml"><head><meta charset="UTF-8">{FONT_LINKS}
    <style>body {{ width: 1600px; height: 1120px; overflow: hidden; display: flex; background: #0d1f26; }} {SHARED_COVER_CSS}</style>
    </head><body>
    {build_back_cover_block()}
    <div class="spine">
      <div class="spine-text">നിലാവിലൊഴുകിയ ചെമ്പരത്തിപ്പൂക്കൾ</div>
      <div class="spine-author">ഷാമിൽ മുഹമ്മദ്</div>
      <div class="spine-logo">KPB</div>
    </div>
    {build_front_cover_block()}
    </body></html>"""

    front_html = f"""<!DOCTYPE html><html lang="ml"><head><meta charset="UTF-8">{FONT_LINKS}
    <style>body {{ width: 765px; height: 1120px; overflow: hidden; background: #0d1f26; }} {SHARED_COVER_CSS}</style>
    </head><body>{build_front_cover_block()}</body></html>"""

    back_html = f"""<!DOCTYPE html><html lang="ml"><head><meta charset="UTF-8">{FONT_LINKS}
    <style>body {{ width: 765px; height: 1120px; overflow: hidden; background: #0d1f26; }} {SHARED_COVER_CSS}</style>
    </head><body>{build_back_cover_block()}</body></html>"""

    (BASE_DIR / "cover_spread.html").write_text(spread_html, encoding="utf-8")
    (BASE_DIR / "front_cover.html").write_text(front_html, encoding="utf-8")
    (BASE_DIR / "back_cover.html").write_text(back_html, encoding="utf-8")

    for html_name, png_name, size in [
        ("cover_spread.html", "book_cover_spread.png", "1600,1120"),
        ("front_cover.html", "front_cover_page.png", "765,1120"),
        ("back_cover.html", "back_cover_page.png", "765,1120"),
    ]:
        subprocess.run([
            CHROME_BIN, "--headless", "--disable-gpu",
            f"--window-size={size}",
            f"--screenshot={BASE_DIR / 'assets' / png_name}",
            (BASE_DIR / html_name).as_uri()
        ], check=True)
    print("Generated all cover PNGs successfully.")


if __name__ == "__main__":
    generate_cover_files()
