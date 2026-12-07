;=============================================================================
; FILE    : testlog.asm   (test program, not part of MARIO.COM)
; PURPOSE : run every Chapter 1-5 logic procedure with normal and edge-case
;           inputs and print PASS / FAIL lines. Build:
;               nasm -f bin tests\testlog.asm -o TESTLOG.COM -I src\
;           Run in DOSBox:  TESTLOG > RESULT.TXT
;=============================================================================
[org 0x0100]
cpu 186
        jmp  start

%include "const.inc"
%include "gamedata.inc"
%include "level.inc"
%include "math.asm"
%include "tilemap.asm"
%include "score.asm"
%include "collide.asm"
%include "camera.asm"
%include "player.asm"

;------------------------------ test helpers ---------------------------------
pass_count  dw 0
fail_count  dw 0
min_y       dw 0
saved_sp    dw 0
pos_test_f  db 0
pos_test_w  dw 0
hexdigits   db '0123456789ABCDEF'
msg_pass    db 'PASS $'
msg_fail    db 'FAIL $'
msg_got     db '  got=$'
msg_exp     db ' expected=$'
msg_crlf    db 13,10,'$'
msg_total   db 13,10,'TOTAL PASS=$'
msg_tfail   db ' FAIL=$'

; EXPECT value, "name"  - compares AX with value
%macro EXPECT 2
        push ax
        push word %1
        push word %%name
        call Check
        jmp  %%skip
%%name: db %2, '$'
%%skip:
%endmacro

; EXPECTW variable, value, "name" - compares a word in memory
%macro EXPECTW 3
        mov  ax, [%1]
        EXPECT %2, %3
%endmacro

; PRESERVE "name", proc, params...  - registers other than AX and SP must
; come back unchanged (checks register preservation and the RET n count)
%macro PRESERVE 2-*
        mov  [saved_sp], sp
        mov  bx, 0B0Bh
        mov  cx, 0C0Ch
        mov  dx, 0D0Dh
        mov  si, 5151h
        mov  di, 0D1D1h
  %xdefine PR_NAME %1
  %xdefine PR_PROC %2
  %rotate 2
  %rep %0-2
        push word %1
    %rotate 1
  %endrep
        call PR_PROC
        cmp  sp, [saved_sp]
        jne  %%bad
        cmp  bx, 0B0Bh
        jne  %%bad
        cmp  cx, 0C0Ch
        jne  %%bad
        cmp  dx, 0D0Dh
        jne  %%bad
        cmp  si, 5151h
        jne  %%bad
        cmp  di, 0D1D1h
        jne  %%bad
        mov  ax, 1
        jmp  %%chk
%%bad:  mov  sp, [saved_sp]
        xor  ax, ax
%%chk:  EXPECT 1, PR_NAME
%endmacro

; Check(actual, expected, namePtr)
Check:
        push bp
        mov  bp, sp
        push ax
        push dx
        mov  ax, [bp+8]
        cmp  ax, [bp+6]
        jne  ck_fail
        inc  word [pass_count]
        mov  dx, msg_pass
        mov  ah, 9
        int  21h
        mov  dx, [bp+4]
        int  21h
        jmp  ck_end
ck_fail:
        inc  word [fail_count]
        mov  dx, msg_fail
        mov  ah, 9
        int  21h
        mov  dx, [bp+4]
        int  21h
        mov  dx, msg_got
        int  21h
        push word [bp+8]
        call PrintHex
        mov  dx, msg_exp
        mov  ah, 9
        int  21h
        push word [bp+6]
        call PrintHex
ck_end:
        mov  dx, msg_crlf
        mov  ah, 9
        int  21h
        pop  dx
        pop  ax
        pop  bp
        ret  6

; PrintHex(value) - 4 hex digits
PrintHex:
        push bp
        mov  bp, sp
        push ax
        push bx
        push cx
        push dx
        mov  cx, 4
        mov  dx, [bp+4]
ph_loop:
        rol  dx, 4
        mov  bx, dx
        and  bx, 0Fh
        push dx
        mov  dl, [hexdigits+bx]
        mov  ah, 2
        int  21h
        pop  dx
        loop ph_loop
        pop  dx
        pop  cx
        pop  bx
        pop  ax
        pop  bp
        ret  2

