;=============================================================================
; FILE    : shots3.asm  (test program) - saves every game screen as a RAW
;           file (SHOTnn.RAW) for checking and for the report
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

shot_name   db 'SHOT00.RAW', 0
SaveFrame:
        push ax
        push bx
        push cx
        push dx
        mov  ah, 3Ch
        xor  cx, cx
        mov  dx, shot_name
        int  21h
        jc   sf_done
        mov  bx, ax
        mov  cx, 64000
        xor  dx, dx
        push ds
        mov  ax, [fb_seg]
        mov  ds, ax
        mov  ah, 40h
        int  21h
        pop  ds
        mov  ah, 3Eh
        int  21h
        inc  byte [shot_name+5]
sf_done:
        pop  dx
        pop  cx
        pop  bx
        pop  ax
        ret

; Step(n): n updates, then draw and save
%macro SHOOT 0
        call DrawState
        call SaveFrame
%endmacro

start:
        call AllocFrameBuffer
        call NewGame
        mov  word [game_state], ST_TITLE
        SHOOT                                   ; 0 title
        mov  word [game_state], ST_PLAYING      ; 1 paused
        mov  word [mario_x], 150
        mov  word [game_state], ST_PAUSED
        SHOOT
        mov  word [lives], 2                    ; 2 life lost
        mov  word [game_state], ST_LIFELOST
        SHOOT
        mov  word [game_state], ST_PLAYING      ; 3 win on the pole (5000)
        mov  word [score_lo], 4200
        mov  word [coins], 23
        mov  word [time_left], 187
        mov  word [camera_x], 640
        mov  word [mario_x], POLE_X
        mov  word [mario_y], 24
        call UpdateState
        mov  cx, 20
s3a:    call UpdateState
        loop s3a
        SHOOT
        mov  cx, 200                            ; 4 level complete
s3b:    call UpdateState
        cmp  word [game_state], ST_COMPLETE
        je   s3c
        loop s3b
s3c:    SHOOT
        mov  word [game_state], ST_GAMEOVER     ; 5 game over
        SHOOT
        call NewGame                            ; 6 dying (enemy death hop)
        mov  word [game_state], ST_PLAYING
        mov  word [mario_x], 100
        mov  word [mario_dead], DEATH_ENEMY
        call UpdateState
        mov  cx, 10
s3d:    call UpdateState
        loop s3d
        SHOOT
        call NewGame                            ; 7 Super Mario hurt: blinking
        mov  word [game_state], ST_PLAYING
        push word FORM_SUPER
        call ChangeForm
        call HurtMario
        mov  word [invuln_timer], 40
        mov  word [mario_x], 100
        SHOOT
        call FreeFrameBuffer
        mov  ax, 4C00h
        int  21h
%include "engdata.inc"
%include "gamedata.inc"
%include "level.inc"
%include "gfx.inc"
