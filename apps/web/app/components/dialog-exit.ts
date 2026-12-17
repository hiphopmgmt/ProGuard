export function exitDialog(dialog: HTMLDialogElement | null, close: () => void) {
  if (!dialog || !matchMedia('(max-width:800px) and (prefers-reduced-motion:no-preference)').matches)
    return close();
  if (dialog.dataset.exiting) return;
  dialog.dataset.exiting = 'true';
  dialog.inert = true;
  const finish = () => {
    if (dialog.isConnected && dialog.open) close();
  };
  const animation = dialog
    .getAnimations()
    .find((a) => a instanceof CSSAnimation && a.animationName === 'pg-leave');
  if (animation) void animation.finished.then(finish, finish);
  else finish();
}
