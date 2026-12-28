// Plays every game from the outside and checks its rules.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const load = async id => (await WebAssembly.instantiate(
  readFileSync(new URL(`build/${id}.wasm`, import.meta.url)))).instance.exports;
const bytes = (g, at, n) => new Uint8Array(g.memory.buffer, at, n);
// node test.mjs [game]: all games, or just one
const only = process.argv[2];
const want = id => !only || only === id;
const [LEFT, UP, RIGHT, DOWN, ACTION] = [0, 1, 2, 3, 4];

// ---------------------------------------------------------------- minesweeper

if (want('minesweeper')) {
  const g = await load('minesweeper');
  const mem = new Uint8Array(g.memory.buffer);
  const LEVELS = [[9, 9, 10], [16, 16, 40], [30, 16, 99]];
  const cell = (r, c) => mem[(r + 1) * 32 + c + 1];
  const CELL = 24, PAD = 6;
  const init = (level, seed) => { g.init(level, seed); g.resize(CELL); };
  const px = (r, c) => [PAD + c * CELL + 12, PAD + r * CELL + 12];
  const click = (r, c) => { g.down(...px(r, c)); g.up(...px(r, c)); };
  const flag = (r, c) => g.flag(...px(r, c));

  // Run every animation to its end; frame() must stop asking for more
  let t = 0;
  const playFrames = () => {
    let n = 0;
    while (g.frame(t += 250)) assert.ok(++n < 100, 'animation never ends');
  };

  LEVELS.forEach(([cols, rows, mines], level) => {
    const all = [];
    for (let r = 0; r < rows; r++) for (let c = 0; c < cols; c++) all.push([r, c]);
    const near = (r, c) => all.filter(([a, b]) =>
      (a !== r || b !== c) && Math.abs(a - r) <= 1 && Math.abs(b - c) <= 1);
    const isMine = ([r, c]) => cell(r, c) & 1;
    const isOpen = ([r, c]) => cell(r, c) & 2;

    for (let seed = 0; seed < 200; seed++) {
      const first = all[(seed * 7) % all.length];

      // First click: safe, right mine count, opens an area
      init(level, seed);
      click(...first);
      assert.equal(all.filter(isMine).length, mines);
      assert.ok([first, ...near(...first)].every(p => !isMine(p) && isOpen(p)));
      // Flood fill: every open zero has all its neighbours open
      for (const p of all.filter(isOpen)) {
        if (!near(...p).some(isMine)) assert.ok(near(...p).every(isOpen));
      }

      // Opening every safe cell wins
      for (const p of all) if (!isMine(p) && !isOpen(p)) click(...p);
      assert.equal(g.state(), 2);
      playFrames();

      // Opening a mine loses, and the board is then frozen
      init(level, seed);
      click(...first);
      click(...all.find(isMine));
      assert.equal(g.state(), 3);
      const before = mem.slice(0, 576);
      all.forEach(p => { click(...p); flag(...p); });
      assert.deepEqual(mem.slice(0, 576), before);
      playFrames();
    }

    // A flagged cell cannot be opened; unflagging releases it
    init(level, 5);
    flag(0, 0); click(0, 0);
    assert.equal(g.state(), 0);
    flag(0, 0); click(0, 0);
    assert.equal(g.state(), 1);

    // Clicking a satisfied number opens the rest of its neighbours
    const number = all.find(p => isOpen(p) && near(...p).some(isMine)
      && near(...p).some(q => !isMine(q) && !isOpen(q)));
    if (number) {
      near(...number).filter(isMine).forEach(p => flag(...p));
      click(...number);
      assert.ok(near(...number).every(p => isMine(p) || isOpen(p)));
      assert.notEqual(g.state(), 3);
    }

    // Timer counts from the first click and stops at 999
    init(level, 1); g.tick(5000); click(0, 0);
    g.tick(12500);
    assert.equal(g.time(), 7);
    g.tick(5_000_000);
    assert.equal(g.time(), 999);
    g.tick(t);

    // Clicks outside the board do nothing; a new game resets everything
    g.down(0, 0); g.up(0, 0); g.flag(-5, 9999);
    assert.equal(g.state(), 1);
    g.newGame();
    assert.equal(g.state(), 0);
    assert.equal(g.time(), 0);
    assert.equal(g.minesLeft(), mines);
    assert.ok(all.every(([r, c]) => cell(r, c) === 0));
  });
  console.log('ok minesweeper');
}

