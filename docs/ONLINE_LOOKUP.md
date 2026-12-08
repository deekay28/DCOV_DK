# DCOV free origin lookup (parts not in the catalogue)

Available from app version **1.3.0**. **Free:** no account, no API key, no
subscription, no paid service. **Private:** photos never leave the phone; only
the marking text is searched online, and only when web search is on.

When a marking, barcode or photo does **not** match the catalogue, the app
looks up who makes the part and where that company is based. If anything
links the part to China it shows a flashing red **CHINESE ORIGIN COMPONENT
FOUND** banner and vibrates.

## How it works

1. **Offline maker table - always, no network.** `assets/data/maker_origin.json`
   on the phone lists 167 component makers and drone brands with their country,
   and 264 part-number prefixes that identify the maker (GD32… → GigaDevice,
   China; CH340… → WCH, China; ESP32… → Espressif, China; STM32… →
   STMicroelectronics; W25Q… → Winbond, Taiwan …). Built by
   `scripts/build_maker_kb.py` from a curated list plus
   `data/source/oem_landscape.tsv`; edit and re-run to add makers.
2. **Keyless web search - needs internet.** The marking text is searched on
   DuckDuckGo (public HTML search, no account). Results that mention the exact
   marking are scanned for:
   - Chinese makers/brands from the table - this catches parts **listed by a
     non-Chinese seller or under another brand** when the listings name the
     Chinese maker;
   - explicit statements: "Made in China", "Country of origin: CN", "COO: China";
   - a "Manufacturer: X" the table does not know → X's country is looked up on
     **Wikidata** (Wikipedia's free open database).

Nothing else is sent anywhere. No data goes to the developers or to any paid API.

## Photos of boards and modules

In the photo sheet, **CHECK ALL MARKINGS IN PHOTO** checks every chip marking
the on-device OCR read (Google ML Kit, runs on the phone) against the catalogue
and then the free lookup. One Chinese marking turns the whole photo red. The
photo itself stays on the phone. Parts with no readable marking cannot be
identified this way - type the brand/model or use **SEARCH IN BROWSER**.

## Verdicts

| Finding | Banner | Headline |
|---|---|---|
| Chinese maker by part-number prefix, or named in ≥ 2 listings | **RED, flashing** | CHINESE ORIGIN COMPONENT FOUND |
| Chinese maker in 1 listing, or 1 listing saying "Made in China" | **RED, flashing** | POSSIBLE CHINESE ORIGIN COMPONENT - CONFIRM |
| Only non-Chinese maker found | YELLOW | NO CHINESE LINK FOUND - NOT A CLEARANCE |
| Maker suggested, country unknown | YELLOW | ORIGIN NOT FOUND - REQUIRES MANUAL REVIEW |
| Nothing found | GREY | NOT IDENTIFIED - REQUIRES MANUAL REVIEW |

Never GREEN: a non-Chinese maker can still manufacture in China. Results never
change the catalogue. Taiwan is not treated as China.

## Limits (be aware)

- Keyword matching, not research: it finds what listings and the maker table
  say. A rebrand whose listings never name the real maker will not be caught.
  Check every GREY/YELLOW result.
- DuckDuckGo can occasionally refuse automated requests; the app then shows
  the offline result and a note. **SEARCH IN BROWSER** opens the same search
  (DuckDuckGo) in the phone's browser; **SEARCH ON GOOGLE** opens it on Google.
  Both only open a browser page: the app never calls Google, so no key and no cost.
- Settings → Origin lookup → turn off automatic web search to keep every
  lookup fully offline.
