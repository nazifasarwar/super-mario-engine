;=============================================================================
; FILE    : mario.asm            >>> SUPER MARIO ENGINE - main program <<<
; PURPOSE : Entry point of MARIO.COM. Includes every module, sets up the
;           machine, runs the game loop and restores everything on exit.
; BUILD   : nasm -f bin -I src\ src\mario.asm -o MARIO.COM
; RUN     : DOSBox:  MARIO
;
; .COM layout (one 64 KB segment, CS = DS = ES = SS):
;   100h  jmp start
;         all procedures (the %include'd modules)
;         start: initialisation + main loop + exit
;         all data (engdata, gamedata, level, gfx)
;   ...   stack at the top of the segment (DOS sets SP = FFFEh)
;   The 64,000-byte frame buffer is a separate block from DOS (AH=48h).
;
; Main loop (Section 5.13):
;   1. WaitTick: sleep until the timer interrupt counts a tick (30 / s)
;   2. run one update of the current state for every tick that passed
;      (normally 1; more if drawing was slow, so the game speed is the same
;      on every PC)
;   3. draw the current state into the frame buffer
;   4. copy the frame buffer to the screen in one block move
;=============================================================================
[org 0x0100]
cpu 186

        jmp  start                  ; skip over the procedures

%include "const.inc"                ; constants first: used everywhere

; ---------------------------- procedures ------------------------------------
%include "math.asm"                 ; Module 9  : fixed-point helpers
%include "tilemap.asm"              ; Module 3  : GetTile, SetTile, ResetMap
%include "camera.asm"               ; Module 6  : camera rule
%include "player.asm"               ; Module 9  : Mario physics, health
%include "collide.asm"              ; Module 10 : overlap, stomp, coins, flag
%include "score.asm"                ; Module 13 : score, lives, clock, digits
%include "enemy.asm"                ; Module 11 : Goomba, Koopa, shells
%include "items.asm"                ; Module 12 : blocks, mushroom
%include "video.asm"                ; Module 2,5: mode 13h, frame buffer
%include "draw.asm"                 ; Module 3,4,6: sprites, map, world
%include "hud.asm"                  ; Module 13 : font, text, HUD
%include "kbd.asm"                  ; Module 7  : keyboard interrupt
%include "timer.asm"                ; Module 8  : timer interrupt, speaker
%include "states.asm"               ; Module 14,15: states, screens, reset

;=============================================================================
; start - program entry (Module 1)
;=============================================================================
start:
        call AllocFrameBuffer       ; 64,000 bytes for the off-screen buffer
        cmp  ax, 0
        je   init_ok
        mov  dx, msg_no_memory      ; nothing was changed yet: just leave
        mov  ah, 9
        int  21h
        mov  ax, 4C01h
        int  21h

init_ok:
        push word MODE_13H
        call SetVideoMode           ; 320 x 200, 256 colours
        call InstallKeyboard        ; our INT 09h
        call InstallTimer           ; our INT 08h at 30 Hz
        call NewGame
        mov  word [game_state], ST_TITLE
        mov  word [menu_sel], 0

main_loop:
        call WaitTick               ; ax = ticks passed (1..4)
        mov  cx, ax
update_loop:
        call UpdateState            ; one game update per tick
        call UpdateSound
        call UpdateKeyEdges         ; for KeyHit in the next update
        cmp  word [game_state], ST_EXIT
        je   exit_program
        loop update_loop

        call DrawState              ; whole picture into the frame buffer
%ifdef SHOWFPS
        call DebugFps               ; test build only: frames per second
%endif
        call CopyBufferToVGA        ; one REP MOVSW to the screen
        jmp  main_loop

;-----------------------------------------------------------------------------
; exit_program - the ONLY way out of the game: restore everything
;-----------------------------------------------------------------------------
exit_program:
        call RemoveTimer            ; 18.2 Hz, old INT 08h, speaker off
        call RemoveKeyboard         ; old INT 09h: DOS keyboard works again
        push word MODE_TEXT
        call SetVideoMode           ; back to 80 x 25 text
        call FreeFrameBuffer
        mov  ax, 4C00h              ; return to DOS
        int  21h

%ifdef SHOWFPS
;-----------------------------------------------------------------------------
; DebugFps - test build only (nasm -dSHOWFPS): counts drawn frames and shows
;            the count of the last second in the top-right corner
;-----------------------------------------------------------------------------
fps_count       dw 0
fps_shown       dw 0
fps_mark        dw 0
DebugFps:
        push ax
        inc  word [fps_count]
        mov  ax, [tick_count]
        sub  ax, [fps_mark]
        cmp  ax, FPS
        jb   df_draw
        mov  ax, [tick_count]
        mov  [fps_mark], ax
        mov  ax, [fps_count]
        mov  [fps_shown], ax
        mov  word [fps_count], 0
df_draw:
        push word [fps_shown]
        push word 0
        push word 2
        push word 300
        push word 184
        push word COL_YELLOW
        call DrawNumber
        pop  ax
        ret
%endif

; ---------------------------- data ------------------------------------------
%include "engdata.inc"              ; engine variables
%include "gamedata.inc"             ; game variables
%include "level.inc"                ; level map, enemy starts, clouds
%include "gfx.inc"                  ; pixel art and font