// A fresh game with its own clock; run(ms) plays frames
async function open(id, seed = 1) {
  const game = await load(id);
  let now = 1000;
  game.tick(now);
  game.init(0, seed);
  game.resize(16);
  const run = (ms, step = 16) => { for (const end = now + ms; now < end;) game.frame(now += step); };
  const at = (x, y) => [Math.floor(4 + x * 16), Math.floor(4 + y * 16)];
  const click = (x, y) => { game.down?.(...at(x, y)); game.up?.(...at(x, y)); };
  const reset = s => { game.tick(now); game.init(0, s); };
  return { game, run, at, click, reset };
}

// ---------------------------------------------------------------- snake
if (want('snake')) {
  const { game, run, reset } = await open('snake');
  const cells = new Int32Array(game.memory.buffer, 8192, 226);
  run(1000);
  assert.equal(cells[0], 110, 'waits for a key');
  game.key(LEFT, 1); run(200);
  assert.equal(cells[0], 111, 'cannot reverse');
  run(5000);
  assert.equal(game.state(), 3, 'wall ends the game');
  // Steer along the shortest free path to the food until the snake traps itself
  reset(5);
  const path = (head, food, body) => {
    const from = new Map([[head, null]]), queue = [head];
    for (const c of queue) {
      if (c === food) {
        let to = c;
        while (from.get(to)[0] !== head) to = from.get(to)[0];
        return from.get(to)[1];
      }
      [[LEFT, -1, c % 15 > 0], [UP, -15, c > 14], [RIGHT, 1, c % 15 < 14], [DOWN, 15, c < 210]]
        .forEach(([code, d, ok]) => {
          if (ok && !from.has(c + d) && !body.has(c + d)) { from.set(c + d, [c, code]); queue.push(c + d); }
        });
    }
    return null;
  };
  const steer = () => {
    const body = new Set(cells.slice(0, game.score() + 3));
    const code = path(cells[0], game.food.value, body);
    if (code !== null) game.key(code, 1);
  };
  steer();
  for (let i = 0, was = cells[0]; i < 100000 && game.state() < 2; i++) {
    run(8, 8);
    if (cells[0] !== was) { was = cells[0]; steer(); }
  }
  const n = game.score() + 3;
  assert.ok(n > 25, `snake grew to ${n}`);
  assert.equal(new Set(cells.slice(0, n)).size, n, 'never overlaps itself');
  console.log('ok snake, length', n);
}

// ---------------------------------------------------------------- blocks
if (want('blocks')) {
  const { game, run, reset } = await open('blocks');
  const field = bytes(game, 8192, 200);
  for (let seed = 1; seed <= 100; seed++) {
    reset(seed);
    game.key(ACTION, 1);
    let rnd = seed;
    const r = n => (rnd = (rnd * 1103515245 + 12345) & 0x7fffffff, (rnd >> 8) % n);
    for (let piece = 0; game.state() === 1 && piece < 500; piece++) {
      for (let i = r(4); i--;) game.key(UP, 1);
      const dir = r(2) ? LEFT : RIGHT;
      for (let i = r(7); i--;) game.key(dir, 1);
      game.key(ACTION, 1);
      const full = [...Array(20).keys()].filter(y => field.subarray(y * 10, y * 10 + 10).every(Boolean));
      assert.equal(full.length, 0, 'full rows are removed');
      // Every piece adds 4 cells, every line removes 10
      if (game.state() === 1) {
        assert.equal(field.filter(Boolean).length, (piece + 1) * 4 - game.stat(0) * 10);
      }
    }
    assert.equal(game.state(), 3);
  }
  // Complete rows by filling everything around the spot where the first piece lands
  for (let seed = 1; seed <= 40; seed++) {
    reset(seed); game.key(ACTION, 1); game.key(ACTION, 1);
    const piece = [...field];
    const cellsIn = y => [...Array(10).keys()].filter(x => piece[y * 10 + x]);
    // The row above can be filled too only if the piece is as wide there
    const rows = cellsIn(18).length === cellsIn(19).length && cellsIn(18)[0] === cellsIn(19)[0] ? [18, 19] : [19];
    reset(seed); game.key(ACTION, 1);
    rows.forEach(y => { for (let x = 0; x < 10; x++) if (!piece[y * 10 + x]) field[y * 10 + x] = 1; });
    field[160] = 5;                            // a marker that must drop with the rest
    game.key(ACTION, 1);
    assert.equal(game.stat(0), rows.length);
    assert.equal(game.score(), 50 + 50 * rows.length ** 2);
    const want = Array(200).fill(0);
    want[160 + rows.length * 10] = 5;
    if (rows.length === 1) cellsIn(18).forEach(x => { want[190 + x] = piece[180 + x]; });
    assert.deepEqual([...field], want);
  }
  reset(9); game.key(ACTION, 1);
  run(20000);
  assert.ok(field.some(Boolean), 'pieces fall on their own');
  console.log('ok blocks');
}