; CopyLevel - test-only copy of the original level into the working map
; (the real ResetMap uses REP MOVSB, Chapter 7)
CopyLevel:
        push bx
        xor  bx, bx
cl_loop:
        mov  al, [level_orig+bx]
        mov  [work_map+bx], al
        inc  bx
        cmp  bx, MAP_SIZE
        jb   cl_loop
        pop  bx
        ret

; RunFrames(inputs, n) - n frames of UpdateMario, tracks the lowest y
RunFrames:
        push bp
        mov  bp, sp
        push ax
        push cx
        mov  cx, [bp+4]
rf_loop:
        push word [bp+6]
        call UpdateMario
        mov  ax, [mario_y]
        cmp  ax, [min_y]
        jge  rf_next
        mov  [min_y], ax
rf_next:
        loop rf_loop
        pop  cx
        pop  ax
        pop  bp
        ret  4

; Fresh - level, Mario and score back to the start
Fresh:
        call CopyLevel
        call ResetMario
        mov  word [jump_prev], 0
        mov  word [score_lo], 0
        mov  word [score_hi], 0
        mov  word [coins], 0
        mov  word [lives], 3
        mov  word [min_y], 7FFFh
        ret

;=============================================================================
start:
        call Fresh

;---------------- math ----------------
        mov  byte [pos_test_f], 0
        mov  word [pos_test_w], 100
        push word pos_test_f
        push word 0180h
        call AddVelocity
        EXPECTW pos_test_w, 101, "AddVelocity +1.5 whole"
        mov  al, [pos_test_f]
        xor  ah, ah
        EXPECT 80h, "AddVelocity +1.5 fraction"
        push word pos_test_f
        push word 0180h
        call AddVelocity
        EXPECTW pos_test_w, 103, "AddVelocity carry from fraction"
        mov  byte [pos_test_f], 0
        mov  word [pos_test_w], 100
        push word pos_test_f
        push word 0FFC0h
        call AddVelocity
        EXPECTW pos_test_w, 99, "AddVelocity -0.25 whole"
        mov  word [pos_test_w], 0
        mov  byte [pos_test_f], 0
        push word pos_test_f
        push word 0FA80h
        call AddVelocity
        EXPECTW pos_test_w, -6, "AddVelocity -5.5 from 0 (-5.5 -> -6 +.5)"

        push word 30h
        push word 10h
        call ApproachZero
        EXPECT 20h, "ApproachZero +30h"
        push word 8
        push word 10h
        call ApproachZero
        EXPECT 0, "ApproachZero no overshoot (+)"
        push word -8
        push word 10h
        call ApproachZero
        EXPECT 0, "ApproachZero no overshoot (-)"
        push word -30h
        push word 10h
        call ApproachZero
        EXPECT -20h, "ApproachZero -30h"

        push word -5
        push word 0
        push word 10
        call ClampSigned
        EXPECT 0, "ClampSigned below min"
        push word 15
        push word 0
        push word 10
        call ClampSigned
        EXPECT 10, "ClampSigned above max"

        push word 3F0h
        call ApplyGravity
        EXPECT MAX_FALL, "ApplyGravity limit"
        push word JUMP_SPEED
        call ApplyGravity
        EXPECT 0FAC0h, "ApplyGravity on rising speed"

;---------------- tile map ----------------
        push word 0
        push word 160
        call GetTile
        EXPECT T_GROUND, "GetTile ground"
        push word -1
        push word 100
        call GetTile
        EXPECT T_GROUND, "GetTile x<0 = wall"
        push word 960
        push word 100
        call GetTile
        EXPECT T_GROUND, "GetTile x=960 = wall"
        push word 100
        push word -5
        call GetTile
        EXPECT T_SKY, "GetTile y<0 = sky"
        push word 100
        push word 192
        call GetTile
        EXPECT T_SKY, "GetTile row 12 = sky"
        push word 22*16
        push word 170
        call GetTile
        EXPECT T_SKY, "GetTile pit"
        push word 6*16+5
        push word 6*16+5
        call GetTile
        EXPECT T_QMUSH, "GetTile ? mushroom (6,6)"
        push word 56*16+15
        push word 2*16
        call GetTile
        EXPECT T_FLAG, "GetTile flag top (56,2)"
        push word 59*16+15
        push word 11*16+15
        call GetTile
        EXPECT T_GROUND, "GetTile last tile (59,11)"

        push word T_COIN
        call IsSolid
        EXPECT 0, "IsSolid coin"
        push word T_STAIR
        call IsSolid
        EXPECT 1, "IsSolid stair"
        push word 200
        call IsSolid
        EXPECT 1, "IsSolid bad code = solid"

        push word 59
        push word 11
        push word T_EMPTY
        call SetTile
        push word 59*16
        push word 11*16
        call GetTile
        EXPECT T_EMPTY, "SetTile last tile"
        mov  al, [level_orig+MAP_SIZE-1]
        xor  ah, ah
        EXPECT T_GROUND, "SetTile leaves original map unchanged"
        mov  al, [work_map+MAP_SIZE]  ; byte after the map must stay
        push ax
        push word 60
        push word 0
        push word 0EEh
        call SetTile
        push word -1
        push word 5
        push word 0EEh
        call SetTile
        push word 5
        push word 12
        push word 0EEh
        call SetTile
        pop  bx
        mov  al, [work_map+MAP_SIZE]
        cmp  al, bl
        mov  ax, 1
        je   t_st_ok
        xor  ax, ax
