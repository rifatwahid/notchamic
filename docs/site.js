const $ = id => document.getElementById(id);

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
