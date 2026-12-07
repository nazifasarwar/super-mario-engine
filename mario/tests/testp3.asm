;=============================================================================
; FILE    : testp3.asm   (test program, not part of MARIO.COM)
; PURPOSE : Part 3 tests: every arrow of the state table (Section 5.12),
;           death / life lost / game over, win and time bonus, debug keys,
;           interrupt install + restore, 30 Hz timer, speaker, registers.
;           Keys are "pressed" by writing key_table, exactly like KeyboardISR.
; Build   : nasm -f bin -I src\ -I tests\ tests\testp3.asm -o TESTP3.COM
; Run     : TESTP3 > RESULT3.TXT
;=============================================================================
[org 0x0100]
cpu 186
        jmp  start

%include "const.inc"
%include "math.asm"
%include "tilemap.asm"
%include "camera.asm"
%include "player.asm"
%include "collide.asm"
%include "score.asm"
%include "enemy.asm"
%include "items.asm"
%include "video.asm"
%include "draw.asm"
%include "hud.asm"
%include "kbd.asm"
%include "timer.asm"
%include "states.asm"
%include "testkit.inc"

;------------------------------ part 3 helpers --------------------------------
; Tick - one main-loop update + a draw (draws catch crashes in every screen)
Tick:
        call UpdateState
        call UpdateSound
        call UpdateKeyEdges
        call DrawState
        ret

; Ticks(n)
Ticks:
        push bp
        mov  bp, sp
        push cx
        mov  cx, [bp+4]
tk_loop:
        call Tick
        loop tk_loop
        pop  cx
        pop  bp
        ret  2

; Tap(scan) - press for one tick, release for one tick
Tap:
        push bp
        mov  bp, sp
        push bx
        mov  bx, [bp+4]
        mov  byte [key_table+bx], 1
        call Tick
        mov  byte [key_table+bx], 0
        call Tick
        pop  bx
        pop  bp
        ret  2

; ReleaseAll - no key held
ReleaseAll:
        push ax
        push cx
        push di
        push es
        push ds
        pop  es
        mov  di, key_table
        mov  cx, 128
        xor  ax, ax
        cld
        rep  stosw                  ; key_table and key_prev
        pop  es
        pop  di
        pop  cx
        pop  ax
        ret

; StartPlaying - title -> Enter -> PLAYING
StartPlaying:
        call ReleaseAll
        mov  word [game_state], ST_TITLE
        mov  word [menu_sel], 0
        push word SC_ENTER
        call Tap
        ret

; RunUntilState(state, maxTicks) -> AX = ticks used (or maxTicks)
RunUntilState:
        push bp
        mov  bp, sp
        push cx
        xor  ax, ax
ru_loop:
        mov  cx, [game_state]
        cmp  cx, [bp+6]
        je   ru_done
        cmp  ax, [bp+4]
        jae  ru_done
        call Tick
        inc  ax
        jmp  ru_loop
ru_done:
        pop  cx
        pop  bp
        ret  4

E0          equ enemy_table
vec_off     dw 0
vec_seg     dw 0
vec2_off    dw 0
vec2_seg    dw 0
saved_ticks dw 0

;=============================================================================
start:
        call AllocFrameBuffer
        EXPECT 0, "AllocFrameBuffer"
        call NewGame
        mov  word [game_state], ST_TITLE
        call ReleaseAll

;---------------- TITLE ----------------
        call Tick
        EXPECTW game_state, ST_TITLE, "Program starts on the title"
        EXPECTW menu_sel, 0, "START highlighted"
        push word SC_DOWN
        call Tap
        EXPECTW menu_sel, 1, "Down -> EXIT highlighted"
        push word SC_UP
        call Tap
        EXPECTW menu_sel, 0, "Up -> START highlighted"
        mov  byte [key_table+SC_DOWN], 1
        push word 10
        call Ticks
        mov  byte [key_table+SC_DOWN], 0
        call Tick
        EXPECTW menu_sel, 1, "Holding Down moves only once"
        push word SC_ENTER
        call Tap
        EXPECTW game_state, ST_EXIT, "Enter on EXIT -> EXIT"
        mov  word [game_state], ST_TITLE
        mov  word [menu_sel], 0
        push word SC_ESC
        call Tap
        EXPECTW game_state, ST_EXIT, "Esc on title -> EXIT"

        mov  word [score_lo], 1234   ; dirty values must be reset
        mov  word [lives], 1
        mov  word [coins], 50
        call StartPlaying
        EXPECTW game_state, ST_PLAYING, "Enter on START -> PLAYING"
        EXPECTW score_lo, 0, "New game: score 0"
        EXPECTW lives, 3, "New game: 3 lives"
        EXPECTW coins, 0, "New game: coins 0"
        EXPECTW time_left, 300, "New game: time 300"
        EXPECTW mario_hp, 1, "New game: Small Mario"
        EXPECTW mario_x, 32, "New game: start x 32"
        EXPECTW camera_x, 0, "New game: camera 0"