// ---------------------------------------------------------------- bricks
if (want('bricks')) {
  const { game, run, at, click, reset } = await open('bricks');
  const ball = new Float32Array(game.memory.buffer, 8256, 2);
  click(7, 15); game.move(...at(1, 15));
  run(30000);
  assert.ok(game.stat(0) < 3, 'missing the ball costs one');
  let wins = 0;
  for (let seed = 1; seed <= 5; seed++) {
    reset(seed);
    for (let i = 0; i < 40000 && game.state() < 2; i++) {
      game.move(...at(ball[0] + Math.sin(i / 37), 15));
      game.key(ACTION, 1);
      run(16);
      assert.ok(ball[0] > 0 && ball[0] < 14 && ball[1] > 0, 'ball stays inside');
    }
    if (game.state() === 2) { wins++; assert.equal(game.score(), 350); }
  }
  assert.ok(wins >= 4, `bricks wins ${wins}/5`);
  console.log('ok bricks');
}

// ---------------------------------------------------------------- hop
if (want('hop')) {
  const { game, run, reset } = await open('hop');
  game.key(ACTION, 1); run(4000);
  assert.equal(game.state(), 3, 'falling ends the game');
  // Autopilot: track the height from outside with the same physics
  let top = 0;
  for (let seed = 1; seed <= 5; seed++) {
    reset(seed);
    const gate = new Float32Array(game.memory.buffer, 8192, 9);
    let y = 6, vy = 0;
    for (let i = 0; i < 4000 && game.state() < 2; i++) {
      const ahead = [0, 3, 6].filter(k => gate[k] > 1.8).sort((a, b) => gate[a] - gate[b])[0];
      if (i === 0 || y > gate[ahead + 1] + 0.75) { game.key(ACTION, 1); vy = -9.2; }
      run(16);
      vy += 30 * 0.016; y = Math.max(0.4, y + vy * 0.016);
    }
    top = Math.max(top, game.score());
  }
  assert.ok(top >= 15, `hop reached ${top}`);
  console.log('ok hop, best', top);
}

// ---------------------------------------------------------------- 2048
if (want('2048')) {
  const { game, reset } = await open('2048');
  const board = bytes(game, 8192, 16);
  // Independent version of one move
  const slide = (b, dir) => {
    const out = Array(16).fill(0); let gain = 0;
    for (let line = 0; line < 4; line++) {
      const ids = [0, 1, 2, 3].map(k => dir % 2 ? k * 4 + line : line * 4 + k);
      if (dir > 1) ids.reverse();
      const v = ids.map(i => b[i]).filter(Boolean), done = [];
      while (v.length) {
        const x = v.shift();
        if (x === v[0]) { v.shift(); done.push(x + 1); gain += 2 ** (x + 1); } else done.push(x);
      }
      done.forEach((x, k) => { out[ids[k]] = x; });
    }
    return [out, gain];
  };
  let checked = 0;
  for (let seed = 1; seed <= 60; seed++) {
    reset(seed);
    for (let i = 0; game.state() < 2; i++) {
      const before = [...board], total = game.score(), dir = (i * 7 + seed + (i >> 2)) % 4;
      const [want, gain] = slide(before, dir);
      game.key(dir, 1);
      if (want.every((v, k) => v === before[k])) { assert.deepEqual([...board], before); continue; }
      const added = want.map((v, k) => k).filter(k => board[k] !== want[k]);
      assert.equal(added.length, 1);
      assert.ok(want[added[0]] === 0 && [1, 2].includes(board[added[0]]));
      assert.equal(game.score() - total, gain);
      checked++;
    }
    if (game.state() === 3) {
      for (let d = 0; d < 4; d++) assert.deepEqual(slide([...board], d)[0], [...board], 'really stuck');
    }
  }
  // Reaching 2048 wins
  reset(1); board.fill(0); board[0] = board[1] = 10; game.key(LEFT, 1);
  assert.equal(game.state(), 2);
  assert.equal(board[0], 11);
  console.log('ok 2048,', checked, 'moves compared');
}

