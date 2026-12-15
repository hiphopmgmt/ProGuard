# Garage A/B — Jet Sport

The A/B map and paint preview share the Jet Sport geometry via models.mjs.
The original asset stays offline. Run `blender -b -P tools/garage/compile.py`
(Blender 4.3) to regenerate the simplified SVG input after asset changes.
Part mapping assumes this asset's dimensions and material names.
Single colors use a matching panel and graphite seat. Explicit overrides
and registered secondary colors take precedence. No database changes.
Verify with `node --test tests/garage*.test.mjs`. Revert the commit to restore the procedural mesh.
