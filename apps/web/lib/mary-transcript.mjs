// Preserve every character; prefer natural boundaries for long messages.
export function transcriptParts(text) {
  const parts = [];
  while (text.length > 2000) {
    let end = text.lastIndexOf(" ", 1999) + 1;
    if (end < 1000) end = 2000;
    if (/[\uD800-\uDBFF]/.test(text[end - 1])) end--;
    parts.push(text.slice(0, end));
    text = text.slice(end);
  }
  if (text) parts.push(text);
  return parts;
}