t_st_ok:
        EXPECT 1, "SetTile out of range writes nothing"

;---------------- score ----------------
        mov  word [score_hi], 0
        mov  word [score_lo], 65500
        push word 100
        call AddScore
        EXPECTW score_hi, 1, "AddScore carry to high word"
        EXPECTW score_lo, 64, "AddScore low word after carry"
        mov  word [score_hi], 000Fh
        mov  word [score_lo], 41DCh         ; 999,900
        push word 8000
        call AddScore
        EXPECTW score_hi, 000Fh, "AddScore clamp hi"
        EXPECTW score_lo, 423Fh, "AddScore clamp lo (999999)"
        push word 0FFFFh
        call AddScore
        EXPECTW score_lo, 423Fh, "AddScore at max stays 999999"

        push word 423Fh
        push word 000Fh
        push word 6
        push word digit_buf
        call NumToDigits
        mov  ax, [digit_buf]
        EXPECT '99', "NumToDigits 999999 first 2"
        mov  ax, [digit_buf+4]
        EXPECT '99', "NumToDigits 999999 last 2"
        push word 0040h
        push word 0001h                    ; 65600
        push word 6
        push word digit_buf
        call NumToDigits
        mov  ax, [digit_buf]
        EXPECT '06', "NumToDigits 065600 a"
        mov  ax, [digit_buf+2]
        EXPECT '56', "NumToDigits 065600 b"
        mov  ax, [digit_buf+4]
        EXPECT '00', "NumToDigits 065600 c"
        push word 0
        push word 0
        push word 3
        push word digit_buf
        call NumToDigits
        mov  ax, [digit_buf]
        EXPECT '00', "NumToDigits 0 -> 000"
        mov  byte [digit_buf], 'X'
        push word 5
        push word 0
        push word 0
        push word digit_buf
        call NumToDigits
        mov  al, [digit_buf]
        xor  ah, ah
        EXPECT 'X', "NumToDigits count 0 writes nothing"

        call Fresh
        call AwardStomp
        call AwardStomp
        call AwardStomp
        EXPECTW score_lo, 700, "Stomp chain 100+200+400"
        mov  word [stomp_chain], 9
        call AwardStomp
        EXPECT 8000, "Stomp 10 = 8000"
        call AwardStomp
        EXPECT 0, "Stomp 11 = 1-UP (0 points)"
        EXPECTW lives, 4, "Stomp 11 gives a life"
        call AwardStomp
        EXPECTW stomp_chain, 10, "Stomp chain capped"

        call Fresh
        mov  cx, 100
t_coins:
        call CollectCoin
        loop t_coins
        EXPECTW coins, 0, "100 coins -> coins 0"
        EXPECTW lives, 4, "100 coins -> +1 life"
        EXPECTW score_lo, 20000, "100 coins -> +20000"
        mov  word [lives], 99
        call AddLife
        EXPECTW lives, 99, "Lives never above 99"

        push word 1
        call FlagPoints
        EXPECT 5000, "Flag row 1"
        push word 3
        call FlagPoints
        EXPECT 5000, "Flag row 3"
        push word 4
        call FlagPoints
        EXPECT 2000, "Flag row 4"
        push word 5
        call FlagPoints
        EXPECT 800, "Flag row 5"
        push word 7
        call FlagPoints
        EXPECT 400, "Flag row 7"
        push word 8
        call FlagPoints
        EXPECT 100, "Flag row 8"

        push word 187
        call TimeBonusPoints
        EXPECT 9350, "Time bonus 187 x 50"
        push word 300
        call TimeBonusPoints
        EXPECT 15000, "Time bonus 300 x 50"

        mov  word [time_left], 2
        mov  word [clock_frames], 0
        mov  word [mario_dead], 0
        mov  cx, 30
