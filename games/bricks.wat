;; Brick breaker on a 14x16 field.
;; Memory: 8192 = 35 bricks, 1 byte each (1 = still there)
;;         8256 = last 9 ball positions (f32 x, f32 y) for the trail
  (global $paddle (mut f32) (f32.const 7))
  (global $bx (mut f32) (f32.const 7))
  (global $by (mut f32) (f32.const 14.5))
  (global $vx (mut f32) (f32.const 0))    ;; units per ms
  (global $vy (mut f32) (f32.const 0))
  (global $stuck (mut i32) (i32.const 1)) ;; ball rests on the paddle
  (global $lives (mut i32) (i32.const 3))
  (global $left (mut i32) (i32.const 35))
  (global $keyL (mut i32) (i32.const 0))
  (global $keyR (mut i32) (i32.const 0))

  ;; stat 0 = balls left
  (func (export "stat") (param $i i32) (result i32) (global.get $lives))

  (func $newGame (export "newGame")
    (call $reset)
    (memory.fill (i32.const 8192) (i32.const 1) (i32.const 35))
    (global.set $left (i32.const 35))
    (global.set $lives (i32.const 3))
    (global.set $stuck (i32.const 1))
    (global.set $paddle (f32.const 7)))

  (func (export "init") (param $level i32) (param $seed i32)
    (call $size (i32.const 14) (i32.const 16))
    (call $seed (local.get $seed))
    (call $newGame))

  (func $launch
    (if (i32.or (i32.eqz (global.get $stuck)) (i32.ge_u (global.get $state) (i32.const 2))) (then (return)))
    (call $play)
    (global.set $stuck (i32.const 0))
    (global.set $vx (select (f32.const 0.0032) (f32.const -0.0032) (call $pick (i32.const 2))))
    (global.set $vy (f32.const -0.0085)))

  (func $aim (param $x f32)
    (global.set $paddle (f32.max (f32.const 1.4) (f32.min (f32.const 12.6) (local.get $x)))))

  (func (export "move") (param $x i32) (param $y i32) (call $aim (call $unit (local.get $x))))
  (func (export "down") (param $x i32) (param $y i32) (call $aim (call $unit (local.get $x))))
  (func (export "up") (param $x i32) (param $y i32) (call $launch))

  (func (export "key") (param $code i32) (param $down i32)
    (if (i32.eqz (local.get $code)) (then (global.set $keyL (local.get $down))))
    (if (i32.eq (local.get $code) (i32.const 2)) (then (global.set $keyR (local.get $down))))
    (if (i32.and (i32.eq (local.get $down) (i32.const 1))
          (i32.or (i32.eq (local.get $code) (i32.const 1)) (i32.eq (local.get $code) (i32.const 4))))
      (then (call $launch))))

  (func $brickX (param $i i32) (result f32)
    (f32.add (f32.mul (call $f (i32.rem_u (local.get $i) (i32.const 7))) (f32.const 2)) (f32.const 1)))
  (func $brickY (param $i i32) (result f32)
    (f32.add (f32.mul (call $f (i32.div_u (local.get $i) (i32.const 7))) (f32.const 0.95)) (f32.const 1.6)))

  ;; Remove the first brick the ball touches and bounce off the nearer side
  (func $hitBricks
    (local $i i32) (local $dx f32) (local $dy f32) (local $ex f32) (local $ey f32)
    (loop $next
      (if (i32.load8_u offset=8192 (local.get $i))
        (then
          (local.set $dx (f32.sub (global.get $bx) (call $brickX (local.get $i))))
          (local.set $dy (f32.sub (global.get $by) (call $brickY (local.get $i))))
          ;; Vector from the closest point of the brick to the ball
          (local.set $ex (f32.sub (local.get $dx)
            (f32.max (f32.const -0.93) (f32.min (f32.const 0.93) (local.get $dx)))))
          (local.set $ey (f32.sub (local.get $dy)
            (f32.max (f32.const -0.4) (f32.min (f32.const 0.4) (local.get $dy)))))
          (if (f32.lt (f32.add (f32.mul (local.get $ex) (local.get $ex)) (f32.mul (local.get $ey) (local.get $ey)))
                      (f32.const 0.0784))
            (then
              (i32.store8 offset=8192 (local.get $i) (i32.const 0))
              (call $burstAt (call $brickX (local.get $i)) (call $brickY (local.get $i))
                (call $pal (i32.div_u (local.get $i) (i32.const 7))))
              (if (f32.gt (f32.abs (local.get $ex)) (f32.abs (local.get $ey)))
                (then (global.set $vx (f32.copysign (global.get $vx) (local.get $dx))))
                (else (global.set $vy (f32.copysign (global.get $vy) (local.get $dy)))))
              ;; Each hit makes the ball a little faster
              (global.set $vx (f32.mul (global.get $vx) (f32.const 1.01)))
              (global.set $vy (f32.mul (global.get $vy) (f32.const 1.01)))
              (global.set $score (i32.add (global.get $score) (i32.const 10)))
              (global.set $left (i32.sub (global.get $left) (i32.const 1)))
              (if (i32.eqz (global.get $left)) (then (call $end (i32.const 2))))
              (return)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $next (i32.lt_u (local.get $i) (i32.const 35)))))

  (func $moveBall (param $ms f32)
    (local $speed f32) (local $off f32)
    (global.set $bx (f32.add (global.get $bx) (f32.mul (global.get $vx) (local.get $ms))))
    (global.set $by (f32.add (global.get $by) (f32.mul (global.get $vy) (local.get $ms))))
    (if (f32.lt (global.get $bx) (f32.const 0.28))
      (then (global.set $bx (f32.const 0.28)) (global.set $vx (f32.abs (global.get $vx)))))
    (if (f32.gt (global.get $bx) (f32.const 13.72))
      (then (global.set $bx (f32.const 13.72)) (global.set $vx (f32.neg (f32.abs (global.get $vx))))))
    (if (f32.lt (global.get $by) (f32.const 0.28))
      (then (global.set $by (f32.const 0.28)) (global.set $vy (f32.abs (global.get $vy)))))
    ;; Paddle: where it lands decides the angle
    (local.set $off (f32.div (f32.sub (global.get $bx) (global.get $paddle)) (f32.const 1.65)))
    (if (i32.and
          (i32.and (f32.gt (global.get $vy) (f32.const 0)) (f32.lt (f32.abs (local.get $off)) (f32.const 1)))
          (i32.and (f32.gt (global.get $by) (f32.const 14.5)) (f32.lt (global.get $by) (f32.const 15.2))))
      (then
        (local.set $speed (f32.sqrt (f32.add
          (f32.mul (global.get $vx) (global.get $vx)) (f32.mul (global.get $vy) (global.get $vy)))))
        (global.set $vx (f32.mul (local.get $speed) (f32.mul (local.get $off) (f32.const 0.8))))
        (global.set $vy (f32.neg (f32.sqrt (f32.sub
          (f32.mul (local.get $speed) (local.get $speed)) (f32.mul (global.get $vx) (global.get $vx))))))
        (global.set $by (f32.const 14.5))))
    (if (f32.gt (global.get $by) (f32.const 16.4))
      (then
        (global.set $lives (i32.sub (global.get $lives) (i32.const 1)))
        (global.set $stuck (i32.const 1))
        (if (i32.eqz (global.get $lives)) (then (call $end (i32.const 3))))
        (return)))
    (call $hitBricks))

  (func (export "frame") (param $now i32) (result i32)
    (local $i i32) (local $s f32)
    (call $begin (local.get $now))
    (if (global.get $keyL) (then (call $aim (f32.sub (global.get $paddle) (f32.mul (global.get $dt) (f32.const 0.014))))))
    (if (global.get $keyR) (then (call $aim (f32.add (global.get $paddle) (f32.mul (global.get $dt) (f32.const 0.014))))))
    ;; Four small steps per frame so the ball cannot skip through a brick
    (loop $sub
      (if (i32.and (i32.eq (global.get $state) (i32.const 1)) (i32.eqz (global.get $stuck)))
        (then (call $moveBall (f32.mul (global.get $dt) (f32.const 0.25)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $sub (i32.lt_u (local.get $i) (i32.const 4))))
    (if (global.get $stuck)
      (then (global.set $bx (global.get $paddle)) (global.set $by (f32.const 14.5))))
    (memory.copy (i32.const 8264) (i32.const 8256) (i32.const 64))
    (f32.store (i32.const 8256) (global.get $bx))
    (f32.store (i32.const 8260) (global.get $by))

    (call $panel (f32.const 14) (f32.const 16))
    (local.set $i (i32.const 0))
    (loop $bricks
      (if (i32.load8_u offset=8192 (local.get $i))
        (then (call $tile3d (call $brickX (local.get $i)) (call $brickY (local.get $i))
          (f32.const 0.93) (f32.const 0.4) (call $intro (local.get $i)) (f32.const 0)
          (call $pal (i32.div_u (local.get $i) (i32.const 7))))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $bricks (i32.lt_u (local.get $i) (i32.const 35))))
    (if (i32.eqz (global.get $stuck))
      (then
        (local.set $i (i32.const 8))
        (loop $trail
          (local.set $s (f32.sub (f32.const 1) (f32.div (call $f (local.get $i)) (f32.const 9))))
          (call $udot (f32.load offset=8256 (i32.shl (local.get $i) (i32.const 3)))
            (f32.load offset=8260 (i32.shl (local.get $i) (i32.const 3)))
            (f32.mul (f32.const 0.24) (local.get $s)) (global.get $CORAL) (f32.mul (f32.const 0.3) (local.get $s)))
          (local.set $i (i32.sub (local.get $i) (i32.const 1)))
          (br_if $trail (local.get $i)))))
    (if (global.get $lives)
      (then (call $disc (global.get $bx) (global.get $by) (f32.const 0.28) (global.get $CORAL))))
    (call $tile3d (global.get $paddle) (f32.const 15) (f32.const 1.4) (f32.const 0.22)
      (f32.const 1) (f32.const 0) (global.get $TILE_B))
    (i32.or
      (i32.or (call $done) (i32.ne (i32.or (global.get $keyL) (global.get $keyR)) (i32.const 0)))
      (i32.eq (global.get $state) (i32.const 1))))
