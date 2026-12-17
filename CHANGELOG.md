# Changelog

## 1.9.3 (build 17) - Photo check: maker first, Google for every marking, other lines checked

- **Photo check finds the maker first:** every marking is checked against the catalogue and the
  offline maker table at once (no internet needed), then the web is searched only for markings
  still unknown, part numbers first. Results are sorted: Chinese first, then identified, then
  not identified.
- **Board silkscreen ignored:** pin names (GROUND, TXD2S, RXD2S, NC, GPIO, SCL, 1PPS ...) and
  component designators (R19, C12, U6) are no longer treated as markings. "lot:M2428U01" is
  read as the lot code M2428U01.
- **SkyTraq (Taiwan) added** to the offline maker table: PX1125S-01A and the SkyTraq logo now
  name the maker.
- **Google for every marking:** each marking not identified has SEARCH ON GOOGLE (opens inside
  the app and is read for you), and SEARCH n NOT IDENTIFIED ON GOOGLE goes through them one
  after another (Back skips one).
- **Other lines are checked too:** when you verify a marking with other lines (typed in "Other
  lines" or read from a chip photo), each word of those lines is checked as well and shown in
  an OTHER LINES CHECKED card under the main result.

## 1.9.2 (build 16) - Check all markings in a photo again

- **Chip photo: CHECK ALL MARKINGS IN PHOTO is back as in 1.9.0.** Every marking read is
  checked (part numbers first, then maker names, codes and other words), up to 12, because any
  of them can reveal the maker or a Chinese link. Only bare short numbers and 1-2 letter
  fragments are left out. Part numbers are still shown first and pre-filled.
- **Maker names recognised offline:** a maker name read off the part (e.g. "BLOX" from the
  u-blox logo, "UBLOX AG", "GigaDevice") is identified from the offline maker table, no internet
  needed.
- **Fewer "are you human" checks:** web searches during a photo check are spaced 1.5 s apart,
  and if DuckDuckGo still asks, automatic searches pause for 3 minutes (was 15).

## 1.9.1 (build 15) - Field-test fixes: barcodes, chip photos, web search

- **Barcode / 2-D code on a module:** when the scanned code is a serial or lot number (as on
  u-blox NEO-M8P / ZED-F9P modules, e.g. A78000045850203), the app now says so ("This code is a
  serial / lot number, not the part number") with CHIP PHOTO and TYPE THE LABEL buttons, and no
  longer wastes a web search on it. The scan itself was always read correctly.
- **Chip photo (OCR):** only text that looks like a part number is checked. Serial numbers,
  maker names (u-blox, UBLOX AG), copyright lines, logo noise (MOOO00000O) and ordinary words
  (SENSOR, CHIPS ...) are shown separately as "other text read" and are not checked. A photo
  with several chips checks up to 8 part numbers.
- **Web search:** DuckDuckGo now answers automatic searches with an "are you human" check (HTTP
  202). The app pauses automatic searches for 15 minutes when this happens and offers SEARCH THE
  WEB HERE: Google results open inside the app and are read for you, then USE RESULTS IN THE
  CHECK. Nothing is bypassed and nothing is paid for.
- **Check screen:** tile labels and helper text no longer get cut off on small screens or with
  large system text (SCAN CODE / CHIP PHOTO, "Other lines (optional)").
- 9 new automated tests from the field photos (151 in all).

## 1.9.0 (build 14) - New look, theme colours, built-in reference photos, stricter verdicts

- **New Home (as in the approved mock-up):** "Offline ready" in the header; a Today card in the
  theme colours with three boxed counts (parts checked, Chinese found, doubtful; or the active
  inspection's) and a red / amber bar; "Check a part" with a large "Photograph a part" card and
  four tiles (scan code, type marking, whole drone, bulk photos); recent checks with photos.
  Photograph chip and Parts guide moved to Tools. The Verify tab is now called Check.
- **Theme colours (Settings > Appearance):** pick the theme colour (9 presets or any colour),
  the card colour (plain, theme colour, 6 tints or any colour) and whether Home tiles are
  colourful or all in the theme colour. Red, green and amber stay reserved for verdicts.
- **Photo check in 3 steps ("Take 3 photos"):** three square tiles in a row (front, back, label)
  with a green tick when taken, a tip for the next photo, and "Already known while you take
  photos" (text read, comparison with the reference photos and the closest model, FCC ID / part
  numbers on the label), with Skip / Take buttons. Text reading and photo comparison run while
  the next photo is taken.
- **New result screen ("Result", step 3 of 3):** big verdict with a confidence bar (Doubt /
  Strong indication / Proof, with how many kinds of check agree), your photo next to the closest
  Chinese model with the match %, all evidence in one card (grade chip, finding, where it came
  from; tap for details), then Report and Save to inspection. The extra checks (image search,
  text, same design, web search) are in folding cards below.
- **Built-in reference photos:** 724 Chinese products (1,822 photos, about 4 MB) from the makers'
  own pages - SIYI, Skydroid, Hobbywing, T-Motor, iFlight, SpeedyBee, Foxeer, FlySky, BetaFPV,
  RadioMaster, Holybro, Caddx / Walksnail, RunCam, Diatone, GEPRC, Gemfan, HQProp and DJI - are
  compared on the phone with no network. A match counts at 80% or more, or from 72% when it is
  at least 12 points ahead of every other maker's products (the unit's B12 remote: 78% Skydroid
  G12-H, 58% for anything else).
- **Stricter verdicts (two-signal rule):** anything read on the item, in the catalogue or decided
  by the inspector is proof. A photo match, image search or web search alone is a strong
  indication ("LIKELY CHINESE - CONFIRM WITH A SECOND CHECK"); red needs two different kinds
  that agree. Indications that point both ways give "DOUBTFUL - CHECKS DISAGREE".
  A photo never gives green.
- **History:** grouped by day (TODAY, YESTERDAY, date) in cards; coloured filter chips with
  counts; search behind the search icon; each row has the photo (or a chip icon), the key finding
  in the verdict colour, a line with how it was checked, the inspection, the inspector and the
  time, and a verdict chip (CHINESE / DOUBT / NO LINK / NOT FOUND).
- **Inspection report PDF (as in the mock-up):** header with the report number; Unit / Inspected
  by / Drone / Generated; a verdict box ("FAIL - 2 CHINESE PARTS FOUND") with a ring chart of the
  results; four tiles (Chinese, Doubtful, No Chinese link found, Not identified); one "Items -
  with evidence" table (Photo, Item, Result, Evidence (grade), Action required); signatures.
  Every PDF carries a report number and a content fingerprint on each page.
- **Reference photo packs** shared between phones carry a checksum; importing one needs an
  administrator or database-manager sign-in, and a damaged or changed pack is refused.
- Not done: the offline FCC ID table (the FCC's grantee list could not be downloaded here);
  the FCC ID button still looks the ID up online.

## 1.8.1 (build 13) - Fixes: PDF columns, History remarks, web search switch

- **PDF reports:** columns are now sized to their content, so short labels like DOUBTFUL or
  CHINESE no longer break into pieces. The History PDF has a Remarks column.
- **History:** a marking not in the catalogue now shows what the online / maker-table lookup
  found (e.g. "Online search: CHINESE - made by GigaDevice (China)") instead of
  "no catalogue match 0%"; a Chinese result turns the entry red and counts in Insights.
- **Web search switch:** the search is tried whenever it is switched on, even when the phone
  wrongly reports no connection (VPN, some Wi-Fi); it never runs when switched off.

## 1.8.0 (build 12) - Image search inside the app, corrected brand list

- **Image search in one tap:** IMAGE SEARCH (GOOGLE LENS) sends the photo to Google Lens
  inside the app (after a warning). The app reads the results page and names the brand and
  model it finds on the watchlist, e.g. "Looks like Chinese Hobbywing X6 Plus", with the result
  lines as evidence and a count of Chinese marketplace listings. A Chinese match turns the check
  red ("LOOKS LIKE A CHINESE MODEL - TREAT AS CHINESE"); FLAG AS ... confirms it and saves the
  photo as a reference. Fallback: open in the Google app and paste what it showed.
- Bing and Yandex buttons removed.
- **Web search by words:** the search words are shown and can be edited; they use the code read
  on the item or the name the image search found, never just "drone component". Results say
  plainly which watchlist brands or "made in China" statements they contain.
- **Brand list corrected against the unit's printed sheet:** Honeybee removed (not on the list);
  Hobbywing gets XRotor / X6 Plus and propellers; "Tattu / Gens Ace", "FIMI", Unicore UM980 /
  UM982 and Diatone Mamba as printed.
- **Watchlist dashboard:** origin chart, unit-list / model / phone counts, Chinese makers by kind
  of part.
- **Remove / restore watchlist entries** (administrator or database manager sign-in, offline
  account works). Removed built-in entries can be restored from the "Removed" filter.
- **Drone BOM check:** BULK PHOTOS / WORD FILE button for drones without a parts list.

## 1.7.0 (build 11) - Chinese look-alikes, unit brand list, bulk photo check

- **Unit's list of 47 Chinese drone brands** built in, with company names and
  models (e.g. SIYI MK15 / HM30 / A8 mini / ZT30, Skydroid H12 / H16 / T10 /
  G20, RadioMaster TX16S, Holybro Pixhawk 6C / Kakute). A model on its own
  now names the Chinese company. Short model codes only count for the right
  kind of part; processor names (F405, H743) are not treated as brands.
- **Chinese brands & models list** on the phone: search it, and add your own
  brands or models (e.g. a model found by image search). Every later check
  uses them.
- **Look-alike check**: each component photo is compared on the phone with
  reference photos of Chinese models. A close match flags the item -
  "LOOKS LIKE A CHINESE MODEL - TREAT AS CHINESE" - naming the model and
  company, as a possible re-labelled import. The inspector can also mark an
  item as the same design as a Chinese model after an image search; that
  photo is then kept as a reference so later look-alikes are caught
  automatically. Reference photos can be shared to other phones as a pack.
  (Matches the same side of a product; not available in the Windows build.)
- **Bulk photo check**: choose many photos from the gallery, or open a Word
  file (.docx) - its pictures and the text next to them are checked one by
  one. Summary of Chinese / doubtful / no link, filter, save all, PDF report
  with thumbnails.

## 1.6.0 (build 10) - Photo check for whole drone parts

- **Gallery is back**: every photo button asks "Take a photo" or "Choose from
  gallery", so pictures already on the phone can be checked.
- **Photograph whole part** (Home and Verify): flight controllers, GPS,
  motors, ESCs, propellers, batteries, remotes, gimbals, thermal cameras,
  radios and more - not only chips. Text on the part is read on the phone and
  checked for Chinese brands (96 drone-module brands with country of origin),
  "Made in China", Chinese addresses, CMIIT ID and CCC marks, "Make in India"
  labels (doubtful - often re-labelled imports), FCC IDs, and model numbers
  against the catalogue and chip-maker table.
- **Three outcomes, never green**: CHINESE ORIGIN COMPONENT FOUND; DOUBTFUL -
  CHECK THOROUGHLY; NO CHINESE LINK FOUND - NOT A CLEARANCE.
- **Search online**: free DuckDuckGo text search (words only, no photo) for
  Chinese makers and "made in China" in the results; Google Images and
  DuckDuckGo Images links.
- **Image search with the photo** for unmarked parts: Google Lens (share or
  open), Bing Visual Search, Yandex Images - only after a warning that the
  photo leaves the phone. The inspector records what the search showed and
  the verdict updates.
- **Drone parts guide**: parts of FPV / strike, surveillance, logistics and
  fixed-wing / VTOL drones, China risk of each, what to look for, and known
  makers to compare look-alikes.
- Component checks go to History and the active inspection, and export as a
  PDF with the photo.

## 1.5.1 (build 9) - Analytics, Inspections and Reports without a server

- **Analytics, Inspections and Reports now work with no sign-in and no
  server**, from the phone's own checks and catalogue. Signed in to a server,
  they show the unit-wide server versions as before.
- **Inspections on the phone**: start one with the drone's details; every
  check made while it is active is added to it. Sign off as Completed or
  Escalated, and export it as a PDF.
- **Analytics on the phone**: checks and Chinese findings over 7 / 30 / 90 /
  365 days, activity chart, most-found Chinese parts, checks by subsystem and
  by inspector, catalogue make-up.
- **Reports on the phone**, as PDF or CSV (opens in Excel): Inspection report,
  Chinese-origin components, unestablished-origin components, component
  statistics, monthly summary.
- Windows build fixed for the current Microsoft compiler.

## 1.5.0 (build 8) - Trishakti Kavach

- **New name: Trishakti Kavach** (त्रिशक्ति कवच, "shield of three powers"):
  the catalogue, the marking analysis and the online origin search. Updates
  install over DCOV 1.4; scans and settings are kept.
- **Drone BOM check**: load a drone's parts list (Excel, CSV, JSON or a pasted
  list) and check every part at once. Scorecard with PASS / REVIEW / FAIL
  (FAIL = a Chinese part in a CRITICAL subsystem), % verified, filters, and
  online lookup of the unknown parts. *Try sample drone* for demos.
- **PDF reports on the phone**: one-tap PDF of a single check, a drone
  scorecard or the whole history, with logo, unit, inspector, verdict,
  evidence and a Checked / Verified / Approved signature block. Share on
  WhatsApp, email, or print. No server needed.
- **Hindi**: Settings > Appearance > Language > हिंदी. Main screens,
  verdicts, BOM, reports dialog, settings and the tour are translated;
  administrator screens stay in English.
- **Two app icons**: switch in Settings > Appearance > App icon (Army emblem
  or the Trishakti shield). See docs/CHANGE_APP_ICON.md to replace either picture.
- **Fingerprint / face unlock** for the screen lock (PIN still works).
- **First-launch tour** (Settings > Show app tour again) and an animated
  start-up screen.

## 1.4.0 (build 7) - modern interface, presentation mode

- **New look**: navy-and-azure design with rounded cards, gradient header,
  verdict banners with icons, and verdict icons in History and Catalogue.
  Theme now follows the phone (Auto / Light / Dark in Settings).
- **New Home tab**: status, one-tap *Scan code / Photograph / Type marking*,
  catalogue chart, recent checks and a grid of every tool.
  Tabs are now Home, Verify, Catalogue, History, Insights; *About & limits*
  is on Home.
- **Wide screens** (tablet, landscape, laptop, TV) get a side menu and a
  two-column Home.
- **Presentation mode** (Home → Present, or Settings): 25% larger text for
  demos on a TV, projector or laptop. See `docs/DEMO_ON_TV_OR_LAPTOP.md`.
- Fixed: tapping a part in the Catalogue now opens and checks it in Verify
  (it used to open an empty Verify screen).

## 1.3.1 (build 6) - app icon and Google search button

- **New app icon** made from `frontend_flutter/tool/branding/app_icon_source.png`
  by `tool/make_icons.py`: the launcher icon on Android 8+, round and legacy icons,
  an Android 13 themed (one-colour) icon, a Windows icon, and the logo on the
  sign-in and About screens. CI regenerates the icons on every build, so changing
  the logo only means replacing that one picture. See `docs/CHANGE_APP_ICON.md`.
- **Added: SEARCH ON GOOGLE** next to SEARCH IN BROWSER. It opens Google's results
  page in the phone's browser. The app itself never contacts Google, so there is
  no API key, no cost, and no scraping.

## 1.3.0 (build 5) — free origin lookup for parts not in the catalogue

- **Added: free origin lookup** (no account, no API key, no fees). Markings not
  in the catalogue are checked against an offline maker table (167 makers,
  264 part-number prefixes, `assets/data/maker_origin.json`) and - with
  internet - a keyless DuckDuckGo search plus Wikidata for unknown makers. Any
  China link, including parts listed by non-Chinese sellers, flashes red
  **CHINESE ORIGIN COMPONENT FOUND** and vibrates. Never GREEN; never edits the
  catalogue. Only marking text goes online; photos stay on the phone.
- **Added: CHECK ALL MARKINGS IN PHOTO** for boards/modules: every OCR-read
  marking is checked; one Chinese part turns the photo red.
- Removed the earlier paid AI (Claude API) lookup design and its server
  endpoints before release. See `docs/ONLINE_LOOKUP.md`.

## 1.2.0 (build 4) — 2026-10-04 — offline mode, part 1

Goal: run DCOV with no server and no network at all.

- **Added: offline accounts on the device.** First use creates the device's
  administrator; administrators add inspectors / database managers / viewers,
  change roles, reset passwords (forced change at next sign-in), disable or
  remove accounts. Passwords are never stored: PBKDF2-HMAC-SHA256 (60 000
  iterations, random 16-byte salt) in OS-keystore-backed secure storage;
  5 wrong attempts lock the account for 60 s; the last administrator cannot be
  removed. Scans are attributed to the signed-in device user.
- **Added: catalogue import from a file on the phone** (.xlsx, .csv/.tsv,
  .json): header detection, the server importer's column synonyms
  ("Name of Item", "Chip No", "Mfr", "COO"…), the same validation and origin
  rule (unknown country → UNKNOWN, never non-Chinese), preview with new /
  updated / rejected rows, **origin changes must be explicitly confirmed**,
  MERGE or REPLACE, persisted across restarts, one-step **UNDO**, import log
  with file SHA-256. A later server sync replaces a device import (and says so).
- **Fixed (significant, offline only):** 116 of the 203 bundled records have no
  chip number; the app's Dart engine indexed them under an empty key
  (`chip_number ?? part_number` does not skip ""), so typing their part number
  found nothing offline. JS engine and server were correct. Regression test
  checks every bundled record is found by its own marking.
- CI: `flutter analyze` errors and `flutter test` failures are published as
  file/line annotations on the public run page.

## 1.1.1 (build 3) — 2026-10-04 — fixes from the first phone test

First physical-device test (Android phone, offline, not signed in): app
installs and launches; offline marking verification against the bundled
203-record catalogue works (typed "TAIMAG" → prefix match 88% → YELLOW).

- **Fixed:** the verdict sub-line was chosen by result category only, so an
  approximate match to a part with a *documented* origin (TAIMAG → Taiwan,
  technical-inspection worksheet) said "its origin was never established".
  Now explains the actual reason (identity unconfirmed / OEM-only record /
  low confidence). Same fix in the web demo. Regression test added.
- **Added:** Settings → **UPDATE CATALOGUE NOW** with record count and last
  sync time; explains that updates come from the signed-in server.
- **Changed:** TEST CONNECTION now reads **CONNECTED** / **CONNECTION FAILED**
  followed by the details (Phase 2 brief wording).

## 1.1.0 (build 2) — 2026-10-04 — first Android APK (CI)

- **Android release APK builds in CI** (run #11): `com.dcov.field` 1.1.0 (2),
  minSdk 24, targetSdk 36, not debuggable, debug-key signed. Published as
  GitHub pre-release `android-v1.1.0-build2-run11`.
- **Fixed:** Android build failure on Flutter 3.47 (AGP 9 built-in-Kotlin vs
  plugins still applying kotlin-android). Flutter pinned to 3.41.9;
  `google_mlkit_text_recognition` capped `<0.17`.
- **Fixed:** universal APK lost when the per-ABI build reused the output dir.
- **Fixed:** APK secret scan false positive on Apache Tika's MIME table (now
  requires a real PEM body) and scan step not failing the job on a hit.
- CI: public annotations for build errors and APK facts, build-log artifact,
  pre-release publishing, docs-only pushes skip the build.
- Physical-device testing: **not performed** — `release/ANDROID_FIELD_TEST.md`.

## 1.1.0 (build 2) — 2026-10-03 — field-readiness pass

Every item below was found by running the code (or, for the Flutter app, by
reading it against the backend contract), then fixed, then re-tested. Backend
suite: 69 → **119 tests, all passing**.

### Origin / verdict correctness
- **Fixed:** `derive_is_chinese` turned an explicit "Unknown" country into `NO`
  → 16 unknown-origin records showed **GREEN** on the server (YELLOW offline).
  Now UNKNOWN; repair existing DBs with `python -m app.cli reclassify_unknown`.
- **Fixed:** 104 manufacturer-level ("OEM landscape") records gave GREEN from
  the OEM's home country. Now YELLOW `OEM NON-CHINESE - COMPONENT ORIGIN NOT
  DOCUMENTED`; Chinese OEMs stay RED, labelled as manufacturer-level.
- **Fixed:** approximate identifications (multi-glyph OCR fold, partial prefix,
  fuzzy) could give GREEN. Now YELLOW `IDENTITY UNCERTAIN - REQUIRES MANUAL
  REVIEW`; to a Chinese record, RED `PROBABLE … CONFIRM MARKING`.
- Added to every scan result: `origin_evidence`, `evidence_detail`,
  `review_required`, `policy_decision` (Python, Dart, JS identical).
- Added reel/bag label barcode parsing (ECIA / ANSI MH10.8.2: 1P part number
  looked up; 4L label country shown as a claim only).
- Added JS↔Python parity test over all 203 records × 8 methods × 3 scores.

### OCR (server)
- **Fixed:** Tesseract whitelist lost its space when parsed → multi-word lines
  ("CHN 302", lot codes) came back with confidence 0 and were discarded, so the
  country-of-origin check never saw the COO code.
- **Fixed:** crash `cannot unpack non-iterable numpy.int32` on any rotated photo
  (OpenCV 5 HoughLinesP shape). Deskew replaced by projection-profile skew
  detection; 90/180/270° retries.
- **Fixed:** physical lines rebuilt with spaces for the marking check.
- **Fixed:** two packages in one photo — one chip's CHN line was applied to the
  other chip's verdict. Multi-chip mode now returns one scan per package;
  single mode flags "more than one part number" and does not auto-select.
- Photos are stored as evidence and linked to the confirmed scan (`image_ref`,
  path-traversal-safe). `auto_lookup=false` OCR-only mode.

### Backend / deployment
- **Fixed:** production TrustedHost list hard-coded to localhost → every phone
  on the LAN got `400 Invalid host header`. Now `DCOV_TRUSTED_HOSTS`.
- New `scripts/run_lan_server.sh` / `.ps1`: binds 0.0.0.0, persists
  `DCOV_SECRET_KEY` (restarts no longer sign every device out), prints the URL
  to type into the phone.
- `/auth/refresh` and `/auth/pin` accept JSON bodies (query forms kept; they
  leak credentials into access logs). Warning logged when no secret key is set.
- **Fixed:** `smoke_test.sh` never wrote report files (two `-o` flags) and
  hard-coded `/tmp`.

### Flutter app
- **Fixed:** sessions were treated as signed-out 30 min after sign-in (no
  refresh), after which offline scans were **silently not queued**. Tokens are
  now refreshed; scans queue whenever signed in and are attributed to the
  operator who made them.
- **Fixed:** OCR photo upload sent `application/octet-stream` → server
  rejected it (415). Now `image/jpeg`.
- **Fixed:** photo flow recorded two server scans per photo.
- **Fixed:** "online" meant "has Wi-Fi". Now a `/health` probe every 30 s.
- **Fixed:** offline restart fell back to the bundled seed catalogue; the last
  server catalogue is now cached on the device.
- **Fixed:** one corrupt queued scan made the whole queue unreadable.
- **Fixed:** default server `127.0.0.1` (the phone itself). Now unset, with
  validation and TEST CONNECTION in Settings; login asks for it first.
- Added: ONLINE VERIFIED / OFFLINE — PENDING SYNCHRONISATION / LOCAL ONLY on
  every result; scan ID, operator, timestamp; evidence card (component,
  marking, barcode, manufacturer, origin, evidence, method, confidence,
  policy); server verdict shown when online; repeat-scan notice.
- Added: on-device OCR (Google ML Kit, bundled model, Android/iOS) with
  candidate selection; server OCR as second opinion.
- Added: camera-permission-denied handling for scanner and photo; multiple
  barcodes → chooser; more symbologies; Windows falls back to USB scanner/typing.
- Added: offline queue upload via `/sync/push` (batched, idempotent), SYNC NOW.
- Added: forced password change on first sign-in.
- mobile_scanner 6 → 7 (Apple Vision on iOS, no ML Kit pod conflict).
- Compact app bar for phone widths.

### Build / release
- `.github/workflows/build-apps.yml`: Android release APK (universal +
  per-ABI, checksum, manifest dump, secret scan), Windows release zip, iOS
  no-codesign compile.
- `tool/configure_platforms.py`: permissions, app ID, minSdk 24, signing from
  `key.properties`, R8 rules for ML Kit, icons, iOS plist/15.5 — tested
  against the current Flutter templates.
- `tool/check_apk.py`: secret scan + bundled-data check.