t_clk1: call CountClock
        loop t_clk1
        EXPECTW time_left, 1, "Clock: 30 frames = 1 second"
        EXPECTW mario_dead, DEATH_NONE, "Clock: alive at 1"
        mov  cx, 30
t_clk2: call CountClock
        loop t_clk2
        EXPECTW time_left, 0, "Clock reaches 0"
        EXPECTW mario_dead, DEATH_TIME, "Clock 0 kills Mario"
        call CountClock
        EXPECTW time_left, 0, "Clock never below 0"

;---------------- collision ----------------
        push word 0
        push word 0
        push word 16
        push word 16
        push word 16
        push word 0
        push word 16
        push word 16
        call RectOverlap
        EXPECT 0, "RectOverlap touching edges = no"
        push word 0
        push word 0
        push word 16
        push word 16
        push word 15
        push word 15
        push word 16
        push word 16
        call RectOverlap
        EXPECT 1, "RectOverlap corner 1px = yes"
        push word -10
        push word -10
        push word 40
        push word 40
        push word 0
        push word 0
        push word 4
        push word 4
        call RectOverlap
        EXPECT 1, "RectOverlap contained, negative coords"

        push word 142
        push word 100h
        push word 144
        call IsStomp
        EXPECT 1, "IsStomp falling from above"
        push word 152
        push word 100h
        push word 144
        call IsStomp
        EXPECT 1, "IsStomp feet exactly at middle"
        push word 153
        push word 100h
        push word 144
        call IsStomp
        EXPECT 0, "IsStomp feet below middle = hurt"
        push word 142
        push word 0
        push word 144
        call IsStomp
        EXPECT 0, "IsStomp vy=0 = hurt"
        push word 142
        push word 0FE00h
        push word 144
        call IsStomp
        EXPECT 0, "IsStomp rising = hurt"

;---------------- camera: worked example of Section 5.3 ----------------
        call Fresh
        mov  word [mario_x], 100
        call UpdateCamera
        EXPECTW camera_x, 0, "Camera x=100 -> 0"
        mov  word [mario_x], 160
        call UpdateCamera
        EXPECTW camera_x, 0, "Camera x=160 -> 0"
        mov  word [mario_x], 200
        call UpdateCamera
        EXPECTW camera_x, 40, "Camera x=200 -> 40"
        mov  word [mario_x], 500
        call UpdateCamera
        EXPECTW camera_x, 340, "Camera x=500 -> 340"
        mov  word [mario_x], 400
        call UpdateCamera
        EXPECTW camera_x, 340, "Camera walking back stays 340"
        mov  word [mario_x], 330
        mov  word [mario_vx], -100h
        call UpdateCamera
        EXPECTW mario_x, 340, "Left wall pushes Mario to camera"
        EXPECTW mario_vx, 0, "Left wall speed = 0"
        mov  word [mario_x], 800
        call UpdateCamera
        EXPECTW camera_x, 640, "Camera x=800 -> 640"
        mov  word [mario_x], 944
        call UpdateCamera
        EXPECTW camera_x, 640, "Camera end stays 640"
        mov  word [camera_x], 340
        push word 325
        call IsVisibleX
        EXPECT 1, "IsVisibleX screen -15"
        push word 324
        call IsVisibleX
        EXPECT 0, "IsVisibleX screen -16"
        push word 659
        call IsVisibleX
        EXPECT 1, "IsVisibleX screen 319"
        push word 660
        call IsVisibleX
        EXPECT 0, "IsVisibleX screen 320"

