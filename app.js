// Host page for the games. Each game is a WebAssembly module (core.wat plus one
// file from games/) that owns its rules and pixels. This file routes between
// them, forwards input, and copies the framebuffer to a canvas.

const GLYPHS = 65536, FRAME = 196608;           // see the memory map in core.wat
const LEFT = 0, UP = 1, RIGHT = 2, DOWN = 3, ACTION = 4;
const KEYS = {
  ArrowLeft: LEFT, ArrowUp: UP, ArrowRight: RIGHT, ArrowDown: DOWN, ' ': ACTION, Enter: ACTION,
  a: LEFT, w: UP, d: RIGHT, s: DOWN,
};

const $ = id => document.getElementById(id);
const clock = s => `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`;
const plural = (n, word) => `${n} ${word}${n === 1 ? '' : 's'}`;
const score = ['score', g => g.score()];
const moves = ['moves', g => g.score()];
const time = ['time', g => clock(g.time())];

/* input: 'point' sends pointer positions, 'swipe' turns drags into arrow keys.
   best:  'high' or 'low' keeps a record of the score (or of `record`).
   demo:  moves that make a good picture for the game list. */
const GAMES = [
  {
    id: 'minesweeper', name: 'Minesweeper', blurb: 'Clear the field', input: 'point',
    digits: '12345678', cell: 52, minCell: 26, levels: true,
    stats: [['mines left', g => g.minesLeft()], time],
    best: 'low', record: g => g.time(), showBest: clock,
    help: 'Click to open. Right-click to flag.', touch: 'Tap to open. Hold to flag.',
    won: g => `Field cleared in ${clock(g.time())}.`, lost: () => 'You hit a mine.',
    demo(g) { const p = g.width() / 2; g.down(p, p); g.up(p, p); g.cancel(); },
  },
  {
    id: 'snake', name: 'Snake', blurb: 'Eat, grow, turn in time', input: 'swipe', cell: 44, arcade: true,
    stats: [score], best: 'high',
    help: 'Arrow keys to steer.', touch: 'Swipe to steer.',
    won: () => 'You filled the whole field.', lost: g => `You ate ${plural(g.score(), 'apple')}.`,
    demo(g, run) {
      g.key(UP, 1); run(500); g.key(RIGHT, 1); run(600); g.key(DOWN, 1); run(900);
    },
  },
  {
    id: 'blocks', name: 'Blocks', blurb: 'Fill rows to clear them', input: 'swipe', cell: 40, arcade: true,
    tap: UP, swipeDown: ACTION,
    stats: [score, ['lines', g => g.stat(0)]], best: 'high',
    help: 'Left and right to move, up to turn, down to speed up, Space to drop.',
    touch: 'Swipe sideways to move, tap to turn, swipe down to drop.',
    won: () => '', lost: g => `Stacked to the top after ${plural(g.stat(0), 'line')}.`,
    demo(g, run) {
      g.key(ACTION, 1);
      for (const x of [-3, 3, 0, -3, 4, 1, -2, 3, 0, -4, 2]) {
        for (let i = 0; i < Math.abs(x); i++) g.key(x < 0 ? LEFT : RIGHT, 1);
        g.key(ACTION, 1);
      }
      run(3500);
    },
  },
  {
    id: 'bricks', name: 'Bricks', blurb: 'Keep the ball in play', input: 'point', cell: 42, arcade: true,
    follow: true, stats: [score, ['balls', g => g.stat(0)]], best: 'high',
    help: 'Move the mouse or use the arrow keys. Click to launch.', touch: 'Drag to move. Let go to launch.',
    won: () => 'Every brick is gone.', lost: () => 'Out of balls.',
    demo(g, run) { g.key(ACTION, 1); run(2300); },
  },
  {
    id: 'hop', name: 'Hop', blurb: 'Flap through the gaps', input: 'point', cell: 44, arcade: true,
    stats: [score], best: 'high',
    help: 'Click or press Space to flap.', touch: 'Tap to flap.',
    won: () => '', lost: g => `You passed ${plural(g.score(), 'gate')}.`,
    demo(g, run) { for (let i = 0; i < 4; i++) { g.key(ACTION, 1); run(480); } },
  },
  {
    id: '2048', name: '2048', blurb: 'Merge equal tiles', input: 'swipe', cell: 56, once: true,
    digits: '0123456789', stats: [score], best: 'high',
    help: 'Arrow keys slide every tile.', touch: 'Swipe to slide every tile.',
    won: () => 'You made 2048.', lost: () => 'No moves left.',
    demo(g) { for (let i = 0; i < 90; i++) g.key([LEFT, DOWN, LEFT, DOWN, RIGHT, DOWN][i % 6], 1); },
  },
  {
    id: 'fifteen', name: 'Fifteen', blurb: 'Put the tiles in order', input: 'point', cell: 56,
    digits: '0123456789', stats: [moves, time], best: 'low',
    help: 'Click a tile in line with the gap, or use the arrow keys.', touch: 'Tap a tile in line with the gap.',
    won: g => `Solved in ${plural(g.score(), 'move')}.`, lost: () => '',
  },
  {
    id: 'lights', name: 'Lights', blurb: 'Turn every lamp off', input: 'point', cell: 48,
    stats: [moves, time],
    help: 'Click a lamp to flip it and its neighbours. Turn them all off.',
    touch: 'Tap a lamp to flip it and its neighbours. Turn them all off.',
    won: g => `All dark in ${plural(g.score(), 'move')}.`, lost: () => '',
  },
  {
    id: 'four', name: 'Four in a Row', blurb: 'Line up four discs', input: 'point', cell: 76,
    stats: [['you', g => g.stat(0)], ['computer', g => g.stat(1)]],
    help: 'Click a column to drop a disc.', touch: 'Tap a column to drop a disc.',
    turn: g => g.stat(2) === 2 && 'Computer is thinking.',
    won: () => 'Four in a row. You win.', lost: () => 'The computer lined up four.',
    demo(g, run) {
      g.key(LEFT, 1);
      for (const c of [3, 3, 2, 4, 5]) { g.move((c + 0.75) * g.width() / 7.5, 9); g.key(ACTION, 1); run(1000); }
      g.cancel();
    },
  },
  {
    id: 'reversi', name: 'Reversi', blurb: 'Trap discs to turn them', input: 'point', cell: 64,
    stats: [['you', g => g.stat(0)], ['computer', g => g.stat(1)]],
    help: 'Play on a dot to trap discs between yours.', touch: 'Tap a dot to trap discs between yours.',
    turn: g => g.stat(3) === 2 ? 'The computer has no move. Your turn again.'
      : g.stat(3) === 1 ? 'You have no move. The computer plays again.'
      : g.stat(2) === 2 && 'Computer is thinking.',
    won: g => `You win ${g.stat(0)} to ${g.stat(1)}.`, lost: g => `The computer wins ${g.stat(1)} to ${g.stat(0)}.`,
    demo(g, run) {
      const u = g.width() / 8.5;
      for (let turn = 0; turn < 7; turn++) {
        for (let i = 0, before = g.stat(0) + g.stat(1); i < 64 && g.stat(0) + g.stat(1) === before; i++) {
          const x = ((i * 27 + 10) % 64 % 8 + 0.75) * u, y = (((i * 27 + 10) % 64 >> 3) + 0.75) * u;
          g.down(x, y); g.up(x, y);
        }
        run(1000);
      }
      g.cancel();
    },
  },
];

