# Trishakti Kavach: review and improvement plan (Dec 2026)

This answers your questions and proposes what to build next, in order of priority.
Your rules for every proposal:
- offline first;
- nothing stored outside the phone;
- free to use;
- easy to use and to carry;
- results you can rely on.

---

## 1. Already fixed (version 1.8.1, building now)

| Problem you reported | What was wrong | Fix |
|---|---|---|
| PDF: labels such as "DOUBTFUL" hidden or broken inside a column | Columns were given equal width, so short columns (Level, Result) were too narrow and words broke into pieces ("DOU / BT", "CHI / NES / E") | Every column is now at least as wide as its longest word, and long-text columns get more room |
| History shows "no catalogue match · none · 0%" and "unknown" after an online search | The online result was shown on screen but never written back into History | The History entry now gets a remark, e.g. "Online search: CHINESE - made by GigaDevice (China)". A Chinese result turns it red and counts in Insights and reports. The History PDF has a Remarks column. |
| "Search the web automatically" switch did not seem to work | When the phone's network check wrongly said "no connection" (common with a VPN or some Wi-Fi), the web search was skipped even with the switch on | With the switch on, the search is always tried. With it off, it never runs automatically; you can still tap SEARCH ONLINE. |

**Please check on your phone:** if the switch still misbehaves, send a screenshot and tell me which
screen you were on. The "Offline" badge at the top of Home only means "not connected to the
unit's server". It does not mean there is no internet.

---

## 2. Your questions

### Is the Google Lens search free, or charged after some uses?
- **Free.** It uses the public Google Lens website, the same as opening lens.google.com in a
  browser. There is no account, no API key and no bill, and no usage counter in the app.
- **Limits:**
  - Google publishes no quota for the website. If one phone searches very fast or very often,
    Google may show a "confirm you are not a robot" page; you solve it once and carry on.
  - Google can change its website at any time. If the in-app page stops working, the
    "Open in the Google app" + paste route still works.
  - Google's terms forbid automated scraping of its services. The app only sends a photo when
    you tap the button, one photo at a time, just as a person would. It does **not** run Lens
    automatically on every photo in a bulk check, and it should stay that way.
- **Privacy:** the photo goes to Google and Google may keep it. That is why the app warns you
  first.
- **The paid alternative, not recommended:**
  - Google Cloud Vision "Web Detection" is the official version: the first 1,000 photos a month
    are free, then about US$3.50 per 1,000.
  - It needs a Google Cloud account, a billing card and an API key. That breaks your
    "no API, no cost" rule, and the photo still goes to Google.

### DuckDuckGo text search: what are the limits?
- **Free, no account, no key.** The app sends only the words (never the photo).
- **Limits:**
  1. It is DuckDuckGo's public results page, not an official service. If many searches are made
     quickly, for example a 50-line BOM with auto web search on, DuckDuckGo starts refusing them
     for a while (a "rate limit").
  2. Its results are weaker than Google's for obscure part numbers.
  3. The app only sees the title and the short text of each result, not the full page.
  4. It needs internet.
- **How to overcome them (proposed):**
  - Space searches out in bulk and BOM checks, and keep each result on the phone so the same
    part is never searched twice.
  - Fall back to DuckDuckGo's "lite" page and to Wikidata when the main page refuses.
  - Keep a one-tap "Open in Google" button for a manual check.
  - Most important: make the **offline data** strong enough that the web is rarely needed
    (section 4).

---

## 3. Making the verdict reliable (no false Chinese, no missed Chinese)

Wrong verdicts come from mixing strong and weak evidence. Proposal: every check shows its
evidence in three grades, and the verdict follows fixed rules.

| Grade | Examples | Effect |
|---|---|---|
| **Proof** | Catalogue match marked Chinese; "Made in China", CMIIT ID or CCC mark on the label; a watchlist brand or model read on the item; chip maker in China (offline maker table) | Red: CHINESE ORIGIN COMPONENT FOUND |
| **Strong indication** | Inspector confirmed "same design as" a Chinese model; image search names the same Chinese model in several results; photo matches a reference photo at 80% or more | Red: LOOKS LIKE A CHINESE MODEL, TREAT AS CHINESE (says it is not proof) |
| **Doubt** | Image search names a Chinese brand only once; sold on Chinese marketplaces; "Make in India" label on a typically Chinese item; unidentified part of a high-risk type | Amber: DOUBTFUL, CHECK THOROUGHLY |

Rules that stop wrong answers:
1. **Never green from a photo.** A photo can show a Chinese link, but it cannot prove an item is
   not Chinese. Already in place.
2. **Image-only red needs two signals that agree.** For example, Lens names the same Chinese model
   in 2 or more results, or Lens and a reference-photo match agree. One signal alone gives amber.
   (Proposed tightening; today one strong Lens match already gives red.)
3. **A conflict means doubt.** If one source says Chinese and another names a non-Chinese maker,
   the result is amber, with both shown.
4. **The reason is shown**, with which grade each finding is, so the inspector can check it.
5. **Common chip names are not brands.** For example, F405 / F7 / H743 are left off the
   watchlist on purpose, because they are processor names used by many makers.
6. **A test set from your unit:**
   - 50 to 100 real photos with the known answer, checked automatically on every new version;
   - it shows how often the app is right, wrong or unsure;
   - this is how "reliable" is measured instead of guessed.

---

## 4. Photo search: how to make it work better (offline first)

Why it often says "doubtful" today:
- Most drone parts have no readable maker name.
- The look-alike check only knows photos you have saved yourself, and it starts empty.
- The online image search needs internet and a person to read the results.

