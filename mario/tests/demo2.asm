;=============================================================================
; FILE    : demo2.asm   (test program, not part of MARIO.COM)
; PURPOSE : Part 2 visual check. A small "bot" plays the level using the
;           real game procedures, and the picture is drawn by the real
;           drawing procedures through the frame buffer.
;           Normal build : watch it in DOSBox, any key quits.
;           -dDUMP build : draws test scenes + the bot run and saves the
;                          frames as SHOTnn.RAW files (for the report /
;                          checking), then quits.
; NOTE    : Our own keyboard and timer interrupts arrive in Part 3. Only this
;           demo uses the BIOS clock (0040:006Ch) and INT 16h to wait/quit.
; Build   : nasm -f bin -I src\ -I tests\ tests\demo2.asm -o DEMO2.COM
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
%include "testkit.inc"

shot_name   db 'SHOT00.RAW', 0
bot_frames  dw 0
bot_deaths  dw 0
msg_bot     db 'BOT frames=$'
msg_deaths  db ' deaths=$'
msg_flag    db ' flag=$'
msg_score   db ' score=$'
bot_flag    dw 0

;-----------------------------------------------------------------------------
; SaveFrame - write the 64,000-byte frame buffer to SHOTnn.RAW, nn += 1
;-----------------------------------------------------------------------------
SaveFrame:
        push ax
        push bx
        push cx
        push dx
        mov  ah, 3Ch                ; create file
        xor  cx, cx
        mov  dx, shot_name
        int  21h
        jc   sf_done
        mov  bx, ax                 ; handle
        mov  cx, 64000
        xor  dx, dx
        push ds
        mov  ax, [fb_seg]
        mov  ds, ax                 ; DS:DX = frame buffer
        mov  ah, 40h
        int  21h
        pop  ds
        mov  ah, 3Eh
        int  21h
        inc  byte [shot_name+5]     ; SHOT00 -> SHOT01 ...
        cmp  byte [shot_name+5], '9'
        jbe  sf_done
        mov  byte [shot_name+5], '0'
        inc  byte [shot_name+4]
sf_done:
        pop  dx
        pop  cx
        pop  bx
        pop  ax
        ret

;-----------------------------------------------------------------------------
; BotInputs - AX = keys the bot "holds" this frame: always Right + Run,
;             jump at pits, walls and enemies ahead
;-----------------------------------------------------------------------------
BotInputs:
        push bx
        push cx
        push si
        xor  cx, cx                 ; cx = 1: wants to jump

        mov  bx, [mario_x]          ; pit ahead?
        add  bx, 30
        push bx
        push word 168
        call IsSolidAt
        cmp  ax, 0
        jne  bi_wall
        mov  cx, 1
bi_wall:
        mov  bx, [mario_x]          ; wall ahead?
        add  bx, 22
        mov  si, [mario_y]
        add  si, [mario_h]
        sub  si, 4
        push bx
        push si
        call IsSolidAt
        or   cx, ax
        mov  si, enemy_table        ; enemy ahead (within 48 px)?
bi_en:
        cmp  word [si+EN_TYPE], E_NONE
        je   bi_en_next
        cmp  word [si+EN_STATE], ES_FLAT
        je   bi_en_next
        mov  ax, [si+EN_X]
        sub  ax, [mario_x]
        cmp  ax, 8
        jl   bi_en_next
        cmp  ax, 48
        jg   bi_en_next
        mov  cx, 1
bi_en_next:
        add  si, ENEMY_SIZE
        cmp  si, enemy_table+MAX_ENEMIES*ENEMY_SIZE
        jb   bi_en

        mov  ax, IN_RIGHT|IN_RUN
        cmp  word [on_ground], 0
        je   bi_air
        cmp  cx, 0                  ; on the ground: press Space only if
        je   bi_done                ; needed and it was released before
        cmp  word [jump_prev], 0
        jne  bi_done
        or   ax, IN_JUMP
        jmp  bi_done
