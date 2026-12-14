# Built-in reference pack (makers' product photos)

`frontend_flutter/assets/data/reference_pack.{json,bin}` and `reference_thumbs.zip` hold
photo fingerprints of Chinese drone components, used by the photo check for look-alikes
on the phone (no network).

* **Source:** the makers' own product pages, collected Dec 2026: BetaFPV, RadioMaster,
  Holybro, Caddx / Walksnail, RunCam, Diatone (their stores' public `products.json`) and
  GEPRC (its store API). Added the same month: SIYI, Skydroid (its site's product API),
  Hobbywing, T-Motor, iFlight, SpeedyBee, Foxeer and FlySky (their product pages, `crawl.py`).
  Up to 3 photos per product, about 14 products per maker and kind of part (24 for SIYI,
  Skydroid, Hobbywing and T-Motor). For page-crawled makers the photos most like a studio
  shot (plain border, object in the middle) are kept, and a photo used for more than one
  product (a shared banner) is dropped. 724 products, 1,822 photos, about 4 MB.
  Accessories, spare parts, cables, merchandise and bundles are left out.
* **Resold brands:** a product whose title names a non-Chinese brand on the watchlist
  (e.g. u-blox, Microhard) is dropped. A product whose title starts with another Chinese brand
  (e.g. "Gemfan ..." sold by BetaFPV) is filed under that brand.
* **What is stored:** one 1024-number fingerprint per photo (int8, with a scale per row), the
  same MobileNetV3-small embedder as the app, white-padded to a square, 224 x 224, values
  -1..1. Near-duplicate views (cosine > 0.97) are stored once. One 160 px thumbnail per
  product for the side-by-side view. 
* **How it is used:** matches of 0.80 or more count, and so does a match of 0.72 or more that
  is at least 0.12 above the best product of every other maker (it clearly stands out: the
  unit's B12 remote scored 0.78 against Skydroid G12-H and 0.58 against anything else). A match is
  a *strong indication*, never proof. In tests, unrelated product photos scored up to 0.70 against the
  pack, so the app needs a second, different kind of signal (image search, label text,
  the inspector's decision) before it shows red.

The photos belong to their makers. The pack is for internal screening only; do not publish
the app or the pack publicly.

## Rebuilding

```
# 1. download each store's products.json pages into raw/<host>.<page>.json (and GEPRC's
#    wp-json/wc/store/v1/products pages into raw/geprc.<page>.json), then:
python3 select_products.py sel.json          # choose components and their photo URLs
#    download the photos to img/<n>_<view>.jpg, filter resold brands into sel3.json
python3 crawl.py siyi hobbywing tmotor foxeer iflight speedybee flysky   # raw2/cand_<site>.json
#    Skydroid: save https://www.skydroid.xin/api/system/home/getProductCategoryAndInfoList
#    as raw2/sky_getProductCategoryAndInfoList.json
python3 select_new.py && python3 fetch_pick.py   # sel_new.json + img2/ (copy into img/)
#    merge sel3.json and the new rows that kept a photo into sel_all.json
python3 build_pack.py image_embedder.tflite <work dir> <out dir>
```
`build_pack.py` needs `ai-edge-litert`, `numpy` and `Pillow`.
