# Garage A/B — Jet Sport

The A/B map and paint preview share the Jet Sport geometry via models.mjs.
The original asset stays offline. Run `blender -b -P tools/garage/compile.py`
(Blender 4.3) to regenerate the simplified SVG input after asset changes.
Part mapping assumes this asset's dimensions and material names.
Single colors use a matching panel and graphite seat. Explicit overrides
and registered secondary colors take precedence. No database changes.
Verify with `node --test tests/garage*.test.mjs`. Revert the commit to restore the procedural mesh.

## Nautical garage — launch

Rebuild the three bundled views from the original dayboat geometry with Blender 4.3 and ImageMagick (WebP support) from the repository root.

```sh
blender -b -P tools/garage/dayboat.py
bash tools/garage/pack-dayboat.sh
node --test tests/garage*.test.mjs
```

Both commands use /tmp/dayboat by default. Set OUT to change the intermediate directory. Each WebP stacks three equal-height layers for fixed lighting and the contributions of the upper and lower paint. Keep the map aspect ratio at 640 × 248 in sync with models.mjs. The map caches up to 32 color combinations. The vessel drawer loads its angles independently.

Only occupied boat spaces with type containing Lancha use this artwork. The earlier boat.py generator is no longer used by this renderer. Revert the change to restore the previous mesh. No data migration is needed.