bi_air:
        cmp  word [mario_vy], 0     ; in the air: hold Space while rising
        jge  bi_done
        or   ax, IN_JUMP
bi_done:
        pop  si
        pop  cx
        pop  bx
        ret

;-----------------------------------------------------------------------------
; RestartLife - what Part 3 will do after a death (simplified)
;-----------------------------------------------------------------------------
RestartLife:
        call ResetMario
        call ResetMap
        call ResetEnemies
        call ResetItems
        mov  word [time_left], START_TIME
        inc  word [bot_deaths]
        ret

; WaitBiosTick - wait until the BIOS tick counter changes (demo only)
WaitBiosTick:
        push ax
        push es
        mov  ax, 40h
        mov  es, ax
        mov  ax, [es:6Ch]
wbt:    cmp  ax, [es:6Ch]
        je   wbt
        pop  es
        pop  ax
        ret

;=============================================================================
start:
        call AllocFrameBuffer
        cmp  ax, 0
        je   mem_ok
        mov  dx, msg_no_memory
        mov  ah, 9
        int  21h
        mov  ax, 4C01h
        int  21h
mem_ok:
%ifndef DUMP
        push word MODE_13H
        call SetVideoMode
%endif
        call Fresh2
        call ResetEnemies

%ifdef DUMP
;------------------------------- scene 1: level start -------------------------
        push word 6
        push word 6
        call HitBlock               ; mushroom out of the first block
        mov  word [mush_rec+EN_X], 120
        mov  word [mush_rec+EN_Y], 144
        push word 12
        push word 6
        call HitBlock               ; coin popping out
        sub  word [pop_y], 10
        mov  word [mario_x], 60
        call UpdateEnemies
        call DrawWorld
        call DrawHUD
        call SaveFrame              ; SHOT00

;------------------------------- scene 2: middle ------------------------------
        call Fresh2
        mov  word [camera_x], 340
        push word FORM_SUPER
        call ChangeForm
        mov  word [mario_x], 470
        mov  word [mario_y], 80     ; Super Mario standing on the tall pipe
        mov  word [pose], POSE_RUN
        mov  word [facing], FACE_LEFT
        push word 0
        push word E_KOOPA
        push word ES_WALK
        push word 26*16
        push word 144
        push word KOOPA_SPEED
        call PlaceEnemy
        push word 1
        push word E_KOOPA
        push word ES_SLIDE
        push word 33*16
        push word 144
        push word -SHELL_SPEED
        call PlaceEnemy
        push word 2
        push word E_GOOMBA
        push word ES_FLAT
        push word 36*16
        push word 144
        push word 0
        call PlaceEnemy
        push word 3
        push word E_GOOMBA
        push word ES_WALK
        push word 43*16
        push word 144
        push word -GOOMBA_SPEED
        call PlaceEnemy
        mov  word [score_hi], 0
        mov  word [score_lo], 12340
        mov  word [coins], 7
        mov  word [time_left], 87   ; "hurry" (visible half of the blink)
        mov  word [clock_frames], 3
        call DrawWorld
        call DrawHUD
        call SaveFrame              ; SHOT01

;------------------------------- scene 3: level end ---------------------------
        call Fresh2
        mov  word [camera_x], 640
        mov  word [mario_x], 53*16
        mov  word [mario_y], 5*16+16-16
        mov  word [mario_y], 80
        mov  word [pose], POSE_JUMP
        call DrawWorld
        call DrawHUD
        call SaveFrame              ; SHOT02

;------------------------------- scene 4: clipping and flags ------------------
        push word COL_SKY
        call ClearBuffer
%macro SPR 4
        push word %1
        push word %2
        push word %3
        push word %4
        call DrawSprite