;---------------- physics ----------------
        call Fresh
        push word IN_RIGHT
        push word 1
        call RunFrames
        EXPECTW mario_vx, 20h, "Walk: 1 frame accel"
        push word IN_RIGHT
        push word 30
        call RunFrames
        EXPECTW mario_vx, MAX_WALK, "Walk: max 1.5"
        push word IN_RIGHT|IN_RUN
        push word 30
        call RunFrames
        EXPECTW mario_vx, MAX_RUN, "Run: max 2.5"
        push word IN_RIGHT
        push word 1
        call RunFrames
        EXPECTW mario_vx, MAX_RUN-FRICTION, "Shift released: slows gently"
        call Fresh
        mov  word [mario_vx], MAX_WALK
        push word IN_LEFT
        push word 1
        call RunFrames
        EXPECTW mario_vx, MAX_WALK-BRAKE, "Brake: opposite key"
        EXPECTW facing, FACE_LEFT, "Facing follows last key"
        call Fresh
        mov  word [mario_vx], MAX_WALK
        push word 0
        push word 24
        call RunFrames
        EXPECTW mario_vx, 0, "Friction stops in 24 frames"
        EXPECTW pose, POSE_STAND, "Pose stand"

        call Fresh                         ; full jump
        push word IN_JUMP
        push word 1
        call RunFrames
        EXPECTW pose, POSE_JUMP, "Pose jump"
        push word IN_JUMP
        push word 60
        call RunFrames
        EXPECTW min_y, 80, "Full jump apex y=80 (63 px, ~3.9 tiles)"
        EXPECTW mario_y, 144, "Lands back on ground"
        EXPECTW on_ground, 1, "on_ground after landing"
        push word IN_JUMP                  ; still holding Space
        push word 10
        call RunFrames
        EXPECTW on_ground, 1, "Held Space does not re-jump"

        call Fresh                         ; short tap
        push word IN_JUMP
        push word 1
        call RunFrames
        push word 0
        push word 40
        call RunFrames
        EXPECTW min_y, 129, "Tap jump apex y=129 (small hop)"

        call Fresh                         ; no double jump
        push word IN_JUMP
        push word 5
        call RunFrames
        push word 0
        push word 1
        call RunFrames
        mov  ax, [mario_vy]
        push ax
        push word IN_JUMP
        push word 1
        call RunFrames
        pop  bx
        mov  ax, [mario_vy]
        sub  ax, bx
        EXPECT GRAVITY, "No double jump in the air"

        call Fresh                         ; walk into the 2-high pipe
        push word IN_RIGHT
        push word 200
        call RunFrames
        EXPECTW mario_x, 16*16-14, "Stops at pipe wall x=242"
        EXPECTW mario_vx, 0, "Speed 0 at the wall"
        EXPECTW mario_y, 144, "Still on the ground at the wall"

        call Fresh                         ; pipe wall on the left side
        mov  word [mario_x], 18*16+4
        push word IN_LEFT
        push word 60
        call RunFrames
        EXPECTW mario_x, 18*16-2, "Stops at pipe wall from the right"
        EXPECTW mario_vx, 0, "Left wall speed 0"
        call Fresh                         ; level left end
        mov  word [mario_x], 3
        push word IN_LEFT|IN_RUN
        push word 30
        call RunFrames
        EXPECTW mario_x, 0, "Level left end x=0"
        call Fresh                         ; level right end (walk on ground
        mov  word [mario_x], 57*16         ; past the flag base)
        push word IN_RIGHT|IN_RUN
        push word 60
        call RunFrames
        EXPECTW mario_x, LEVEL_W-MARIO_W, "Level right end x=944"
        EXPECTW mario_vx, 0, "Right end speed 0"
        call Fresh                         ; flag base block is a wall
        mov  word [mario_x], 54*16
        push word IN_RIGHT
        push word 60
        call RunFrames
        EXPECTW mario_x, 56*16-14, "Flag base block stops Mario"
        call TouchingFlag
        EXPECT 0, "Walking on ground never touches the pole"

        call Fresh                         ; max speed fall onto floor
        mov  word [mario_y], 20
        mov  word [mario_vy], MAX_FALL
        push word 0
        push word 60
        call RunFrames
        EXPECTW mario_y, 144, "Fall at max speed: no sink"
        call Fresh
        push word FORM_SUPER
        call ChangeForm
        mov  word [mario_y], 3
        mov  word [mario_vy], MAX_FALL
        push word 0
        push word 60
        call RunFrames
        EXPECTW mario_y, 128, "Super Mario lands y=128"

        call Fresh                         ; stand on the pipe top
        mov  word [mario_x], 16*16+2
        mov  word [mario_y], 90
        push word 0
        push word 30
        call RunFrames
        EXPECTW mario_y, 8*16-16, "Stands on pipe top"

        call Fresh                         ; pit death
        mov  word [mario_x], 22*16+4
        push word 0
        push word 40
        call RunFrames
        EXPECTW mario_dead, DEATH_PIT, "Pit kills Mario"
        call Fresh                         ; super pit death
        push word FORM_SUPER
        call ChangeForm
        mov  word [mario_x], 38*16+10
        push word 0
        push word 40
        call RunFrames
        EXPECTW mario_dead, DEATH_PIT, "Pit kills Super Mario too"

        call Fresh                         ; head hit ? block (6,6)
        mov  word [mario_x], 6*16
        mov  cx, 40
