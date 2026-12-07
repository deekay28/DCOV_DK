# DCOV online lookup (parts not in the catalogue)

Available from app version **1.3.0**. Needs an internet connection.

When a marking, barcode or photo does **not** match the catalogue, DCOV can
research it on the web and report who actually makes it and where. If any
online source links the item to China, the app shows a flashing red
**CHINESE ORIGIN COMPONENT FOUND** banner and vibrates.

## What it checks

- Identifies the item: exact manufacturer part number (lot/date and top-mark
  codes are resolved), or - from a photo - the module, motor, camera, PCB, and
  every legible chip on it.
- Searches datasheets, manufacturer pages and authorised distributors
  (Mouser, Digi-Key, Arrow, Farnell, LCSC …), including their
  "country of origin" fields.
- **Traces the real maker.** A part sold under a non-Chinese brand, or by a
  seller/distributor outside China, is still reported as Chinese origin when
  it is made or assembled in the PRC (incl. Hong Kong / Macau), made by a
  PRC-headquartered company or its subsidiary, or is a rebrand / OEM /
  white-label of such a product. Taiwan is not treated as the PRC.

The research is done by Claude (model `claude-opus-5-5`) with Anthropic's
server-side web search and web fetch tools. The marking text or the photo is
sent to Anthropic for this. Do not use online lookup for items whose markings
or photos must not leave the site.

## Verdicts (decided by the app, not by the model)

| Online finding | Banner | Headline |
|---|---|---|
| Any item linked to China (confidence ≥ 60 %) | **RED, flashing** | CHINESE ORIGIN COMPONENT FOUND |
| Any item linked to China (confidence < 60 %) | **RED, flashing** | POSSIBLE CHINESE ORIGIN COMPONENT - CONFIRM |
| Every item documented non-Chinese | YELLOW | NO CHINESE ORIGIN FOUND ONLINE - NOT A CLEARANCE |
| Identified, origin unclear | YELLOW | ORIGIN NOT FOUND ONLINE - REQUIRES MANUAL REVIEW |
| Nothing identified | GREY | NOT IDENTIFIED ONLINE - REQUIRES MANUAL REVIEW |

Online results never give GREEN and never change the catalogue: they are
screening evidence. If the reported country names China but the model's flag
said otherwise, the app treats it as Chinese (a missed Chinese part is the
expensive mistake). Each finding lists its sources.

## Using it

- **Typed / scanned marking not found** → the search starts automatically
  (turn off under Settings → Online lookup). It is also offered as
  **SEARCH ONLINE** on "not found" and "origin not found" results.
- **Photo of a chip not found** → the photo itself is searched online.
- **Photo of a module / PCB / part without a readable marking** → in the photo
  sheet choose **IDENTIFY ONLINE FROM PHOTO**. Each identified component is
  listed with its own origin; one Chinese part makes the whole result red.
- A Chinese-origin finding is also added to the notification centre.

## Setting it up

Either route works; the server route is preferred.

**1. Through the DCOV server (key stays on the server, every lookup is
written to the audit log).** Set the API key in the server environment and
restart:

```bash
export DCOV_ANTHROPIC_API_KEY=sk-ant-...      # or put it in deploy/.env
# optional tuning
export DCOV_ONLINE_LOOKUP_EFFORT=high          # low | medium | high | xhigh | max
export DCOV_ONLINE_LOOKUP_MAX_SEARCHES=8
```

Signed-in phones use it automatically. Endpoints:
`GET /api/v1/online/status`, `POST /api/v1/online/lookup`
(`{"marking": "...", "other_lines": "..."}`), `POST /api/v1/online/lookup-image`
(multipart `image`, optional `hint`). Inspectors, database managers and
administrators may run lookups; viewers may not.

**2. Directly from the phone (no server).** An administrator opens
Settings → Online lookup and saves an API key. It is kept in the phone's
secure storage. Used whenever no signed-in server offers online lookup.

Get a key from the Claude Console (console.anthropic.com → API keys). Each
lookup is billed to that account (web searches plus tokens; a photo of a busy
PCB costs more than a single marking).
