// A small Mac to try Notchamic on. It first asks which kind of screen the visitor has.
// Without JavaScript the dashboard is simply shown open.
(() => {
  const $ = id => document.getElementById(id), all = (q, root = document) => [...root.querySelectorAll(q)];
  const desk = $('desk'), hub = $('hub'), cut = $('cut'), pages = $('pages'), ghost = $('ghost'), coach = $('coach');
  const calm = matchMedia('(prefers-reduced-motion: reduce)').matches;
  const touch = matchMedia('(hover: none)').matches;
  desk.classList.toggle('touch', touch);
  let page = 'home', closing, alertEnd, played = false;

  // MARK: opening and closing

  const narrow = () => desk.clientWidth <= 640;
  function resize() {
    const row = pages.querySelector(`[data-page=${page}]`);
    const cards = [...row.children].filter(card => !card.hidden);
    const sum = cards.reduce((w, card) => w + Number(card.style.getPropertyValue('--w')), 0) + (cards.length - 1) * 10 + 36;
    hub.style.setProperty('--hub', `${Math.max(644, sum)}px`);
    if (narrow()) hub.style.setProperty('--hub-h', `${pages.offsetTop + row.offsetHeight + 16}px`);
    else hub.style.removeProperty('--hub-h');
  }
  function show(state) {
    clearTimeout(closing);
    clearTimeout(alertEnd);
    hub.dataset.state = state;
    cut.setAttribute('aria-expanded', state === 'open');
    pages.inert = state !== 'open';
    hub.querySelector('.tabs').inert = state !== 'open';
    if (state === 'open') { resize(); done('open'); guide(null); }
  }
  function go(name) {
    if (name !== page) done(name === 'home' ? null : 'page');
    page = name;
    all('.page-row', pages).forEach(row => { row.hidden = row.dataset.page !== name; });
    all('[role=tab]', hub).forEach(tab => {
      const on = tab.dataset.page === name;
      tab.setAttribute('aria-selected', on);
      tab.tabIndex = on ? 0 : -1;
    });
    resize();
  }
  const typing = () => document.activeElement === $('note');

  let hoveredAt = 0;
  [cut, hub].forEach(part => {
    part.addEventListener('pointerenter', event => {
      if (event.pointerType !== 'mouse' || drag) return;
      clearTimeout(closing);
      if (hub.dataset.state !== 'open') { hoveredAt = Date.now(); show('open'); }
    });
    part.addEventListener('pointerleave', event => {
      if (event.pointerType !== 'mouse' || typing()) return;
      closing = setTimeout(() => show('closed'), 320);
    });
  });
  cut.addEventListener('click', () => {
    // A click that lands just as hovering opened it must not close it again.
    if (Date.now() - hoveredAt < 600) return;
    show(hub.dataset.state === 'open' ? 'closed' : 'open');
  });
  desk.addEventListener('pointerdown', event => {
    if (!event.target.closest('.hub, .cut, .file, .dock, .ask') && hub.dataset.state === 'open') show('closed');
  });
  desk.addEventListener('keydown', event => {
    if (event.key === 'Escape' && hub.dataset.state === 'open') { show('closed'); cut.focus(); }
    const tab = event.target.closest('[role=tab]');
    if (tab && (event.key === 'ArrowRight' || event.key === 'ArrowLeft')) {
      const tabs = all('[role=tab]', hub), next = tabs[(tabs.indexOf(tab) + (event.key === 'ArrowRight' ? 1 : tabs.length - 1)) % tabs.length];
      go(next.dataset.page);
      next.focus();
    }
  });
  all('[role=tab]', hub).forEach(tab => tab.addEventListener('click', () => go(tab.dataset.page)));
  addEventListener('resize', resize);

  // MARK: the question, and showing the way

  function ask() {
    show('closed');
    guide(null);
    $('todo').hidden = true;
    tray.length = 0;
    all('.file').forEach(file => { file.hidden = false; });
    drawTray();
    $('ask').inert = false;
    [cut, $('dock'), $('desk-files')].forEach(part => { part.inert = true; });
    desk.dataset.step = 'ask';
    invite();
  }
  function start(kind, byKeyboard) {
    desk.dataset.kind = kind;
    desk.dataset.step = 'play';
    $('ask').inert = true;
    [cut, $('dock'), $('desk-files')].forEach(part => { part.inert = false; });
    $('todo').hidden = false;
    played = true;
    stopGhost();
    go('home');
    const thing = { island: 'the island', notch: 'the notch', none: 'the top edge' }[kind];
    setTimeout(() => guide(touch ? `Tap ${thing}` : `Rest your pointer on ${thing}`), calm ? 0 : 700);
    if (byKeyboard) cut.focus();
  }
  all('.picks button').forEach(button => button.addEventListener('click', event => start(button.dataset.kind, event.detail === 0)));

  let ghostRun = 0;
  function stopGhost() { ghostRun += 1; ghost.getAnimations().forEach(a => a.cancel()); all('.picks .hint').forEach(b => b.classList.remove('hint')); }
  const spot = element => {
    const a = element.getBoundingClientRect(), b = desk.getBoundingClientRect();
    return [a.left - b.left + a.width / 2, a.top - b.top + Math.min(a.height * .62, a.height - 6)];
  };
  const move = ([x0, y0], [x1, y1], time) => ghost.animate(
    [{ translate: `${x0}px ${y0}px`, opacity: 1 }, { translate: `${x1}px ${y1}px`, opacity: 1 }],
    { duration: time, easing: 'cubic-bezier(.45,0,.2,1)', fill: 'forwards' }
  ).finished;
  const wait = time => new Promise(done => setTimeout(done, time));

  // While the question waits, a pointer goes back and forth between the two answers.
  async function invite() {
    stopGhost();
    if (calm) return;
    const run = ghostRun, picks = all('.picks button').slice(0, 2);
    let from = [desk.clientWidth * .82, desk.clientHeight * .9];
    try {
      await wait(500);
      for (let i = 0; run === ghostRun; i += 1) {
        const pick = picks[i % 2], to = spot(pick);
        await move(from, to, 1100);
        if (run !== ghostRun) return;
        pick.classList.add('hint');
        await wait(1100);
        pick.classList.remove('hint');
        from = to;
      }
    } catch { /* cancelled */ }
  }
  // Then it shows where to go, until the visitor opens the hub.
  async function guide(text) {
    stopGhost();
    coach.hidden = !text || hub.dataset.state === 'open';
    if (coach.hidden) return;
    coach.textContent = text;
    if (calm) return;
    const run = ghostRun;
    try {
      while (run === ghostRun) {
        await move([desk.clientWidth * .62, desk.clientHeight * .6], spot(cut), 1200);
        await wait(1300);
        if (run === ghostRun) await ghost.animate([{ opacity: 1 }, { opacity: 0 }], { duration: 250, fill: 'forwards' }).finished;
        await wait(500);
      }
    } catch { /* cancelled */ }
  }
  // The visitor's own pointer takes over.
  desk.addEventListener('pointermove', event => { if (event.pointerType === 'mouse') stopGhost(); });

  // MARK: things to try

  function done(what) {
    if (!what || !played) return;
    all('[data-todo]').find(item => item.dataset.todo === what)?.classList.add('done');
  }
  const point = elements => elements.forEach(element => {
    element.classList.remove('point');
    void element.offsetWidth;
    element.classList.add('point');
  });
  all('[data-todo]').forEach(item => item.addEventListener('click', () => {
    const what = item.dataset.todo;
    if (what === 'open') return show('open');
    if (what === 'page') { show('open'); return point(all('[role=tab]', hub).slice(1)); }
    if (what === 'focus') { show('open'); go('home'); return point([$('c-start').hidden ? $('c-timer') : $('start-focus')]); }
    show('closed');
    return point(what === 'file' ? all('.file') : all('[data-dock=claude], [data-dock=power], [data-dock=buds]'));
  }));

  // MARK: alerts

  const alerts = {
    claude: ['hand', 'Claude needs you', 'Fix the login page'],
    power: ['bolt', 'Charger connected', 'Battery at 64%'],
    buds: ['buds', 'Earbuds', 'Connected, L 90% and R 85%'],
  };
  function drop(name) {
    const [icon, title, text] = alerts[name];
    $('a-icon').className = `a-icon ${icon}`;
    $('a-title').textContent = title;
    $('a-text').textContent = text;
    guide(null);
    show('alert');
    done('alert');
    $('win').classList.toggle('asks', name === 'claude');
    $('win-state').textContent = name === 'claude' ? 'Waiting for your answer' : 'Working…';
    alertEnd = setTimeout(() => show('closed'), 3400);
  }
  all('[data-dock]').forEach(app => app.addEventListener('click', () => {
    const what = app.dataset.dock;
    if (what === 'mac') return ask();
    if (what !== 'music') return drop(what);
    show('open');
    go('home');
    return playing || togglePlay();
  }));

  // MARK: files

  const tray = [];
  let drag = null;
  function drawTray() {
    const box = $('tray');
    box.classList.toggle('has', tray.length > 0);
    box.replaceChildren(...(tray.length ? tray.map(name => {
      const item = document.createElement('div'), icon = document.createElement('i');
      icon.className = `page ${name.endsWith('png') ? 'png' : 'pdf'}`;
      item.append(icon, name);
      return item;
    }) : ['Drag a file from the desktop onto the notch']));
  }
  function keep(button) {
    tray.push(button.dataset.file);
    button.hidden = true;
    drawTray();
    show('open');
    go('tray');
    done('file');
  }
  const over = (event, slack) => {
    const box = (hub.dataset.state === 'open' ? hub : cut).getBoundingClientRect();
    return event.clientX > box.left - slack && event.clientX < box.right + slack && event.clientY > box.top - slack && event.clientY < box.bottom + slack;
  };
  all('.file').forEach(file => {
    file.addEventListener('pointerdown', event => {
      drag = { x: event.clientX, y: event.clientY, moved: false };
      file.setPointerCapture(event.pointerId);
    });
    file.addEventListener('pointermove', event => {
      if (!drag) return;
      const x = event.clientX - drag.x, y = event.clientY - drag.y;
      if (!drag.moved && Math.hypot(x, y) < 5) return;
      drag.moved = true;
      file.classList.add('drag');
      $('desk-files').style.zIndex = 30;
      file.style.transform = `translate(${x}px, ${y}px)`;
      if (hub.dataset.state !== 'open' && over(event, 60)) { show('open'); go('tray'); }
      $('tray').classList.toggle('over', hub.dataset.state === 'open' && over(event, 0));
    });
    const end = event => {
      if (!drag) return;
      const dropped = drag.moved && event.type === 'pointerup' && hub.dataset.state === 'open' && over(event, 0);
      drag.ended = drag.moved;
      file.classList.remove('drag');
      file.style.transform = '';
      $('desk-files').style.zIndex = '';
      $('tray').classList.remove('over');
      const moved = drag.moved;
      drag = null;
      if (dropped) keep(file);
      else if (moved && hub.dataset.state === 'open') closing = setTimeout(() => show('closed'), 500);
    };
    file.addEventListener('pointerup', end);
    file.addEventListener('pointercancel', end);
    // Keyboards cannot drag.
    file.addEventListener('click', event => { if (event.detail === 0) keep(file); });
  });
  drawTray();

  // MARK: clipboard

  const clips = [['https://rifatwahid.github.io/notchamic', '1 min'], ['Meet at the station, 18:15', '4 min'], ['Thanks, that works for me!', '16 min'], ['npm run build', '31 min']];
  function drawClips(copied = -1) {
    $('clips').replaceChildren(...clips.slice(0, 4).map(([text, age], i) => {
      const button = document.createElement('button'), label = document.createElement('span'), small = document.createElement('small');
      button.type = 'button';
      button.className = `line-btn${i === copied ? ' done' : ''}`;
      label.textContent = text;
      small.textContent = i === copied ? 'Copied' : age;
      button.append(label, small);
      button.addEventListener('click', () => { drawClips(i); $('clips').children[i].focus({ preventScroll: true }); });
      return button;
    }));
  }
  drawClips();

  // MARK: note, timer, music

  let playing = true, position = 72, left = 1500, running = false;
  const time = s => `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`;
  function cards() {
    const timer = running || left < 1500, note = !$('c-note').hidden;
    $('c-timer').hidden = !timer;
    $('start-focus').hidden = timer;
    $('new-note').hidden = note;
    $('c-start').hidden = timer && note;
    $('t-toggle').textContent = running ? 'Pause' : 'Start';
    resize();
  }
  $('new-note').addEventListener('click', () => { $('c-note').hidden = false; cards(); $('note').focus({ preventScroll: true }); });
  $('note').addEventListener('blur', () => { if (!$('note').value.trim()) { $('c-note').hidden = true; cards(); } });
  $('start-focus').addEventListener('click', () => { running = true; cards(); done('focus'); $('t-toggle').focus({ preventScroll: true }); });
  $('t-toggle').addEventListener('click', () => { running = !running; cards(); });
  $('t-reset').addEventListener('click', () => { running = false; left = 1500; cards(); draw(); });
  function togglePlay() {
    playing = !playing;
    $('play').classList.toggle('paused', !playing);
    $('play').setAttribute('aria-label', playing ? 'Pause' : 'Play');
  }
  $('play').addEventListener('click', togglePlay);

  // MARK: tools

  all('[data-act]').forEach(button => button.addEventListener('click', () => {
    const say = text => { $('act-title').textContent = text; setTimeout(() => { $('act-title').textContent = 'Quick actions'; }, 1800); };
    const act = button.dataset.act;
    if (button.hasAttribute('aria-pressed')) {
      const on = button.getAttribute('aria-pressed') !== 'true';
      button.setAttribute('aria-pressed', on);
      if (act === 'dark') desk.classList.toggle('night', on);
    } else if (act === 'shot') {
      if (!calm) $('flash').animate([{ opacity: .85 }, { opacity: 0 }], 420);
      say('Screenshot copied');
    } else {
      clips.unshift(act === 'color' ? ['#7C5CFF', 'now'] : ['Fix the login page', 'now']);
      drawClips();
      say(act === 'color' ? '#7C5CFF copied' : 'Text copied');
    }
  }));
  const zones = [['New York', 'America/New_York'], ['London', 'Europe/London'], ['Dhaka', 'Asia/Dhaka']];
  const clock = zone => new Date().toLocaleTimeString([], { hour: 'numeric', minute: '2-digit', timeZone: zone });

  function draw() {
    $('song-bar').style.width = `${position / 228 * 100}%`;
    $('now').textContent = time(position);
    $('left').textContent = time(left);
    $('ring').style.setProperty('--p', (1500 - left) / 15);
    $('clock').textContent = $('t-now').textContent = clock();
    $('zones').replaceChildren(...zones.map(([city, zone]) => {
      const row = document.createElement('div');
      row.className = 'r';
      row.append(city, Object.assign(document.createElement('span'), { textContent: clock(zone) }));
      return row;
    }));
  }
  setInterval(() => {
    if (playing) position = (position + 1) % 228;
    if (running && left > 0) left -= 1;
    const cpu = 12 + Math.round(Math.random() * 14);
    $('cpu').textContent = `${cpu}%`;
    $('cpu-bar').style.width = `${cpu}%`;
    draw();
  }, 1000);
  draw();
  ask();
  // The README links here with the answer, for example ?mac=notch#try.
  const mac = new URLSearchParams(location.search).get('mac');
  if (['island', 'notch', 'none'].includes(mac)) start(mac);
})();
