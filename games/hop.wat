;; Hop: flap through the gaps. 12x14 field.
;; Memory: 8192 = 3 gates, 12 bytes each: f32 x, f32 gap centre, i32 passed
  (global $y (mut f32) (f32.const 6))
  (global $vy (mut f32) (f32.const 0))    ;; units per second
  (global $dist (mut f32) (f32.const 0))
  (global $flapAt (mut i32) (i32.const 0))

  (func $gapAt (param $p i32)
    (f32.store offset=8196 (local.get $p)
      (f32.add (f32.const 3.4) (f32.mul (f32.const 0.1) (call $f (call $pick (i32.const 62))))))
    (i32.store offset=8200 (local.get $p) (i32.const 0)))

  (func $newGame (export "newGame")
    (local $p i32)
    (call $reset)
    (global.set $y (f32.const 6))
    (global.set $vy (f32.const 0))
    (global.set $dist (f32.const 0))
    (loop $gate
      (f32.store offset=8192 (local.get $p)
        (f32.add (f32.const 13) (f32.mul (call $f (local.get $p)) (f32.const 0.4583333))))
      (call $gapAt (local.get $p))
      (local.set $p (i32.add (local.get $p) (i32.const 12)))
      (br_if $gate (i32.lt_u (local.get $p) (i32.const 36)))))

  (func (export "init") (param $level i32) (param $seed i32)
    (call $size (i32.const 12) (i32.const 14))
    (call $seed (local.get $seed))
    (call $newGame))

  (func $flap
    (if (i32.ge_u (global.get $state) (i32.const 2)) (then (return)))
    (call $play)
    (global.set $flapAt (global.get $now))
    (global.set $vy (f32.const -9.2)))

  (func (export "down") (param $x i32) (param $y i32) (call $flap))
  (func (export "key") (param $code i32) (param $down i32)
    (if (i32.and (i32.eq (local.get $down) (i32.const 1))
          (i32.or (i32.eq (local.get $code) (i32.const 1)) (i32.eq (local.get $code) (i32.const 4))))
      (then (call $flap))))

  (func $crash
    (if (i32.ne (global.get $state) (i32.const 1)) (then (return)))
    (call $burstAt (f32.const 3) (global.get $y) (global.get $CORAL))
    (call $end (i32.const 3)))

  (func $advance (param $s f32)
    (local $p i32) (local $x f32) (local $run f32)
    (local.set $run (f32.mul (local.get $s) (f32.add (f32.const 3.8)
      (f32.mul (f32.const 0.05) (f32.min (f32.const 40) (call $f (global.get $score)))))))
    (global.set $dist (f32.add (global.get $dist) (local.get $run)))
    (loop $gate
      (local.set $x (f32.sub (f32.load offset=8192 (local.get $p)) (local.get $run)))
      (if (f32.lt (local.get $x) (f32.const -1.5))
        (then
          (local.set $x (f32.add (local.get $x) (f32.const 16.5)))
          (call $gapAt (local.get $p))))
      (f32.store offset=8192 (local.get $p) (local.get $x))
      (if (i32.and
            (f32.lt (f32.abs (f32.sub (local.get $x) (f32.const 3))) (f32.const 1.15))
            (f32.gt (f32.abs (f32.sub (global.get $y) (f32.load offset=8196 (local.get $p)))) (f32.const 1.6)))
        (then (call $crash)))
      (if (i32.and (f32.lt (local.get $x) (f32.const 2.4))
                   (i32.eqz (i32.load offset=8200 (local.get $p))))
        (then
          (i32.store offset=8200 (local.get $p) (i32.const 1))
          (global.set $score (i32.add (global.get $score) (i32.const 1)))))
      (local.set $p (i32.add (local.get $p) (i32.const 12)))
      (br_if $gate (i32.lt_u (local.get $p) (i32.const 36)))))

  (func $post (param $x f32) (param $top f32) (param $bottom f32) (param $lip f32)
    (call $ubox (local.get $x) (f32.mul (f32.add (local.get $top) (local.get $bottom)) (f32.const 0.5))
      (f32.const 0.72) (f32.mul (f32.sub (local.get $bottom) (local.get $top)) (f32.const 0.5))
      (f32.const 0.1) (global.get $TILE_A) (f32.const 1))
    (call $tile3d (local.get $x) (local.get $lip) (f32.const 0.9) (f32.const 0.3)
      (f32.const 1) (f32.const 0) (global.get $TILE_B)))

  (func (export "frame") (param $now i32) (result i32)
    (local $p i32) (local $x f32) (local $g f32) (local $s f32) (local $wing f32)
    (call $begin (local.get $now))
    (local.set $s (f32.mul (global.get $dt) (f32.const 0.001)))
    (if (i32.eq (global.get $state) (i32.const 1)) (then (call $advance (local.get $s))))
    ;; After a crash the bird still falls to the ground
    (if (global.get $state)
      (then
        (global.set $vy (f32.add (global.get $vy) (f32.mul (f32.const 30) (local.get $s))))
        (global.set $y (f32.max (f32.const 0.4)
          (f32.add (global.get $y) (f32.mul (global.get $vy) (local.get $s)))))
        (if (f32.gt (global.get $y) (f32.const 12.9))
          (then (global.set $y (f32.const 12.9)) (call $crash)))))

    (call $panel (f32.const 12) (f32.const 14))
    ;; Hills drift by at a third of the speed
    (loop $hill
      (local.set $x (f32.sub (f32.mul (call $f (local.get $p)) (f32.const 4))
        (f32.mul (f32.const 0.3333333) (global.get $dist))))
      (local.set $x (f32.sub (local.get $x)
        (f32.mul (f32.const 20) (f32.floor (f32.div (f32.add (local.get $x) (f32.const 4)) (f32.const 20))))))
      (call $udot (local.get $x) (f32.const 14.6)
        (f32.add (f32.const 2.4) (f32.mul (f32.const 1.6) (call $noise (local.get $p) (i32.const 9))))
        (global.get $PAGE) (f32.const 1))
      (local.set $p (i32.add (local.get $p) (i32.const 1)))
      (br_if $hill (i32.lt_u (local.get $p) (i32.const 5))))
    (local.set $p (i32.const 0))
    (loop $gate
      (local.set $x (f32.load offset=8192 (local.get $p)))
      (local.set $g (f32.load offset=8196 (local.get $p)))
      (call $post (local.get $x) (f32.const -1) (f32.sub (local.get $g) (f32.const 2.1)) (f32.sub (local.get $g) (f32.const 2.25)))
      (call $post (local.get $x) (f32.add (local.get $g) (f32.const 2.1)) (f32.const 14) (f32.add (local.get $g) (f32.const 2.25)))
      (local.set $p (i32.add (local.get $p) (i32.const 12)))
      (br_if $gate (i32.lt_u (local.get $p) (i32.const 36))))
    ;; Ground with moving dashes
    (call $ubox (f32.const 6) (f32.const 13.7) (f32.const 6.1) (f32.const 0.4) (f32.const 0) (global.get $TILE_B) (f32.const 1))
    (local.set $p (i32.const 0))
    (local.set $x (f32.sub (global.get $dist) (f32.mul (f32.const 1.5) (f32.floor (f32.div (global.get $dist) (f32.const 1.5))))))
    (loop $dash
      (local.set $g (f32.sub (f32.add (f32.mul (call $f (local.get $p)) (f32.const 1.5)) (f32.const 0.3)) (local.get $x)))
      (call $uline (local.get $g) (f32.const 13.7) (f32.add (local.get $g) (f32.const 0.6)) (f32.const 13.7)
        (f32.const 0.07) (global.get $TILE_A) (f32.const 1))
      (local.set $p (i32.add (local.get $p) (i32.const 1)))
      (br_if $dash (i32.lt_u (local.get $p) (i32.const 10))))

    ;; Bird: tilts with its speed, wing beats on each flap
    (local.set $g (f32.mul (f32.const 0.02) (f32.max (f32.const -9) (f32.min (f32.const 12) (global.get $vy)))))
    (local.set $wing (f32.mul (f32.const 0.3) (call $sin (f32.mul (f32.const 9.424778)
      (call $prog (global.get $flapAt) (f32.const 300))))))
    (call $uline (f32.const 3.35) (f32.add (global.get $y) (local.get $g))
      (f32.const 3.58) (f32.add (global.get $y) (f32.mul (local.get $g) (f32.const 1.8)))
      (f32.const 0.1) (call $pal (i32.const 2)) (f32.const 1))
    (call $disc (f32.const 3) (global.get $y) (f32.const 0.45) (global.get $CORAL))
    (call $udot (f32.const 3.18) (f32.add (f32.sub (global.get $y) (f32.const 0.14)) (f32.mul (local.get $g) (f32.const 0.4)))
      (f32.const 0.13) (global.get $WHITE) (f32.const 1))
    (call $udot (f32.const 3.22) (f32.add (f32.sub (global.get $y) (f32.const 0.14)) (f32.mul (local.get $g) (f32.const 0.4)))
      (f32.const 0.065) (global.get $INK) (f32.const 1))
    (call $uline (f32.const 2.85) (f32.add (global.get $y) (f32.const 0.08))
      (f32.const 2.5) (f32.add (f32.add (global.get $y) (f32.const 0.1)) (local.get $wing))
      (f32.const 0.13) (global.get $WHITE) (f32.const 0.9))
    ;; Hide posts that stick out past the field
    (call $ubox (f32.const -0.35) (f32.const 7) (f32.const 0.25) (f32.const 8) (f32.const 0) (global.get $PAGE) (f32.const 1))
    (call $ubox (f32.const 12.35) (f32.const 7) (f32.const 0.25) (f32.const 8) (f32.const 0) (global.get $PAGE) (f32.const 1))
    (call $ubox (f32.const 6) (f32.const -0.35) (f32.const 7) (f32.const 0.25) (f32.const 0) (global.get $PAGE) (f32.const 1))
    (i32.or (call $done) (i32.eq (global.get $state) (i32.const 1))))
