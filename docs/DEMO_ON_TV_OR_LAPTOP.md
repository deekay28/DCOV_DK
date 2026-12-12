# Showing DCOV to an audience (TV, projector or laptop)

DCOV can be shown on any big screen. Pick the option that matches what is in
the room. All options below are free and need no account or app from a store
except where noted.

## Before you start (2 minutes)

1. In DCOV, turn on **Presentation mode**: Home → **Present** tile, or
   Settings → Appearance → Presentation mode. Text and buttons get 25% larger
   so the back row can read them. Tap it again to turn it off.
2. Turn on **Do Not Disturb** on the phone so personal notifications do not
   pop up on the big screen.
3. Optional: turn on auto-rotate and hold the phone sideways. On a wide screen
   DCOV switches to a side-menu layout that looks better on a TV.
4. Optional, for the audience to see your taps: Settings → About phone → tap
   *Build number* 7 times → Developer options → **Show taps**.

## Option A - Phone to Smart TV, wireless (easiest)

Works with most Smart TVs (Samsung, LG, Sony, Mi, OnePlus, any Android TV /
Google TV) and Chromecast or Fire TV sticks.

1. Phone and TV on the **same Wi-Fi** (not needed for Miracast TVs, but it helps).
2. On the phone, pull down Quick Settings and tap the mirroring tile. It has
   different names:
   - Samsung: **Smart View**
   - Pixel / stock Android: **Screen Cast** or **Cast**
   - Xiaomi / Redmi / POCO: **Cast**
   - OnePlus / Oppo / Realme / Vivo: **Screen Cast** / **Screen mirroring**
   - If no tile: install the free **Google Home** app → your TV/Chromecast → *Cast my screen*.
3. Pick the TV. Accept the prompt on the TV if it asks.
4. Open DCOV. Everything on the phone now appears on the TV.

If the TV is not listed: on the TV, open *Screen Mirroring* / *Miracast* /
*Screen Share* from its input or apps menu, then try again.

## Option B - Phone to TV or projector with a cable

Needs a **USB-C to HDMI adapter** (about Rs 800-1500) and a phone that supports
video over USB-C (Samsung Galaxy S series and most Fold/Flip/Tab, Pixel 8 and
newer, many flagship phones; most budget phones do **not**). Plug the adapter
into the phone and an HDMI cable into the TV or projector. If nothing appears
within a few seconds, the phone does not support it: use Option A or C.

## Option C - Phone shown on a laptop (then laptop to projector)

Best for a conference room where the projector is cabled to a laptop.

### C1. scrcpy - free, open source, very smooth (recommended)

Shows the phone on the laptop screen and lets you control it with the mouse
and keyboard. Nothing is installed on the phone, nothing goes to the internet.

1. On the laptop, download scrcpy from its official GitHub page
   (`github.com/Genymobile/scrcpy`, *Releases*, the Windows zip) and unzip it.
2. On the phone: Settings → About phone → tap *Build number* 7 times →
   Developer options → turn on **USB debugging**.
3. Connect the phone to the laptop with a USB cable, accept *Allow USB debugging*.
4. Double-click `scrcpy.exe`. The phone's screen opens in a window on the laptop.
5. Connect the laptop to the projector/TV (HDMI) and press **Windows + P →
   Duplicate**.

Turn USB debugging off again after the demo if your unit's policy requires it.

### C2. Windows "Wireless Display" (no cable)

1. Laptop: Settings → System → **Projecting to this PC**. If it says the
   feature is missing, click *Optional features* → add **Wireless Display**.
2. Set it to *Available everywhere* and launch *Connect*.
3. Phone: use the mirroring tile from Option A and pick the laptop.

Needs Wi-Fi on both; latency is higher than scrcpy.

## Option D - Run DCOV on the laptop itself

DCOV is also built for Windows by the same GitHub workflow.

1. On GitHub: **Actions → Build apps →** the latest successful run →
   *Artifacts* → **DCOV-Windows-release** (you must be signed in to GitHub).
2. Unzip and run `dcov_field.exe`. Windows may warn that the app is from an
   unknown publisher: *More info → Run anyway*.
3. Maximise the window and connect the laptop to the projector.

On a laptop, typing markings, the catalogue, history, insights, reports and
the online lookup all work, with the wide side-menu layout. **Camera scanning
and chip photographs are phone features**: use Option A or C to demo those.

There is also an offline browser demo of the matching engine in
`web_demo/index.html` (open it in Chrome or Edge, no install).

## A 5-minute demo script

1. **Home**: status, the catalogue chart (Chinese / non-Chinese / unknown), tools.
2. **Verify → Demo markings**: tap the *Chinese* one: red **CHINESE COMPONENT
   DETECTED** banner, evidence and the matching trace.
3. Tap *Non-Chinese* (green, "not a clearance") and *Unknown* (amber).
4. Tap *OCR misread*: the app still finds the right part despite wrong letters.
5. Tap *Not in catalogue*: the free origin lookup runs; show **SEARCH ON
   GOOGLE** for a manual check.
6. **Scan code** on a real label and **Photograph chip** on a real board.
7. **Insights** and **History**, then **Reports** to show the export.