t_head1:
        push word IN_JUMP
        push word 1
        call RunFrames
        cmp  word [head_hit], 0
        jne  t_head1_done
        loop t_head1
t_head1_done:
        EXPECTW head_hit, 1, "Head hits ? block"
        EXPECTW head_col, 6, "Head hit col 6"
        EXPECTW head_row, 6, "Head hit row 6"
        EXPECTW mario_y, 7*16, "Head stops under the block"
        EXPECTW mario_vy, 0, "Head hit vy = 0"

        call Fresh                         ; centre of head chooses tile
        mov  word [mario_x], 152           ; hitbox cols 9|10, centre 10
        mov  cx, 40
t_head2:
        push word IN_JUMP
        push word 1
        call RunFrames
        cmp  word [head_hit], 0
        jne  t_head2_done
        loop t_head2
t_head2_done:
        EXPECTW head_col, 10, "Head over 2 tiles uses centre"

        call Fresh                         ; jump over the 3-high pipe
        mov  word [mario_x], 26*16+8
        push word IN_RIGHT|IN_RUN
        push word 14
        call RunFrames
        mov  cx, 80
t_pipe3:
        push word IN_RIGHT|IN_RUN|IN_JUMP
        push word 1
        call RunFrames
        loop t_pipe3
        mov  ax, 0
        cmp  word [mario_x], 32*16
        jl   t_pipe3_no
        mov  ax, 1
t_pipe3_no:
        EXPECT 1, "Running jump clears the 3-high pipe"

        call Fresh                         ; stairs and flag
        mov  word [mario_x], 47*16
        xor  si, si                        ; frame counter
        xor  di, di                        ; 1 = flag touched
t_stairs:
        mov  ax, IN_RIGHT
        test si, 16                        ; hold Space 16, release 16
        jz   t_st_nojump
        or   ax, IN_JUMP
t_st_nojump:
        push ax
        push word 1
        call RunFrames
        call TouchingFlag
        or   di, ax
        inc  si
        cmp  si, 400
        jb   t_stairs
        mov  ax, di
        EXPECT 1, "Climbs 4 stairs and reaches the flag"

        call Fresh
        mov  word [mario_x], 56*16-4
        mov  word [mario_y], 100
        call TouchingFlag
        EXPECT 1, "TouchingFlag"
        call MarioFeetRow
        EXPECT 7, "Feet row at y=100"
        mov  word [mario_x], 56*16-20
        call TouchingFlag
        EXPECT 0, "Not touching flag 1 tile away"

        call Fresh                         ; free coins
        mov  word [mario_x], 19*16
        mov  word [mario_y], 8*16
        call CollectMapCoins
        EXPECTW coins, 1, "Map coin collected"
        EXPECTW score_lo, 200, "Map coin +200"
        push word 19*16
        push word 8*16
        call GetTile
        EXPECT T_SKY, "Coin tile becomes sky"
        mov  al, [level_orig+8*60+19]
        xor  ah, ah
        EXPECT T_COIN, "Original map still has the coin"
        mov  word [mario_x], 19*16+8       ; overlaps cols 19 (gone) & 20
        call CollectMapCoins
        EXPECTW coins, 2, "Next coin, no double count"