// ---------------------------------------------------------------- fifteen
if (want('fifteen')) {
  const { game, click, reset } = await open('fifteen');
  const board = bytes(game, 8192, 16);
  for (let seed = 1; seed <= 200; seed++) {
    reset(seed);
    assert.equal(new Set(board).size, 16);
    // Solvable: inversions + gap row from the bottom is even
    const t = [...board].filter(Boolean);
    let inv = 0;
    t.forEach((a, i) => t.slice(i + 1).forEach(b => { inv += a > b; }));
    assert.equal((inv + 3 - (board.indexOf(0) >> 2)) % 2, 0, 'solvable');
  }
  // One move from solved; a click finishes it. Shuffle state is set by keys.
  const gap = board.indexOf(0), x = gap % 4, y = gap >> 2, far = x < 2 ? 3 : 0;
  const row = [...board].slice(y * 4, y * 4 + 4).filter(Boolean);
  click(far * 2 + 1, y * 2 + 1);
  assert.equal(board[y * 4 + far], 0, 'gap jumps to the clicked cell');
  assert.deepEqual([...board].slice(y * 4, y * 4 + 4).filter(Boolean), row, 'order in the row is kept');
  assert.equal(game.score(), Math.abs(far - x));
  const g0 = board.indexOf(0);
  click((g0 % 4 ? 0 : 1) * 2 + 1, ((g0 >> 2) ? 0 : 1) * 2 + 1);
  assert.equal(board.indexOf(0), g0, 'tiles out of line do not move');
  // Bring the gap to the last corner, lay out a nearly solved board, finish it
  for (let i = 0; i < 3; i++) { game.key(LEFT, 1); game.key(UP, 1); }
  assert.equal(board.indexOf(0), 15);
  board.set([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 0]);
  game.key(RIGHT, 1);
  assert.equal(game.state(), 1);
  game.key(LEFT, 1);
  assert.equal(game.state(), 2);
  console.log('ok fifteen');
}

// ---------------------------------------------------------------- lights
if (want('lights')) {
  const { game, click, reset } = await open('lights');
  const lamps = bytes(game, 8192, 25);
  const press = (b, i) => [i, i % 5 && i - 1, i % 5 < 4 && i + 1, i > 4 && i - 5, i < 20 && i + 5]
    .forEach((j, k) => { if (k === 0 || (j !== false && !(k === 1 && i % 5 === 0))) b[j] ^= 1; });
  for (let seed = 1; seed <= 100; seed++) {
    reset(seed);
    assert.ok(lamps.some(Boolean));
    // Try every first row, then chase the lights down
    let solution = null;
    for (let m = 0; m < 32 && !solution; m++) {
      const b = [...lamps], list = [];
      for (let i = 0; i < 25; i++) {
        if (i < 5 ? m >> i & 1 : b[i - 5]) { press(b, i); list.push(i); }
      }
      if (!b.some(Boolean)) solution = list;
    }
    assert.ok(solution, 'solvable');
    solution.forEach(i => click(i % 5 * 2 + 1, (i / 5 | 0) * 2 + 1));
    assert.equal(game.state(), 2);
    assert.equal(game.score(), solution.length);
  }
  console.log('ok lights');
}

// ---------------------------------------------------------------- four
if (want('four')) {
  const { game, run, click, reset } = await open('four');
  const results = [0, 0, 0, 0, 0];
  for (let seed = 1; seed <= 40; seed++) {
    reset(seed);
    let heights = Array(7).fill(0), discs = 0;
    let rnd = seed * 7919;
    while (game.state() < 2) {
      rnd = (rnd * 1103515245 + 12345) & 0x7fffffff;
      const c = (rnd >> 8) % 7;
      if (heights[c] === 6) { click(c + 0.5, 3); assert.equal(game.stat(2), 1, 'full column refused'); continue; }
      discs++;
      click(c + 0.5, 3);
      if (game.state() >= 2) break;
      assert.equal(game.stat(2), 2);
      click(c + 0.5, 3);                       // ignored while the computer thinks
      run(900);
      assert.ok(game.stat(2) === 1 || game.state() >= 2, 'computer answered');
      discs++;
      heights = columns(game);
      assert.equal(heights.reduce((a, b) => a + b), discs, 'one disc per turn');
    }
    results[game.state()]++;
  }
  assert.ok(results[3] >= 34, `computer beats random play: ${results}`);
  // It blocks an open three: stack one column
  let blocked = 0;
  for (let seed = 1; seed <= 20; seed++) {
    reset(seed);
    for (let i = 0; i < 4 && game.state() < 2; i++) { click(0.5, 3); run(900); }
    blocked += game.state() !== 2;
  }
  assert.equal(blocked, 20, 'computer blocks a vertical three');
  console.log('ok four, computer won', results[3], 'of 40 against random play');
}
// Column heights as drawn: sample the framebuffer at each hole
function columns(game) {
  const w = game.width(), fb = new Uint32Array(game.memory.buffer, 196608, w * game.height());
  return [...Array(7).keys()].map(c => [...Array(6).keys()].filter(r => {
    const v = fb[(4 + 16 * (r + 1) + 5) * w + 4 + 16 * c + 5];
    return v !== 0xffeaeddd;
  }).length);
}

