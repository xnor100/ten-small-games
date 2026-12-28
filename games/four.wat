;; Four in a row against the computer.
;; Each side is a 64-bit board: bit = column * 7 + height, 7 bits per column
;; with the top one always empty, so shifts by 1, 6, 7 and 8 never wrap.
  (data (i32.const 8192) "\01\06\07\08")          ;; line directions
  (data (i32.const 8200) "\03\02\04\01\05\00\06") ;; search centre columns first
  (global $you (mut i64) (i64.const 0))
  (global $cpu (mut i64) (i64.const 0))
  (global $line (mut i64) (i64.const 0))   ;; the winning discs
  (global $turn (mut i32) (i32.const 1))   ;; 1 you, 2 computer
  (global $fell (mut i32) (i32.const -1))  ;; bit of the falling disc
  (global $dropAt (mut i32) (i32.const 0))
  (global $aiAt (mut i32) (i32.const 0))
  (global $hot (mut i32) (i32.const -1))
  (global $hotX (mut f32) (f32.const 3.5))
  (global $wins (mut i32) (i32.const 0))
  (global $losses (mut i32) (i32.const 0))

  ;; stat 0 = your wins, 1 = computer wins, 2 = whose turn
  (func (export "stat") (param $i i32) (result i32)
    (if (i32.eqz (local.get $i)) (then (return (global.get $wins))))
    (select (global.get $losses) (global.get $turn) (i32.eq (local.get $i) (i32.const 1))))

  (func $newGame (export "newGame")
    (call $reset)
    (global.set $you (i64.const 0))
    (global.set $cpu (i64.const 0))
    (global.set $line (i64.const 0))
    (global.set $turn (i32.const 1))
    (global.set $fell (i32.const -1)))

  (func (export "init") (param $level i32) (param $seed i32)
    (call $size (i32.const 7) (i32.const 7))
    (call $seed (local.get $seed))
    (call $newGame))

  ;; All discs that belong to a line of four
  (func $fours (param $b i64) (result i64)
    (local $k i32) (local $d i64) (local $m i64) (local $out i64)
    (loop $next
      (local.set $d (i64.load8_u offset=8192 (local.get $k)))
      (local.set $m (i64.and (local.get $b) (i64.shr_u (local.get $b) (local.get $d))))
      (local.set $m (i64.and (local.get $m) (i64.shr_u (local.get $m) (i64.shl (local.get $d) (i64.const 1)))))
      (local.set $m (i64.or (local.get $m) (i64.shl (local.get $m) (local.get $d))))
      (local.set $out (i64.or (local.get $out) (i64.or (local.get $m)
        (i64.shl (local.get $m) (i64.shl (local.get $d) (i64.const 1))))))
      (local.set $k (i32.add (local.get $k) (i32.const 1)))
      (br_if $next (i32.lt_u (local.get $k) (i32.const 4))))
    (local.get $out))

  ;; Lowest free bit of a column, 0 when full. Adding the bottom bit carries
  ;; up through the discs already there.
  (func $slot (param $all i64) (param $c i32) (result i64)
    (local $s i64)
    (local.set $s (i64.extend_i32_u (i32.mul (local.get $c) (i32.const 7))))
    (i64.and
      (i64.add (local.get $all) (i64.shl (i64.const 1) (local.get $s)))
      (i64.and (i64.shl (i64.const 0x3f) (local.get $s)) (i64.xor (local.get $all) (i64.const -1)))))

  ;; Discs near the centre take part in more lines
  (func $weigh (param $b i64) (result i32)
    (i32.wrap_i64 (i64.add (i64.add
      (i64.mul (i64.const 3) (i64.popcnt (i64.and (local.get $b) (i64.const 0x7e00000))))
      (i64.mul (i64.const 2) (i64.popcnt (i64.and (local.get $b) (i64.const 0x3f00fc000)))))
      (i64.popcnt (i64.and (local.get $b) (i64.const 0x1f800001f80))))))

  ;; Negamax with alpha-beta; score from the side to move
  (func $search (param $me i64) (param $them i64) (param $depth i32) (param $alpha i32) (param $beta i32) (result i32)
    (local $k i32) (local $m i64) (local $v i32) (local $moved i32)
    (if (i32.eqz (local.get $depth))
      (then (return (i32.sub (call $weigh (local.get $me)) (call $weigh (local.get $them))))))
    (loop $next
      (local.set $m (call $slot (i64.or (local.get $me) (local.get $them)) (i32.load8_u offset=8200 (local.get $k))))
      (if (i64.ne (local.get $m) (i64.const 0))
        (then
          (local.set $moved (i32.const 1))
          (local.set $m (i64.or (local.get $m) (local.get $me)))
          ;; Quicker wins score higher
          (local.set $v (if (result i32) (i64.ne (call $fours (local.get $m)) (i64.const 0))
            (then (i32.add (i32.const 1000) (local.get $depth)))
            (else (i32.sub (i32.const 0) (call $search (local.get $them) (local.get $m)
              (i32.sub (local.get $depth) (i32.const 1))
              (i32.sub (i32.const 0) (local.get $beta)) (i32.sub (i32.const 0) (local.get $alpha)))))))
          (if (i32.ge_s (local.get $v) (local.get $beta)) (then (return (local.get $v))))
          (if (i32.gt_s (local.get $v) (local.get $alpha)) (then (local.set $alpha (local.get $v))))))
      (local.set $k (i32.add (local.get $k) (i32.const 1)))
      (br_if $next (i32.lt_u (local.get $k) (i32.const 7))))
    (select (local.get $alpha) (i32.const 0) (local.get $moved)))

  ;; Best column for the computer, with a little randomness between equals
  (func $choose (result i32)
    (local $k i32) (local $m i64) (local $v i32) (local $best i32) (local $col i32)
    (local.set $best (i32.const -100000))
    (loop $next
      (local.set $m (call $slot (i64.or (global.get $you) (global.get $cpu)) (i32.load8_u offset=8200 (local.get $k))))
      (if (i64.ne (local.get $m) (i64.const 0))
        (then
          (local.set $m (i64.or (local.get $m) (global.get $cpu)))
          (local.set $v (if (result i32) (i64.ne (call $fours (local.get $m)) (i64.const 0))
            (then (i32.const 5000))
            (else (i32.sub (i32.const 0)
              (call $search (global.get $you) (local.get $m) (i32.const 5) (i32.const -100000) (i32.const 100000))))))
          (local.set $v (i32.add (i32.shl (local.get $v) (i32.const 2)) (call $pick (i32.const 4))))
          (if (i32.gt_s (local.get $v) (local.get $best))
            (then
              (local.set $best (local.get $v))
              (local.set $col (i32.load8_u offset=8200 (local.get $k)))))))
      (local.set $k (i32.add (local.get $k) (i32.const 1)))
      (br_if $next (i32.lt_u (local.get $k) (i32.const 7))))
    (local.get $col))

  (func $drop (param $c i32)
    (local $m i64) (local $side i64)
    (local.set $m (call $slot (i64.or (global.get $you) (global.get $cpu)) (local.get $c)))
    (if (i64.eqz (local.get $m)) (then (return)))
    (call $play)
    (global.set $fell (i32.wrap_i64 (i64.ctz (local.get $m))))
    (global.set $dropAt (global.get $now))
    (call $busyUntil (i32.add (global.get $now) (i32.const 900)))
    (if (i32.eq (global.get $turn) (i32.const 1))
      (then
        (global.set $you (i64.or (global.get $you) (local.get $m)))
        (local.set $side (global.get $you)))
      (else
        (global.set $cpu (i64.or (global.get $cpu) (local.get $m)))
        (local.set $side (global.get $cpu))))
    (global.set $line (call $fours (local.get $side)))
    (if (i64.ne (global.get $line) (i64.const 0))
      (then
        (if (i32.eq (global.get $turn) (i32.const 1))
          (then (global.set $wins (i32.add (global.get $wins) (i32.const 1))) (call $end (i32.const 2)))
          (else (global.set $losses (i32.add (global.get $losses) (i32.const 1))) (call $end (i32.const 3))))
        ;; Celebrate once the disc has landed
        (global.set $endAt (i32.add (global.get $now) (i32.const 500)))
        (call $busyUntil (i32.add (global.get $endAt) (i32.const 3000)))
        (return)))
    (if (i64.eq (i64.popcnt (i64.or (global.get $you) (global.get $cpu))) (i64.const 42))
      (then (call $end (i32.const 4)) (return)))
    (global.set $turn (i32.sub (i32.const 3) (global.get $turn)))
    (if (i32.eq (global.get $turn) (i32.const 2))
      (then
        (global.set $aiAt (i32.add (global.get $now) (i32.const 750)))
        (call $busyUntil (i32.add (global.get $aiAt) (i32.const 100))))))

  (func $press
    (if (i32.or (i32.lt_s (global.get $hot) (i32.const 0))
          (i32.or (i32.ge_u (global.get $state) (i32.const 2)) (i32.ne (global.get $turn) (i32.const 1))))
      (then (return)))
    (call $drop (global.get $hot)))

  (func $move (export "move") (param $x i32) (param $y i32)
    (local.set $x (i32.sub (local.get $x) (global.get $pad)))
    (global.set $hot (select (i32.div_u (local.get $x) (global.get $cell)) (i32.const -1)
      (i32.lt_u (local.get $x) (i32.mul (global.get $cell) (i32.const 7))))))
  (func (export "down") (param $x i32) (param $y i32) (call $move (local.get $x) (local.get $y)))
  (func (export "up") (param $x i32) (param $y i32)
    (call $move (local.get $x) (local.get $y))
    (call $press))
  (func (export "cancel") (global.set $hot (i32.const -1)))
  (func (export "key") (param $code i32) (param $down i32)
    (if (i32.eqz (local.get $down)) (then (return)))
    (if (i32.lt_s (global.get $hot) (i32.const 0)) (then (global.set $hot (i32.const 3)) (return)))
    (if (i32.eqz (local.get $code))
      (then (global.set $hot (i32.sub (global.get $hot) (i32.gt_s (global.get $hot) (i32.const 0))))))
    (if (i32.eq (local.get $code) (i32.const 2))
      (then (global.set $hot (i32.add (global.get $hot) (i32.lt_s (global.get $hot) (i32.const 6))))))
    (if (i32.and (i32.eq (local.get $down) (i32.const 1)) (i32.ge_u (local.get $code) (i32.const 3)))
      (then (call $press))))

  ;; Paint the pixels of an n x n square that lie outside a circle. A whole cell
  ;; gives a hole in the board; a small square at a corner rounds that corner.
  (func $outside (param $x0 i32) (param $y i32) (param $n i32)
                 (param $cx f32) (param $cy f32) (param $r f32) (param $c i32)
    (local $x i32) (local $i i32) (local $j i32) (local $dx f32) (local $dy f32)
    (loop $row
      (local.set $i (i32.const 0))
      (local.set $x (local.get $x0))
      (loop $col
        (local.set $dx (f32.sub (f32.add (call $f (local.get $x)) (f32.const 0.5)) (local.get $cx)))
        (local.set $dy (f32.sub (f32.add (call $f (local.get $y)) (f32.const 0.5)) (local.get $cy)))
        (call $plot (call $addr (local.get $x) (local.get $y))
          (f32.sub (local.get $r) (f32.sqrt (f32.add
            (f32.mul (local.get $dx) (local.get $dx)) (f32.mul (local.get $dy) (local.get $dy)))))
          (local.get $c) (f32.const 1))
        (local.set $x (i32.add (local.get $x) (i32.const 1)))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br_if $col (i32.lt_u (local.get $i) (local.get $n))))
      (local.set $y (i32.add (local.get $y) (i32.const 1)))
      (local.set $j (i32.add (local.get $j) (i32.const 1)))
      (br_if $row (i32.lt_u (local.get $j) (local.get $n)))))

  ;; Round one corner of the board: right and bottom are 0 or 1
  (func $corner (param $right i32) (param $bottom i32)
    (local $n i32) (local $x i32) (local $y i32)
    (local.set $n (i32.div_u (global.get $cell) (i32.const 4)))
    (local.set $x (i32.add (global.get $pad) (i32.mul (local.get $right)
      (i32.sub (i32.mul (global.get $cell) (i32.const 7)) (local.get $n)))))
    (local.set $y (i32.add (i32.add (global.get $pad) (global.get $cell)) (i32.mul (local.get $bottom)
      (i32.sub (i32.mul (global.get $cell) (i32.const 6)) (local.get $n)))))
    (call $outside (local.get $x) (local.get $y) (local.get $n)
      (call $f (i32.add (local.get $x) (i32.mul (local.get $n) (i32.eqz (local.get $right)))))
      (call $f (i32.add (local.get $y) (i32.mul (local.get $n) (i32.eqz (local.get $bottom)))))
      (call $f (local.get $n)) (global.get $PAGE)))

  ;; Height above its resting place, in rows: fall, then one small bounce
  (func $falling (param $rows f32) (result f32)
    (local $t f32) (local $q f32)
    (if (i32.eqz (global.get $motion)) (then (return (f32.const 0))))
    (local.set $t (f32.convert_i32_s (i32.sub (global.get $now) (global.get $dropAt))))
    (local.set $q (f32.mul (f32.mul (local.get $t) (local.get $t)) (f32.const 0.00004)))
    (if (f32.lt (local.get $q) (local.get $rows)) (then (return (f32.sub (local.get $rows) (local.get $q)))))
    (local.set $t (f32.div (f32.sub (local.get $t) (f32.sqrt (f32.mul (local.get $rows) (f32.const 25000)))) (f32.const 180)))
    (if (f32.ge (local.get $t) (f32.const 1)) (then (return (f32.const 0))))
    (f32.mul (f32.mul (f32.const 0.09) (local.get $rows))
      (f32.mul (local.get $t) (f32.sub (f32.const 1) (local.get $t)))))

  (func (export "frame") (param $now i32) (result i32)
    (local $i i32) (local $c i32) (local $r i32) (local $x f32) (local $y f32) (local $bit i64) (local $mine i32)
    (call $begin (local.get $now))
    (if (i32.and (i32.eq (global.get $state) (i32.const 1)) (i32.eq (global.get $turn) (i32.const 2)))
      (then (if (i32.ge_s (global.get $now) (global.get $aiAt)) (then (call $drop (call $choose))))))
    ;; Your next disc waits above the column under the pointer
    (if (i32.and (i32.and (i32.ge_s (global.get $hot) (i32.const 0)) (i32.eq (global.get $turn) (i32.const 1)))
                 (i32.lt_u (global.get $state) (i32.const 2)))
      (then
        (global.set $hotX (call $ease (global.get $hotX) (f32.add (call $f (global.get $hot)) (f32.const 0.5)) (f32.const 0.025)))
        (call $disc (global.get $hotX) (f32.const 0.45) (f32.const 0.38) (global.get $CORAL))))
    ;; Discs go behind the board
    (loop $discs
      (local.set $c (i32.div_u (local.get $i) (i32.const 7)))
      (local.set $r (i32.rem_u (local.get $i) (i32.const 7)))
      (local.set $bit (i64.shl (i64.const 1) (i64.extend_i32_u (local.get $i))))
      (local.set $mine (i64.ne (i64.and (global.get $you) (local.get $bit)) (i64.const 0)))
      (local.set $x (f32.add (call $f (local.get $c)) (f32.const 0.5)))
      (local.set $y (f32.sub (f32.const 6.5) (call $f (local.get $r))))
      (if (i64.ne (i64.and (i64.or (global.get $you) (global.get $cpu)) (local.get $bit)) (i64.const 0))
        (then
          (if (i32.eq (local.get $i) (global.get $fell))
            (then (local.set $y (f32.sub (local.get $y) (call $falling (local.get $y))))))
          (call $disc (local.get $x) (local.get $y) (f32.const 0.42)
            (select (global.get $CORAL) (call $pal (i32.const 2)) (local.get $mine)))
          ;; Winning line pulses
          (if (i64.ne (i64.and (global.get $line) (local.get $bit)) (i64.const 0))
            (then (call $udot (local.get $x) (local.get $y)
              (f32.add (f32.const 0.15) (f32.mul (f32.const 0.06) (call $sin
                (f32.mul (f32.const 25) (call $prog (global.get $endAt) (f32.const 3000))))))
              (global.get $WHITE) (f32.const 0.95))))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $discs (i32.lt_u (local.get $i) (i32.const 49))))
    (local.set $i (i32.const 0))
    (loop $holes
      (local.set $c (i32.rem_u (local.get $i) (i32.const 7)))
      (local.set $r (i32.div_u (local.get $i) (i32.const 7)))
      (call $outside
        (i32.add (global.get $pad) (i32.mul (local.get $c) (global.get $cell)))
        (i32.add (global.get $pad) (i32.mul (i32.add (local.get $r) (i32.const 1)) (global.get $cell)))
        (global.get $cell)
        (call $px (f32.add (call $f (local.get $c)) (f32.const 0.5)))
        (call $px (f32.add (call $f (local.get $r)) (f32.const 1.5)))
        (f32.mul (global.get $S) (f32.const 0.4))
        (call $mix (global.get $TILE_A) (global.get $TILE_B)
          (f32.div (call $f (i32.add (local.get $c) (local.get $r))) (f32.const 11))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $holes (i32.lt_u (local.get $i) (i32.const 42))))
    (call $corner (i32.const 0) (i32.const 0))
    (call $corner (i32.const 1) (i32.const 0))
    (call $corner (i32.const 0) (i32.const 1))
    (call $corner (i32.const 1) (i32.const 1))
    (call $done))