// ---------------------------------------------------------------- modules

const modules = new Map();
function load(id) {
  if (!modules.has(id)) {
    const module = fetch(`build/${id}.wasm`).then(async r => {
      if (!r.ok) throw new Error(`build/${id}.wasm: ${r.status}`);
      return WebAssembly.compile(await r.arrayBuffer());
    });
    module.catch(() => modules.delete(id));     // allow another try
    modules.set(id, module);
  }
  return modules.get(id).then(m => WebAssembly.instantiate(m)).then(i => i.exports);
}

// Digits come from the browser's fonts; the games tint and scale them
function drawGlyphs(game, digits, cell) {
  const c = new OffscreenCanvas(cell, cell).getContext('2d', { willReadFrequently: true });
  c.font = `800 ${cell * 0.58}px ${getComputedStyle(document.body).fontFamily}`;
  c.textAlign = 'center';
  const mem = new Uint8Array(game.memory.buffer);
  [...digits].forEach((digit, n) => {
    c.clearRect(0, 0, cell, cell);
    const m = c.measureText(digit);
    c.fillText(digit, cell / 2, (cell + m.actualBoundingBoxAscent - m.actualBoundingBoxDescent) / 2);
    const px = c.getImageData(0, 0, cell, cell).data;
    const at = GLYPHS + n * cell * cell;
    for (let i = 0; i < cell * cell; i++) mem[at + i] = px[i * 4 + 3];
  });
}