// ---------------------------------------------------------------- reversi
if (want('reversi')) {
  const { game, run, click, reset } = await open('reversi');
  const board = bytes(game, 8192, 100);
  const DIRS = [-11, -10, -9, -1, 1, 9, 10, 11];
  // Independent rules
  const flips = (b, i, side) => b[i] ? [] : DIRS.flatMap(d => {
    const line = [];
    let j = i + d;
    while (b[j] === 3 - side) { line.push(j); j += d; }
    return b[j] === side ? line : [];
  });
  const legal = (b, side) => [...Array(100).keys()].filter(i => flips(b, i, side).length);
  const results = [0, 0, 0, 0, 0];
  for (let seed = 1; seed <= 60; seed++) {
    reset(seed);
    let rnd = seed * 104729;
    while (game.state() < 2) {
      const b = [...board], side = game.stat(2), can = legal(b, side);
      assert.ok(can.length, 'side to move has a move');
      let i;
      if (side === 1) {
        rnd = (rnd * 1103515245 + 12345) & 0x7fffffff;
        i = can[(rnd >> 8) % can.length];
        const bad = [...Array(100).keys()].find(k => b[k] === 0 && !can.includes(k));
        if (bad) { click(bad % 10 - 0.5, (bad / 10 | 0) - 0.5); assert.deepEqual([...board], b); }
        click(i % 10 - 0.5, (i / 10 | 0) - 0.5);
      } else {
        for (let k = 0; k < 80 && board.every((v, n) => v === b[n]); k++) run(16);
        i = b.findIndex((v, k) => v === 0 && board[k] !== 0);
        assert.ok(can.includes(i), 'computer plays a legal move');
      }
      const want = [...b];
      flips(b, i, side).forEach(j => { want[j] = side; });
      want[i] = side;
      assert.deepEqual([...board], want);
    }
    assert.ok(!legal([...board], 1).length && !legal([...board], 2).length, 'game is really over');
    const you = board.filter(v => v === 1).length, cpu = board.filter(v => v === 2).length;
    assert.deepEqual([game.stat(0), game.stat(1)], [you, cpu]);
    assert.equal(game.state(), you > cpu ? 2 : you < cpu ? 3 : 4);
    results[game.state()]++;
  }
  assert.ok(results[3] >= 42, `computer beats random play: ${results}`);
  console.log('ok reversi, computer won', results[3], 'of 60 against random play');
}

// ---------------------------------------------------------------- all: random input
// Nothing may trap, draw outside the framebuffer, or animate forever.
for (const id of ['minesweeper', 'snake', 'blocks', 'bricks', 'hop', '2048', 'fifteen', 'lights', 'four', 'reversi'].filter(want)) {
  const { game, run, at } = await open(id, 77);
  const after = bytes(game, 196608 + game.width() * game.height() * 4, 65536).fill(7);
  let rnd = 99;
  const r = n => (rnd = (rnd * 1103515245 + 12345) & 0x7fffffff, (rnd >> 8) % n);
  for (let i = 0; i < 4000; i++) {
    const p = at(r(40) - 5, r(40) - 5);
    [() => game.key?.(r(5), r(3)), () => game.down?.(...p), () => game.up?.(...p),
      () => game.move?.(...p), () => game.cancel?.(), () => game.flag?.(...p)][r(6)]();
    run(r(3) * 16);
    if (game.state() >= 2 && r(20) === 0) game.newGame();
  }
  assert.ok(after.every(v => v === 7), `${id} drew outside its framebuffer`);
  for (let k = 0; k < 5; k++) game.key?.(k, 0);
  game.newGame(); game.cancel?.();
  let last = 0;
  const t = 10_000_000;
  game.frame(t);
  for (let i = 1; i < 400; i++) last = game.frame(t + i * 16);
  assert.equal(last, 0, `${id} goes idle`);
}
console.log('ok random input:', only ?? 'all');
