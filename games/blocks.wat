;; Falling blocks on a 10x20 field, next piece shown on the right.
;; Memory: 8192 = field, 200 bytes, 0 empty or colour + 1
;;         8448 = f32 per row, how far above its place the row is drawn
;;         8600 = piece shapes, 7 pieces * 4 turns, 4x4 bits, top left first
  (data (i32.const 8600)
    "\00\0f\22\22\f0\00\44\44" "\00\8e\40\64\20\0e\c0\44" "\00\2e\60\44\80\0e\40\c4"
    "\00\66\00\66\00\66\00\66" "\00\6c\20\46\c0\06\40\8c" "\00\4e\40\46\40\0e\40\4c"
    "\00\c6\40\26\60\0c\80\4c")
  (global $t (mut i32) (i32.const 0))
  (global $r (mut i32) (i32.const 0))
  (global $x (mut i32) (i32.const 0))
  (global $y (mut i32) (i32.const 0))
  (global $vx (mut f32) (f32.const 0))    ;; drawn position, chases x and y
  (global $vy (mut f32) (f32.const 0))
  (global $next (mut i32) (i32.const 0))
  (global $bag (mut i32) (i32.const 0))   ;; pieces already dealt, one bit each
  (global $soft (mut i32) (i32.const 0))
  (global $acc (mut f32) (f32.const 0))
  (global $lines (mut i32) (i32.const 0))

  ;; stat 0 = lines cleared
  (func (export "stat") (param $i i32) (result i32) (global.get $lines))

  (func $bit (param $t i32) (param $r i32) (param $k i32) (result i32)
    (i32.and (i32.const 1) (i32.shr_u
      (i32.load16_u offset=8600 (i32.shl
        (i32.add (i32.shl (local.get $t) (i32.const 2)) (local.get $r)) (i32.const 1)))
      (i32.sub (i32.const 15) (local.get $k)))))

  (func $fits (param $r i32) (param $x i32) (param $y i32) (result i32)
    (local $k i32) (local $cx i32) (local $cy i32)
    (loop $next
      (if (call $bit (global.get $t) (local.get $r) (local.get $k))
        (then
          (local.set $cx (i32.add (local.get $x) (i32.and (local.get $k) (i32.const 3))))
          (local.set $cy (i32.add (local.get $y) (i32.shr_u (local.get $k) (i32.const 2))))
          (if (i32.or (i32.ge_u (local.get $cx) (i32.const 10)) (i32.ge_s (local.get $cy) (i32.const 20)))
            (then (return (i32.const 0))))
          (if (i32.ge_s (local.get $cy) (i32.const 0))
            (then (if (i32.load8_u offset=8192 (i32.add (i32.mul (local.get $cy) (i32.const 10)) (local.get $cx)))
              (then (return (i32.const 0))))))))
      (local.set $k (i32.add (local.get $k) (i32.const 1)))
      (br_if $next (i32.lt_u (local.get $k) (i32.const 16))))
    (i32.const 1))

  ;; Every run of seven pieces contains each shape once
  (func $deal (result i32)
    (local $v i32)
    (loop $again
      (local.set $v (call $pick (i32.const 7)))
      (br_if $again (i32.and (i32.shr_u (global.get $bag) (local.get $v)) (i32.const 1))))
    (global.set $bag (i32.or (global.get $bag) (i32.shl (i32.const 1) (local.get $v))))
    (if (i32.eq (global.get $bag) (i32.const 127)) (then (global.set $bag (i32.const 0))))
    (local.get $v))

  (func $spawn
    (global.set $t (global.get $next))
    (global.set $next (call $deal))
    (global.set $r (i32.const 0))
    (global.set $x (i32.const 3))
    (global.set $y (i32.const 0))
    (global.set $vx (f32.const 3))
    (global.set $vy (f32.const -0.4))
    (global.set $acc (f32.const 0))
    (if (i32.eqz (call $fits (i32.const 0) (i32.const 3) (i32.const 0)))
      (then (call $end (i32.const 3)))))

  (func $newGame (export "newGame")
    (call $reset)
    (memory.fill (i32.const 8192) (i32.const 0) (i32.const 400))
    (global.set $lines (i32.const 0))
    (global.set $bag (i32.const 0))
    (global.set $soft (i32.const 0))
    (global.set $next (call $deal))
    (call $spawn))

  (func (export "init") (param $level i32) (param $seed i32)
    (call $size (i32.const 14) (i32.const 20))
    (call $seed (local.get $seed))
    (call $newGame))

  ;; Remove full rows; everything above drops and is eased into place
  (func $clearLines
    (local $row i32) (local $i i32) (local $n i32) (local $full i32)
    (local.set $row (i32.const 19))
    (loop $rows
      (local.set $full (i32.const 1))
      (local.set $i (i32.const 0))
      (loop $cells
        (if (i32.eqz (i32.load8_u offset=8192 (i32.add (i32.mul (local.get $row) (i32.const 10)) (local.get $i))))
          (then (local.set $full (i32.const 0))))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br_if $cells (i32.lt_u (local.get $i) (i32.const 10))))
      (if (local.get $full)
        (then
          (local.set $i (i32.const 1))
          (loop $sparks
            (call $burstAt (call $f (local.get $i))
              (f32.add (call $f (i32.sub (local.get $row) (local.get $n))) (f32.const 0.5))
              (call $pal (i32.sub (i32.load8_u offset=8192
                (i32.add (i32.mul (local.get $row) (i32.const 10)) (local.get $i))) (i32.const 1))))
            (local.set $i (i32.add (local.get $i) (i32.const 2)))
            (br_if $sparks (i32.lt_u (local.get $i) (i32.const 10))))
          (memory.copy (i32.const 8202) (i32.const 8192) (i32.mul (local.get $row) (i32.const 10)))
          (memory.fill (i32.const 8192) (i32.const 0) (i32.const 10))
          (memory.copy (i32.const 8452) (i32.const 8448) (i32.shl (local.get $row) (i32.const 2)))
          (f32.store (i32.const 8448) (f32.const 0))
          (local.set $i (local.get $row))
          (loop $fall
            (f32.store offset=8448 (i32.shl (local.get $i) (i32.const 2))
              (f32.add (f32.load offset=8448 (i32.shl (local.get $i) (i32.const 2))) (f32.const 1)))
            (local.set $i (i32.sub (local.get $i) (i32.const 1)))
            (br_if $fall (i32.ge_s (local.get $i) (i32.const 0))))
          (local.set $n (i32.add (local.get $n) (i32.const 1))))
        (else (local.set $row (i32.sub (local.get $row) (i32.const 1)))))
      (br_if $rows (i32.ge_s (local.get $row) (i32.const 0))))
    ;; 100, 250, 500, 850
    (if (local.get $n)
      (then
        (global.set $lines (i32.add (global.get $lines) (local.get $n)))
        (global.set $score (i32.add (global.get $score) (i32.add (i32.const 50)
          (i32.mul (i32.const 50) (i32.mul (local.get $n) (local.get $n)))))))))

  (func $lock
    (local $k i32) (local $cy i32)
    (loop $next
      (if (call $bit (global.get $t) (global.get $r) (local.get $k))
        (then
          (local.set $cy (i32.add (global.get $y) (i32.shr_u (local.get $k) (i32.const 2))))
          (if (i32.ge_s (local.get $cy) (i32.const 0))
            (then (i32.store8 offset=8192
              (i32.add (i32.mul (local.get $cy) (i32.const 10))
                (i32.add (global.get $x) (i32.and (local.get $k) (i32.const 3))))
              (i32.add (global.get $t) (i32.const 1)))))))
      (local.set $k (i32.add (local.get $k) (i32.const 1)))
      (br_if $next (i32.lt_u (local.get $k) (i32.const 16))))
    (call $clearLines)
    (call $spawn))

  ;; Move or turn if the result fits
  (func $try (param $r i32) (param $dx i32) (result i32)
    (if (i32.eqz (call $fits (local.get $r) (i32.add (global.get $x) (local.get $dx)) (global.get $y)))
      (then (return (i32.const 0))))
    (global.set $r (local.get $r))
    (global.set $x (i32.add (global.get $x) (local.get $dx)))
    (i32.const 1))

  (func $turn
    (local $r i32)
    (local.set $r (i32.and (i32.add (global.get $r) (i32.const 1)) (i32.const 3)))
    ;; Against a wall, nudge sideways to make room
    (if (call $try (local.get $r) (i32.const 0)) (then (return)))
    (if (call $try (local.get $r) (i32.const -1)) (then (return)))
    (if (call $try (local.get $r) (i32.const 1)) (then (return)))
    (if (call $try (local.get $r) (i32.const -2)) (then (return)))
    (drop (call $try (local.get $r) (i32.const 2))))

  ;; 0 left, 1 turn, 2 right, 3 fall faster, 4 drop
  (func (export "key") (param $code i32) (param $down i32)
    (if (i32.eq (local.get $code) (i32.const 3))
      (then (global.set $soft (i32.ne (local.get $down) (i32.const 0)))))
    (if (i32.or (i32.eqz (local.get $down)) (i32.ge_u (global.get $state) (i32.const 2))) (then (return)))
    ;; The key that starts the game does nothing else
    (if (i32.eqz (global.get $state)) (then (call $play) (return)))
    (if (i32.eqz (local.get $code))
      (then (drop (call $try (global.get $r) (i32.const -1)))))
    (if (i32.eq (local.get $code) (i32.const 2))
      (then (drop (call $try (global.get $r) (i32.const 1)))))
    (if (i32.eq (local.get $down) (i32.const 2)) (then (return)))
    (if (i32.eq (local.get $code) (i32.const 1)) (then (call $turn)))
    (if (i32.eq (local.get $code) (i32.const 4))
      (then
        (global.set $y (call $floor))
        (call $lock))))

  ;; Row where the piece would land
  (func $floor (result i32)
    (local $y i32)
    (local.set $y (global.get $y))
    (loop $down
      (if (call $fits (global.get $r) (global.get $x) (i32.add (local.get $y) (i32.const 1)))
        (then
          (local.set $y (i32.add (local.get $y) (i32.const 1)))
          (br $down))))
    (local.get $y))

  (func (export "frame") (param $now i32) (result i32)
    (local $i i32) (local $v i32) (local $period f32) (local $ghost f32) (local $fx f32) (local $fy f32)
    (call $begin (local.get $now))
    (if (i32.eq (global.get $state) (i32.const 1))
      (then
        ;; One level every ten lines
        (local.set $period (f32.max (f32.const 90) (f32.sub (f32.const 700)
          (f32.mul (f32.const 65) (call $f (i32.div_u (global.get $lines) (i32.const 10)))))))
        (if (global.get $soft) (then (local.set $period (f32.const 45))))
        (global.set $acc (f32.add (global.get $acc) (global.get $dt)))
        (if (f32.ge (global.get $acc) (local.get $period))
          (then
            (global.set $acc (f32.const 0))
            (if (call $fits (global.get $r) (global.get $x) (i32.add (global.get $y) (i32.const 1)))
              (then (global.set $y (i32.add (global.get $y) (i32.const 1))))
              (else (call $lock)))))))
    (global.set $vx (call $ease (global.get $vx) (call $f (global.get $x)) (f32.const 0.03)))
    (global.set $vy (call $ease (global.get $vy) (call $f (global.get $y)) (f32.const 0.03)))

    (call $panel (f32.const 10) (f32.const 20))
    (local.set $i (i32.const 1))
    (loop $stripe
      (call $ubox (f32.add (call $f (local.get $i)) (f32.const 0.5)) (f32.const 10)
        (f32.const 0.5) (f32.const 10) (f32.const 0.1) (global.get $CHECK) (f32.const 1))
      (local.set $i (i32.add (local.get $i) (i32.const 2)))
      (br_if $stripe (i32.lt_u (local.get $i) (i32.const 10))))

    (local.set $i (i32.const 0))
    (loop $rows
      (drop (call $easeAt (i32.add (i32.const 8448) (i32.shl (local.get $i) (i32.const 2)))
        (f32.const 0) (f32.const 0.014)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $rows (i32.lt_u (local.get $i) (i32.const 20))))
    (local.set $i (i32.const 0))
    (loop $cells
      (local.set $v (i32.load8_u offset=8192 (local.get $i)))
      (if (local.get $v)
        (then (call $tile3d
          (f32.add (call $f (i32.rem_u (local.get $i) (i32.const 10))) (f32.const 0.5))
          (f32.sub (f32.add (call $f (i32.div_u (local.get $i) (i32.const 10))) (f32.const 0.5))
            (f32.load offset=8448 (i32.shl (i32.div_u (local.get $i) (i32.const 10)) (i32.const 2))))
          (f32.const 0.45) (f32.const 0.45) (f32.const 1) (f32.const 0)
          (call $pal (i32.sub (local.get $v) (i32.const 1))))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $cells (i32.lt_u (local.get $i) (i32.const 200))))

    ;; Landing shadow, falling piece and the next piece share one 4x4 scan
    (local.set $ghost (call $f (call $floor)))
    (local.set $i (i32.const 0))
    (loop $piece
      (local.set $fx (call $f (i32.and (local.get $i) (i32.const 3))))
      (local.set $fy (call $f (i32.shr_u (local.get $i) (i32.const 2))))
      (if (i32.and (call $bit (global.get $t) (global.get $r) (local.get $i))
                   (i32.lt_u (global.get $state) (i32.const 2)))
        (then (call $ubox
          (f32.add (f32.add (call $f (global.get $x)) (local.get $fx)) (f32.const 0.5))
          (f32.add (f32.add (local.get $ghost) (local.get $fy)) (f32.const 0.5))
          (f32.const 0.45) (f32.const 0.45) (f32.const 0.16) (call $pal (global.get $t)) (f32.const 0.25))))
      (if (call $bit (global.get $next) (i32.const 0) (local.get $i))
        (then (call $tile3d
          (f32.add (f32.const 11) (f32.mul (local.get $fx) (f32.const 0.75)))
          (f32.add (f32.const 0.6) (f32.mul (local.get $fy) (f32.const 0.75)))
          (f32.const 0.33) (f32.const 0.33) (f32.const 1) (f32.const 0) (call $pal (global.get $next)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $piece (i32.lt_u (local.get $i) (i32.const 16))))
    (local.set $i (i32.const 0))
    (loop $active
      (if (call $bit (global.get $t) (global.get $r) (local.get $i))
        (then (call $tile3d
          (f32.add (f32.add (global.get $vx) (call $f (i32.and (local.get $i) (i32.const 3)))) (f32.const 0.5))
          (f32.add (f32.add (global.get $vy) (call $f (i32.shr_u (local.get $i) (i32.const 2)))) (f32.const 0.5))
          (f32.const 0.45) (f32.const 0.45) (f32.const 1) (f32.const 0) (call $pal (global.get $t)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $active (i32.lt_u (local.get $i) (i32.const 16))))
    (i32.or (call $done) (i32.eq (global.get $state) (i32.const 1))))