// Size the framebuffer and return an image that views it
function setCell(game, cfg, cell, canvas) {
  game.resize(cell);
  if (cfg.digits) drawGlyphs(game, cfg.digits, cell);
  const w = canvas.width = game.width(), h = canvas.height = game.height();
  return new ImageData(new Uint8ClampedArray(game.memory.buffer, FRAME, w * h * 4), w, h);
}

const randomSeed = () => crypto.getRandomValues(new Int32Array(1))[0];

// ---------------------------------------------------------------- game list

$('cards').append(...GAMES.map((cfg, i) => {
  const a = document.createElement('a');
  a.href = `#${cfg.id}`;
  a.style.setProperty('--i', i);
  a.innerHTML = `<div class="art"><canvas width="1" height="1" aria-hidden="true"></canvas></div>
    <strong>${cfg.name}</strong><span>${cfg.blurb}</span>`;
  return a;
}));

// Each picture is the real game, played for a moment on a private clock
async function drawCards() {
  const canvases = document.querySelectorAll('#cards canvas');
  for (const [i, cfg] of GAMES.entries()) {
    try {
      const game = await load(cfg.id);
      let t = 1000;
      const run = ms => { for (const end = t + ms; t < end;) game.frame(t += 16); };
      game.setMotion(0);
      game.tick(t);
      game.init(0, 12345);
      const dpr = Math.min(devicePixelRatio || 1, 2);
      const cell = Math.floor(Math.min(180 / (game.rows() + 0.5), 200 / (game.cols() + 0.5)) * dpr);
      const image = setCell(game, cfg, cell, canvases[i]);
      canvases[i].style.width = `${image.width / dpr}px`;
      cfg.demo?.(game, run);
      game.frame(t += 16);
      canvases[i].getContext('2d').putImageData(image, 0, 0);
    } catch (err) {
      console.error(err);
    }
  }
}

// ---------------------------------------------------------------- playing

const canvas = $('screen');
const ctx = canvas.getContext('2d', { alpha: false });
const calm = matchMedia('(prefers-reduced-motion: reduce)');
const coarse = matchMedia('(pointer: coarse)');
let cfg = null, game = null, image = null, level = 0;
let raf = 0, lastState = 0, overAt = 0, best = null;

const now = () => Math.floor(performance.now());
const setText = (el, text) => { if (el.textContent !== text) el.textContent = text; };

const bestKey = () => `best:${cfg.id}${cfg.levels ? `:${level}` : ''}`;
function readBest() {
  try { best = JSON.parse(localStorage.getItem(bestKey())); } catch { best = null; }
}
function saveBest(state) {
  if (!cfg.best || (cfg.best === 'low' && state !== 2)) return;
  const value = (cfg.record ?? (g => g.score()))(game);
  if (best !== null && (cfg.best === 'low' ? value >= best : value <= best)) return;
  best = value;
  try { localStorage.setItem(bestKey(), JSON.stringify(best)); } catch { /* private mode */ }
}

