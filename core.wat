;; Shared runtime for every game: clock, easing, random numbers, drawing.
;; The Makefile wraps this file plus one file from games/ in a (module).
;;
;; Memory map
;;   0       free for the game (up to 60000), except 4160-4191
;;   4160    palette
;;   60000   16 particle bursts: x f32, y f32, start i32, colour i32
;;   65536   digit glyphs, one alpha byte per pixel, cell * cell each
;;   196608  framebuffer, RGBA, width * height
;;
;; Games draw in units: 1 unit = one cell = $S pixels, origin inside the margin.

  (memory (export "memory") 256)

  ;; Palette, RGBA; confetti uses the first four
  (data (i32.const 4160)
    "\ff\7a\45\ff" "\22\af\a2\ff" "\ff\c8\3d\ff" "\17\69\e0\ff"
    "\5b\3b\b5\ff" "\1e\8e\4e\ff" "\e5\48\3f\ff" "\0c\5f\73\ff")
  (global $cols (mut i32) (i32.const 9))
  (global $rows (mut i32) (i32.const 9))
  (global $cell (mut i32) (i32.const 32)) ;; cell size in framebuffer pixels
  (global $S (mut f32) (f32.const 32))    ;; the same as a float
  (global $pad (mut i32) (i32.const 8))
  (global $w (mut i32) (i32.const 304))
  (global $h (mut i32) (i32.const 304))
  (global $state (mut i32) (i32.const 0)) ;; 0 ready, 1 playing, 2 won, 3 lost
  (global $time (mut i32) (i32.const 0))
  (global $rng (mut i32) (i32.const 1))
  (global $now (mut i32) (i32.const 0))
  (global $t0 (mut i32) (i32.const 0))    ;; first click
  (global $gameAt (mut i32) (i32.const 0)) ;; board created
  (global $endAt (mut i32) (i32.const 0)) ;; won or lost
  (global $busy (mut i32) (i32.const 0))  ;; animations run until this time
  (global $motion (mut i32) (i32.const 1))
  ;; Colours are 0xAABBGGRR
  (global $PAGE i32 (i32.const 0xffeaeddd))
  (global $OPEN i32 (i32.const 0xfffbfcf7))
  (global $TILE_A i32 (i32.const 0xffa2af22))
  (global $TILE_B i32 (i32.const 0xff735f0c))
  (global $CORAL i32 (i32.const 0xff457aff))
  (global $RED i32 (i32.const 0xff3f48e5))
  (global $PINK i32 (i32.const 0xffced5f9))
  (global $INK i32 (i32.const 0xff38301b))
  (global $WHITE i32 (i32.const 0xffffffff))
  (func (export "width") (result i32) (global.get $w))
  (func (export "height") (result i32) (global.get $h))
  (func (export "cols") (result i32) (global.get $cols))
  (func (export "rows") (result i32) (global.get $rows))
  (func (export "state") (result i32) (global.get $state))
  (func (export "time") (result i32) (global.get $time))
  (func (export "setMotion") (param $on i32) (global.set $motion (local.get $on)))
  ;; Set the clock. Call before any input so events are stamped correctly.
  (func $tick (export "tick") (param $now i32)
    (local $t i32)
    (global.set $now (local.get $now))
    (if (i32.ne (global.get $state) (i32.const 1)) (then (return)))
    (local.set $t (i32.div_u (i32.sub (local.get $now) (global.get $t0)) (i32.const 1000)))
    (global.set $time
      (select (local.get $t) (i32.const 999) (i32.lt_u (local.get $t) (i32.const 999)))))
  ;; Keep frames coming until $t
  (func $busyUntil (param $t i32)
    (if (i32.gt_s (local.get $t) (global.get $busy))
      (then (global.set $busy (local.get $t)))))
  ;; Progress 0..1 of an animation; always finished when motion is off
  (func $prog (param $start i32) (param $dur f32) (result f32)
    (if (i32.eqz (global.get $motion)) (then (return (f32.const 1))))
    (f32.max (f32.const 0) (f32.min (f32.const 1)
      (f32.div (f32.convert_i32_s (i32.sub (global.get $now) (local.get $start)))
               (local.get $dur)))))

  ;; Ease out with a small overshoot
  (func $back (param $p f32) (result f32)
    (local $q f32)
    (local.set $p (f32.sub (local.get $p) (f32.const 1)))
    (local.set $q (f32.mul (local.get $p) (local.get $p)))
    (f32.add (f32.const 1) (f32.add
      (f32.mul (f32.const 2.7) (f32.mul (local.get $q) (local.get $p)))
      (f32.mul (f32.const 1.7) (local.get $q)))))

  ;; Parabolic sine approximation
  (func $sin (param $x f32) (result f32)
    (local.set $x (f32.sub (local.get $x) (f32.mul (f32.const 6.2831853)
      (f32.nearest (f32.div (local.get $x) (f32.const 6.2831853))))))
    (f32.sub (f32.mul (f32.const 1.2732395) (local.get $x))
      (f32.mul (f32.const 0.4052847) (f32.mul (local.get $x) (f32.abs (local.get $x))))))
  ;; xorshift32
  (func $rand (result i32)
    (local $x i32)
    (local.set $x (global.get $rng))
    (local.set $x (i32.xor (local.get $x) (i32.shl (local.get $x) (i32.const 13))))
    (local.set $x (i32.xor (local.get $x) (i32.shr_u (local.get $x) (i32.const 17))))
    (local.set $x (i32.xor (local.get $x) (i32.shl (local.get $x) (i32.const 5))))
    (global.set $rng (local.get $x))
    (local.get $x))
  ;; Set the cell size in pixels. The caller keeps cell <= 128 and the
  ;; framebuffer inside memory.
  (func (export "resize") (param $cell i32)
    (global.set $cell (local.get $cell))
    (global.set $S (f32.convert_i32_u (local.get $cell)))
    (global.set $pad (i32.shr_u (local.get $cell) (i32.const 2)))
    (global.set $w (i32.add (i32.mul (global.get $cols) (local.get $cell))
                            (i32.shl (global.get $pad) (i32.const 1))))
    (global.set $h (i32.add (i32.mul (global.get $rows) (local.get $cell))
                            (i32.shl (global.get $pad) (i32.const 1)))))

  ;; Blend colour b over a; t is 0..1. Works on two channels at a time.
  (func $mix (param $a i32) (param $b i32) (param $t f32) (result i32)
    (local $k i32) (local $j i32)
    (local.set $k (i32.trunc_f32_s (f32.mul (local.get $t) (f32.const 256))))
    (local.set $j (i32.sub (i32.const 256) (local.get $k)))
    (i32.or (i32.const 0xff000000) (i32.or
      (i32.and (i32.const 0x00ff00ff) (i32.shr_u (i32.add
        (i32.mul (i32.and (local.get $a) (i32.const 0x00ff00ff)) (local.get $j))
        (i32.mul (i32.and (local.get $b) (i32.const 0x00ff00ff)) (local.get $k))) (i32.const 8)))
      (i32.and (i32.const 0x0000ff00) (i32.shr_u (i32.add
        (i32.mul (i32.and (local.get $a) (i32.const 0x0000ff00)) (local.get $j))
        (i32.mul (i32.and (local.get $b) (i32.const 0x0000ff00)) (local.get $k))) (i32.const 8))))))

  ;; Clamp a float coordinate to 0..max
  (func $clip (param $v f32) (param $max i32) (result i32)
    (i32.trunc_f32_s (f32.max (f32.const 0)
      (f32.min (f32.convert_i32_s (local.get $max)) (local.get $v)))))
  (func $addr (param $x i32) (param $y i32) (result i32)
    (i32.add (i32.const 196608) (i32.shl
      (i32.add (i32.mul (local.get $y) (global.get $w)) (local.get $x)) (i32.const 2))))

  ;; Paint one pixel given its signed distance to a shape's edge
  (func $plot (param $p i32) (param $d f32) (param $c i32) (param $a f32)
    (local.set $d (f32.sub (f32.const 0.5) (local.get $d)))
    (if (f32.le (local.get $d) (f32.const 0)) (then (return)))
    (i32.store (local.get $p) (call $mix (i32.load (local.get $p)) (local.get $c)
      (f32.mul (local.get $a) (f32.min (local.get $d) (f32.const 1))))))
  ;; Rounded rectangle: centre, half width, half height, corner radius
  (func $box (param $cx f32) (param $cy f32) (param $hw f32) (param $hh f32) (param $rad f32)
             (param $c i32) (param $a f32)
    (local $x i32) (local $y i32) (local $x0 i32) (local $x1 i32) (local $y1 i32)
    (local $p i32) (local $inx f32) (local $iny f32) (local $qx f32) (local $qy f32)
    (local $fillFrom i32) (local $fillTo i32)
    (if (f32.lt (f32.min (local.get $hw) (local.get $hh)) (f32.const 0.25)) (then (return)))
    (local.set $inx (f32.sub (local.get $hw) (local.get $rad)))
    (local.set $iny (f32.sub (local.get $hh) (local.get $rad)))
    (local.set $x0 (call $clip (f32.sub (f32.sub (local.get $cx) (local.get $hw)) (f32.const 1)) (global.get $w)))
    (local.set $x1 (call $clip (f32.add (f32.add (local.get $cx) (local.get $hw)) (f32.const 2)) (global.get $w)))
    (local.set $y (call $clip (f32.sub (f32.sub (local.get $cy) (local.get $hh)) (f32.const 1)) (global.get $h)))
    (local.set $y1 (call $clip (f32.add (f32.add (local.get $cy) (local.get $hh)) (f32.const 2)) (global.get $h)))
    ;; Columns that are fully covered on rows between the corners
    (local.set $fillFrom (call $clip (f32.add (f32.sub (local.get $cx) (local.get $hw)) (f32.const 1)) (global.get $w)))
    (local.set $fillTo (call $clip (f32.sub (f32.add (local.get $cx) (local.get $hw)) (f32.const 1)) (global.get $w)))
    (block $end (loop $row
      (br_if $end (i32.ge_s (local.get $y) (local.get $y1)))
      (local.set $qy (f32.sub (f32.abs (f32.sub
        (f32.add (f32.convert_i32_s (local.get $y)) (f32.const 0.5)) (local.get $cy))) (local.get $iny)))
      (local.set $x (local.get $x0))
      (local.set $p (call $addr (local.get $x) (local.get $y)))
      (block $rowEnd (loop $px
        (br_if $rowEnd (i32.ge_s (local.get $x) (local.get $x1)))
        ;; Fast path: solid span
        (if (i32.and (i32.eq (local.get $x) (local.get $fillFrom))
              (i32.and (f32.le (local.get $qy) (f32.const 0)) (f32.ge (local.get $a) (f32.const 1))))
          (then
            (block $spanEnd (loop $span
              (br_if $spanEnd (i32.ge_s (local.get $x) (local.get $fillTo)))
              (i32.store (local.get $p) (local.get $c))
              (local.set $p (i32.add (local.get $p) (i32.const 4)))
              (local.set $x (i32.add (local.get $x) (i32.const 1)))
              (br $span)))))
        (br_if $rowEnd (i32.ge_s (local.get $x) (local.get $x1)))
        (local.set $qx (f32.sub (f32.abs (f32.sub
          (f32.add (f32.convert_i32_s (local.get $x)) (f32.const 0.5)) (local.get $cx))) (local.get $inx)))
        (call $plot (local.get $p)
          (f32.sub
            (if (result f32) (i32.and (f32.gt (local.get $qx) (f32.const 0)) (f32.gt (local.get $qy) (f32.const 0)))
              (then (f32.sqrt (f32.add (f32.mul (local.get $qx) (local.get $qx)) (f32.mul (local.get $qy) (local.get $qy)))))
              (else (f32.max (local.get $qx) (local.get $qy))))
            (local.get $rad))
          (local.get $c) (local.get $a))
        (local.set $p (i32.add (local.get $p) (i32.const 4)))
        (local.set $x (i32.add (local.get $x) (i32.const 1)))
        (br $px)))
      (local.set $y (i32.add (local.get $y) (i32.const 1)))
      (br $row))))
  ;; Thick round-ended line; a circle when both ends meet. ring > 0 hollows it.
  (func $line (param $ax f32) (param $ay f32) (param $bx f32) (param $by f32)
              (param $r f32) (param $ring f32) (param $c i32) (param $a f32)
    (local $x i32) (local $y i32) (local $x0 i32) (local $x1 i32) (local $y1 i32)
    (local $p i32) (local $t f32) (local $len f32) (local $px f32) (local $py f32) (local $d f32)
    (local.set $x0 (call $clip (f32.sub (f32.sub (f32.min (local.get $ax) (local.get $bx)) (local.get $r)) (f32.const 1)) (global.get $w)))
    (local.set $x1 (call $clip (f32.add (f32.add (f32.max (local.get $ax) (local.get $bx)) (local.get $r)) (f32.const 2)) (global.get $w)))
    (local.set $y (call $clip (f32.sub (f32.sub (f32.min (local.get $ay) (local.get $by)) (local.get $r)) (f32.const 1)) (global.get $h)))
    (local.set $y1 (call $clip (f32.add (f32.add (f32.max (local.get $ay) (local.get $by)) (local.get $r)) (f32.const 2)) (global.get $h)))
    ;; b becomes the vector from a to b
    (local.set $bx (f32.sub (local.get $bx) (local.get $ax)))
    (local.set $by (f32.sub (local.get $by) (local.get $ay)))
    (local.set $len (f32.max (f32.const 0.0001) (f32.add
      (f32.mul (local.get $bx) (local.get $bx)) (f32.mul (local.get $by) (local.get $by)))))
    (block $end (loop $row
      (br_if $end (i32.ge_s (local.get $y) (local.get $y1)))
      (local.set $x (local.get $x0))
      (local.set $p (call $addr (local.get $x) (local.get $y)))
      (block $rowEnd (loop $col
        (br_if $rowEnd (i32.ge_s (local.get $x) (local.get $x1)))
        (local.set $px (f32.sub (f32.add (f32.convert_i32_s (local.get $x)) (f32.const 0.5)) (local.get $ax)))
        (local.set $py (f32.sub (f32.add (f32.convert_i32_s (local.get $y)) (f32.const 0.5)) (local.get $ay)))
        (local.set $t (f32.max (f32.const 0) (f32.min (f32.const 1) (f32.div
          (f32.add (f32.mul (local.get $px) (local.get $bx)) (f32.mul (local.get $py) (local.get $by)))
          (local.get $len)))))
        (local.set $px (f32.sub (local.get $px) (f32.mul (local.get $t) (local.get $bx))))
        (local.set $py (f32.sub (local.get $py) (f32.mul (local.get $t) (local.get $by))))
        (local.set $d (f32.sub (f32.sqrt (f32.add
          (f32.mul (local.get $px) (local.get $px)) (f32.mul (local.get $py) (local.get $py)))) (local.get $r)))
        (if (f32.gt (local.get $ring) (f32.const 0))
          (then (local.set $d (f32.max (local.get $d)
            (f32.sub (f32.neg (local.get $ring)) (local.get $d))))))
        (call $plot (local.get $p) (local.get $d) (local.get $c) (local.get $a))
        (local.set $p (i32.add (local.get $p) (i32.const 4)))
        (local.set $x (i32.add (local.get $x) (i32.const 1)))
        (br $col)))
      (local.set $y (i32.add (local.get $y) (i32.const 1)))
      (br $row))))

  (func $dot (param $x f32) (param $y f32) (param $r f32) (param $c i32) (param $a f32)
    (call $line (local.get $x) (local.get $y) (local.get $x) (local.get $y)
      (local.get $r) (f32.const 0) (local.get $c) (local.get $a)))
  ;; Digit glyph scaled about its centre, bilinear filtered
  (func $glyph (param $n i32) (param $cx f32) (param $cy f32) (param $scale f32) (param $c i32)
    (local $x i32) (local $y i32) (local $x0 i32) (local $x1 i32) (local $y1 i32)
    (local $half f32) (local $u f32) (local $v f32) (local $iu i32) (local $iv i32)
    (local $q i32) (local $base i32) (local $top f32) (local $a f32)
    (if (f32.lt (local.get $scale) (f32.const 0.05)) (then (return)))
    (local.set $base (i32.add (i32.const 65536) (i32.mul
      (i32.sub (local.get $n) (i32.const 1)) (i32.mul (global.get $cell) (global.get $cell)))))
    (local.set $half (f32.mul (global.get $S) (f32.const 0.5)))
    (local.set $x0 (call $clip (f32.sub (local.get $cx) (f32.mul (local.get $half) (local.get $scale))) (global.get $w)))
    (local.set $x1 (call $clip (f32.add (local.get $cx) (f32.mul (local.get $half) (local.get $scale))) (global.get $w)))
    (local.set $y (call $clip (f32.sub (local.get $cy) (f32.mul (local.get $half) (local.get $scale))) (global.get $h)))
    (local.set $y1 (call $clip (f32.add (local.get $cy) (f32.mul (local.get $half) (local.get $scale))) (global.get $h)))
    (block $end (loop $row
      (br_if $end (i32.ge_s (local.get $y) (local.get $y1)))
      (local.set $v (f32.sub (f32.add (local.get $half) (f32.div (f32.sub
        (f32.add (f32.convert_i32_s (local.get $y)) (f32.const 0.5)) (local.get $cy)) (local.get $scale))) (f32.const 0.5)))
      (local.set $iv (i32.trunc_f32_s (f32.floor (local.get $v))))
      (local.set $v (f32.sub (local.get $v) (f32.floor (local.get $v))))
      (local.set $x (local.get $x0))
      (block $rowEnd (loop $col
        (br_if $rowEnd (i32.ge_s (local.get $x) (local.get $x1)))
        (local.set $u (f32.sub (f32.add (local.get $half) (f32.div (f32.sub
          (f32.add (f32.convert_i32_s (local.get $x)) (f32.const 0.5)) (local.get $cx)) (local.get $scale))) (f32.const 0.5)))
        (local.set $iu (i32.trunc_f32_s (f32.floor (local.get $u))))
        (local.set $u (f32.sub (local.get $u) (f32.floor (local.get $u))))
        (if (i32.and
              (i32.lt_u (local.get $iu) (i32.sub (global.get $cell) (i32.const 1)))
              (i32.lt_u (local.get $iv) (i32.sub (global.get $cell) (i32.const 1))))
          (then
            (local.set $q (i32.add (local.get $base)
              (i32.add (i32.mul (local.get $iv) (global.get $cell)) (local.get $iu))))
            (local.set $top (f32.add
              (f32.mul (f32.convert_i32_u (i32.load8_u (local.get $q))) (f32.sub (f32.const 1) (local.get $u)))
              (f32.mul (f32.convert_i32_u (i32.load8_u offset=1 (local.get $q))) (local.get $u))))
            (local.set $q (i32.add (local.get $q) (global.get $cell)))
            (local.set $a (f32.add
              (f32.mul (local.get $top) (f32.sub (f32.const 1) (local.get $v)))
              (f32.mul (local.get $v) (f32.add
                (f32.mul (f32.convert_i32_u (i32.load8_u (local.get $q))) (f32.sub (f32.const 1) (local.get $u)))
                (f32.mul (f32.convert_i32_u (i32.load8_u offset=1 (local.get $q))) (local.get $u))))))
            (if (f32.gt (local.get $a) (f32.const 0))
              (then (call $plot (call $addr (local.get $x) (local.get $y)) (f32.const -1)
                (local.get $c) (f32.div (local.get $a) (f32.const 255)))))))
        (local.set $x (i32.add (local.get $x) (i32.const 1)))
        (br $col)))
      (local.set $y (i32.add (local.get $y) (i32.const 1)))
      (br $row))))

  ;; Repeatable pseudo-random 0..1 for particle k, property j
  (func $noise (param $k i32) (param $j i32) (result f32)
    (local $x i32)
    (local.set $x (i32.mul (i32.add (i32.mul (local.get $k) (i32.const 31)) (local.get $j)) (i32.const 0x9e3779b1)))
    (local.set $x (i32.mul (i32.xor (local.get $x) (i32.shr_u (local.get $x) (i32.const 15))) (i32.const 0x85ebca6b)))
    (f32.div (f32.convert_i32_u (i32.shr_u (local.get $x) (i32.const 8))) (f32.const 16777216)))
  (func $confetti
    (local $k i32) (local $t f32) (local $x f32) (local $y f32) (local $ang f32)
    (local $dx f32) (local $dy f32) (local $a f32)
    (local.set $t (call $prog (global.get $endAt) (f32.const 3000)))
    (if (i32.or (f32.le (local.get $t) (f32.const 0)) (f32.ge (local.get $t) (f32.const 1))) (then (return)))
    (local.set $a (f32.min (f32.const 1) (f32.mul (f32.const 5) (f32.sub (f32.const 1) (local.get $t)))))
    (loop $next
      (local.set $ang (f32.add (f32.mul (call $noise (local.get $k) (i32.const 1)) (f32.const 6.28))
        (f32.mul (local.get $t) (f32.const 14))))
      (local.set $x (f32.add
        (f32.mul (call $noise (local.get $k) (i32.const 2)) (f32.convert_i32_u (global.get $w)))
        (f32.mul (f32.mul (global.get $S) (f32.const 0.4)) (call $sin (f32.mul (local.get $ang) (f32.const 0.6))))))
      (local.set $y (f32.mul (f32.convert_i32_u (global.get $h)) (f32.sub
        (f32.mul (local.get $t) (f32.add (f32.const 1.5) (call $noise (local.get $k) (i32.const 3))))
        (f32.add (f32.const 0.05) (f32.mul (f32.const 0.6) (call $noise (local.get $k) (i32.const 4)))))))
      (local.set $dx (f32.mul (f32.mul (global.get $S) (f32.const 0.1)) (call $sin (local.get $ang))))
      (local.set $dy (f32.mul (f32.mul (global.get $S) (f32.const 0.1))
        (call $sin (f32.add (local.get $ang) (f32.const 1.5707963)))))
      (call $line (f32.sub (local.get $x) (local.get $dx)) (f32.sub (local.get $y) (local.get $dy))
        (f32.add (local.get $x) (local.get $dx)) (f32.add (local.get $y) (local.get $dy))
        (f32.mul (global.get $S) (f32.const 0.06)) (f32.const 0)
        (i32.load offset=4160 (i32.shl (i32.and (local.get $k) (i32.const 3)) (i32.const 2)))
        (local.get $a))
      (local.set $k (i32.add (local.get $k) (i32.const 1)))
      (br_if $next (i32.lt_u (local.get $k) (i32.const 140)))))

  ;; ------------------------------------------------- shared by the newer games

  (global $score (mut i32) (i32.const 0))
  (global $dt (mut f32) (f32.const 16))   ;; ms since the last frame, 1..34
  (global $last (mut i32) (i32.const 0))
  (global $burst (mut i32) (i32.const 0)) ;; next particle slot
  (global $CHECK i32 (i32.const 0xfff2f5ea))
  (global $SLOT i32 (i32.const 0xffd2d8c2))

  (func (export "score") (result i32) (global.get $score))

  (func $f (param $i i32) (result f32) (f32.convert_i32_s (local.get $i)))

  ;; xorshift must never be seeded with zero
  (func $seed (param $seed i32)
    (global.set $rng (i32.or (local.get $seed) (i32.const 1))))

  ;; Random integer 0..n-1
  (func $pick (param $n i32) (result i32)
    (i32.rem_u (i32.shr_u (call $rand) (i32.const 3)) (local.get $n)))

  (func $size (param $cols i32) (param $rows i32)
    (global.set $cols (local.get $cols))
    (global.set $rows (local.get $rows)))

  (func $reset
    (local $i i32)
    (global.set $state (i32.const 0))
    (global.set $score (i32.const 0))
    (global.set $time (i32.const 0))
    (global.set $gameAt (global.get $now))
    (loop $next
      (i32.store offset=60008 (local.get $i) (i32.sub (global.get $now) (i32.const 100000)))
      (local.set $i (i32.add (local.get $i) (i32.const 16)))
      (br_if $next (i32.lt_u (local.get $i) (i32.const 256))))
    (call $busyUntil (i32.add (global.get $now) (i32.const 1000))))

  ;; First input: ready -> playing
  (func $play
    (if (i32.eqz (global.get $state))
      (then
        (global.set $state (i32.const 1))
        (global.set $t0 (global.get $now)))))

  ;; 2 won, 3 lost, 4 draw
  (func $end (param $state i32)
    (global.set $state (local.get $state))
    (global.set $endAt (global.get $now))
    (call $busyUntil (i32.add (global.get $now) (i32.const 3000))))

  ;; Start a frame: advance the clock and clear to the page colour
  (func $begin (param $now i32)
    (local $p i32) (local $end i32)
    (global.set $dt (f32.min (f32.const 34) (f32.max (f32.const 1)
      (call $f (i32.sub (local.get $now) (global.get $last))))))
    (global.set $last (local.get $now))
    (call $tick (local.get $now))
    (local.set $p (i32.const 196608))
    (local.set $end (call $addr (i32.const 0) (global.get $h)))
    (loop $clear
      (i32.store (local.get $p) (global.get $PAGE))
      (local.set $p (i32.add (local.get $p) (i32.const 4)))
      (br_if $clear (i32.lt_u (local.get $p) (local.get $end)))))

  ;; 1 while an animation still needs frames
  (func $moving (result i32) (i32.gt_s (global.get $busy) (global.get $now)))

  ;; Move v towards goal; rate is the fraction covered per ms
  (func $ease (param $v f32) (param $goal f32) (param $rate f32) (result f32)
    (local.set $v (f32.add (local.get $v) (f32.mul
      (f32.sub (local.get $goal) (local.get $v))
      (f32.min (f32.const 1) (f32.mul (global.get $dt) (local.get $rate))))))
    (if (i32.or (i32.eqz (global.get $motion))
          (f32.lt (f32.abs (f32.sub (local.get $goal) (local.get $v))) (f32.const 0.005)))
      (then (return (local.get $goal))))
    (call $busyUntil (i32.add (global.get $now) (i32.const 1)))
    (local.get $v))

  ;; Same, for an f32 kept in memory
  (func $easeAt (param $p i32) (param $goal f32) (param $rate f32) (result f32)
    (f32.store (local.get $p)
      (call $ease (f32.load (local.get $p)) (local.get $goal) (local.get $rate)))
    (f32.load (local.get $p)))

  ;; Pop-in scale for the k-th piece of a new board
  (func $intro (param $k i32) (result f32)
    (call $back (call $prog
      (i32.add (global.get $gameAt) (i32.mul (local.get $k) (i32.const 22))) (f32.const 340))))

  (func $pal (param $k i32) (result i32)
    (i32.load offset=4160 (i32.shl (i32.and (local.get $k) (i32.const 7)) (i32.const 2))))

  ;; Units to pixels, and pixels to units
  (func $px (param $u f32) (result f32)
    (f32.add (call $f (global.get $pad)) (f32.mul (local.get $u) (global.get $S))))
  (func $unit (param $p i32) (result f32)
    (f32.div (call $f (i32.sub (local.get $p) (global.get $pad))) (global.get $S)))

  (func $ubox (param $x f32) (param $y f32) (param $hw f32) (param $hh f32) (param $r f32)
              (param $c i32) (param $a f32)
    (call $box (call $px (local.get $x)) (call $px (local.get $y))
      (f32.mul (local.get $hw) (global.get $S)) (f32.mul (local.get $hh) (global.get $S))
      (f32.mul (local.get $r) (global.get $S)) (local.get $c) (local.get $a)))

  (func $uline (param $ax f32) (param $ay f32) (param $bx f32) (param $by f32) (param $r f32)
               (param $c i32) (param $a f32)
    (call $line (call $px (local.get $ax)) (call $px (local.get $ay))
      (call $px (local.get $bx)) (call $px (local.get $by))
      (f32.mul (local.get $r) (global.get $S)) (f32.const 0) (local.get $c) (local.get $a)))

  (func $udot (param $x f32) (param $y f32) (param $r f32) (param $c i32) (param $a f32)
    (call $dot (call $px (local.get $x)) (call $px (local.get $y))
      (f32.mul (local.get $r) (global.get $S)) (local.get $c) (local.get $a)))

  ;; Raised tile, the look every game shares: dark underside, face lifted above
  (func $tile3d (param $x f32) (param $y f32) (param $hw f32) (param $hh f32)
                (param $scale f32) (param $lift f32) (param $c i32)
    (local $r f32)
    (local.set $hw (f32.mul (local.get $hw) (local.get $scale)))
    (local.set $hh (f32.mul (local.get $hh) (local.get $scale)))
    (local.set $r (f32.mul (f32.min (local.get $hw) (local.get $hh)) (f32.const 0.36)))
    (call $ubox (local.get $x) (f32.add (local.get $y) (f32.mul (local.get $hh) (f32.const 0.09)))
      (local.get $hw) (local.get $hh) (local.get $r)
      (call $mix (local.get $c) (global.get $INK) (f32.const 0.45)) (f32.const 1))
    (call $ubox (local.get $x)
      (f32.sub (local.get $y) (f32.mul (local.get $hh)
        (f32.add (f32.const 0.045) (f32.mul (local.get $lift) (f32.const 0.09)))))
      (local.get $hw) (local.get $hh) (local.get $r)
      (call $mix (local.get $c) (global.get $WHITE)
        (f32.mul (f32.const 0.22) (f32.max (f32.const 0) (local.get $lift)))) (f32.const 1)))

  ;; Raised round piece
  (func $disc (param $x f32) (param $y f32) (param $r f32) (param $c i32)
    (if (f32.lt (local.get $r) (f32.const 0.02)) (then (return)))
    (call $udot (local.get $x) (f32.add (local.get $y) (f32.mul (local.get $r) (f32.const 0.1))) (local.get $r)
      (call $mix (local.get $c) (global.get $INK) (f32.const 0.45)) (f32.const 1))
    (call $udot (local.get $x) (f32.sub (local.get $y) (f32.mul (local.get $r) (f32.const 0.04))) (local.get $r)
      (local.get $c) (f32.const 1)))

  ;; Light playing field, w * h units from the origin
  (func $panel (param $w f32) (param $h f32)
    (call $ubox (f32.mul (local.get $w) (f32.const 0.5)) (f32.mul (local.get $h) (f32.const 0.5))
      (f32.add (f32.mul (local.get $w) (f32.const 0.5)) (f32.const 0.1))
      (f32.add (f32.mul (local.get $h) (f32.const 0.5)) (f32.const 0.1))
      (f32.const 0.3) (global.get $OPEN) (f32.const 1)))

  ;; Whole number centred on x, y. Glyph k is digit k - 1.
  (func $number (param $n i32) (param $x f32) (param $y f32) (param $scale f32) (param $c i32)
    (local $m i32) (local $step f32)
    (local.set $step (f32.mul (local.get $scale) (f32.const 0.36)))
    (local.set $m (local.get $n))
    (block $one (loop $count
      (local.set $m (i32.div_u (local.get $m) (i32.const 10)))
      (br_if $one (i32.eqz (local.get $m)))
      (local.set $x (f32.add (local.get $x) (f32.mul (local.get $step) (f32.const 0.5))))
      (br $count)))
    (loop $digit
      (call $glyph (i32.add (i32.rem_u (local.get $n) (i32.const 10)) (i32.const 1))
        (call $px (local.get $x)) (call $px (local.get $y)) (local.get $scale) (local.get $c))
      (local.set $x (f32.sub (local.get $x) (local.get $step)))
      (local.set $n (i32.div_u (local.get $n) (i32.const 10)))
      (br_if $digit (local.get $n))))

  ;; Throw particles from a point
  (func $burstAt (param $x f32) (param $y f32) (param $c i32)
    (local $p i32)
    (local.set $p (i32.shl (i32.and (global.get $burst) (i32.const 15)) (i32.const 4)))
    (global.set $burst (i32.add (global.get $burst) (i32.const 1)))
    (f32.store offset=60000 (local.get $p) (local.get $x))
    (f32.store offset=60004 (local.get $p) (local.get $y))
    (i32.store offset=60008 (local.get $p) (global.get $now))
    (i32.store offset=60012 (local.get $p) (local.get $c))
    (call $busyUntil (i32.add (global.get $now) (i32.const 550))))

  (func $bursts
    (local $i i32) (local $k i32) (local $q f32) (local $a f32) (local $r f32)
    (loop $next
      (local.set $q (call $prog (i32.load offset=60008 (local.get $i)) (f32.const 500)))
      (if (f32.lt (local.get $q) (f32.const 1))
        (then
          (local.set $k (i32.const 0))
          (loop $part
            (local.set $a (f32.mul (f32.const 6.2831853)
              (call $noise (i32.add (local.get $i) (local.get $k)) (i32.const 5))))
            (local.set $r (f32.mul
              (f32.add (f32.const 0.4) (f32.mul (f32.const 1.3)
                (call $noise (i32.add (local.get $i) (local.get $k)) (i32.const 6))))
              (f32.mul (local.get $q) (f32.sub (f32.const 2) (local.get $q)))))
            (call $udot
              (f32.add (f32.load offset=60000 (local.get $i)) (f32.mul (local.get $r) (call $sin (local.get $a))))
              (f32.add (f32.load offset=60004 (local.get $i)) (f32.mul (local.get $r)
                (call $sin (f32.add (local.get $a) (f32.const 1.5707963)))))
              (f32.mul (f32.const 0.13) (f32.sub (f32.const 1) (local.get $q)))
              (i32.load offset=60012 (local.get $i)) (f32.const 1))
            (local.set $k (i32.add (local.get $k) (i32.const 1)))
            (br_if $part (i32.lt_u (local.get $k) (i32.const 12))))))
      (local.set $i (i32.add (local.get $i) (i32.const 16)))
      (br_if $next (i32.lt_u (local.get $i) (i32.const 256)))))

  ;; Finish a frame: particles, confetti after a win, and "keep going?"
  (func $done (result i32)
    (call $bursts)
    (if (i32.eq (global.get $state) (i32.const 2)) (then (call $confetti)))
    (call $moving))
