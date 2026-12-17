import { jetPicture } from './models.mjs';

const cache = new Map();

export function peekJetBitmap(key) {
  return cache.get(key) || '';
}

export function jetBitmap(paint) {
  const picture = jetPicture(paint);
  const cached = cache.get(picture.key);
  if (cached) return cached;
  if (typeof document === 'undefined') return '';
  const canvas = document.createElement('canvas');
  try {
    const ratio = window.innerWidth < 768 ? 1 : 2;
    canvas.width = Math.max(1, Math.round(picture.width * ratio));
    canvas.height = Math.max(1, Math.round(picture.height * ratio));
    const context = canvas.getContext('2d');
    if (!context) throw Error('Canvas unavailable');
    context.scale(ratio, ratio);
    for (const path of picture.paths) {
      const shape = new Path2D(path.d);
      context.globalAlpha = path.opacity;
      context.fillStyle = path.fill;
      context.fill(shape);
    }
    const url = canvas.toDataURL('image/png');
    if (!url.startsWith('data:image/png')) throw Error('Canvas allocation failed');
    cache.set(picture.key, url);
  } catch {
    // A failed canvas allocation must not interrupt the remaining bays.
    const paths = picture.paths
      .map((p) => `<path d="${p.d}" fill="${p.fill}" opacity="${p.opacity}"/>`)
      .join('');
    cache.set(
      picture.key,
      'data:image/svg+xml;charset=utf-8,' +
        encodeURIComponent(
          `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${picture.width} ${picture.height}">${paths}</svg>`,
        ),
    );
  } finally {
    canvas.width = canvas.height = 0;
  }
  const url = cache.get(picture.key);
  return url;
}