%endmacro
        SPR -8, 60, gfx_mb_stand, SPR_TALL                  ; left edge
        SPR 312, 60, gfx_mb_stand, SPR_TALL|SPR_MIRROR      ; right edge
        SPR 150, -12, gfx_mb_jump, SPR_TALL                 ; top edge
        SPR 150, 190, gfx_ms_stand, 0                       ; bottom edge
        SPR 60, 100, gfx_ms_stand, 0                        ; normal
        SPR 80, 100, gfx_ms_stand, SPR_MIRROR               ; mirrored
        SPR 100, 100, gfx_ms_stand, SPR_HALF                ; half (blink)
        SPR 130, 100, gfx_goomba, 0
        SPR 150, 100, gfx_koopa, 0
        SPR 170, 100, gfx_koopa, SPR_MIRROR
        SPR 190, 100, gfx_shell, 0
        SPR 210, 100, gfx_mushroom, 0
        SPR 230, 100, gfx_coin, 0
        SPR 250, 100, gfx_goomba_flat, 0
        push word 20
        push word 130
        push word 280
        push word 50
        push word 3
        push word COL_YELLOW
        call DrawFrame
        push word 140
        push word str_test
        push word COL_WHITE
        call DrawTextCentered
        push word 156
        push word str_font
        push word COL_YELLOW
        call DrawTextCentered
        call SaveFrame              ; SHOT03

;------------------------------- scene 5: HUD limits --------------------------
        call Fresh2
        mov  word [score_hi], SCORE_MAX_HI
        mov  word [score_lo], SCORE_MAX_LO
        mov  word [coins], 99
        mov  word [lives], 99
        mov  word [mario_hp], 2
        call DrawWorld
        call DrawHUD
        call SaveFrame              ; SHOT04
        call Fresh2
        call ResetEnemies
%endif

;------------------------------- bot play-through -----------------------------
bot_loop:
        call BotInputs
        push ax
        call GameFrame
        call CountClock
        inc  word [bot_frames]

        cmp  word [mario_dead], DEATH_NONE
        je   bot_alive
        call RestartLife
bot_alive:
        call TouchingFlag
        cmp  ax, 0
        je   bot_draw
        mov  word [bot_flag], 1

bot_draw:
        call DrawWorld
        call DrawHUD
%ifdef DUMP
        mov  ax, [bot_frames]       ; save every 60th frame
        xor  dx, dx
        mov  bx, 60
        div  bx
        cmp  dx, 0
        jne  bot_next
        cmp  word [bot_frames], 60*12
        ja   bot_next
        call SaveFrame
bot_next:
%else
        call WaitBiosTick
        call CopyBufferToVGA
        mov  ah, 1                  ; key pressed? -> quit
        int  16h
        jnz  bot_end
%endif
        cmp  word [bot_flag], 0
        jne  bot_end
        cmp  word [bot_frames], 3000
        jb   bot_loop

bot_end:
%ifdef DUMP
        call SaveFrame              ; final frame
%else
        mov  cx, 36                 ; show the last frame for ~2 seconds
be_hold:
        call WaitBiosTick
        loop be_hold
        mov  ah, 1                  ; a key waiting? read it so it does not
        int  16h                    ; appear at the DOS prompt. (AH=0 alone
        jz   be_no_key              ; would WAIT for a key - that froze the
        mov  ah, 0                  ; first version of this demo)
        int  16h
be_no_key:
        push word MODE_TEXT
        call SetVideoMode
%endif
        call FreeFrameBuffer
        mov  dx, msg_bot
        mov  ah, 9
        int  21h
        push word [bot_frames]
        call PrintHex
        mov  dx, msg_deaths
        mov  ah, 9
        int  21h
        push word [bot_deaths]
        call PrintHex
        mov  dx, msg_flag
        mov  ah, 9
        int  21h
        push word [bot_flag]
        call PrintHex
        mov  dx, msg_score
        mov  ah, 9
        int  21h
        push word [score_lo]
        call PrintHex
        mov  dx, msg_crlf
        mov  ah, 9
        int  21h
        mov  ax, 4C00h
        int  21h

str_test    db 'CLIPPING TEST: EDGES, MIRROR, HALF', 0
str_font    db '0123456789 *05 [] 1-1 GAME OVER!', 0

%include "engdata.inc"
%include "gamedata.inc"
%include "level.inc"
%include "gfx.inc"
