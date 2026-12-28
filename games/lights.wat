;; Lights: a press flips a lamp and its neighbours; turn them all off.
;; 5x5 lamps, 2x2 units each.
;; Memory: 8192 = lamps, 25 bytes
;;         8256 = drawn brightness (f32), 8384 = hover (f32), 8512 = flipped at (i32)
  (global $hot (mut i32) (i32.const -1))

  (func $flip (param $x i32) (param $y i32) (param $late i32)
    (local $i i32)
    (if (i32.or (i32.ge_u (local.get $x) (i32.const 5)) (i32.ge_u (local.get $y) (i32.const 5))) (then (return)))
    (local.set $i (i32.add (i32.mul (local.get $y) (i32.const 5)) (local.get $x)))
    (i32.store8 offset=8192 (local.get $i) (i32.xor (i32.load8_u offset=8192 (local.get $i)) (i32.const 1)))
    (i32.store offset=8512 (i32.shl (local.get $i) (i32.const 2)) (i32.add (global.get $now) (local.get $late))))

  (func $cross (param $i i32)
    (local $x i32) (local $y i32)
    (local.set $x (i32.rem_u (local.get $i) (i32.const 5)))
    (local.set $y (i32.div_u (local.get $i) (i32.const 5)))
    (call $flip (local.get $x) (local.get $y) (i32.const 0))
    (call $flip (i32.sub (local.get $x) (i32.const 1)) (local.get $y) (i32.const 70))
    (call $flip (i32.add (local.get $x) (i32.const 1)) (local.get $y) (i32.const 70))
    (call $flip (local.get $x) (i32.sub (local.get $y) (i32.const 1)) (i32.const 70))
    (call $flip (local.get $x) (i32.add (local.get $y) (i32.const 1)) (i32.const 70)))

  (func $dark (result i32)
    (local $i i32)
    (loop $next
      (if (i32.load8_u offset=8192 (local.get $i)) (then (return (i32.const 0))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $next (i32.lt_u (local.get $i) (i32.const 25))))
    (i32.const 1))

  (func $newGame (export "newGame")
    (local $n i32)
    (call $reset)
    (global.set $hot (i32.const -1))
    (memory.fill (i32.const 8192) (i32.const 0) (i32.const 448))
    ;; Random presses from a dark board can always be undone
    (loop $press
      (call $cross (call $pick (i32.const 25)))
      (local.set $n (i32.add (local.get $n) (i32.const 1)))
      (br_if $press (i32.or (i32.lt_u (local.get $n) (i32.const 9)) (call $dark))))
    (local.set $n (i32.const 0))
    (loop $still
      (i32.store offset=8512 (local.get $n) (i32.sub (global.get $now) (i32.const 10000)))
      (local.set $n (i32.add (local.get $n) (i32.const 4)))
      (br_if $still (i32.lt_u (local.get $n) (i32.const 100)))))

  (func (export "init") (param $level i32) (param $seed i32)
    (call $size (i32.const 10) (i32.const 10))
    (call $seed (local.get $seed))
    (call $newGame))

  (func $press (param $i i32)
    (if (i32.or (i32.lt_s (local.get $i) (i32.const 0)) (i32.ge_u (global.get $state) (i32.const 2))) (then (return)))
    (call $play)
    (call $cross (local.get $i))
    (call $busyUntil (i32.add (global.get $now) (i32.const 500)))
    (global.set $score (i32.add (global.get $score) (i32.const 1)))
    (if (call $dark) (then (call $end (i32.const 2)))))

  (func $at (param $x i32) (param $y i32) (result i32)
    (local.set $x (i32.sub (local.get $x) (global.get $pad)))
    (local.set $y (i32.sub (local.get $y) (global.get $pad)))
    (if (i32.or (i32.ge_u (local.get $x) (i32.mul (global.get $cell) (i32.const 10)))
                (i32.ge_u (local.get $y) (i32.mul (global.get $cell) (i32.const 10))))
      (then (return (i32.const -1))))
    (i32.add
      (i32.mul (i32.div_u (local.get $y) (i32.shl (global.get $cell) (i32.const 1))) (i32.const 5))
      (i32.div_u (local.get $x) (i32.shl (global.get $cell) (i32.const 1)))))

  (func $move (export "move") (param $x i32) (param $y i32)
    (global.set $hot (call $at (local.get $x) (local.get $y))))
  (func (export "down") (param $x i32) (param $y i32)
    (call $move (local.get $x) (local.get $y))
    (call $press (global.get $hot)))
  (func (export "cancel") (global.set $hot (i32.const -1)))

  ;; Arrows move the highlight, action presses it
  (func (export "key") (param $code i32) (param $down i32)
    (local $x i32) (local $y i32)
    (if (i32.eqz (local.get $down)) (then (return)))
    (if (i32.lt_s (global.get $hot) (i32.const 0)) (then (global.set $hot (i32.const 12)) (return)))
    (if (i32.eq (local.get $code) (i32.const 4))
      (then (if (i32.eq (local.get $down) (i32.const 1)) (then (call $press (global.get $hot)))) (return)))
    (local.set $x (i32.add (i32.rem_u (global.get $hot) (i32.const 5))
      (i32.sub (i32.eq (local.get $code) (i32.const 2)) (i32.eqz (local.get $code)))))
    (local.set $y (i32.add (i32.div_u (global.get $hot) (i32.const 5))
      (i32.sub (i32.eq (local.get $code) (i32.const 3)) (i32.eq (local.get $code) (i32.const 1)))))
    (if (i32.and (i32.lt_u (local.get $x) (i32.const 5)) (i32.lt_u (local.get $y) (i32.const 5)))
      (then (global.set $hot (i32.add (i32.mul (local.get $y) (i32.const 5)) (local.get $x))))))

  (func (export "frame") (param $now i32) (result i32)
    (local $i i32) (local $p i32) (local $x f32) (local $y f32) (local $a f32) (local $goal f32)
    (call $begin (local.get $now))
    (loop $lamp
      (local.set $p (i32.shl (local.get $i) (i32.const 2)))
      (local.set $x (f32.add (f32.const 1) (f32.mul (f32.const 2) (call $f (i32.rem_u (local.get $i) (i32.const 5))))))
      (local.set $y (f32.add (f32.const 1) (f32.mul (f32.const 2) (call $f (i32.div_u (local.get $i) (i32.const 5))))))
      ;; The change reaches the neighbours slightly later
      (local.set $a (f32.load offset=8256 (local.get $p)))
      (if (i32.or (i32.eqz (global.get $motion))
                  (i32.ge_s (global.get $now) (i32.load offset=8512 (local.get $p))))
        (then (local.set $a (call $easeAt (i32.add (i32.const 8256) (local.get $p))
          (call $f (i32.load8_u offset=8192 (local.get $i))) (f32.const 0.013)))))
      (call $tile3d (local.get $x) (local.get $y) (f32.const 0.9) (f32.const 0.9)
        (f32.mul (call $intro (local.get $i)) (f32.sub (f32.const 1) (f32.mul (f32.const 0.13)
          (call $sin (f32.mul (f32.const 3.1415926) (call $prog (i32.load offset=8512 (local.get $p)) (f32.const 260)))))))
        (call $easeAt (i32.add (i32.const 8384) (local.get $p))
          (select (f32.const 0.8) (f32.const 0) (i32.and
            (i32.eq (local.get $i) (global.get $hot)) (i32.lt_u (global.get $state) (i32.const 2))))
          (f32.const 0.02))
        (call $mix (global.get $TILE_B) (call $pal (i32.const 2)) (local.get $a)))
      ;; Glint on lit lamps
      (call $udot (f32.sub (local.get $x) (f32.const 0.45)) (f32.sub (local.get $y) (f32.const 0.5))
        (f32.const 0.16) (global.get $WHITE) (f32.mul (local.get $a) (f32.const 0.75)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $lamp (i32.lt_u (local.get $i) (i32.const 25))))
    (call $done))
