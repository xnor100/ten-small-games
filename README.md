# Ten small games

Minesweeper, Snake, Blocks, Bricks, Hop, 2048, Fifteen, Lights, Four in a Row and
Reversi. The rules, the computer opponents, the animation and every pixel on the
boards are hand-written WebAssembly text.

Play: https://xnor100.github.io/ten-small-games/

## Run it

Needs [wabt](https://github.com/WebAssembly/wabt) (`brew install wabt`), Python 3
and, for the tests, Node.

    make run          # http://127.0.0.1:8123
    make -j8 test

## Layout

- `core.wat`: shared clock, easing, random numbers and drawing
- `games/*.wat`: one file per game, joined with `core.wat` by the Makefile
- `app.js`: game list, input, and copying the framebuffer to a canvas
- `test.mjs`: plays every game and checks its rules
