import {jetPicture} from './models.mjs';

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
  const ratio = 2;
  canvas.width = Math.max(1, Math.round(picture.width * ratio));
  canvas.height = Math.max(1, Math.round(picture.height * ratio));
  const context = canvas.getContext('2d');
  if (!context) return '';
  context.scale(ratio, ratio);
  for (const path of picture.paths) {
    const shape = new Path2D(path.d);
    context.globalAlpha = path.opacity;
    context.fillStyle = path.fill;
    context.fill(shape);
  }
  const url = canvas.toDataURL('image/png');
  cache.set(picture.key, url);
  return url;
}
