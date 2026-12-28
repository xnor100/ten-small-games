;; Reversi against the computer.
;; Memory: 8192 = board, 10x10 bytes with a border: 0 empty, 1 you, 2 computer, 3 border
;;         8300 = 8 directions, 8320 = square values by distance from the edge
;;         8400 = ms when a square last changed (i32 each)
;;         8800 = side the square showed before that change
;;         9000 / 9200 = board copies for the search
  (data (i32.const 8300) "\f5\f6\f7\ff\01\09\0a\0b")
  (data (i32.const 8320) "\64\ec\0a\05\ec\ce\fe\fe\0a\fe\01\00\05\fe\00\00")
  (global $turn (mut i32) (i32.const 1))
  (global $passed (mut i32) (i32.const 0)) ;; side that just had no move
  (global $aiAt (mut i32) (i32.const 0))
  (global $hot (mut i32) (i32.const 0))
  (global $you (mut i32) (i32.const 2))
  (global $cpu (mut i32) (i32.const 2))

  ;; stat 0 = your discs, 1 = computer discs, 2 = whose turn, 3 = who passed
  (func (export "stat") (param $i i32) (result i32)
    (if (i32.eqz (local.get $i)) (then (return (global.get $you))))
    (if (i32.eq (local.get $i) (i32.const 1)) (then (return (global.get $cpu))))
    (select (global.get $turn) (global.get $passed) (i32.eq (local.get $i) (i32.const 2))))

  (func $at (param $i i32) (result i32) (i32.load8_u offset=8192 (local.get $i)))

  ;; Put a disc down, noting when and what was there for the animation
  (func $set (param $i i32) (param $side i32) (param $late i32)
    (i32.store8 offset=8800 (local.get $i) (call $at (local.get $i)))
    (i32.store8 offset=8192 (local.get $i) (local.get $side))
    (i32.store offset=8400 (i32.shl (local.get $i) (i32.const 2)) (i32.add (global.get $now) (local.get $late))))

  (func $newGame (export "newGame")
    (local $r i32)
    (call $reset)
    (memory.fill (i32.const 8192) (i32.const 3) (i32.const 100))
    (local.set $r (i32.const 11))
    (loop $row
      (memory.fill (i32.add (i32.const 8192) (local.get $r)) (i32.const 0) (i32.const 8))
      (local.set $r (i32.add (local.get $r) (i32.const 10)))
      (br_if $row (i32.lt_u (local.get $r) (i32.const 90))))
    (call $set (i32.const 44) (i32.const 2) (i32.const 300))
    (call $set (i32.const 45) (i32.const 1) (i32.const 380))
    (call $set (i32.const 54) (i32.const 1) (i32.const 460))
    (call $set (i32.const 55) (i32.const 2) (i32.const 540))
    (global.set $turn (i32.const 1))
    (global.set $passed (i32.const 0))
    (global.set $hot (i32.const 0))
    (call $count))

  (func (export "init") (param $level i32) (param $seed i32)
    (call $size (i32.const 8) (i32.const 8))
    (call $seed (local.get $seed))
    (call $newGame))

  (func $count
    (local $i i32)
    (global.set $you (i32.const 0))
    (global.set $cpu (i32.const 0))
    (loop $next
      (global.set $you (i32.add (global.get $you) (i32.eq (call $at (local.get $i)) (i32.const 1))))
      (global.set $cpu (i32.add (global.get $cpu) (i32.eq (call $at (local.get $i)) (i32.const 2))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $next (i32.lt_u (local.get $i) (i32.const 100)))))

  ;; Discs a move would turn. mode: 0 only count, 1 play silently, 2 play and animate
  (func $try (param $i i32) (param $side i32) (param $mode i32) (result i32)
    (local $k i32) (local $d i32) (local $j i32) (local $n i32) (local $total i32)
    (if (call $at (local.get $i)) (then (return (i32.const 0))))
    (loop $dirs
      (local.set $d (i32.load8_s offset=8300 (local.get $k)))
      (local.set $j (i32.add (local.get $i) (local.get $d)))
      (local.set $n (i32.const 0))
      (block $stop (loop $run
        (br_if $stop (i32.ne (call $at (local.get $j)) (i32.sub (i32.const 3) (local.get $side))))
        (local.set $j (i32.add (local.get $j) (local.get $d)))
        (local.set $n (i32.add (local.get $n) (i32.const 1)))
        (br $run)))
      (if (i32.and (i32.ne (local.get $n) (i32.const 0)) (i32.eq (call $at (local.get $j)) (local.get $side)))
        (then
          (local.set $total (i32.add (local.get $total) (local.get $n)))
          (if (local.get $mode)
            (then
              (loop $back
                (local.set $j (i32.sub (local.get $j) (local.get $d)))
                (if (i32.eq (local.get $mode) (i32.const 2))
                  (then (call $set (local.get $j) (local.get $side)
                    (i32.add (i32.const 80) (i32.mul (local.get $n) (i32.const 70)))))
                  (else (i32.store8 offset=8192 (local.get $j) (local.get $side))))
                (local.set $n (i32.sub (local.get $n) (i32.const 1)))
                (br_if $back (local.get $n)))))))
      (local.set $k (i32.add (local.get $k) (i32.const 1)))
      (br_if $dirs (i32.lt_u (local.get $k) (i32.const 8))))
    (if (i32.and (i32.ne (local.get $total) (i32.const 0)) (i32.ne (local.get $mode) (i32.const 0)))
      (then
        (if (i32.eq (local.get $mode) (i32.const 2))
          (then (call $set (local.get $i) (local.get $side) (i32.const 0)))
          (else (i32.store8 offset=8192 (local.get $i) (local.get $side))))))
    (local.get $total))

  (func $hasMove (param $side i32) (result i32)
    (local $i i32)
    (local.set $i (i32.const 11))
    (loop $next
      (if (call $try (local.get $i) (local.get $side) (i32.const 0)) (then (return (i32.const 1))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $next (i32.lt_u (local.get $i) (i32.const 89))))
    (i32.const 0))

  ;; Distance of a 1..8 coordinate from the nearer edge, 0..3
  (func $edge (param $v i32) (result i32)
    (local.set $v (i32.sub (local.get $v) (i32.const 1)))
    (select (local.get $v) (i32.sub (i32.const 7) (local.get $v)) (i32.lt_u (local.get $v) (i32.const 4))))

  ;; Board value for the computer: corners are gold, squares next to them poison
  (func $value (result i32)
    (local $i i32) (local $v i32) (local $w i32) (local $sum i32)
    (local.set $i (i32.const 11))
    (loop $next
      (local.set $v (call $at (local.get $i)))
      (if (i32.and (i32.ne (local.get $v) (i32.const 0)) (i32.ne (local.get $v) (i32.const 3)))
        (then
          (local.set $w (i32.load8_s offset=8320 (i32.add
            (i32.shl (call $edge (i32.div_u (local.get $i) (i32.const 10))) (i32.const 2))
            (call $edge (i32.rem_u (local.get $i) (i32.const 10))))))
          (local.set $sum (i32.add (local.get $sum)
            (select (local.get $w) (i32.sub (i32.const 0) (local.get $w)) (i32.eq (local.get $v) (i32.const 2)))))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $next (i32.lt_u (local.get $i) (i32.const 89))))
    (local.get $sum))

  ;; Pick the move whose best answer hurts least
  (func $choose (result i32)
    (local $i i32) (local $j i32) (local $v i32) (local $worst i32) (local $best i32) (local $move i32)
    (local.set $best (i32.const -100000))
    (memory.copy (i32.const 9000) (i32.const 8192) (i32.const 100))
    (local.set $i (i32.const 11))
    (loop $moves
      (if (call $try (local.get $i) (i32.const 2) (i32.const 1))
        (then
          (memory.copy (i32.const 9200) (i32.const 8192) (i32.const 100))
          ;; Leaving no answer at all is worth a bonus
          (local.set $worst (i32.add (call $value) (i32.const 60)))
          (local.set $v (i32.const 100000))
          (local.set $j (i32.const 11))
          (loop $answers
            (if (call $try (local.get $j) (i32.const 1) (i32.const 1))
              (then
                (local.set $v (select (local.get $v) (call $value) (i32.lt_s (local.get $v) (call $value))))
                (memory.copy (i32.const 8192) (i32.const 9200) (i32.const 100))))
            (local.set $j (i32.add (local.get $j) (i32.const 1)))
            (br_if $answers (i32.lt_u (local.get $j) (i32.const 89))))
          (if (i32.ne (local.get $v) (i32.const 100000)) (then (local.set $worst (local.get $v))))
          (memory.copy (i32.const 8192) (i32.const 9000) (i32.const 100))
          (local.set $worst (i32.add (local.get $worst) (call $pick (i32.const 3))))
          (if (i32.gt_s (local.get $worst) (local.get $best))
            (then (local.set $best (local.get $worst)) (local.set $move (local.get $i))))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $moves (i32.lt_u (local.get $i) (i32.const 89))))
    (local.get $move))

  (func $place (param $i i32)
    (local $other i32)
    (if (i32.eqz (call $try (local.get $i) (global.get $turn) (i32.const 2))) (then (return)))
    (call $play)
    (call $count)
    (call $busyUntil (i32.add (global.get $now) (i32.const 1100)))
    (local.set $other (i32.sub (i32.const 3) (global.get $turn)))
    (global.set $passed (i32.const 0))
    (if (call $hasMove (local.get $other))
      (then (global.set $turn (local.get $other)))
      (else
        (if (call $hasMove (global.get $turn))
          (then (global.set $passed (local.get $other)))
          (else
            (call $end (select (i32.const 4)
              (select (i32.const 2) (i32.const 3) (i32.gt_u (global.get $you) (global.get $cpu)))
              (i32.eq (global.get $you) (global.get $cpu))))
            (return)))))
    (if (i32.eq (global.get $turn) (i32.const 2))
      (then
        (global.set $aiAt (i32.add (global.get $now) (i32.const 950)))
        (call $busyUntil (i32.add (global.get $aiAt) (i32.const 100))))))

  (func $press
    (if (i32.and (i32.ne (global.get $hot) (i32.const 0))
          (i32.and (i32.lt_u (global.get $state) (i32.const 2)) (i32.eq (global.get $turn) (i32.const 1))))
      (then (call $place (global.get $hot)))))

  (func $move (export "move") (param $x i32) (param $y i32)
    (local.set $x (i32.sub (local.get $x) (global.get $pad)))
    (local.set $y (i32.sub (local.get $y) (global.get $pad)))
    (global.set $hot (i32.const 0))
    (if (i32.and (i32.lt_u (local.get $x) (i32.shl (global.get $cell) (i32.const 3)))
                 (i32.lt_u (local.get $y) (i32.shl (global.get $cell) (i32.const 3))))
      (then (global.set $hot (i32.add (i32.const 11) (i32.add
        (i32.mul (i32.div_u (local.get $y) (global.get $cell)) (i32.const 10))
        (i32.div_u (local.get $x) (global.get $cell))))))))
  (func (export "down") (param $x i32) (param $y i32) (call $move (local.get $x) (local.get $y)))
  (func (export "up") (param $x i32) (param $y i32)
    (call $move (local.get $x) (local.get $y))
    (call $press))
  (func (export "cancel") (global.set $hot (i32.const 0)))

  ;; Arrows move the highlight, action plays there
  (func (export "key") (param $code i32) (param $down i32)
    (local $to i32)
    (if (i32.eqz (local.get $down)) (then (return)))
    (if (i32.eqz (global.get $hot)) (then (global.set $hot (i32.const 34)) (return)))
    (if (i32.eq (local.get $code) (i32.const 4))
      (then (if (i32.eq (local.get $down) (i32.const 1)) (then (call $press))) (return)))
    (local.set $to (i32.add (global.get $hot) (i32.add
      (i32.sub (i32.eq (local.get $code) (i32.const 2)) (i32.eqz (local.get $code)))
      (i32.mul (i32.const 10) (i32.sub (i32.eq (local.get $code) (i32.const 3)) (i32.eq (local.get $code) (i32.const 1)))))))
    (if (i32.ne (call $at (local.get $to)) (i32.const 3)) (then (global.set $hot (local.get $to)))))

  (func $colour (param $side i32) (result i32)
    (select (global.get $CORAL) (global.get $TILE_B) (i32.eq (local.get $side) (i32.const 1))))

  (func (export "frame") (param $now i32) (result i32)
    (local $i i32) (local $v i32) (local $was i32) (local $x f32) (local $y f32) (local $p f32) (local $can i32) (local $hot i32)
    (call $begin (local.get $now))
    (if (i32.and (i32.eq (global.get $state) (i32.const 1)) (i32.eq (global.get $turn) (i32.const 2)))
      (then (if (i32.ge_s (global.get $now) (global.get $aiAt)) (then (call $place (call $choose))))))
    (local.set $i (i32.const 11))
    (loop $squares
      (local.set $v (call $at (local.get $i)))
      (if (i32.ne (local.get $v) (i32.const 3))
        (then
          (local.set $x (f32.sub (call $f (i32.rem_u (local.get $i) (i32.const 10))) (f32.const 0.5)))
          (local.set $y (f32.sub (call $f (i32.div_u (local.get $i) (i32.const 10))) (f32.const 0.5)))
          (local.set $can (i32.and
            (i32.and (i32.lt_u (global.get $state) (i32.const 2)) (i32.eq (global.get $turn) (i32.const 1)))
            (i32.ne (call $try (local.get $i) (i32.const 1) (i32.const 0)) (i32.const 0))))
          (local.set $hot (i32.and (i32.eq (local.get $i) (global.get $hot)) (i32.lt_u (global.get $state) (i32.const 2))))
          (call $ubox (local.get $x) (local.get $y)
            (f32.mul (f32.const 0.46) (call $intro (i32.shr_u (local.get $i) (i32.const 2))))
            (f32.mul (f32.const 0.46) (call $intro (i32.shr_u (local.get $i) (i32.const 2))))
            (f32.const 0.14) (select (global.get $SLOT) (global.get $OPEN) (local.get $hot)) (f32.const 1))
          (if (local.get $v)
            (then
              ;; First half shrinks the old disc, second half grows the new one
              (local.set $was (i32.load8_u offset=8800 (local.get $i)))
              (local.set $p (call $prog (i32.load offset=8400 (i32.shl (local.get $i) (i32.const 2))) (f32.const 360)))
              (if (f32.lt (local.get $p) (f32.const 0.4))
                (then (if (local.get $was)
                  (then (call $disc (local.get $x) (local.get $y)
                    (f32.mul (f32.const 0.37) (f32.sub (f32.const 1) (f32.mul (local.get $p) (f32.const 2.5))))
                    (call $colour (local.get $was))))))
                (else (call $disc (local.get $x) (local.get $y)
                  (f32.mul (f32.const 0.37) (call $back (f32.div (f32.sub (local.get $p) (f32.const 0.4)) (f32.const 0.6))))
                  (call $colour (local.get $v))))))
            (else
              ;; Dots show where you may play; the pointer previews the disc
              (if (local.get $can)
                (then (call $udot (local.get $x) (local.get $y)
                  (select (f32.const 0.37) (f32.const 0.1) (local.get $hot))
                  (global.get $CORAL) (select (f32.const 0.45) (f32.const 0.7) (local.get $hot)))))))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $squares (i32.lt_u (local.get $i) (i32.const 89))))
    (call $done))