;---------------- PLAYING / PAUSED ----------------
        mov  byte [key_table+SC_RIGHT], 1
        push word 40
        call Ticks
        mov  byte [key_table+SC_RIGHT], 0
        mov  ax, 0
        cmp  word [mario_x], 60
        jl   t_mv
        mov  ax, 1
t_mv:   EXPECT 1, "Right arrow moves Mario"
        push word SC_P
        call Tap
        EXPECTW game_state, ST_PAUSED, "P -> PAUSED"
        mov  ax, [mario_x]
        mov  [vec_off], ax
        mov  ax, [time_left]
        mov  [vec_seg], ax
        mov  ax, [E0+EN_X]
        mov  [vec2_off], ax
        mov  byte [key_table+SC_RIGHT], 1
        push word 90
        call Ticks
        mov  byte [key_table+SC_RIGHT], 0
        mov  ax, [mario_x]
        EXPECT [vec_off], "Paused: Mario frozen"
        mov  ax, [time_left]
        EXPECT [vec_seg], "Paused: clock frozen"
        mov  ax, [E0+EN_X]
        EXPECT [vec2_off], "Paused: enemies frozen"
        push word SC_P
        call Tap
        EXPECTW game_state, ST_PLAYING, "P again -> PLAYING"
        push word SC_P
        call Tap
        push word SC_ESC
        call Tap
        EXPECTW game_state, ST_TITLE, "Esc in PAUSED -> TITLE"
        call StartPlaying
        push word SC_ESC
        call Tap
        EXPECTW game_state, ST_TITLE, "Esc in PLAYING -> TITLE"

;---------------- clock ----------------
        call StartPlaying
        push word 30
        call Ticks
        EXPECTW time_left, 299, "30 updates = 1 second off the clock"

;---------------- death by enemy, life lost, level reset ----------------
        call StartPlaying
        mov  word [score_lo], 700    ; must be kept after the death
        mov  word [coins], 12
        push word 9
        push word 6
        push word T_SKY
        call SetTile                 ; a changed tile must come back
        mov  word [E0+EN_X], 50      ; Goomba next to Small Mario
        mov  word [E0+EN_STATE], ES_WALK
        push word ST_DYING
        push word 60
        call RunUntilState
        EXPECTW game_state, ST_DYING, "Touching a Goomba -> DYING"
        EXPECTW pose, POSE_JUMP, "Death shows the jump pose"
        mov  ax, [time_left]
        mov  [vec_seg], ax
        push word ST_LIFELOST
        push word 200
        call RunUntilState
        mov  bx, ax
        mov  ax, 0
        cmp  bx, DEATH_FRAMES
        jb   t_d1
        cmp  bx, 90
        ja   t_d1
        mov  ax, 1
t_d1:   EXPECT 1, "Death animation 1.5-3 s"
        EXPECTW game_state, ST_LIFELOST, "DYING -> LIFE LOST"
        EXPECTW time_left, [vec_seg], "Clock frozen while dying"
        EXPECTW lives, 2, "Lives - 1"
        push word ST_PLAYING
        push word 100
        call RunUntilState
        mov  bx, ax
        mov  ax, 0
        cmp  bx, 55
        jb   t_d2
        cmp  bx, 65
        ja   t_d2
        mov  ax, 1
t_d2:   EXPECT 1, "Life-lost screen about 2 s"
        EXPECTW game_state, ST_PLAYING, "LIFE LOST -> PLAYING"
        EXPECTW time_left, 300, "Clock back to 300"
        EXPECTW mario_x, 32, "Mario back at the start"
        EXPECTW camera_x, 0, "Camera back to 0"
        EXPECTW mario_hp, 1, "Small Mario after a death"
        EXPECTW score_lo, 700, "Score kept after a death"
        EXPECTW coins, 12, "Coins kept after a death"
        push word 9*16
        push word 6*16
        call GetTile
        EXPECT T_BRICK, "Map restored after a death"
        mov  ax, [E0+EN_X]
        EXPECT 320, "Enemies back at their start"

