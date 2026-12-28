;; Snake on a 15x15 field.
;; Memory: 8192 = body cells (i32, y * 15 + x), head first. One entry past the
;; tail is kept so the tail can glide out of the cell it just left.
  (global $len (mut i32) (i32.const 3))
  (global $dir (mut i32) (i32.const 2))   ;; 0 left, 1 up, 2 right, 3 down
  (global $q1 (mut i32) (i32.const -1))   ;; two queued turns
  (global $q2 (mut i32) (i32.const -1))
  (global $food (export "food") (mut i32) (i32.const 0))
  (global $foodAt (mut i32) (i32.const 0))
  (global $acc (mut f32) (f32.const 0))   ;; ms since the last step

  (func $body (param $i i32) (result i32)
    (i32.load offset=8192 (i32.shl (local.get $i) (i32.const 2))))
  (func $cx (param $c i32) (result f32)
    (f32.add (call $f (i32.rem_u (local.get $c) (i32.const 15))) (f32.const 0.5)))
  (func $cy (param $c i32) (result f32)
    (f32.add (call $f (i32.div_u (local.get $c) (i32.const 15))) (f32.const 0.5)))
  (func $dx (param $d i32) (result i32)
    (i32.sub (i32.eq (local.get $d) (i32.const 2)) (i32.eqz (local.get $d))))
  (func $dy (param $d i32) (result i32)
    (i32.sub (i32.eq (local.get $d) (i32.const 3)) (i32.eq (local.get $d) (i32.const 1))))

  ;; Is the cell covered by one of the first n segments?
  (func $covered (param $c i32) (param $n i32) (result i32)
    (loop $next
      (local.set $n (i32.sub (local.get $n) (i32.const 1)))
      (if (i32.eq (call $body (local.get $n)) (local.get $c)) (then (return (i32.const 1))))
      (br_if $next (local.get $n)))
    (i32.const 0))

  (func $placeFood
    (loop $again
      (global.set $food (call $pick (i32.const 225)))
      (br_if $again (call $covered (global.get $food) (global.get $len))))
    (global.set $foodAt (global.get $now)))

  (func $newGame (export "newGame")
    (call $reset)
    (global.set $len (i32.const 3))
    (global.set $dir (i32.const 2))
    (global.set $q1 (i32.const -1))
    (global.set $q2 (i32.const -1))
    (global.set $acc (f32.const 0))
    (i32.store (i32.const 8192) (i32.const 110))
    (i32.store (i32.const 8196) (i32.const 109))
    (i32.store (i32.const 8200) (i32.const 108))
    (i32.store (i32.const 8204) (i32.const 107))
    (call $placeFood))

  (func (export "init") (param $level i32) (param $seed i32)
    (call $size (i32.const 15) (i32.const 15))
    (call $seed (local.get $seed))
    (call $newGame))

  (func $die
    (call $burstAt (call $cx (call $body (i32.const 0))) (call $cy (call $body (i32.const 0))) (global.get $RED))
    (call $end (i32.const 3)))

  (func $step
    (local $x i32) (local $y i32) (local $c i32)
    (if (i32.ge_s (global.get $q1) (i32.const 0))
      (then
        ;; Turning straight back is ignored
        (if (i32.ne (i32.and (i32.add (global.get $q1) (i32.const 2)) (i32.const 3)) (global.get $dir))
          (then (global.set $dir (global.get $q1))))
        (global.set $q1 (global.get $q2))
        (global.set $q2 (i32.const -1))))
    (local.set $c (call $body (i32.const 0)))
    (local.set $x (i32.add (i32.rem_u (local.get $c) (i32.const 15)) (call $dx (global.get $dir))))
    (local.set $y (i32.add (i32.div_u (local.get $c) (i32.const 15)) (call $dy (global.get $dir))))
    (if (i32.or (i32.ge_u (local.get $x) (i32.const 15)) (i32.ge_u (local.get $y) (i32.const 15)))
      (then (call $die) (return)))
    (local.set $c (i32.add (i32.mul (local.get $y) (i32.const 15)) (local.get $x)))
    ;; The tail moves away this step, so its cell is free
    (if (call $covered (local.get $c) (i32.sub (global.get $len) (i32.const 1)))
      (then (call $die) (return)))
    (memory.copy (i32.const 8196) (i32.const 8192) (i32.shl (global.get $len) (i32.const 2)))
    (i32.store (i32.const 8192) (local.get $c))
    (if (i32.eq (local.get $c) (global.get $food))
      (then
        (global.set $len (i32.add (global.get $len) (i32.const 1)))
        (global.set $score (i32.add (global.get $score) (i32.const 1)))
        (call $burstAt (call $cx (local.get $c)) (call $cy (local.get $c)) (global.get $CORAL))
        (if (i32.eq (global.get $len) (i32.const 225))
          (then (call $end (i32.const 2)))
          (else (call $placeFood))))))

  ;; code: 0-3 arrows, 4 action. down: 1 pressed, 2 repeat, 0 released.
  (func (export "key") (param $code i32) (param $down i32)
    (if (i32.or (i32.ne (local.get $down) (i32.const 1)) (i32.ge_u (global.get $state) (i32.const 2)))
      (then (return)))
    (call $play)
    (if (i32.eq (local.get $code) (i32.const 4)) (then (return)))
    (if (i32.lt_s (global.get $q1) (i32.const 0))
      (then (global.set $q1 (local.get $code)))
      (else (global.set $q2 (local.get $code)))))

  ;; Body tube between two points; k picks the shade along the body
  (func $tube (param $ax f32) (param $ay f32) (param $bx f32) (param $by f32) (param $k i32)
    (call $uline (local.get $ax) (local.get $ay) (local.get $bx) (local.get $by) (f32.const 0.36)
      (call $mix (global.get $TILE_A) (global.get $TILE_B)
        (f32.div (call $f (local.get $k)) (call $f (global.get $len))))
      (f32.const 1)))

  (func $eye (param $x f32) (param $y f32) (param $side f32)
    (local $dx f32) (local $dy f32)
    (local.set $dx (call $f (call $dx (global.get $dir))))
    (local.set $dy (call $f (call $dy (global.get $dir))))
    (local.set $x (f32.add (local.get $x) (f32.add
      (f32.mul (local.get $dx) (f32.const 0.1)) (f32.mul (local.get $dy) (local.get $side)))))
    (local.set $y (f32.add (local.get $y) (f32.add
      (f32.mul (local.get $dy) (f32.const 0.1)) (f32.mul (local.get $dx) (local.get $side)))))
    (call $udot (local.get $x) (local.get $y) (f32.const 0.12) (global.get $WHITE) (f32.const 1))
    (call $udot
      (f32.add (local.get $x) (f32.mul (local.get $dx) (f32.const 0.04)))
      (f32.add (local.get $y) (f32.mul (local.get $dy) (f32.const 0.04)))
      (f32.const 0.065) (global.get $INK) (f32.const 1)))

  (func (export "frame") (param $now i32) (result i32)
    (local $i i32) (local $t f32) (local $x f32) (local $y f32) (local $a i32) (local $b i32) (local $period f32)
    (call $begin (local.get $now))
    ;; Speeds up as the snake grows
    (local.set $period (f32.max (f32.const 72) (f32.sub (f32.const 150)
      (f32.mul (call $f (global.get $score)) (f32.const 2)))))
    (if (i32.eq (global.get $state) (i32.const 1))
      (then
        (global.set $acc (f32.add (global.get $acc) (global.get $dt)))
        (if (f32.ge (global.get $acc) (local.get $period))
          (then
            (global.set $acc (f32.sub (global.get $acc) (local.get $period)))
            (call $step)))))
    (local.set $t (if (result f32) (i32.eq (global.get $state) (i32.const 1))
      (then (f32.min (f32.const 1) (f32.div (global.get $acc) (local.get $period))))
      (else (f32.const 1))))

    (call $panel (f32.const 15) (f32.const 15))
    (local.set $i (i32.const 1))
    (loop $check
      (call $ubox (call $cx (local.get $i)) (call $cy (local.get $i))
        (f32.const 0.5) (f32.const 0.5) (f32.const 0.1) (global.get $CHECK) (f32.const 1))
      (local.set $i (i32.add (local.get $i) (i32.const 2)))
      (br_if $check (i32.lt_u (local.get $i) (i32.const 225))))

    (if (i32.ne (global.get $state) (i32.const 2))
      (then
        (local.set $x (call $cx (global.get $food)))
        (local.set $y (call $cy (global.get $food)))
        (call $disc (local.get $x) (local.get $y)
          (f32.mul (f32.const 0.33) (call $back (call $prog (global.get $foodAt) (f32.const 280)))) (global.get $CORAL))
        (call $uline (local.get $x) (f32.sub (local.get $y) (f32.const 0.3))
          (f32.add (local.get $x) (f32.const 0.14)) (f32.sub (local.get $y) (f32.const 0.42))
          (f32.const 0.05) (call $pal (i32.const 5)) (f32.const 1))))

    ;; Tail first so the head ends up on top
    (local.set $i (i32.sub (global.get $len) (i32.const 1)))
    (local.set $a (call $body (global.get $len)))
    (local.set $b (call $body (local.get $i)))
    (local.set $x (call $cx (local.get $a)))
    (local.set $y (call $cy (local.get $a)))
    (call $tube
      (f32.add (local.get $x) (f32.mul (local.get $t) (f32.sub (call $cx (local.get $b)) (local.get $x))))
      (f32.add (local.get $y) (f32.mul (local.get $t) (f32.sub (call $cy (local.get $b)) (local.get $y))))
      (call $cx (local.get $b)) (call $cy (local.get $b)) (local.get $i))
    (loop $seg
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (local.set $a (call $body (local.get $i)))
      (local.set $b (call $body (i32.add (local.get $i) (i32.const 1))))
      (local.set $x (call $cx (local.get $a)))
      (local.set $y (call $cy (local.get $a)))
      (if (i32.eqz (local.get $i))
        (then ;; the head glides from its previous cell
          (local.set $x (f32.add (call $cx (local.get $b))
            (f32.mul (local.get $t) (f32.sub (local.get $x) (call $cx (local.get $b))))))
          (local.set $y (f32.add (call $cy (local.get $b))
            (f32.mul (local.get $t) (f32.sub (local.get $y) (call $cy (local.get $b))))))))
      (call $tube (local.get $x) (local.get $y) (call $cx (local.get $b)) (call $cy (local.get $b)) (local.get $i))
      (br_if $seg (local.get $i)))
    (call $udot (local.get $x) (local.get $y) (f32.const 0.42) (global.get $TILE_A) (f32.const 1))
    (call $eye (local.get $x) (local.get $y) (f32.const 0.17))
    (call $eye (local.get $x) (local.get $y) (f32.const -0.17))
    (i32.or (call $done) (i32.eq (global.get $state) (i32.const 1))))
