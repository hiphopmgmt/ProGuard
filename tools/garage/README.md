# Garage A/B — Jet Sport

The A/B map and paint preview share the Jet Sport geometry via models.mjs.
The original asset stays offline. Run `blender -b -P tools/garage/compile.py`
(Blender 4.3) to regenerate the simplified SVG input after asset changes.
Part mapping assumes this asset's dimensions and material names.
Single colors use a matching panel and graphite seat. Explicit overrides
and registered secondary colors take precedence. No database changes.
Verify with `node --test tests/garage*.test.mjs`. Revert the commit to restore the procedural mesh.

## Nautical garage — launch
Run `blender -b -P tools/garage/boat.py` to regenerate lancha.mjs.
Only occupied boat slots with type containing Lancha use the new mesh.
The hull follows hull_color. Preserve the existing boat footprint and other vessel types.
Revert this change to restore the generic mesh without a data migration.
