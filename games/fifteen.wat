;; Fifteen puzzle. Tiles are 2x2 units on a 4x4 board.
;; Memory: 8192 = board, 16 bytes, tile number per cell (0 = gap)
;;         8256 = drawn x of each tile (f32), 8320 = drawn y
;;         8448 = hover amount per cell (f32)
  (global $gap (mut i32) (i32.const 15))
  (global $hot (mut i32) (i32.const -1))

  (func $cx (param $i i32) (result f32)
    (f32.add (f32.const 1) (f32.mul (f32.const 2) (call $f (i32.and (local.get $i) (i32.const 3))))))
  (func $cy (param $i i32) (result f32)
    (f32.add (f32.const 1) (f32.mul (f32.const 2) (call $f (i32.shr_u (local.get $i) (i32.const 2))))))

  ;; Push the row or column between a cell and the gap; 0 if not in line
  (func $slide (param $pos i32) (result i32)
    (local $step i32)
    (if (i32.eq (local.get $pos) (global.get $gap)) (then (return (i32.const 0))))
    (if (i32.eq (i32.shr_u (local.get $pos) (i32.const 2)) (i32.shr_u (global.get $gap) (i32.const 2)))
      (then (local.set $step (i32.const 1))))
    (if (i32.eq (i32.and (local.get $pos) (i32.const 3)) (i32.and (global.get $gap) (i32.const 3)))
      (then (local.set $step (i32.const 4))))
    (if (i32.eqz (local.get $step)) (then (return (i32.const 0))))
    (if (i32.lt_s (local.get $pos) (global.get $gap))
      (then (local.set $step (i32.sub (i32.const 0) (local.get $step)))))
    (loop $push
      (i32.store8 offset=8192 (global.get $gap)
        (i32.load8_u offset=8192 (i32.add (global.get $gap) (local.get $step))))
      (global.set $gap (i32.add (global.get $gap) (local.get $step)))
      (global.set $score (i32.add (global.get $score) (i32.const 1)))
      (br_if $push (i32.ne (global.get $gap) (local.get $pos))))
    (i32.store8 offset=8192 (global.get $gap) (i32.const 0))
    (i32.const 1))

  (func $solved (result i32)
    (local $i i32)
    (loop $next
      (if (i32.ne (i32.load8_u offset=8192 (local.get $i)) (i32.add (local.get $i) (i32.const 1)))
        (then (return (i32.const 0))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $next (i32.lt_u (local.get $i) (i32.const 15))))
    (i32.const 1))

  (func $newGame (export "newGame")
    (local $i i32)
    (call $reset)
    (global.set $hot (i32.const -1))
    (loop $fill
      (i32.store8 offset=8192 (local.get $i)
        (i32.and (i32.add (local.get $i) (i32.const 1)) (i32.const 15)))
      ;; Tiles are drawn from their solved places, then glide to the shuffled ones
      (f32.store offset=8260 (i32.shl (local.get $i) (i32.const 2)) (call $cx (local.get $i)))
      (f32.store offset=8324 (i32.shl (local.get $i) (i32.const 2)) (call $cy (local.get $i)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $fill (i32.lt_u (local.get $i) (i32.const 15))))
    (i32.store8 (i32.const 8207) (i32.const 0))
    (global.set $gap (i32.const 15))
    ;; Shuffling with real moves keeps the puzzle solvable
    (local.set $i (i32.const 0))
    (loop $mix
      (drop (call $slide (call $pick (i32.const 16))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $mix (i32.or (i32.lt_u (local.get $i) (i32.const 500)) (call $solved))))
    (global.set $score (i32.const 0)))

  (func (export "init") (param $level i32) (param $seed i32)
    (call $size (i32.const 8) (i32.const 8))
    (call $seed (local.get $seed))
    (call $newGame))

  (func $press (param $pos i32)
    (if (i32.or (i32.lt_s (local.get $pos) (i32.const 0)) (i32.ge_u (global.get $state) (i32.const 2))) (then (return)))
    (if (i32.eqz (call $slide (local.get $pos))) (then (return)))
    (call $play)
    (if (call $solved) (then (call $end (i32.const 2)))))

  (func $at (param $x i32) (param $y i32) (result i32)
    (local.set $x (i32.sub (local.get $x) (global.get $pad)))
    (local.set $y (i32.sub (local.get $y) (global.get $pad)))
    (if (i32.or (i32.ge_u (local.get $x) (i32.shl (global.get $cell) (i32.const 3)))
                (i32.ge_u (local.get $y) (i32.shl (global.get $cell) (i32.const 3))))
      (then (return (i32.const -1))))
    (i32.add
      (i32.shl (i32.div_u (local.get $y) (i32.shl (global.get $cell) (i32.const 1))) (i32.const 2))
      (i32.div_u (local.get $x) (i32.shl (global.get $cell) (i32.const 1)))))

  (func $move (export "move") (param $x i32) (param $y i32)
    (global.set $hot (call $at (local.get $x) (local.get $y))))
  (func (export "down") (param $x i32) (param $y i32)
    (call $move (local.get $x) (local.get $y))
    (call $press (global.get $hot)))
  (func (export "cancel") (global.set $hot (i32.const -1)))

  ;; An arrow moves the neighbouring tile in that direction, into the gap
  (func (export "key") (param $code i32) (param $down i32)
    (local $c i32) (local $r i32)
    (if (i32.or (i32.eqz (local.get $down)) (i32.ge_u (local.get $code) (i32.const 4))) (then (return)))
    (local.set $c (i32.and (global.get $gap) (i32.const 3)))
    (local.set $r (i32.shr_u (global.get $gap) (i32.const 2)))
    (if (i32.eqz (local.get $code)) (then (local.set $c (i32.add (local.get $c) (i32.const 1)))))
    (if (i32.eq (local.get $code) (i32.const 1)) (then (local.set $r (i32.add (local.get $r) (i32.const 1)))))
    (if (i32.eq (local.get $code) (i32.const 2)) (then (local.set $c (i32.sub (local.get $c) (i32.const 1)))))
    (if (i32.eq (local.get $code) (i32.const 3)) (then (local.set $r (i32.sub (local.get $r) (i32.const 1)))))
    (if (i32.or (i32.ge_u (local.get $c) (i32.const 4)) (i32.ge_u (local.get $r) (i32.const 4))) (then (return)))
    (call $press (i32.add (i32.shl (local.get $r) (i32.const 2)) (local.get $c))))

  (func (export "frame") (param $now i32) (result i32)
    (local $i i32) (local $v i32) (local $p i32) (local $x f32) (local $y f32) (local $rate f32)
    (call $begin (local.get $now))
    ;; Slow glide for the shuffle, quick for moves
    (local.set $rate (select (f32.const 0.022) (f32.const 0.009) (global.get $state)))
    (call $ubox (f32.const 4) (f32.const 4) (f32.const 4.1) (f32.const 4.1) (f32.const 0.45) (global.get $SLOT) (f32.const 1))
    (loop $tile
      (local.set $v (i32.load8_u offset=8192 (local.get $i)))
      (local.set $p (i32.shl (local.get $v) (i32.const 2)))
      (if (local.get $v)
        (then
          (local.set $x (call $easeAt (i32.add (i32.const 8256) (local.get $p)) (call $cx (local.get $i)) (local.get $rate)))
          (local.set $y (call $easeAt (i32.add (i32.const 8320) (local.get $p)) (call $cy (local.get $i)) (local.get $rate)))
          (call $tile3d (local.get $x) (local.get $y) (f32.const 0.92) (f32.const 0.92) (f32.const 1)
            (call $easeAt (i32.add (i32.const 8448) (local.get $p))
              (select (f32.const 0.6) (f32.const 0) (i32.and
                (i32.eq (local.get $i) (global.get $hot)) (i32.lt_u (global.get $state) (i32.const 2))))
              (f32.const 0.02))
            ;; Shade depends on the number, so a solved board is one smooth ramp
            (call $mix (global.get $TILE_A) (global.get $TILE_B) (f32.mul (f32.const 0.1666666)
              (call $f (i32.add
                (i32.and (i32.sub (local.get $v) (i32.const 1)) (i32.const 3))
                (i32.shr_u (i32.sub (local.get $v) (i32.const 1)) (i32.const 2)))))))
          (call $number (local.get $v) (local.get $x) (f32.sub (local.get $y) (f32.const 0.04))
            (f32.const 1.5) (global.get $WHITE))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $tile (i32.lt_u (local.get $i) (i32.const 16))))
    (call $done))