;---------------- Super Mario dies in a pit too ----------------
        push word FORM_SUPER
        call ChangeForm
        mov  word [mario_x], 38*16+8
        mov  word [mario_y], 100
        push word ST_DYING
        push word 60
        call RunUntilState
        EXPECTW mario_dead, DEATH_PIT, "Super Mario falls in a pit -> dies"
        push word ST_PLAYING
        push word 300
        call RunUntilState
        EXPECTW lives, 1, "Pit death: lives - 1"

;---------------- time runs out (debug key T) ----------------
        push word SC_T
        call Tap
        EXPECTW time_left, 5, "Debug key T: time = 5"
        push word ST_DYING
        push word 200
        call RunUntilState
        EXPECTW mario_dead, DEATH_TIME, "Clock 0 -> Mario dies"
        push word ST_GAMEOVER
        push word 200
        call RunUntilState
        EXPECTW game_state, ST_GAMEOVER, "Last life lost -> GAME OVER"
        EXPECTW lives, 0, "Lives 0 at game over"
        push word 30
        call Ticks
        EXPECTW game_state, ST_GAMEOVER, "Game over waits for Enter"
        push word SC_ENTER
        call Tap
        EXPECTW game_state, ST_TITLE, "Enter on GAME OVER -> TITLE"
        push word SC_ENTER
        call Tap
        EXPECTW lives, 3, "New game after game over: 3 lives"
        EXPECTW score_lo, 0, "New game after game over: score 0"

;---------------- 100 coins (debug key C) ----------------
        call StartPlaying
        push word SC_C
        call Tap
        EXPECTW coins, 99, "Debug key C: coins = 99"
        mov  word [mario_x], 19*16
        mov  word [mario_y], 8*16
        call Tick
        EXPECTW coins, 0, "100th coin -> coins 0"
        EXPECTW lives, 4, "100th coin -> +1 life"

;---------------- win high: 5000, time bonus ----------------
        call StartPlaying
        mov  word [score_lo], 1000
        mov  word [time_left], 187
        mov  word [camera_x], 640
        mov  word [mario_x], POLE_X
        mov  word [mario_y], 24      ; feet row 2
        mov  word [mario_vy], 0
        call Tick
        EXPECTW game_state, ST_WIN, "Touching the pole -> WIN"
        EXPECTW flag_points, 5000, "Flag top -> 5000"
        EXPECTW score_lo, 6000, "Flag points added"
        push word ST_COMPLETE
        push word 200
        call RunUntilState
        mov  bx, ax
        EXPECTW game_state, ST_COMPLETE, "WIN -> LEVEL COMPLETE"
        mov  ax, 0
        cmp  bx, 30
        jb   t_w1
        cmp  bx, 150
        ja   t_w1
        mov  ax, 1
t_w1:   EXPECT 1, "Win sequence 1-5 s"
        EXPECTW time_at_end, 187, "Clock frozen after the flag"
        EXPECTW bonus_points, 9350, "Time bonus 187 x 50 = 9350"
        EXPECTW score_lo, 15350, "Final score = 6000 + 9350"
        EXPECTW lives, 3, "Completing the level gives no life"
        mov  ax, [flag_y]
        EXPECT FLAG_BOTTOM_Y, "Flag slid down"
        push word 30
        call Ticks
        EXPECTW game_state, ST_COMPLETE, "Complete screen waits for Enter"
        push word SC_ENTER
        call Tap
        EXPECTW game_state, ST_TITLE, "Enter -> TITLE"

;---------------- win low: 100 ----------------
        call StartPlaying
        mov  word [camera_x], 640
        mov  word [mario_x], POLE_X
        mov  word [mario_y], 8*16    ; feet row 8
        call Tick
        EXPECTW game_state, ST_WIN, "Low touch -> WIN"
        EXPECTW flag_points, 100, "Flag bottom -> 100"

        call StartPlaying            ; Super Mario feet row 4 -> 2000
        push word FORM_SUPER
        call ChangeForm
        mov  word [camera_x], 640
        mov  word [mario_x], POLE_X
        mov  word [mario_y], 4*16-16 ; feet row 4
        call Tick
        EXPECTW flag_points, 2000, "Super Mario feet row 4 -> 2000"
        push word ST_COMPLETE
        push word 200
        call RunUntilState
        EXPECTW game_state, ST_COMPLETE, "Super Mario win completes too"

;---------------- speaker ----------------
        push word SND_COIN
        push word 3
        call StartSound
        in   al, SPEAKER_PORT
        and  ax, 3
        EXPECT 3, "Speaker on"
        call UpdateSound
        call UpdateSound
        call UpdateSound
        in   al, SPEAKER_PORT
        and  ax, 3
        EXPECT 0, "Speaker off after 3 updates"

