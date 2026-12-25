// The island in the demo behaves like the app: it opens on hover, closes when the pointer
// leaves, and shows alerts in between. Without JavaScript it simply stays open.
const $ = id => document.getElementById(id);
const island = $('island'), hit = $('hit'), dash = $('dash');
const calm = matchMedia('(prefers-reduced-motion: reduce)').matches;

let closing, alertEnd;
function show(state) {
  clearTimeout(closing);
  clearTimeout(alertEnd);
  island.dataset.state = state;
  hit.setAttribute('aria-expanded', state === 'open');
  dash.inert = state !== 'open';
}

const alerts = {
  claude: ['hand', 'Claude needs you', 'Fix the login page'],
  power: ['bolt', 'Charger connected', 'Battery at 64%'],
  buds: ['buds', 'Earbuds', 'Connected, L 90% and R 85%'],
};
function drop(name, then = 'closed') {
  const [icon, title, text] = alerts[name];
  $('a-icon').className = `a-icon ${icon}`;
  $('a-title').textContent = title;
  $('a-text').textContent = text;
  show('alert');
  alertEnd = setTimeout(() => show(then), 3200);
}

// Opening scene: one alert, then the dashboard. Any use of the demo ends it.
let touched = false;
if (!calm) {
  show('closed');
  setTimeout(() => { if (!touched) drop('claude', 'open'); }, 900);
}

island.addEventListener('pointerenter', event => {
  if (event.pointerType !== 'mouse') return;
  touched = true;
  show('open');
});
island.addEventListener('pointerleave', event => {
  if (event.pointerType !== 'mouse' || island.contains(document.activeElement) && document.activeElement.id === 'note') return;
  closing = setTimeout(() => show('closed'), 300);
});
let openedByMouse = 0;
island.addEventListener('pointerenter', event => { if (event.pointerType === 'mouse') openedByMouse = Date.now(); });
hit.addEventListener('click', () => {
  touched = true;
  // A click that lands just as hovering opened it must not close it again.
  if (Date.now() - openedByMouse < 500) return;
  show(island.dataset.state === 'open' ? 'closed' : 'open');
});
island.addEventListener('keydown', event => {
  if (event.key !== 'Escape') return;
  show('closed');
  hit.focus();
});

document.querySelectorAll('[name=kind]').forEach(input => input.addEventListener('change', () => {
  touched = true;
  $('screen').dataset.kind = input.value;
  show('open');
}));
document.querySelectorAll('[data-alert]').forEach(button => button.addEventListener('click', () => {
  touched = true;
  drop(button.dataset.alert);
}));

// Music and focus timer
const time = s => `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`;
const length = 228;
let position = 72, playing = true, focusLeft = 1500, focusing = false;
function draw() {
  $('bar').style.width = `${position / length * 100}%`;
  $('now').textContent = time(position);
  $('left').textContent = time(focusLeft);
  $('ring').style.setProperty('--p', (1500 - focusLeft) / 15);
  $('clock').textContent = new Date().toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' });
}
setInterval(() => {
  if (playing) position = (position + 1) % length;
  if (focusing && focusLeft > 0) focusLeft -= 1;
  draw();
}, 1000);
draw();
$('play').addEventListener('click', () => {
  playing = !playing;
  $('play').classList.toggle('paused', !playing);
  $('play').setAttribute('aria-label', playing ? 'Pause' : 'Play');
});
$('focus').addEventListener('click', () => {
  focusing = !focusing;
  $('focus').textContent = focusing ? 'Pause' : 'Start';
});

$('tuck').addEventListener('click', () => {
  const tucked = $('strip').dataset.tucked !== 'true';
  $('strip').dataset.tucked = tucked;
  $('tuck').setAttribute('aria-pressed', tucked);
  $('tuck').textContent = tucked ? 'Bring them back' : 'Tuck them away';
});

// The Homebrew command: copy it, or select it where copying is not allowed.
document.getElementById('copy')?.addEventListener('click', async ({ currentTarget: button }) => {
  const code = document.getElementById('brew');
  try {
    await navigator.clipboard.writeText(code.textContent);
    button.textContent = 'Copied';
  } catch {
    getSelection().selectAllChildren(code);
    button.textContent = 'Press ⌘C';
  }
  setTimeout(() => { button.textContent = 'Copy'; }, 2000);
});
