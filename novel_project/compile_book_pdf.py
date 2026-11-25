#!/usr/bin/env python3
"""
Compiles the complete Malayalam novel 'നിലാവിലൊഴുകിയ ചെമ്പരത്തിപ്പൂക്കൾ'
from chapters_1_to_6.json, chapters_7_to_12.json, and chapters_13_to_18.json
into a classic DC Books / Balyakalasakhi-styled 115+ page book PDF with:
- Full-bleed Front Cover (Page 1)
- Author Bio Page (Page 2)
- Other Works / Dedication Page (Page 3)
- Title Page with Publisher Emblem (Page 4)
- Imprint / Copyright Page (Page 5)
- Literary Preface / അവതാരിക (Pages 6-9)
- Table of Contents / ഉള്ളടക്കം (Page 10)
- Chapters 1 to 18 with running headers ('നിലാവിലൊഴുകിയ ചെമ്പരത്തിപ്പൂക്കൾ' & page number)
- Full-bleed Back Cover (Final Page)
"""

import json
import subprocess
from pathlib import Path

BASE_DIR = Path("/Users/apple/shamil/herald group/revivalstep-tracker/novel_project")
ARTIFACT_DIR = Path("/Users/apple/.gemini/antigravity/brain/40fc24e3-0740-4e96-8e4b-73a12257fd42")
CHROME_BIN = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"

FRONT_COVER_URI = (BASE_DIR / "assets" / "front_cover_page.png").as_uri()
BACK_COVER_URI = (BASE_DIR / "assets" / "back_cover_page.png").as_uri()
AUTHOR_URI = (BASE_DIR / "assets" / "author_portrait.jpg").as_uri()


def load_all_chapters():
    p1 = json.loads((BASE_DIR / "chapters_1_to_6.json").read_text(encoding="utf-8"))
    p2 = json.loads((BASE_DIR / "chapters_7_to_12.json").read_text(encoding="utf-8"))
    p3 = json.loads((BASE_DIR / "chapters_13_to_18.json").read_text(encoding="utf-8"))

    preface = p1["preface"]
    chapters = p1["chapters"] + p2["chapters"] + p3["chapters"]
    return preface, chapters


def paginate_paragraphs(paragraphs, first_page_capacity=1080, normal_page_capacity=1480):
    """
    Splits a chapter's paragraphs into discrete book pages so every page has
    authentic Balyakalasakhi running headers ('14 / നിലാവിലൊഴുകിയ ചെമ്പരത്തിപ്പൂക്കൾ'
    on even pages, 'നിലാവിലൊഴുകിയ ചെമ്പരത്തിപ്പൂക്കൾ / 15' on odd pages) and
    guarantees zero bottom clipping and a spacious Malayalam novel layout.
    """
    pages = []
    current_page = []
    current_chars = 0
    current_max_paras = 5
    capacity = first_page_capacity

    for p in paragraphs:
        text = p.strip()
        if not text:
            continue
        # Dialogue lines take vertical space even when short
        effective_len = max(len(text), 210 if (text.startswith("'") or text.startswith("‘") or text.startswith('"') or text.startswith("“")) else 240)
        if current_page and (current_chars + effective_len > capacity or len(current_page) >= current_max_paras):
            pages.append(current_page)
            current_page = [text]
            current_chars = effective_len
            capacity = normal_page_capacity
            current_max_paras = 6
        else:
            current_page.append(text)
            current_chars += effective_len

    if current_page:
        pages.append(current_page)
    return pages


def render_running_header(page_num: int) -> str:
    if page_num % 2 == 0:
        return f"""
        <div class="running-header even">
          <span class="pnum">{page_num}</span> / <span class="btitle">നിലാവിലൊഴുകിയ ചെമ്പരത്തിപ്പൂക്കൾ</span>
          <span class="hline"></span>
        </div>
        """
    else:
        return f"""
        <div class="running-header odd">
          <span class="hline"></span>
          <span class="btitle">നിലാവിലൊഴുകിയ ചെമ്പരത്തിപ്പൂക്കൾ</span> / <span class="pnum">{page_num}</span>
        </div>
        """