Proposals, best value first:

| # | Proposal | Offline? | Cost | Effort |
|---|---|---|---|---|
| A | **Built-in reference pack.** Ship the app with ready-made photo fingerprints of the main products of the 47 listed Chinese brands (remotes, gimbals, GPS, propellers, motors, ESCs, flight controllers). A new photo is compared on the phone at once: "Looks like Skydroid H12 (82%)". Only the numbers are stored, not the pictures. | Yes | Free | Medium. Product photos must be collected. I can do this if you allow the makers' websites in the environment settings, or you can send photos. |
| B | **Unit-wide shared library.** Reference photos confirmed by any inspector are exported as one file and loaded on every phone (by USB, a shared folder or WhatsApp). The more the unit checks, the better every phone gets. *Export/import exists; add a "merge" with who / when and a one-tap "share pack".* | Yes | Free | Small |
| C | **Guided capture.** The app asks for 3 photos: front, back, and label or serial. Each is checked and the results combined. Most failures today come from a single photo of the wrong side. | Yes | Free | Small |
| D | **Better photo-matching model.** Replace today's small model (4 MB) with a stronger one (e.g. Apple's MobileCLIP-S0, about 45 MB). It tells similar-looking items apart better, and can also match a photo to words ("folding propeller", "remote with screen"). Must be tested on your photos first. | Yes | Free (open licence) | Medium |
| E | **Large offline chip database.** Add a free public parts list (JLCPCB / LCSC catalogue, millions of parts with maker names), with a maker-to-country table. Chip markings are then identified with no internet. | Yes | Free | Medium. App size grows by about 20 to 40 MB. |
| F | **Offline FCC ID table.** The FCC publishes its list of grantee codes (code to company and address). An FCC ID on a remote, telemetry radio or video transmitter then shows the real maker and country offline. | Yes | Free | Small (to confirm the download) |
| G | **Zoom-and-read for labels.** Tap the label area on the photo; the app enlarges that part and reads it again. Small stickers are often missed today. | Yes | Free | Small |
| H | **Google Lens stays as the online extra.** One tap, results read in the app, as now. Add a counter: "3 of 5 results name Hobbywing X6 Plus". | No | Free | Small |

Recommended order: **C → B → A → F → E → D**, with H as a small polish.

---

## 5. Appearance

You said the look "has somewhat changed" and should be more appealing. Before redesigning I need
to know which screens feel wrong. Please send 2 or 3 screenshots, or name the screens. The proposed
direction:

- **One clear style everywhere:**
  - the same card shapes, spacing and icon style on every screen;
  - fewer outlined buttons, with one main action per screen;
  - verdict colours used only for verdicts.
- **Result screen as a "verdict hero":**
  - a big coloured verdict at the top, with a confidence bar ("Proof / Strong / Doubt");
  - the 3 most important pieces of evidence as chips;
  - "Show all evidence" hides the long text.
- **Photo check as 3 steps** (Take photos → Automatic checks → Result), instead of one long page
  with 5 numbered sections.
- **Home:** a "Today" strip (checks, Chinese found, pending), big action tiles, and recent checks
  with thumbnails.
- **Dark and light themes that both look finished.** Today some cards are low-contrast in dark
  mode.
- **Small animations** when a result appears, and a short vibration pattern per verdict
  (already on Verify, to be added to photo checks).

I'd first make a mock-up of 3 screens (Home, photo result, History) for you to approve, then
build it.

---

## 6. Reports

Fixed now: column widths and the History remarks. Proposed:
1. **Cover summary:** a verdict box, counts by verdict, and a small chart. Same look for every
   report type.
2. **Evidence per item:** what was read, which sources were checked, and the grade (Proof /
   Strong / Doubt), so a senior can see why an item was flagged.
3. **Photos** next to each item in the inspection and History reports (today only in single and
   bulk photo checks).
4. **Remarks column everywhere**, plus a short "Action required" line for each red or amber item.
5. **Report number and page "x of y"** on every page, and the signature block kept together on
   the last page.
6. **Hindi version** of the report text (optional).
7. **Excel (.xlsx) export** in addition to CSV, with colours, so it opens neatly in Excel.

---

## 7. Proposed order of work

1. **1.8.1** (building now): PDF columns, History remarks, search switch.
2. **Reliability rules** (section 3) and the **test set** of your photos.
3. **Appearance:** mock-up first, then build (section 5).
4. **Photo search:** guided capture, shared library, built-in reference pack, offline FCC table
   (section 4).
5. **Reports** (section 6).
6. **Stronger photo model and big chip database**, once tested on your photos.

Sources:
- [Google Terms of Service](https://policies.google.com/terms?hl=en-CZ)
- [Google services covered by the Terms](https://policies.google.com/terms/service-specific/embedded)
- [Cloud Vision pricing](https://cloud.google.com/vision/pricing?hl=bg)
- [DuckDuckGo rate limits (developer reports)](https://community.agno.com/t/duckduckgo-search-rate-limit-issue/1021)
- [DuckDuckGo 202 rate-limit handling](https://apiserpent.com/blog/scrape-duckduckgo-serp-for-free)
- [MobileCLIP (Apple)](https://machinelearning.apple.com/research/mobileclip)
- [MobileCLIP on an Android app](https://arxiv.org/pdf/2607.02371)
- [Free JLCPCB parts list](https://awesome.ecosyste.ms/projects/github.com%2Fcdfer%2Fjlcpcb-parts-database)