;---------------- interrupts: install, rate, restore ----------------
        mov  ax, 3509h
        int  21h
        mov  [vec_off], bx
        mov  [vec_seg], es
        mov  ax, 3508h
        int  21h
        mov  [vec2_off], bx
        mov  [vec2_seg], es
        push ds
        pop  es

        call InstallKeyboard
        call InstallTimer
        mov  ax, 3509h
        int  21h
        push ds
        pop  es
        mov  ax, bx
        EXPECT KeyboardISR, "INT 09h points to KeyboardISR"
        mov  ax, 3508h
        int  21h
        push ds
        pop  es
        mov  ax, bx
        EXPECT TimerISR, "INT 08h points to TimerISR"

        ; 18 BIOS ticks (1 s) must give about 30 of our ticks; the BIOS
        ; counter still moving proves the old handler is chained
        push es
        mov  ax, 40h
        mov  es, ax
        mov  bx, [es:6Ch]
t_b1:   cmp  bx, [es:6Ch]           ; align to a BIOS tick edge
        je   t_b1
        mov  ax, [tick_count]
        mov  [saved_ticks], ax
        mov  bx, [es:6Ch]
        add  bx, 18
t_b2:   hlt
        cmp  bx, [es:6Ch]
        jne  t_b2
        pop  es
        mov  ax, [tick_count]
        sub  ax, [saved_ticks]
        mov  bx, ax
        mov  ax, 0
        cmp  bx, 28
        jb   t_rate
        cmp  bx, 31
        ja   t_rate
        mov  ax, 1
t_rate: EXPECT 1, "Timer: ~30 ticks per BIOS second"
        mov  ax, bx
        EXPECT 1Eh, "Timer: ticks in 18 BIOS ticks (exact 30)"
        call WaitTick
        call WaitTick
        EXPECT 1, "WaitTick returns 1 tick"

        call RemoveTimer
        call RemoveKeyboard
        mov  ax, 3509h
        int  21h
        mov  ax, bx
        mov  cx, es
        push ds
        pop  es
        EXPECT [vec_off], "INT 09h offset restored"
        mov  ax, cx
        EXPECT [vec_seg], "INT 09h segment restored"
        mov  ax, 3508h
        int  21h
        mov  ax, bx
        mov  cx, es
        push ds
        pop  es
        EXPECT [vec2_off], "INT 08h offset restored"
        mov  ax, cx
        EXPECT [vec2_seg], "INT 08h segment restored"
        call RemoveTimer             ; second call must be harmless
        call RemoveKeyboard
        EXPECT [vec2_seg], "Remove twice is harmless"

;---------------- register preservation ----------------
        call NewGame
        mov  word [game_state], ST_PLAYING
        PRESERVE "keep regs KeyHeld", KeyHeld, SC_P
        PRESERVE "keep regs KeyHit", KeyHit, SC_P
        PRESERVE "keep regs UpdateKeyEdges", UpdateKeyEdges
        PRESERVE "keep regs ReadInputs", ReadInputs
        PRESERVE "keep regs StartSound", StartSound, SND_COIN, 1
        PRESERVE "keep regs UpdateSound", UpdateSound
        PRESERVE "keep regs SpeakerOff", SpeakerOff
        PRESERVE "keep regs SetTimerRate", SetTimerRate, 0
        PRESERVE "keep regs ResetLevel", ResetLevel
        PRESERVE "keep regs NewGame", NewGame
        PRESERVE "keep regs DrawChar2x", DrawChar2x, 10, 10, 'A', 15
        PRESERVE "keep regs DrawTextBig", DrawTextBig, 10, str_paused, 15
        PRESERVE "keep regs DrawTile", DrawTile, 16, 32, T_GROUND
        PRESERVE "keep regs DrawTile clipped", DrawTile, -5, 32, T_GROUND
%assign st 0
%rep 8
        mov  word [game_state], st
        mov  word [state_timer], 5
        PRESERVE "keep regs UpdateState (all states)", UpdateState
        mov  word [game_state], st
        PRESERVE "keep regs DrawState (all states)", DrawState
%assign st st+1
%endrep
        mov  word [game_state], ST_EXIT
        PRESERVE "keep regs UpdateState EXIT", UpdateState

;---------------- summary ----------------
        call FreeFrameBuffer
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

%include "engdata.inc"
%include "gamedata.inc"
%include "level.inc"
%include "gfx.inc"
