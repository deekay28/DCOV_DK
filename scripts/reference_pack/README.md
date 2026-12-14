# Built-in reference pack (makers' product photos)

`frontend_flutter/assets/data/reference_pack.{json,bin}` and `reference_thumbs.zip` hold
photo fingerprints of Chinese drone components, used by the photo check for look-alikes
on the phone (no network).

* **Source:** the makers' own product pages, collected Dec 2026: BetaFPV, RadioMaster,
  Holybro, Caddx / Walksnail, RunCam, Diatone (their stores' public `products.json`) and
  GEPRC (its store API). Up to 3 photos per product, about 14 products per maker and kind of part.
  Accessories, spare parts, cables, merchandise and bundles are left out.
* **Resold brands:** a product whose title names a non-Chinese brand on the watchlist
  (e.g. u-blox, Microhard) is dropped. A product whose title starts with another Chinese brand
  (e.g. "Gemfan ..." sold by BetaFPV) is filed under that brand.
* **What is stored:** one 1024-number fingerprint per photo (int8, with a scale per row), the
  same MobileNetV3-small embedder as the app, white-padded to a square, 224 x 224, values
  -1..1. Near-duplicate views (cosine > 0.97) are stored once. One 160 px thumbnail per
  product for the side-by-side view. About 2.4 MB in total.
* **How it is used:** only matches of 0.80 or more count, and a match is a *strong
  indication*, never proof. In tests, unrelated product photos scored up to 0.70 against the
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
python3 build_pack.py image_embedder.tflite <work dir> <out dir>
```
`build_pack.py` needs `ai-edge-litert`, `numpy` and `Pillow`.