function hud() {
  const state = game.state();
  if (state !== lastState) {
    lastState = state;
    if (state >= 2) { overAt = now(); saveBest(state); }
    if (state === 3 && !calm.matches) {
      canvas.animate(
        [0, -9, 8, -6, 4, -2, 0].map(x => ({ transform: `translate(${x}px, ${x / -2}px)` })),
        { duration: 420, easing: 'ease-out' });
    }
  }
  const values = document.querySelectorAll('#stats dd');
  cfg.stats.forEach(([, read], i) => setText(values[i], String(read(game))));
  if (cfg.best) setText(values[cfg.stats.length], best === null ? '–' : (cfg.showBest ?? String)(best));
  $('status').classList.toggle('over', state >= 2);
  setText($('status'),
    state === 2 ? cfg.won(game) : state === 3 ? cfg.lost(game) : state === 4 ? 'A draw.'
    : cfg.turn?.(game) || (coarse.matches ? cfg.touch : cfg.help));
}

// Draw only while something is moving
function step() {
  raf = 0;
  if (!game) return;
  const busy = game.frame(now());
  ctx.putImageData(image, 0, 0);
  hud();
  if (busy) wake();
}
function wake() { raf ||= requestAnimationFrame(step); }

function fit() {
  if (!game) return;
  const cols = game.cols(), rows = game.rows();
  // The canvas is half a cell larger than the board, for the margin
  const css = Math.max(cfg.minCell ?? 12, Math.min(cfg.cell,
    (innerWidth - 32) / (cols + 0.5), (innerHeight - 235) / (rows + 0.5)));
  const room = (game.memory.buffer.byteLength - FRAME) / 4;
  const cell = Math.floor(Math.min(css * (devicePixelRatio || 1),
    cfg.digits ? 112 : 240,                     // ten glyphs must fit their buffer
    Math.sqrt(room / ((cols + 0.5) * (rows + 0.5)))));
  image = setCell(game, cfg, cell, canvas);
  canvas.style.width = `${image.width * css / cell}px`;
  canvas.style.height = `${image.height * css / cell}px`;
  wake();
}

function start() {
  $('levels').style.setProperty('--level', level);
  game.tick(now());
  game.init(level, randomSeed());
  lastState = 0;
  readBest();
  fit();
}
function restart() {
  game.tick(now());
  game.newGame();
  lastState = 0;
  wake();
}

async function open(next) {
  cfg = next;
  document.title = $('name').textContent = cfg.name;
  canvas.setAttribute('aria-label', `${cfg.name} board`);
  canvas.classList.toggle('scrolls', !!cfg.levels);
  $('levels').hidden = !cfg.levels;
  level = 0;
  document.querySelector('#levels input').checked = true;
  $('stats').replaceChildren(...[...cfg.stats, ...(cfg.best ? [['best']] : [])].map(([label]) => {
    const div = document.createElement('div');
    div.append(document.createElement('dt'), document.createElement('dd'));
    div.firstChild.textContent = label;
    return div;
  }));
  $('status').textContent = '';
  try {
    const loaded = await load(next.id);
    if (cfg !== next) return;                   // left while loading
    game = loaded;
    game.setMotion(calm.matches ? 0 : 1);
    start();
    canvas.focus({ preventScroll: true });
  } catch (err) {
    console.error(err);
    if (cfg === next) $('status').textContent = 'Could not load this game. Start the site with "make run".';
  }
}

let cardsDrawn = false;
function route() {
  game = null;
  clearTimeout(hold);
  gesture = null;
  const next = GAMES.find(g => g.id === location.hash.slice(1));
  $('hub').hidden = !!next;
  $('play').hidden = !next;
  if (next) { open(next); return; }
  cfg = null;
  document.title = 'Ten small games';
  if (!cardsDrawn) { cardsDrawn = true; drawCards(); }
}

// ---------------------------------------------------------------- input

let gesture = null, hold = 0;

// Screen position to framebuffer pixel
function at(e) {
  const r = canvas.getBoundingClientRect();
  return [Math.floor((e.clientX - r.left) * canvas.width / r.width),
          Math.floor((e.clientY - r.top) * canvas.height / r.height)];
}
const over = () => game.state() >= 2;
const settled = () => now() - overAt > 600;     // so a late tap does not restart

