export function alignFixed(anchor: HTMLElement, panel: HTMLElement, width: number) {
  const limit = Math.min(width, window.innerWidth - 16)
  panel.style.position = "fixed"
  panel.style.right = "auto"
  panel.style.margin = "0"
  panel.style.top = "0px"
  panel.style.left = "0px"
  panel.style.width = limit + "px"
  panel.style.zIndex = "80"
  const origin = panel.getBoundingClientRect()
  const rect = anchor.getBoundingClientRect()
  let left = rect.left - origin.left
  let top = rect.bottom - origin.top + 6
  const height = panel.offsetHeight
  if (rect.left + limit > window.innerWidth - 8) left = window.innerWidth - 8 - limit - origin.left
  if (left + origin.left < 8) left = 8 - origin.left
  if (top + origin.top + height > window.innerHeight - 8) top = Math.max(8 - origin.top, rect.top - origin.top - height - 6)
  panel.style.top = top + "px"
  panel.style.left = left + "px"
}