;---------------- health ----------------
        call Fresh
        push word FORM_SUPER
        call ChangeForm
        EXPECTW mario_y, 128, "Grow keeps feet (y 144 -> 128)"
        EXPECTW mario_hp, 2, "Super HP 2"
        call HurtMario
        EXPECT 1, "Hurt Super -> shrinks"
        EXPECTW mario_y, 144, "Shrink keeps feet"
        EXPECTW mario_hp, 1, "Small HP 1"
        EXPECTW invuln_timer, INVULN_FRAMES, "2 s invulnerability"
        call HurtMario
        EXPECT 0, "Hurt while blinking = nothing"
        call MarioVisible
        push ax
        call UpdateInvuln
        call MarioVisible
        pop  bx
        add  ax, bx
        EXPECT 1, "Blink: visible every other frame"
        mov  word [invuln_timer], 0
        call HurtMario
        EXPECT 2, "Hurt Small -> dies"
        EXPECTW mario_dead, DEATH_ENEMY, "Death cause enemy"
        call Fresh
        push word FORM_SUPER
        call ChangeForm
        call GrowMario
        EXPECTW mario_hp, 2, "Mushroom while Super: HP stays 2"
        EXPECTW score_lo, 1000, "Mushroom +1000"
        EXPECTW mario_y, 128, "Mushroom while Super: no move"

;---------------- register preservation and RET n ----------------
        call Fresh
        PRESERVE "keep regs AddVelocity", AddVelocity, pos_test_f, 100h
        PRESERVE "keep regs ApproachZero", ApproachZero, 5, 1
        PRESERVE "keep regs ClampSigned", ClampSigned, 5, 0, 9
        PRESERVE "keep regs ApplyGravity", ApplyGravity, 0
        PRESERVE "keep regs GetTile", GetTile, 30, 30
        PRESERVE "keep regs SetTile", SetTile, 0, 0, 0
        PRESERVE "keep regs IsSolid", IsSolid, 3
        PRESERVE "keep regs IsSolidAt", IsSolidAt, 3, 3
        PRESERVE "keep regs AddScore", AddScore, 5
        PRESERVE "keep regs AddLife", AddLife
        PRESERVE "keep regs CollectCoin", CollectCoin
        PRESERVE "keep regs AwardStomp", AwardStomp
        PRESERVE "keep regs FlagPoints", FlagPoints, 4
        PRESERVE "keep regs TimeBonusPoints", TimeBonusPoints, 9
        PRESERVE "keep regs CountClock", CountClock
        PRESERVE "keep regs NumToDigits", NumToDigits, 1, 2, 6, digit_buf
        PRESERVE "keep regs RectOverlap", RectOverlap, 1,2,3,4,5,6,7,8
        PRESERVE "keep regs IsStomp", IsStomp, 1, 2, 3
        PRESERVE "keep regs CollectMapCoins", CollectMapCoins
        PRESERVE "keep regs TouchingFlag", TouchingFlag
        PRESERVE "keep regs MarioFeetRow", MarioFeetRow
        PRESERVE "keep regs UpdateCamera", UpdateCamera
        PRESERVE "keep regs WorldToScreenX", WorldToScreenX, 5
        PRESERVE "keep regs IsVisibleX", IsVisibleX, 5
        PRESERVE "keep regs UpdateMarioSpeed", UpdateMarioSpeed, IN_LEFT
        PRESERVE "keep regs MarioJump", MarioJump, IN_JUMP
        PRESERVE "keep regs ProbeColumn", ProbeColumn, 50
        PRESERVE "keep regs ProbeRow", ProbeRow, 50
        PRESERVE "keep regs MoveMarioX", MoveMarioX
        PRESERVE "keep regs MoveMarioY", MoveMarioY
        PRESERVE "keep regs UpdatePose", UpdatePose
        PRESERVE "keep regs UpdateMario", UpdateMario, IN_RIGHT
        PRESERVE "keep regs MarioBounce", MarioBounce, IN_JUMP
        PRESERVE "keep regs ChangeForm", ChangeForm, FORM_SUPER
        PRESERVE "keep regs HurtMario", HurtMario
        PRESERVE "keep regs GrowMario", GrowMario
        PRESERVE "keep regs UpdateInvuln", UpdateInvuln
        PRESERVE "keep regs MarioVisible", MarioVisible
        PRESERVE "keep regs ResetMario", ResetMario

;---------------- summary ----------------
        mov  dx, msg_total
        mov  ah, 9
        int  21h
        push word [pass_count]
        call PrintHex
        mov  dx, msg_tfail
        mov  ah, 9
        int  21h
        push word [fail_count]
        call PrintHex
        mov  dx, msg_crlf
        mov  ah, 9
        int  21h

        mov  ax, 0x4c00
        int  0x21