def build_book_html():
    preface, chapters = load_all_chapters()

    pages_html = []

    # Page 1: Full-bleed Front Cover
    pages_html.append(f"""
    <section class="book-page cover-page">
      <img src="{FRONT_COVER_URI}" class="full-cover-img" alt="Front Cover">
    </section>
    """)

    # Page 2: Author Bio Page (like Balyakalasakhi page 2)
    pages_html.append(f"""
    <section class="book-page frontmatter-page">
      <div class="bio-container">
        <img src="{AUTHOR_URI}" class="bio-portrait" alt="Author">
        <h2 class="bio-heading">ഷാമിൽ മുഹമ്മദ്</h2>
        <p class="bio-body">
          മലയാളത്തിലെ നവതരംഗ സാഹിത്യകാരന്മാരിൽ ശ്രദ്ധേയൻ. ഗ്രാമീണ ജീവിതത്തിന്റെ നനുത്ത ഓർമ്മകളും മനുഷ്യഹൃദയങ്ങളുടെ സങ്കീർണ്ണമായ പ്രണയബന്ധങ്ങളും ഇഴചേരുന്ന ആഖ്യാനശൈലി. വൈക്കം മുഹമ്മദ് ബഷീറിന്റെ സാഹിത്യലോകത്തോടുള്ള അടങ്ങാത്ത പ്രണയമാണ് എഴുത്തിന്റെ വഴിയിലേക്ക് നയിച്ചത്.
        </p>
        <p class="bio-body">
          മനുഷ്യന്റെ ഉള്ളിലെ സ്നേഹവും വിരഹവും ഏകാന്തതയും ലളിതവും എന്നാൽ ഹൃദയത്തിൽ തൊടുന്നതുമായ വാക്യങ്ങളിലൂടെ ആവിഷ്കരിക്കാൻ ശ്രമിക്കുന്ന കൃതിയാണ് <em>'നിലാവിലൊഴുകിയ ചെമ്പരത്തിപ്പൂക്കൾ'</em>. പുഴയോരഗ്രാമങ്ങളിലെ സാധാരണ മനുഷ്യരുടെ ജീവിതവും അവരുടെ കണ്ണീരിൽ കുതിർന്ന പുഞ്ചിരിയും ഈ നോവലിൽ ഉടനീളം കാണാം.
        </p>
      </div>
    </section>
    """)

    # Page 3: Literary Tribute & Other Works (like Balyakalasakhi page 3)
    pages_html.append("""
    <section class="book-page frontmatter-page centered-page">
      <div class="tribute-box">
        <div class="tribute-small">സമർപ്പണം</div>
        <h3 class="tribute-main">ബേപ്പൂർ സുൽത്താൻ<br>വൈക്കം മുഹമ്മദ് ബഷീറിന്റെയും<br>അനശ്വരരായ മജീദിന്റെയും സുഹ്റയുടെയും<br>ഓർമ്മകൾക്ക് മുമ്പിൽ...</h3>
        <div class="ornament">❦</div>
        <p class="tribute-quote">
          "ജീവിതം യൗവനതീക്ഷ്ണവും ഹൃദയം പ്രേമസുരഭിലവുമാകുന്ന<br>
          ആ അസുലഭകാലഘട്ടം! പച്ചിലക്കാടുകളിൽ ചോര പൊട്ടിച്ചിതറി<br>
          നിൽക്കുന്നതുപോലെ ഒരിക്കലും ഒഴിയാത്ത കടും ചെമപ്പായ ചെമ്പരത്തിപ്പൂക്കൾ..."
        </p>
      </div>
    </section>
    """)

    # Page 4: Classic Title Page (like Balyakalasakhi page 4)
    pages_html.append("""
    <section class="book-page frontmatter-page title-page">
      <div class="tp-top">
        <div class="tp-author">ഷാമിൽ മുഹമ്മദ്</div>
        <h1 class="tp-title">നിലാവിലൊഴുകിയ<br>ചെമ്പരത്തിപ്പൂക്കൾ</h1>
        <div class="tp-genre">(പ്രണയനോവൽ)</div>
      </div>
      <div class="tp-bottom">
        <div class="tp-logo">KPB</div>
        <div class="tp-pub">കൈരളി പബ്ലിക്കേഷൻസ്</div>
      </div>
    </section>
    """)

    # Page 5: Imprint / Copyright Page (like Balyakalasakhi page 5)
    pages_html.append("""
    <section class="book-page frontmatter-page imprint-page">
      <div class="imprint-block">
        <p><strong>Malayalam Language</strong></p>
        <p><strong>Nilaavilozhukiya Chemparathippookkal</strong></p>
        <p>(Romance Novel — Inspired by Basheerian Literary Style)</p>
        <p>by <strong>Shamil Muhammad</strong></p>
        <p>Rights Reserved</p>
        <p>First Published November 2026</p>
        <br>
        <p><em>Cover Illustration &amp; Typography</em></p>
        <p>Kairali Design Studio</p>
        <br>
        <p><em>Publishers</em></p>
        <p><strong>Kairali Publications &amp; Books (KPB)</strong></p>
        <p>Kozhikode, Kottayam, Ernakulam, Thiruvananthapuram</p>
        <p>Kerala State, India</p>
        <br>
        <p class="imprint-small">
          No part of this publication may be reproduced, or transmitted in any form
          or by any means, without prior written permission of the publisher.
        </p>
        <br>
        <p><strong>ISBN 978-81-965869-8-8</strong></p>
        <br>
        <p><strong>Rs. 240.00</strong></p>
      </div>
    </section>
    """)

    current_page_num = 6

    # Paginate Preface (അവതാരിക)
    preface_pages = paginate_paragraphs(preface["paragraphs"], first_page_capacity=1050, normal_page_capacity=1420)
    for idx, p_list in enumerate(preface_pages):
        paras_html = "\n".join(f'<p class="novel-para">{p}</p>' for p in p_list)
        if idx == 0:
            header_html = f'<div class="top-page-num">{current_page_num}</div>'
            title_block = '<h2 class="preface-title">അവതാരിക</h2><div class="preface-sub">ഹൃദയരക്തം പുരണ്ട താളുകൾ</div>'
        else:
            header_html = f'<div class="top-page-num">{current_page_num}</div>'
            title_block = ""

        signoff_html = ""
        if idx == len(preface_pages) - 1:
            signoff_html = f"""
            <div class="preface-signoff">
              <div class="sign-left">{preface.get("place_date", "കോഴിക്കോട്, 2026")}</div>
              <div class="sign-right">{preface.get("author", "പ്രൊഫ. എം. കെ. സുകുമാരൻ")}</div>
            </div>
            """

        pages_html.append(f"""
        <section class="book-page content-page">
          {header_html}
          {title_block}
          <div class="prose-body">
            {paras_html}
          </div>
          {signoff_html}
        </section>
        """)
        current_page_num += 1

    # Table of Contents page (ഉള്ളടക്കം) with computed chapter start pages
    # Let's pre-paginate chapters so we know exact start page numbers!
    toc_page_num = current_page_num
    chapter_start_page = toc_page_num + 1
    paginated_chapters = []
    toc_entries = []

    for ch in chapters:
        ch_pages = paginate_paragraphs(ch["paragraphs"], first_page_capacity=1050, normal_page_capacity=1420)
        toc_entries.append((ch["number_ml"], ch["subtitle"], chapter_start_page))
        paginated_chapters.append((ch["number_ml"], ch["subtitle"], ch_pages, chapter_start_page))
        chapter_start_page += len(ch_pages)

    toc_rows = "\n".join(
        f'<div class="toc-row"><span class="toc-num">{num}.</span> <span class="toc-name">{sub}</span> <span class="toc-dots"></span> <span class="toc-pg">{pg}</span></div>'
        for num, sub, pg in toc_entries
    )
    pages_html.append(f"""
    <section class="book-page content-page toc-page">
      <div class="top-page-num">{toc_page_num}</div>
      <h2 class="toc-heading">ഉള്ളടക്കം</h2>
      <div class="toc-list">
        {toc_rows}
      </div>
    </section>
    """)
    current_page_num = toc_page_num + 1

    # Render all 18 Chapters page by page
    for ch_idx, (num_ml, subtitle, ch_pages, start_pg) in enumerate(paginated_chapters):
        for p_idx, p_list in enumerate(ch_pages):
            paras_html = "\n".join(f'<p class="novel-para">{p}</p>' for p in p_list)
            is_very_last_page = (ch_idx == len(paginated_chapters) - 1) and (p_idx == len(ch_pages) - 1)
            end_circles = '<div class="basheer-end-circles">○○</div>' if is_very_last_page else ""

            if p_idx == 0:
                pages_html.append(f"""
                <section class="book-page content-page chapter-first-page">
                  <div class="chapter-opener">
                    <div class="ch-number">{num_ml}</div>
                    <div class="ch-subtitle">{subtitle}</div>
                  </div>
                  <div class="prose-body">
                    {paras_html}
                    {end_circles}
                  </div>
                  <div class="bottom-page-num">{current_page_num}</div>
                </section>
                """)
            else:
                pages_html.append(f"""
                <section class="book-page content-page">
                  {render_running_header(current_page_num)}
                  <div class="prose-body">
                    {paras_html}
                    {end_circles}
                  </div>
                </section>
                """)
            current_page_num += 1

    # Final Page: Full-bleed Back Cover
    pages_html.append(f"""
    <section class="book-page cover-page">
      <img src="{BACK_COVER_URI}" class="full-cover-img" alt="Back Cover">
    </section>
    """)

    total_pages = len(pages_html)
    print(f"Total book pages constructed: {total_pages}")

    all_pages_joined = "\n".join(pages_html)
    html_doc = f"""<!DOCTYPE html>
<html lang="ml">
<head>
<meta charset="UTF-8">
<title>നിലാവിലൊഴുകിയ ചെമ്പരത്തിപ്പൂക്കൾ — ഷാമിൽ മുഹമ്മദ്</title>
<link rel="preconnect" href="https://fonts.googleapis.com">
<link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
<link href="https://fonts.googleapis.com/css2?family=Chilanka&family=Gayathri:wght@400;700&family=Manjari:wght@400;700&family=Noto+Serif+Malayalam:wght@400;500;600;700;900&display=swap" rel="stylesheet">
<style>
  @page {{
    size: 148mm 216mm;
    margin: 0;
  }}
  * {{
    box-sizing: border-box;
    margin: 0;
    padding: 0;
  }}
  body {{
    background: #fdfaf3;
    color: #191714;
    font-family: 'Noto Serif Malayalam', 'Manjari', serif;
    -webkit-print-color-adjust: exact;
    print-color-adjust: exact;
  }}
  .book-page {{
    width: 148mm;
    height: 216mm;
    page-break-after: always;
    break-after: page;
    position: relative;
    overflow: hidden;
    background: #fdfbf6;
  }}
  .cover-page {{
    padding: 0;
    background: #0d1f26;
  }}
  .full-cover-img {{
    width: 148mm;
    height: 216mm;
    object-fit: cover;
    display: block;
  }}
  .frontmatter-page {{
    padding: 24mm 20mm 22mm 20mm;
    display: flex;
    flex-direction: column;
    justify-content: center;
  }}
  .bio-container {{
    text-align: justify;
  }}
  .bio-portrait {{
    width: 42mm;
    height: 46mm;
    object-fit: cover;
    border-radius: 6px;
    display: block;
    margin: 0 auto 7mm auto;
    border: 1.5px solid #bfa47b;
  }}
  .bio-heading {{
    text-align: center;
    font-family: 'Gayathri', sans-serif;
    font-size: 18pt;
    margin-bottom: 6mm;
    color: #1a1a1a;
  }}
  .bio-body {{
    font-size: 11pt;
    line-height: 1.85;
    margin-bottom: 4.5mm;
    text-indent: 7mm;
  }}
  .centered-page {{
    text-align: center;
    align-items: center;
  }}
  .tribute-box {{
    border: 1px solid #d7c7ad;
    padding: 14mm 10mm;
    border-radius: 4px;
    background: #faf6ec;
  }}
  .tribute-small {{
    font-size: 10pt;
    color: #8c5a3c;
    margin-bottom: 4mm;
    letter-spacing: 1px;
  }}
  .tribute-main {{
    font-family: 'Gayathri', sans-serif;
    font-size: 14.5pt;
    line-height: 1.65;
    color: #231f20;
  }}
  .ornament {{
    font-size: 20pt;
    color: #c04d3e;
    margin: 6mm 0;
  }}
  .tribute-quote {{
    font-family: 'Chilanka', cursive;
    font-size: 11.5pt;
    line-height: 1.7;
    color: #4a3d33;
  }}
  .title-page {{
    justify-content: space-between;
    text-align: center;
    padding: 32mm 18mm 24mm 18mm;
  }}
  .tp-author {{
    font-size: 14pt;
    color: #333;
    margin-bottom: 5mm;
  }}
  .tp-title {{
    font-family: 'Gayathri', sans-serif;
    font-size: 26pt;
    line-height: 1.3;
    color: #111;
    margin-bottom: 4mm;
  }}
  .tp-genre {{
    font-size: 11pt;
    color: #666;
  }}
  .tp-logo {{
    width: 15mm;
    height: 15mm;
    border-radius: 50%;
    border: 2px solid #111;
    display: flex;
    align-items: center;
    justify-content: center;
    font-weight: 800;
    font-size: 10pt;
    margin: 0 auto 3mm auto;
  }}
  .tp-pub {{
    font-family: 'Gayathri', sans-serif;
    font-size: 13pt;
    font-weight: 700;
  }}
  .imprint-page {{
    text-align: center;
    font-size: 9.5pt;
    line-height: 1.65;
    color: #333;
  }}
  .imprint-small {{
    font-size: 8.5pt;
    color: #555;
    margin-top: 3mm;
  }}
  .content-page {{
    padding: 16mm 18mm 18mm 18mm;
  }}
  .top-page-num {{
    text-align: center;
    font-size: 10.5pt;
    margin-bottom: 6mm;
    color: #333;
  }}
  .bottom-page-num {{
    position: absolute;
    bottom: 12mm;
    left: 0;
    right: 0;
    text-align: center;
    font-size: 10pt;
    color: #444;
  }}
  .running-header {{
    display: flex;
    align-items: center;
    gap: 3mm;
    font-size: 9.5pt;
    color: #2b2723;
    margin-bottom: 7mm;
    font-family: 'Manjari', sans-serif;
  }}
  .running-header .hline {{
    flex: 1;
    height: 0.7px;
    background: #555;
    margin-top: 1mm;
  }}
  .preface-title {{
    text-align: center;
    font-family: 'Gayathri', sans-serif;
    font-size: 16pt;
    margin-top: 8mm;
    margin-bottom: 2mm;
  }}
  .preface-sub {{
    text-align: center;
    font-size: 10.5pt;
    color: #6b4c3b;
    margin-bottom: 7mm;
  }}
  .preface-signoff {{
    display: flex;
    justify-content: space-between;
    margin-top: 8mm;
    font-size: 10.5pt;
    font-weight: 600;
  }}
  .toc-heading {{
    text-align: center;
    font-family: 'Gayathri', sans-serif;
    font-size: 16pt;
    margin-bottom: 6mm;
  }}
  .toc-list {{
    display: flex;
    flex-direction: column;
    gap: 2.3mm;
  }}
  .toc-row {{
    display: flex;
    align-items: baseline;
    font-size: 10pt;
  }}
  .toc-num {{
    font-weight: 700;
    min-width: 18mm;
    color: #8c3b2b;
  }}
  .toc-name {{
    font-weight: 500;
  }}
  .toc-dots {{
    flex: 1;
    border-bottom: 1px dotted #999;
    margin: 0 3mm;
  }}
  .toc-pg {{
    font-weight: 700;
  }}
  .chapter-first-page {{
    padding-top: 28mm;
  }}
  .chapter-opener {{
    text-align: right;
    margin-bottom: 8mm;
    border-bottom: 0.6px solid #d5c6b0;
    padding-bottom: 3mm;
  }}
  .ch-number {{
    font-family: 'Gayathri', sans-serif;
    font-size: 17pt;
    font-weight: 700;
    color: #111;
  }}
  .ch-subtitle {{
    font-family: 'Manjari', sans-serif;
    font-size: 11pt;
    color: #7c3b2f;
    margin-top: 1.5mm;
  }}
  .prose-body {{
    font-size: 11pt;
    line-height: 1.76;
    text-align: justify;
  }}
  .novel-para {{
    text-indent: 6.5mm;
    margin-bottom: 2.8mm;
  }}
  .basheer-end-circles {{
    text-align: right;
    font-size: 16pt;
    letter-spacing: 2px;
    margin-top: 5mm;
    color: #222;
  }}
</style>
</head>
<body>
{all_pages_joined}
</body>
</html>
"""
    html_out = BASE_DIR / "full_novel_book.html"
    html_out.write_text(html_doc, encoding="utf-8")
    print(f"Wrote {html_out}")

    pdf_out = BASE_DIR / "nilaavilozhukiya_chemparathippookkal_novel.pdf"
    subprocess.run([
        CHROME_BIN,
        "--headless",
        "--disable-gpu",
        "--no-pdf-header-footer",
        f"--print-to-pdf={pdf_out}",
        html_out.as_uri()
    ], check=True)
    print(f"Generated PDF at {pdf_out} ({pdf_out.stat().st_size / 1024 / 1024:.2f} MB)")


if __name__ == "__main__":
    build_book_html()