canvas.addEventListener('pointerdown', e => {
  if (!game) return;
  const flagging = e.button === 2 || (e.button === 0 && e.ctrlKey);
  if (e.button !== 0 && !flagging) return;
  game.tick(now());
  if (cfg.arcade && over()) { if (settled()) restart(); return; }
  const p = at(e);
  if (flagging) {
    game.flag?.(...p);
  } else {
    gesture = { x: e.clientX, y: e.clientY, moved: false };
    if (cfg.input === 'point') {
      game.down(...p);
      if (game.flag && e.pointerType !== 'mouse') {
        hold = setTimeout(() => {
          gesture = null;
          game.cancel(); game.tick(now()); game.flag(...p); wake();
        }, 350);
      }
    }
  }
  wake();
});

addEventListener('pointermove', e => {
  if (!game) return;
  if (cfg.input === 'point') {
    if (cfg.follow || gesture || e.target === canvas) { game.move?.(...at(e)); wake(); }
    return;
  }
  if (!gesture || (cfg.once && gesture.moved)) return;
  const dx = e.clientX - gesture.x, dy = e.clientY - gesture.y;
  if (Math.max(Math.abs(dx), Math.abs(dy)) < 26) return;
  let code = Math.abs(dx) > Math.abs(dy) ? (dx < 0 ? LEFT : RIGHT) : (dy < 0 ? UP : DOWN);
  if (code === DOWN && cfg.swipeDown !== undefined) {
    code = cfg.swipeDown;
    if (gesture.dropped) return;                // one drop per swipe
    gesture.dropped = true;
  }
  Object.assign(gesture, { x: e.clientX, y: e.clientY, moved: true });
  game.tick(now());
  game.key(code, 1);
  game.key(code, 0);
  wake();
});

addEventListener('pointerup', e => {
  clearTimeout(hold);
  if (!game || !gesture) return;
  const { moved } = gesture;
  gesture = null;
  game.tick(now());
  if (cfg.input === 'point') {
    game.up?.(...at(e));
    if (e.pointerType !== 'mouse') game.cancel?.();
  } else if (!moved) {
    game.key(cfg.tap ?? ACTION, 1);
  }
  wake();
});

function cancel() {
  clearTimeout(hold);
  gesture = null;
  if (!game) return;
  game.cancel?.();
  wake();
}
addEventListener('pointercancel', cancel);
canvas.addEventListener('pointerleave', () => { if (!gesture) cancel(); });
canvas.addEventListener('contextmenu', e => e.preventDefault());

function onKey(e, down) {
  if (!game || e.ctrlKey || e.metaKey || e.altKey) return;
  if (down && e.key === 'F2') { e.preventDefault(); restart(); return; }
  const code = KEYS[e.key.length === 1 ? e.key.toLowerCase() : e.key];
  // Buttons, links and the level picker keep their own keys
  if (code === undefined || e.target.closest?.('button, a, input')) return;
  e.preventDefault();
  game.tick(now());
  if (down && over()) {
    if (code === ACTION && !e.repeat && settled()) restart();
    return;
  }
  game.key?.(code, down ? (e.repeat ? 2 : 1) : 0);
  wake();
}
addEventListener('keydown', e => onKey(e, true));
addEventListener('keyup', e => onKey(e, false));
addEventListener('blur', () => { if (game?.key) for (let k = 0; k < 5; k++) game.key(k, 0); });

$('levels').addEventListener('change', e => { level = Number(e.target.value); if (game) start(); });
$('new').addEventListener('click', () => { if (game) { restart(); canvas.focus({ preventScroll: true }); } });
addEventListener('resize', fit);
calm.addEventListener('change', () => { game?.setMotion(calm.matches ? 0 : 1); if (game) wake(); });
// Timers tick even when the board is still
setInterval(() => { if (game?.state() === 1) { game.tick(now()); hud(); } }, 200);

addEventListener('hashchange', route);
route();
