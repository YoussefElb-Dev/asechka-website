// The old Friday countdown has no markup on the dashboard. Never make
// navigation or motion controls depend on that optional, time-based block.
const dialog = document.getElementById('letter-dialog');
let letterOpener;
document.querySelectorAll('[data-open-letter]').forEach(button => button.addEventListener('click', () => {
  if (!dialog || dialog.open) return;
  letterOpener = button;
  dialog.showModal();
  document.body.classList.add('letter-open');
}));
document.getElementById('close-letter')?.addEventListener('click', () => dialog.close());
dialog?.addEventListener('click', event => {
  const bounds = dialog.getBoundingClientRect();
  if (event.clientX < bounds.left || event.clientX > bounds.right || event.clientY < bounds.top || event.clientY > bounds.bottom) dialog.close();
});
dialog?.addEventListener('close', () => {
  document.body.classList.remove('letter-open');
  letterOpener?.focus({ preventScroll: true });
});

document.querySelectorAll('.feeling-card').forEach(card => card.addEventListener('click', () => {
  const opened = card.getAttribute('aria-expanded') === 'true';
  card.setAttribute('aria-expanded', String(!opened));
  card.querySelector('.card-reveal').hidden = opened;
  card.querySelector('.card-teaser').hidden = !opened;
  card.querySelector('.card-prompt').innerHTML = opened ? 'tap for a little more <span>↗</span>' : 'keep this little feeling <span>♡</span>';
}));

const reducedMotion = window.matchMedia('(prefers-reduced-motion: reduce)');
const motionButton = document.getElementById('motion-toggle');
let motionPaused = reducedMotion.matches;
function applyMotion() {
  document.body.classList.toggle('motion-paused', motionPaused);
  if (!motionButton) return;
  motionButton.setAttribute('aria-pressed', String(motionPaused));
  motionButton.innerHTML = motionPaused ? 'Resume the magic <span>▷</span>' : 'Pause the magic <span>Ⅱ</span>';
}
applyMotion();
motionButton?.addEventListener('click', () => { motionPaused = !motionPaused; applyMotion(); });
reducedMotion.addEventListener('change', event => { motionPaused = event.matches; applyMotion(); });
