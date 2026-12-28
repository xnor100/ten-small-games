;; Minesweeper. Uses the shared runtime in core.wat.
;;
;; Memory map
;;   0       board, 1 byte per cell, 32 cells per row, with a 1-cell border
;;           bit0 = mine, bit1 = open, bit2 = flag (border cells are "open")
;;   1024    flood-fill stack (i32 cell indexes)
;;   8192    openAt: i32 ms per cell, when its reveal animation starts
;;   12288   flagAt: i32 ms per cell, when its flag last changed
;;   16384   lift:   f32 per cell, eased hover (+1) / press (-1) amount

  ;; Neighbour offsets as signed bytes: -33 -32 -31 -1 1 31 32 33
  (data (i32.const 4096) "\df\e0\e1\ff\01\1f\20\21")

  ;; Number colours 1-8, RGBA
  (data (i32.const 4128)
    "\17\69\e0\ff" "\1e\8e\4e\ff" "\e0\41\3a\ff" "\5b\3b\b5\ff"
    "\a8\3a\1c\ff" "\0b\87\93\ff" "\22\31\3f\ff" "\6b\78\85\ff")
  (global $mines (mut i32) (i32.const 10))
  (global $flags (mut i32) (i32.const 0))
  (global $opened (mut i32) (i32.const 0))
  (global $held (mut i32) (i32.const 0))
  (global $hot (mut i32) (i32.const 0))   ;; cell under the pointer
  (global $boom (mut i32) (i32.const 0))  ;; mine that ended the game
  (global $origin (mut i32) (i32.const 0)) ;; last clicked cell, waves start here
  (func (export "minesLeft") (result i32) (i32.sub (global.get $mines) (global.get $flags)))
  ;; Distance in cells from the last click, times $ms, as a delay
  (func $delay (param $i i32) (param $ms f32) (result i32)
    (local $dx f32) (local $dy f32)
    (local.set $dx (f32.convert_i32_s (i32.sub
      (i32.and (local.get $i) (i32.const 31)) (i32.and (global.get $origin) (i32.const 31)))))
    (local.set $dy (f32.convert_i32_s (i32.sub
      (i32.shr_u (local.get $i) (i32.const 5)) (i32.shr_u (global.get $origin) (i32.const 5)))))
    (i32.trunc_f32_s (f32.mul (local.get $ms) (f32.sqrt (f32.add
      (f32.mul (local.get $dx) (local.get $dx)) (f32.mul (local.get $dy) (local.get $dy)))))))

  (func $openAt (param $i i32) (result i32)
    (i32.load offset=8192 (i32.shl (local.get $i) (i32.const 2))))

  (func $flagAt (param $i i32) (result i32)
    (i32.load offset=12288 (i32.shl (local.get $i) (i32.const 2))))
  (func $newGame (export "newGame")
    (local $r i32) (local $i i32)
    ;; Everything starts as border, then the playable rows are cleared.
    (memory.fill (i32.const 0) (i32.const 2) (i32.const 1024))
    (memory.fill (i32.const 16384) (i32.const 0) (i32.const 4096))
    (loop $row
      (memory.fill
        (i32.add (i32.shl (i32.add (local.get $r) (i32.const 1)) (i32.const 5)) (i32.const 1))
        (i32.const 0)
        (global.get $cols))
      (local.set $r (i32.add (local.get $r) (i32.const 1)))
      (br_if $row (i32.lt_u (local.get $r) (global.get $rows))))
    ;; No flag animation pending anywhere
    (loop $next
      (i32.store offset=12288 (local.get $i) (i32.sub (global.get $now) (i32.const 100000)))
      (local.set $i (i32.add (local.get $i) (i32.const 4)))
      (br_if $next (i32.lt_u (local.get $i) (i32.const 4096))))
    (call $reset)
    (global.set $flags (i32.const 0))
    (global.set $opened (i32.const 0))
    (global.set $held (i32.const 0))
    (global.set $hot (i32.const 0))
    (global.set $boom (i32.const 0)))
  ;; level: 0 = 9x9/10, 1 = 16x16/40, 2 = 30x16/99
  (func (export "init") (param $level i32) (param $seed i32)
    (global.set $cols (i32.const 9))
    (global.set $rows (i32.const 9))
    (global.set $mines (i32.const 10))
    (if (i32.eq (local.get $level) (i32.const 1))
      (then
        (global.set $cols (i32.const 16))
        (global.set $rows (i32.const 16))
        (global.set $mines (i32.const 40))))
    (if (i32.eq (local.get $level) (i32.const 2))
      (then
        (global.set $cols (i32.const 30))
        (global.set $rows (i32.const 16))
        (global.set $mines (i32.const 99))))
    (call $seed (local.get $seed))
    (call $newGame))

  ;; k-th neighbour of cell i
  (func $nb (param $i i32) (param $k i32) (result i32)
    (i32.add (local.get $i) (i32.load8_s offset=4096 (local.get $k))))

  ;; How many of the 8 neighbours have the given bit set
  (func $around (param $i i32) (param $bit i32) (result i32)
    (local $k i32) (local $n i32)
    (loop $next
      (local.set $n (i32.add (local.get $n)
        (i32.and
          (i32.shr_u (i32.load8_u (call $nb (local.get $i) (local.get $k))) (local.get $bit))
          (i32.const 1))))
      (local.set $k (i32.add (local.get $k) (i32.const 1)))
      (br_if $next (i32.lt_u (local.get $k) (i32.const 8))))
    (local.get $n))
  ;; Lay mines, keeping the first click and its neighbours clear
  (func $placeMines (param $safe i32)
    (local $left i32) (local $r i32) (local $c i32) (local $i i32)
    (local.set $left (global.get $mines))
    (loop $again
      (local.set $r (i32.add (i32.rem_u (call $rand) (global.get $rows)) (i32.const 1)))
      (local.set $c (i32.add (i32.rem_u (call $rand) (global.get $cols)) (i32.const 1)))
      (local.set $i (i32.add (i32.shl (local.get $r) (i32.const 5)) (local.get $c)))
      ;; (d + 1) <= 2 unsigned is the same as -1 <= d <= 1
      (br_if $again (i32.and
        (i32.le_u (i32.add (i32.const 1)
          (i32.sub (local.get $r) (i32.shr_u (local.get $safe) (i32.const 5)))) (i32.const 2))
        (i32.le_u (i32.add (i32.const 1)
          (i32.sub (local.get $c) (i32.and (local.get $safe) (i32.const 31)))) (i32.const 2))))
      (br_if $again (i32.and (i32.load8_u (local.get $i)) (i32.const 1)))
      (i32.store8 (local.get $i) (i32.or (i32.load8_u (local.get $i)) (i32.const 1)))
      (local.set $left (i32.sub (local.get $left) (i32.const 1)))
      (br_if $again (local.get $left))))
  ;; Mark a cell open and schedule its reveal
  (func $reveal (param $i i32) (param $ms f32)
    (local $t i32)
    (local.set $t (i32.add (global.get $now) (call $delay (local.get $i) (local.get $ms))))
    (i32.store8 (local.get $i) (i32.or (i32.load8_u (local.get $i)) (i32.const 2)))
    (i32.store offset=8192 (i32.shl (local.get $i) (i32.const 2)) (local.get $t))
    (call $busyUntil (i32.add (local.get $t) (i32.const 600))))
  ;; Flag every mine and start the victory wave
  (func $win
    (local $i i32) (local $v i32) (local $t i32)
    (global.set $state (i32.const 2))
    (global.set $flags (global.get $mines))
    (global.set $endAt (i32.add (global.get $now) (i32.const 250)))
    (loop $next
      (local.set $v (i32.load8_u (local.get $i)))
      (if (i32.eq (i32.and (local.get $v) (i32.const 5)) (i32.const 1))
        (then
          (i32.store8 (local.get $i) (i32.or (local.get $v) (i32.const 4)))
          (i32.store offset=12288 (i32.shl (local.get $i) (i32.const 2))
            (i32.add (global.get $endAt) (call $delay (local.get $i) (f32.const 40))))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $next (i32.lt_u (local.get $i) (i32.const 576))))
    (call $busyUntil (i32.add (global.get $endAt) (i32.const 3000))))
  ;; Reveal unflagged mines and wrong flags in a wave from the one that blew
  (func $lose (param $i i32)
    (local $v i32)
    (global.set $state (i32.const 3))
    (global.set $boom (local.get $i))
    (global.set $origin (local.get $i))
    (global.set $endAt (global.get $now))
    (local.set $i (i32.const 0))
    (loop $next
      (local.set $v (i32.and (i32.load8_u (local.get $i)) (i32.const 7)))
      (if (i32.or (i32.eq (local.get $v) (i32.const 1)) (i32.eq (local.get $v) (i32.const 4)))
        (then (call $reveal (local.get $i) (f32.const 55))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $next (i32.lt_u (local.get $i) (i32.const 576))))
    (call $busyUntil (i32.add (global.get $now) (i32.const 1000))))
  ;; Open a cell and flood outwards through cells with no adjacent mines
  (func $open (param $i i32)
    (local $sp i32) (local $k i32) (local $n i32) (local $v i32)
    (if (i32.ne (global.get $state) (i32.const 1)) (then (return)))
    (local.set $v (i32.load8_u (local.get $i)))
    (if (i32.and (local.get $v) (i32.const 6)) (then (return)))
    (if (i32.and (local.get $v) (i32.const 1))
      (then (call $lose (local.get $i)) (return)))
    (call $reveal (local.get $i) (f32.const 32))
    (i32.store offset=1024 (i32.const 0) (local.get $i))
    (local.set $sp (i32.const 4))
    (loop $pop
      (local.set $sp (i32.sub (local.get $sp) (i32.const 4)))
      (local.set $i (i32.load offset=1024 (local.get $sp)))
      (global.set $opened (i32.add (global.get $opened) (i32.const 1)))
      (if (i32.eqz (call $around (local.get $i) (i32.const 0)))
        (then
          (local.set $k (i32.const 0))
          (loop $next
            (local.set $n (call $nb (local.get $i) (local.get $k)))
            (if (i32.eqz (i32.and (i32.load8_u (local.get $n)) (i32.const 6)))
              (then
                ;; Marked on push, so each cell enters the stack once
                (call $reveal (local.get $n) (f32.const 32))
                (i32.store offset=1024 (local.get $sp) (local.get $n))
                (local.set $sp (i32.add (local.get $sp) (i32.const 4)))))
            (local.set $k (i32.add (local.get $k) (i32.const 1)))
            (br_if $next (i32.lt_u (local.get $k) (i32.const 8))))))
      (br_if $pop (local.get $sp)))
    (if (i32.eq (global.get $opened)
          (i32.sub (i32.mul (global.get $cols) (global.get $rows)) (global.get $mines)))
      (then (call $win))))
  ;; Pixel to cell index, 0 (a border cell) when outside the board
  (func $cellAt (param $x i32) (param $y i32) (result i32)
    (local.set $x (i32.sub (local.get $x) (global.get $pad)))
    (local.set $y (i32.sub (local.get $y) (global.get $pad)))
    (if (i32.or
          (i32.ge_u (local.get $x) (i32.mul (global.get $cols) (global.get $cell)))
          (i32.ge_u (local.get $y) (i32.mul (global.get $rows) (global.get $cell))))
      (then (return (i32.const 0))))
    (i32.add
      (i32.shl (i32.add (i32.div_u (local.get $y) (global.get $cell)) (i32.const 1)) (i32.const 5))
      (i32.add (i32.div_u (local.get $x) (global.get $cell)) (i32.const 1))))
  (func $move (export "move") (param $x i32) (param $y i32)
    (global.set $hot (call $cellAt (local.get $x) (local.get $y))))
  (func (export "down") (param $x i32) (param $y i32)
    (call $move (local.get $x) (local.get $y))
    (global.set $held (i32.ne (global.get $hot) (i32.const 0))))
  ;; Pointer left, or the press turned into something else
  (func (export "cancel")
    (global.set $held (i32.const 0))
    (global.set $hot (i32.const 0)))
  (func (export "up") (param $x i32) (param $y i32)
    (local $i i32) (local $k i32) (local $v i32) (local $held i32)
    (call $move (local.get $x) (local.get $y))
    (local.set $held (global.get $held))
    (global.set $held (i32.const 0))
    (local.set $i (global.get $hot))
    (if (i32.or (i32.eqz (local.get $held))
          (i32.or (i32.eqz (local.get $i)) (i32.ge_u (global.get $state) (i32.const 2))))
      (then (return)))
    (local.set $v (i32.load8_u (local.get $i)))
    (if (i32.and (local.get $v) (i32.const 4)) (then (return)))
    (global.set $origin (local.get $i))
    (if (i32.eqz (global.get $state))
      (then
        (call $placeMines (local.get $i))
        (global.set $t0 (global.get $now))
        (global.set $state (i32.const 1))))
    (if (i32.eqz (i32.and (local.get $v) (i32.const 2)))
      (then (call $open (local.get $i)) (return)))
    ;; Clicking an open number with enough flags opens its other neighbours
    (if (i32.eq (call $around (local.get $i) (i32.const 0))
                (call $around (local.get $i) (i32.const 2)))
      (then
        (loop $next
          (call $open (call $nb (local.get $i) (local.get $k)))
          (local.set $k (i32.add (local.get $k) (i32.const 1)))
          (br_if $next (i32.lt_u (local.get $k) (i32.const 8)))))))
  (func (export "flag") (param $x i32) (param $y i32)
    (local $i i32) (local $v i32)
    (local.set $i (call $cellAt (local.get $x) (local.get $y)))
    (local.set $v (i32.load8_u (local.get $i)))
    ;; Border cells count as open, so this also rejects clicks off the board
    (if (i32.or (i32.and (local.get $v) (i32.const 2))
                (i32.ge_u (global.get $state) (i32.const 2)))
      (then (return)))
    (i32.store8 (local.get $i) (i32.xor (local.get $v) (i32.const 4)))
    (i32.store offset=12288 (i32.shl (local.get $i) (i32.const 2)) (global.get $now))
    (call $busyUntil (i32.add (global.get $now) (i32.const 400)))
    (global.set $flags (i32.add (global.get $flags)
      (select (i32.const -1) (i32.const 1) (i32.and (local.get $v) (i32.const 4))))))
  ;; Triangle pointing right: left edge x, centre y, length l, half height k
  (func $pennant (param $x0 f32) (param $cy f32) (param $l f32) (param $k f32) (param $c i32)
    (local $x i32) (local $y i32) (local $x1 i32) (local $y1 i32) (local $dx f32) (local $n f32)
    (local.set $n (f32.sqrt (f32.add
      (f32.mul (local.get $l) (local.get $l)) (f32.mul (local.get $k) (local.get $k)))))
    (if (f32.lt (local.get $n) (f32.const 0.5)) (then (return)))
    (local.set $y (call $clip (f32.sub (f32.sub (local.get $cy) (local.get $k)) (f32.const 1)) (global.get $h)))
    (local.set $y1 (call $clip (f32.add (f32.add (local.get $cy) (local.get $k)) (f32.const 2)) (global.get $h)))
    (local.set $x1 (call $clip (f32.add (f32.add (local.get $x0) (local.get $l)) (f32.const 2)) (global.get $w)))
    (block $end (loop $row
      (br_if $end (i32.ge_s (local.get $y) (local.get $y1)))
      (local.set $x (call $clip (f32.sub (local.get $x0) (f32.const 1)) (global.get $w)))
      (block $rowEnd (loop $col
        (br_if $rowEnd (i32.ge_s (local.get $x) (local.get $x1)))
        (local.set $dx (f32.sub (f32.add (f32.convert_i32_s (local.get $x)) (f32.const 0.5)) (local.get $x0)))
        (call $plot (call $addr (local.get $x) (local.get $y))
          (f32.max (f32.neg (local.get $dx))
            (f32.div (f32.add
              (f32.mul (local.get $l) (f32.abs (f32.sub
                (f32.add (f32.convert_i32_s (local.get $y)) (f32.const 0.5)) (local.get $cy))))
              (f32.mul (local.get $k) (f32.sub (local.get $dx) (local.get $l)))) (local.get $n)))
          (local.get $c) (f32.const 1))
        (local.set $x (i32.add (local.get $x) (i32.const 1)))
        (br $col)))
      (local.set $y (i32.add (local.get $y) (i32.const 1)))
      (br $row))))
  ;; Unopened tile: a darker underside with the face raised above it
  (func $tile (param $i i32) (param $cx f32) (param $cy f32) (param $scale f32) (param $lift f32)
    (local $c i32) (local $half f32) (local $rad f32)
    (local.set $half (f32.mul (global.get $S) (f32.mul (f32.const 0.45) (local.get $scale))))
    (local.set $rad (f32.mul (local.get $half) (f32.const 0.36)))
    ;; Colour runs diagonally across the whole board
    (local.set $c (call $mix (global.get $TILE_A) (global.get $TILE_B)
      (f32.div
        (f32.convert_i32_u (i32.sub (i32.add
          (i32.and (local.get $i) (i32.const 31)) (i32.shr_u (local.get $i) (i32.const 5))) (i32.const 2)))
        (f32.convert_i32_u (i32.add (global.get $cols) (global.get $rows))))))
    (call $square (local.get $cx)
      (f32.add (local.get $cy) (f32.mul (global.get $S) (f32.mul (f32.const 0.04) (local.get $scale))))
      (local.get $half) (local.get $rad)
      (call $mix (local.get $c) (global.get $INK) (f32.const 0.45)) (f32.const 1))
    (call $square (local.get $cx)
      (f32.sub (local.get $cy) (f32.mul (global.get $S)
        (f32.mul (local.get $scale) (f32.add (f32.const 0.02) (f32.mul (local.get $lift) (f32.const 0.045))))))
      (local.get $half) (local.get $rad)
      (call $mix (local.get $c) (global.get $WHITE)
        (f32.mul (f32.const 0.22) (f32.max (f32.const 0) (local.get $lift)))) (f32.const 1)))
  (func $flagIcon (param $cx f32) (param $cy f32) (param $scale f32) (param $pole i32)
    (local $u f32) (local $x f32)
    (if (f32.lt (local.get $scale) (f32.const 0.05)) (then (return)))
    (local.set $u (f32.mul (global.get $S) (local.get $scale)))
    (local.set $x (f32.sub (local.get $cx) (f32.mul (local.get $u) (f32.const 0.11))))
    (call $pennant (local.get $x) (f32.sub (local.get $cy) (f32.mul (local.get $u) (f32.const 0.1)))
      (f32.mul (local.get $u) (f32.const 0.34)) (f32.mul (local.get $u) (f32.const 0.16)) (global.get $CORAL))
    (call $line (local.get $x) (f32.sub (local.get $cy) (f32.mul (local.get $u) (f32.const 0.25)))
      (local.get $x) (f32.add (local.get $cy) (f32.mul (local.get $u) (f32.const 0.22)))
      (f32.mul (local.get $u) (f32.const 0.032)) (f32.const 0) (local.get $pole) (f32.const 1)))
  (func $mineIcon (param $cx f32) (param $cy f32) (param $scale f32) (param $c i32)
    (local $u f32) (local $a f32) (local $b f32) (local $r f32)
    (if (f32.lt (local.get $scale) (f32.const 0.05)) (then (return)))
    (local.set $u (f32.mul (global.get $S) (local.get $scale)))
    (local.set $a (f32.mul (local.get $u) (f32.const 0.27)))
    (local.set $b (f32.mul (local.get $u) (f32.const 0.19)))
    (local.set $r (f32.mul (local.get $u) (f32.const 0.03)))
    (call $line (f32.sub (local.get $cx) (local.get $a)) (local.get $cy)
      (f32.add (local.get $cx) (local.get $a)) (local.get $cy) (local.get $r) (f32.const 0) (local.get $c) (f32.const 1))
    (call $line (local.get $cx) (f32.sub (local.get $cy) (local.get $a))
      (local.get $cx) (f32.add (local.get $cy) (local.get $a)) (local.get $r) (f32.const 0) (local.get $c) (f32.const 1))
    (call $line (f32.sub (local.get $cx) (local.get $b)) (f32.sub (local.get $cy) (local.get $b))
      (f32.add (local.get $cx) (local.get $b)) (f32.add (local.get $cy) (local.get $b)) (local.get $r) (f32.const 0) (local.get $c) (f32.const 1))
    (call $line (f32.sub (local.get $cx) (local.get $b)) (f32.add (local.get $cy) (local.get $b))
      (f32.add (local.get $cx) (local.get $b)) (f32.sub (local.get $cy) (local.get $b)) (local.get $r) (f32.const 0) (local.get $c) (f32.const 1))
    (call $dot (local.get $cx) (local.get $cy) (f32.mul (local.get $u) (f32.const 0.185)) (local.get $c) (f32.const 1))
    (call $dot (f32.sub (local.get $cx) (f32.mul (local.get $u) (f32.const 0.065)))
      (f32.sub (local.get $cy) (f32.mul (local.get $u) (f32.const 0.065)))
      (f32.mul (local.get $u) (f32.const 0.04)) (global.get $WHITE) (f32.const 0.9)))
  (func $centreX (param $i i32) (result f32)
    (f32.add (f32.convert_i32_u (global.get $pad)) (f32.mul (global.get $S)
      (f32.sub (f32.convert_i32_u (i32.and (local.get $i) (i32.const 31))) (f32.const 0.5)))))
  (func $centreY (param $i i32) (result f32)
    (f32.add (f32.convert_i32_u (global.get $pad)) (f32.mul (global.get $S)
      (f32.sub (f32.convert_i32_u (i32.shr_u (local.get $i) (i32.const 5))) (f32.const 0.5)))))
  ;; Ease the hover/press amount of a cell; dt in ms
  (func $easeLift (param $i i32) (result f32)
    (local $p i32) (local $goal f32) (local $lift f32)
    (local.set $p (i32.shl (local.get $i) (i32.const 2)))
    (if (i32.and (i32.eq (local.get $i) (global.get $hot)) (i32.lt_u (global.get $state) (i32.const 2)))
      (then (local.set $goal (select (f32.const -1) (f32.const 1) (global.get $held)))))
    (local.set $lift (f32.load offset=16384 (local.get $p)))
    (local.set $lift (f32.add (local.get $lift) (f32.mul
      (f32.sub (local.get $goal) (local.get $lift))
      (f32.min (f32.const 1) (f32.mul (global.get $dt) (f32.const 0.02))))))
    (if (i32.or (i32.eqz (global.get $motion))
          (f32.lt (f32.abs (f32.sub (local.get $goal) (local.get $lift))) (f32.const 0.02)))
      (then (local.set $lift (local.get $goal)))
      (else (call $busyUntil (i32.add (global.get $now) (i32.const 1)))))
    (f32.store offset=16384 (local.get $p) (local.get $lift))
    (local.get $lift))
  (func $drawCell (param $i i32)
    (local $v i32) (local $cx f32) (local $cy f32) (local $p f32) (local $f f32)
    (local $in f32) (local $lift f32) (local $n i32)
    (local.set $v (i32.load8_u (local.get $i)))
    (local.set $cx (call $centreX (local.get $i)))
    (local.set $cy (call $centreY (local.get $i)))
    ;; New board: tiles pop in along the diagonal
    (local.set $in (call $prog
      (i32.add (global.get $gameAt) (i32.mul (i32.const 11) (i32.add
        (i32.and (local.get $i) (i32.const 31)) (i32.shr_u (local.get $i) (i32.const 5)))))
      (f32.const 340)))
    (if (f32.le (local.get $in) (f32.const 0)) (then (return)))
    (local.set $in (call $back (local.get $in)))
    ;; Victory: a wave lifts every cell in turn
    (if (i32.eq (global.get $state) (i32.const 2))
      (then (local.set $cy (f32.sub (local.get $cy) (f32.mul (f32.mul (global.get $S) (f32.const 0.22))
        (call $sin (f32.mul (f32.const 3.1415926) (call $prog
          (i32.add (global.get $endAt) (call $delay (local.get $i) (f32.const 40))) (f32.const 420)))))))))

    (if (i32.and (local.get $v) (i32.const 2))
      (then
        (local.set $p (call $prog (call $openAt (local.get $i)) (f32.const 340)))
        (call $square (local.get $cx) (local.get $cy)
          (f32.mul (global.get $S) (f32.const 0.45)) (f32.mul (global.get $S) (f32.const 0.16))
          (if (result i32) (i32.eq (local.get $i) (global.get $boom))
            (then (global.get $RED))
            (else (select (global.get $PINK) (global.get $OPEN) (i32.and (local.get $v) (i32.const 5)))))
          (f32.const 1))
        ;; First half: the tile shrinks away. Second half: the content pops in.
        (if (f32.lt (local.get $p) (f32.const 0.5))
          (then (call $tile (local.get $i) (local.get $cx) (local.get $cy)
            (f32.mul (local.get $in) (f32.sub (f32.const 1) (f32.mul (f32.const 4) (f32.mul (local.get $p) (local.get $p))))) (f32.const 0))))
        (local.set $p (call $back (f32.max (f32.const 0)
          (f32.sub (f32.mul (local.get $p) (f32.const 2)) (f32.const 1)))))
        (if (i32.and (local.get $v) (i32.const 1))
          (then
            (call $mineIcon (local.get $cx) (local.get $cy) (local.get $p)
              (select (global.get $WHITE) (global.get $INK) (i32.eq (local.get $i) (global.get $boom))))
            (return)))
        (if (i32.and (local.get $v) (i32.const 4))
          (then ;; wrong flag, struck through
            (call $flagIcon (local.get $cx) (local.get $cy) (f32.const 1)
              (select (global.get $INK) (global.get $WHITE) (f32.gt (local.get $p) (f32.const 0))))
            (local.set $f (f32.mul (local.get $p) (f32.mul (global.get $S) (f32.const 0.27))))
            (call $line (f32.sub (local.get $cx) (local.get $f)) (f32.sub (local.get $cy) (local.get $f))
              (f32.add (local.get $cx) (local.get $f)) (f32.add (local.get $cy) (local.get $f))
              (f32.mul (global.get $S) (f32.const 0.035)) (f32.const 0) (global.get $RED) (f32.const 1))
            (return)))
        (local.set $n (call $around (local.get $i) (i32.const 0)))
        (if (local.get $n)
          (then (call $glyph (local.get $n) (local.get $cx) (local.get $cy) (local.get $p)
            (i32.load offset=4124 (i32.shl (local.get $n) (i32.const 2))))))
        (return)))

    (local.set $lift (call $easeLift (local.get $i)))
    (call $tile (local.get $i) (local.get $cx) (local.get $cy) (local.get $in) (local.get $lift))
    ;; Flags pop in, and shrink away when removed
    (local.set $f (call $prog (call $flagAt (local.get $i)) (f32.const 280)))
    (call $flagIcon (local.get $cx)
      (f32.sub (local.get $cy) (f32.mul (global.get $S)
        (f32.add (f32.const 0.02) (f32.mul (local.get $lift) (f32.const 0.045)))))
      (if (result f32) (i32.and (local.get $v) (i32.const 4))
        (then (call $back (local.get $f)))
        (else (f32.sub (f32.const 1) (local.get $f))))
      (global.get $WHITE)))
  ;; Shock ring on every mine, plus debris from the one that was clicked
  (func $explosions
    (local $i i32) (local $q f32) (local $x f32) (local $y f32) (local $ang f32) (local $r f32)
    (loop $next
      (if (i32.eq (i32.and (i32.load8_u (local.get $i)) (i32.const 3)) (i32.const 3))
        (then
          (local.set $q (call $prog (call $openAt (local.get $i)) (f32.const 450)))
          (if (i32.and (f32.gt (local.get $q) (f32.const 0)) (f32.lt (local.get $q) (f32.const 1)))
            (then (call $line
              (call $centreX (local.get $i)) (call $centreY (local.get $i))
              (call $centreX (local.get $i)) (call $centreY (local.get $i))
              (f32.mul (global.get $S) (f32.add (f32.const 0.2) (f32.mul (local.get $q) (f32.const 0.75))))
              (f32.mul (global.get $S) (f32.const 0.12))
              (global.get $CORAL) (f32.sub (f32.const 1) (local.get $q)))))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $next (i32.lt_u (local.get $i) (i32.const 576))))
    (local.set $q (call $prog (global.get $endAt) (f32.const 800)))
    (if (f32.ge (local.get $q) (f32.const 1)) (then (return)))
    (local.set $x (call $centreX (global.get $boom)))
    (local.set $y (call $centreY (global.get $boom)))
    (local.set $i (i32.const 0))
    (loop $debris
      (local.set $ang (f32.mul (f32.const 6.2831853) (call $noise (local.get $i) (i32.const 5))))
      ;; Fast at first, then slowing down
      (local.set $r (f32.mul
        (f32.mul (global.get $S) (f32.add (f32.const 0.8) (f32.mul (f32.const 2.4) (call $noise (local.get $i) (i32.const 6)))))
        (f32.mul (local.get $q) (f32.sub (f32.const 2) (local.get $q)))))
      (call $dot
        (f32.add (local.get $x) (f32.mul (local.get $r) (call $sin (local.get $ang))))
        (f32.add (local.get $y) (f32.mul (local.get $r) (call $sin (f32.add (local.get $ang) (f32.const 1.5707963)))))
        (f32.mul (f32.mul (global.get $S) (f32.const 0.09)) (f32.sub (f32.const 1) (local.get $q)))
        (select (global.get $CORAL) (global.get $RED) (i32.and (local.get $i) (i32.const 1)))
        (f32.const 1))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $debris (i32.lt_u (local.get $i) (i32.const 32)))))
  ;; Draw one frame. Returns 1 while anything is still moving.
  (func (export "frame") (param $now i32) (result i32)
    (local $r i32) (local $c i32)
    (call $begin (local.get $now))
    (loop $row
      (local.set $c (i32.const 0))
      (loop $col
        (call $drawCell
          (i32.add (i32.shl (i32.add (local.get $r) (i32.const 1)) (i32.const 5))
                   (i32.add (local.get $c) (i32.const 1))))
        (local.set $c (i32.add (local.get $c) (i32.const 1)))
        (br_if $col (i32.lt_u (local.get $c) (global.get $cols))))
      (local.set $r (i32.add (local.get $r) (i32.const 1)))
      (br_if $row (i32.lt_u (local.get $r) (global.get $rows))))
    (if (i32.eq (global.get $state) (i32.const 2)) (then (call $confetti)))
    (if (i32.eq (global.get $state) (i32.const 3)) (then (call $explosions)))
    (call $moving))

  (func $square (param $cx f32) (param $cy f32) (param $half f32) (param $rad f32)
                (param $c i32) (param $a f32)
    (call $box (local.get $cx) (local.get $cy) (local.get $half) (local.get $half)
      (local.get $rad) (local.get $c) (local.get $a)))
