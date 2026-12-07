;=============================================================================
; FILE    : states.asm
; PURPOSE : Game states and screens (Module 14), death / win / restart
;           (Module 15). The state number in game_state indexes two jump
;           tables: one update procedure (runs once per timer tick) and one
;           draw procedure (runs once per drawn frame) for every state.
;
;   TITLE    : Up/Down move the highlight, Enter selects, Esc = exit
;   PLAYING  : the game. P = pause, Esc = title. Death -> DYING,
;              flag pole -> WIN
;   PAUSED   : everything frozen, "PAUSED" shown. P = resume, Esc = title
;   DYING    : jump pose, hop up, fall off the screen (~1.5 s), lives - 1,
;              then LIFE LOST (lives left) or GAME OVER
;   LIFELOST : world name, Mario icon and lives for 2 s, then the level
;              restarts (score and coins are kept)
;   WIN      : flag points by height, slide down the pole, walk off (~2 s)
;   COMPLETE : score, coins, time bonus (time x 50), final score. Enter =
;              title
;   GAMEOVER : final score. Enter = title
;   EXIT     : the main loop restores everything and returns to DOS
;=============================================================================

;-----------------------------------------------------------------------------
; UpdateState / DrawState
; Purpose : call the update / draw procedure of the current state through
;           the jump tables (indexed indirect CALL)
; Inputs  : none     Outputs: depends on the state     Changes: nothing
;-----------------------------------------------------------------------------
UpdateState:
        push bx
        mov  bx, [game_state]
        cmp  bx, ST_EXIT
        jae  ust_done               ; EXIT (or a bad value): nothing to do
        shl  bx, 1                  ; word table
        call [update_table+bx]
ust_done:
        pop  bx
        ret

DrawState:
        push bx
        mov  bx, [game_state]
        cmp  bx, ST_EXIT
        jae  dst_done
        shl  bx, 1
        call [draw_table+bx]
dst_done:
        pop  bx
        ret

;-----------------------------------------------------------------------------
; ResetLevel
; Purpose : what is reset for every new life and new game (Section 5.8):
;           map (from the original copy), enemies, items, Mario, camera,
;           clock = 300
; Inputs  : none     Outputs: level state     Changes: nothing
;-----------------------------------------------------------------------------
ResetLevel:
        call ResetMap
        call ResetEnemies
        call ResetItems
        call ResetMario             ; also camera_x = 0
        mov  word [time_left], START_TIME
        mov  word [clock_frames], 0
        ret

;-----------------------------------------------------------------------------
; NewGame
; Purpose : a new game: score 0, coins 0, lives 3 + ResetLevel
; Inputs  : none     Outputs: everything reset     Changes: nothing
;-----------------------------------------------------------------------------
NewGame:
        mov  word [score_lo], 0
        mov  word [score_hi], 0
        mov  word [coins], 0
        mov  word [lives], START_LIVES
        call ResetLevel
        ret

;=============================================================================
;                                  TITLE
;=============================================================================
TitleUpdate:
        push ax
        push bx

        push word SC_UP
        call KeyHit
        mov  bx, ax
        push word SC_DOWN
        call KeyHit
        or   ax, bx
        jz   tu_enter
        xor  word [menu_sel], 1     ; 2 options: toggle the highlight

tu_enter:
        push word SC_ENTER
        call KeyHit
        cmp  ax, 0
        je   tu_esc
        cmp  word [menu_sel], 0
        jne  tu_exit
        call NewGame                ; START GAME
        mov  word [game_state], ST_PLAYING
        jmp  tu_done
tu_esc:
        push word SC_ESC
        call KeyHit
        cmp  ax, 0
        je   tu_done
tu_exit:
        mov  word [game_state], ST_EXIT
tu_done:
        pop  bx
        pop  ax
        ret

TitleDraw:
        push ax
        push bx
        push cx

        push word COL_SKY
        call ClearBuffer

        xor  cx, cx                 ; ground row along the bottom
td_ground:
        push cx
        push word SCREEN_H-TILE_SIZE
        push word T_GROUND
        call DrawTile
        add  cx, TILE_SIZE
        cmp  cx, SCREEN_W
        jb   td_ground

        push word 40                ; decoration
        push word SCREEN_H-2*TILE_SIZE
        push word gfx_ms_stand
        push word 0
        call DrawSprite
        push word 264
        push word SCREEN_H-2*TILE_SIZE
        push word gfx_goomba
        push word 0
        call DrawSprite

        push word 16                ; title panel
        push word 18
        push word 288
        push word 92
        push word COL_HUD_BG
        call FillRect
        push word 16
        push word 18
        push word 288
        push word 92
        push word 3
        push word COL_YELLOW
        call DrawFrame
        push word 28
        push word str_title1
        push word COL_RED
        call DrawTextBig
        push word 48
        push word str_title2
        push word COL_WHITE
        call DrawTextBig
        push word 72
        push word str_subtitle
        push word COL_YELLOW
        call DrawTextCentered
        push word 88
        push word str_controls
        push word COL_WHITE
        call DrawTextCentered

        ; ---- menu: highlighted option in yellow with arrows ----
        mov  ax, COL_WHITE          ; START GAME
        mov  bx, str_start
        cmp  word [menu_sel], 0
        jne  td_m1
        mov  ax, COL_YELLOW
        mov  bx, str_start_sel
td_m1:  push word 120
        push bx
        push ax
        call DrawTextCentered

        mov  ax, COL_WHITE          ; EXIT
        mov  bx, str_exit
        cmp  word [menu_sel], 1
        jne  td_m2
        mov  ax, COL_YELLOW
        mov  bx, str_exit_sel
td_m2:  push word 134
        push bx
        push ax
        call DrawTextCentered

        push word 152               ; team details
        push word str_team1
        push word COL_BLACK
        call DrawTextCentered
        push word 162
        push word str_team2
        push word COL_BLACK
        call DrawTextCentered

        pop  cx
        pop  bx
        pop  ax
        ret

;=============================================================================
;                                  PLAYING
; Update order = Section 5.13 steps 2..8 (step 1 is WaitTick in the main
; loop, steps 9..10 are PlayingDraw and CopyBufferToVGA)
;=============================================================================
PlayingUpdate:
        push ax
        push dx

        push word SC_ESC
        call KeyHit
        cmp  ax, 0
        je   pu_pause
        call SpeakerOff
        mov  word [game_state], ST_TITLE
        jmp  pu_done
pu_pause:
        push word SC_P
        call KeyHit
        cmp  ax, 0
        je   pu_debug
        call SpeakerOff
        mov  word [game_state], ST_PAUSED
        jmp  pu_done

pu_debug:                           ; debug keys (listed in the README)
        push word SC_T
        call KeyHit
        cmp  ax, 0
        je   pu_debug2
        mov  word [time_left], 5    ; T: clock = 5 seconds
        mov  word [clock_frames], 0
pu_debug2:
        push word SC_C
        call KeyHit
        cmp  ax, 0
        je   pu_play
        mov  word [coins], 99       ; C: next coin gives a life

pu_play:
        call TakeSnapshot
        call ReadInputs             ; step 2: key-state table
        mov  dx, ax                 ; dx = input bits for this update
        push dx
        call UpdateMario            ; step 3
        call ProcessHeadHit         ;   head hits trigger blocks
        call UpdateEnemies          ; step 4
        call UpdateMushroom
        call UpdateCoinPop
        push dx
        call MarioVsEnemies         ; step 5: stomp, damage, kick
        call CollectMapCoins        ;   collect, score
        call CountClock             ; step 6
        call UpdateInvuln
        call PlayEventSounds

        cmp  word [mario_dead], DEATH_NONE  ; step 7: death and flag
        je   pu_flag
        call StartDeath
        jmp  pu_done
pu_flag:
        call TouchingFlag
        cmp  ax, 0
        je   pu_camera
        call StartWin
        jmp  pu_done
pu_camera:
        call UpdateCamera           ; step 8
pu_done:
        pop  dx
        pop  ax
        ret

PlayingDraw:
        call DrawWorld              ; step 9
        call DrawHUD
        ret

;-----------------------------------------------------------------------------
; TakeSnapshot / PlayEventSounds   (bonus: sound effects)
; Purpose : remember some values before the update and compare them after
;           it, so the game logic itself never touches the speaker
; Inputs  : none     Outputs: snap_..., speaker     Changes: nothing
;-----------------------------------------------------------------------------
TakeSnapshot:
        push ax
        mov  ax, [coins]
        mov  [snap_coins], ax
        mov  ax, [stomp_chain]
        mov  [snap_chain], ax
        mov  ax, [mario_form]
        mov  [snap_form], ax
        mov  ax, [on_ground]
        mov  [snap_ground], ax
        mov  ax, [score_lo]
        mov  [snap_score], ax
        mov  word [last_hit], HIT_NOTHING
        pop  ax
        ret

%macro BEEP 2
        push word %1
        push word %2
        call StartSound
        jmp  pe_done
%endmacro

PlayEventSounds:
        push ax
        mov  ax, [mario_form]
        cmp  ax, [snap_form]
        je   pe_coin
        ja   pe_grow
        BEEP SND_HURT, 8
pe_grow:
        BEEP SND_POWER, 10
pe_coin:
        mov  ax, [coins]
        cmp  ax, [snap_coins]
        je   pe_stomp
        BEEP SND_COIN, 4
pe_stomp:
        mov  ax, [stomp_chain]
        cmp  ax, [snap_chain]
        jbe  pe_brick
        BEEP SND_STOMP, 4
pe_brick:
        cmp  word [last_hit], HIT_BRICK
        jne  pe_score
        BEEP SND_BRICK, 5
pe_score:
        mov  ax, [score_lo]
        cmp  ax, [snap_score]
        je   pe_jump
        BEEP SND_KICK, 4            ; kick or shell kill
pe_jump:
        cmp  word [snap_ground], 0
        je   pe_done
        cmp  word [on_ground], 0
        jne  pe_done
        cmp  word [mario_vy], 0
        jge  pe_done
        BEEP SND_JUMP, 3
pe_done:
        pop  ax
        ret

;=============================================================================
;                                  PAUSED
;=============================================================================
PausedUpdate:
        push ax
        push word SC_P
        call KeyHit
        cmp  ax, 0
        je   pa_esc
        mov  word [game_state], ST_PLAYING
        jmp  pa_done
pa_esc:
        push word SC_ESC
        call KeyHit
        cmp  ax, 0
        je   pa_done
        mov  word [game_state], ST_TITLE
pa_done:
        pop  ax
        ret

PausedDraw:
        call DrawWorld              ; the frozen picture stays visible
        call DrawHUD
        push word 64
        push word 76
        push word 192
        push word 44
        push word COL_HUD_BG
        call FillRect
        push word 64
        push word 76
        push word 192
        push word 44
        push word 2
        push word COL_YELLOW
        call DrawFrame
        push word 84
        push word str_paused
        push word COL_YELLOW
        call DrawTextBig
        push word 104
        push word str_pause_help
        push word COL_WHITE
        call DrawTextCentered
        ret

;=============================================================================
;                                  DYING  (Section 5.8)
;=============================================================================
;-----------------------------------------------------------------------------
; StartDeath
; Purpose : step 1-2 of Section 5.8: freeze the world, jump pose, hop up
;           (no hop for a pit death: Mario just keeps falling)
;-----------------------------------------------------------------------------
StartDeath:
        push word SND_DIE
        push word 20
        call StartSound
        mov  word [game_state], ST_DYING
        mov  word [state_timer], DEATH_FRAMES
        mov  word [pose], POSE_JUMP
        mov  word [invuln_timer], 0     ; always visible
        mov  word [mario_vx], 0
        cmp  word [mario_dead], DEATH_PIT
        je   sd_done
        mov  word [mario_vy], DEATH_HOP
sd_done:
        ret

;-----------------------------------------------------------------------------
; DyingUpdate
; Purpose : gravity with no collisions until Mario is below the screen and
;           at least DEATH_FRAMES have passed, then lives - 1 and
;           LIFE LOST or GAME OVER
;-----------------------------------------------------------------------------
DyingUpdate:
        push ax
        push word [mario_vy]
        call ApplyGravity
        mov  [mario_vy], ax
        cmp  word [mario_y], 400
        jge  dy_timer               ; far below: stop moving (no overflow)
        push word mario_yf
        push word [mario_vy]
        call AddVelocity
dy_timer:
        cmp  word [state_timer], 0
        je   dy_check
        dec  word [state_timer]
        jmp  dy_done
dy_check:
        cmp  word [mario_y], SCREEN_H
        jl   dy_done                ; still visible: keep falling
        dec  word [lives]           ; step 3
        jz   dy_game_over
        mov  word [game_state], ST_LIFELOST
        mov  word [state_timer], LIFELOST_FRAMES
        jmp  dy_done
dy_game_over:
        mov  word [game_state], ST_GAMEOVER
dy_done:
        pop  ax
        ret

DyingDraw:
        call DrawWorld
        call DrawHUD
        ret

;=============================================================================
;                                  LIFE LOST
;=============================================================================
LifeLostUpdate:
        dec  word [state_timer]
        jg   ll_done
        call ResetLevel             ; score, coins, lives are kept
        mov  word [game_state], ST_PLAYING
ll_done:
        ret

LifeLostDraw:
        push word COL_BLACK
        call ClearBuffer
        push word 60
        push word str_world_title
        push word COL_WHITE
        call DrawTextBig
        push word 132
        push word 92
        push word gfx_ms_stand
        push word 0
        call DrawSprite
        push word 156
        push word 96
        push word '*'
        push word COL_WHITE
        call DrawChar
        push word [lives]
        push word 0
        push word 2
        push word 168
        push word 96
        push word COL_WHITE
        call DrawNumber
        push word 130
        push word str_lives_left
        push word COL_YELLOW
        call DrawTextCentered
        ret

;=============================================================================
;                                  WIN  (Section 5.11)
;=============================================================================
;-----------------------------------------------------------------------------
; StartWin
; Purpose : clock frozen, controls off, flag points for the height of the
;           feet (Section 5.4), Mario snaps to the pole
;-----------------------------------------------------------------------------
StartWin:
        push ax
        push word SND_FLAG
        push word 15
        call StartSound
        call MarioFeetRow
        push ax
        call FlagPoints
        mov  [flag_points], ax
        push ax
        call AddScore
        mov  word [game_state], ST_WIN
        mov  word [win_phase], 0
        mov  word [mario_x], POLE_X     ; hold the pole
        mov  byte [mario_xf], 0
        mov  word [mario_vx], 0
        mov  word [mario_vy], 0
        mov  word [facing], FACE_RIGHT
        mov  word [pose], POSE_JUMP
        mov  word [invuln_timer], 0
        pop  ax
        ret

;-----------------------------------------------------------------------------
; WinUpdate
; Purpose : phase 0: Mario and the flag slide down the pole together
;           phase 1: Mario walks right for 1 s (normal physics, he drops off
;                    the base block), then LEVEL COMPLETE
;-----------------------------------------------------------------------------
WinUpdate:
        push ax
        push cx
        cmp  word [win_phase], 0
        jne  wu_walk

        xor  cx, cx                 ; cx = 1 while something still moves
        mov  ax, [mario_y]
        add  ax, [mario_h]
        cmp  ax, 9*TILE_SIZE        ; feet on the base block (row 9 top)?
        jge  wu_flag
        add  word [mario_y], SLIDE_SPEED
        mov  cx, 1
        mov  ax, 9*TILE_SIZE
        sub  ax, [mario_h]
        cmp  [mario_y], ax
        jle  wu_flag
        mov  [mario_y], ax          ; do not pass the base
wu_flag:
        cmp  word [flag_y], FLAG_BOTTOM_Y
        jge  wu_check
        add  word [flag_y], SLIDE_SPEED
        mov  cx, 1
wu_check:
        cmp  cx, 0
        jne  wu_done
        mov  word [win_phase], 1    ; both at the bottom
        mov  word [state_timer], WIN_WALK_FRAMES
        mov  byte [mario_yf], 0
        mov  word [mario_vy], 0
        jmp  wu_done

wu_walk:
        push word IN_RIGHT
        call UpdateMario
        dec  word [state_timer]
        jg   wu_done
        call EnterComplete
wu_done:
        pop  cx
        pop  ax
        ret

WinDraw:
        push ax
        push cx
        call DrawWorld
        call DrawHUD
        mov  cx, 4                      ; 5000/2000 -> 4 digits,
        cmp  word [flag_points], 1000   ; 800/400/100 -> 3 digits
        jae  wd_digits
        mov  cx, 3
wd_digits:
        mov  ax, FLAG_COL*TILE_SIZE+12  ; flag points next to the pole
        sub  ax, [camera_x]
        push word [flag_points]
        push word 0
        push cx
        push ax
        push word 20
        push word COL_WHITE
        call DrawNumber
        pop  cx
        pop  ax
        ret

;-----------------------------------------------------------------------------
; EnterComplete
; Purpose : remaining time x 50 is added to the score (Section 5.11 step 4)
;-----------------------------------------------------------------------------
EnterComplete:
        push ax
        mov  ax, [score_lo]
        mov  [score_before_lo], ax
        mov  ax, [score_hi]
        mov  [score_before_hi], ax
        mov  ax, [time_left]
        mov  [time_at_end], ax
        push ax
        call TimeBonusPoints
        mov  [bonus_points], ax
        push ax
        call AddScore
        mov  word [game_state], ST_COMPLETE
        pop  ax
        ret

;=============================================================================
;                                  LEVEL COMPLETE
;=============================================================================
CompleteUpdate:
        push ax
        push word SC_ENTER
        call KeyHit
        cmp  ax, 0
        je   cu_done
        mov  word [game_state], ST_TITLE
cu_done:
        pop  ax
        ret

CompleteDraw:
        call DrawEndBackground
        push word 30
        push word str_complete
        push word COL_YELLOW
        call DrawTextBig

        push word 56                ; SCORE (before the bonus)
        push word 70
        push word str_score
        push word COL_WHITE
        call DrawText
        push word [score_before_lo]
        push word [score_before_hi]
        push word 6
        push word 200
        push word 70
        push word COL_WHITE
        call DrawNumber

        push word 56                ; COINS
        push word 86
        push word str_coins
        push word COL_WHITE
        call DrawText
        push word 200
        push word 86
        push word '*'
        push word COL_WHITE
        call DrawChar
        push word [coins]
        push word 0
        push word 2
        push word 208
        push word 86
        push word COL_WHITE
        call DrawNumber

        push word 56                ; TIME BONUS  ttt*50=bbbbb
        push word 102
        push word str_time_bonus
        push word COL_WHITE
        call DrawText
        push word [time_at_end]
        push word 0
        push word 3
        push word 152
        push word 102
        push word COL_WHITE
        call DrawNumber
        push word 176
        push word 102
        push word str_times50
        push word COL_WHITE
        call DrawText
        push word [bonus_points]
        push word 0
        push word 5
        push word 216
        push word 102
        push word COL_WHITE
        call DrawNumber

        push word 56                ; FINAL SCORE
        push word 126
        push word str_final
        push word COL_YELLOW
        call DrawText
        push word [score_lo]
        push word [score_hi]
        push word 6
        push word 200
        push word 126
        push word COL_YELLOW
        call DrawNumber

        push word 160
        push word str_press_enter
        push word COL_WHITE
        call DrawTextCentered
        ret

;=============================================================================
;                                  GAME OVER
;=============================================================================
GameOverUpdate:
        push ax
        push word SC_ENTER
        call KeyHit
        cmp  ax, 0
        je   go_done
        mov  word [game_state], ST_TITLE
go_done:
        pop  ax
        ret

GameOverDraw:
        call DrawEndBackground
        push word 50
        push word str_game_over
        push word COL_RED
        call DrawTextBig
        push word 72
        push word 100
        push word str_final
        push word COL_WHITE
        call DrawText
        push word [score_lo]
        push word [score_hi]
        push word 6
        push word 184
        push word 100
        push word COL_YELLOW
        call DrawNumber
        push word 150
        push word str_press_enter
        push word COL_WHITE
        call DrawTextCentered
        ret

;-----------------------------------------------------------------------------
; DrawEndBackground - black screen with a double border (end screens)
;-----------------------------------------------------------------------------
DrawEndBackground:
        push word COL_BLACK
        call ClearBuffer
        push word 8
        push word 8
        push word 304
        push word 184
        push word 3
        push word COL_YELLOW
        call DrawFrame
        push word 14
        push word 14
        push word 292
        push word 172
        push word 1
        push word COL_RED
        call DrawFrame
        ret

;=============================================================================
;                    state jump tables and screen texts
;=============================================================================
update_table:   dw TitleUpdate, PlayingUpdate, PausedUpdate, DyingUpdate
                dw LifeLostUpdate, WinUpdate, CompleteUpdate, GameOverUpdate
draw_table:     dw TitleDraw, PlayingDraw, PausedDraw, DyingDraw
                dw LifeLostDraw, WinDraw, CompleteDraw, GameOverDraw

str_title1      db 'SUPER MARIO', 0
str_title2      db 'ENGINE', 0
str_subtitle    db 'COAL PROJECT - NASM + DOSBOX', 0
str_controls    db 'ARROWS MOVE SHIFT RUN SPACE JUMP', 0
str_start       db '  START GAME  ', 0
str_start_sel   db '> START GAME <', 0
str_exit        db '  EXIT  ', 0
str_exit_sel    db '> EXIT <', 0
str_team1       db 'STUDENT ONE  25F-0044', 0    
str_team2       db 'STUDENT TWO  25F-0123', 0     
str_paused      db 'PAUSED', 0
str_pause_help  db 'P RESUME  ESC TITLE', 0
str_world_title db 'WORLD 1-1', 0
str_lives_left  db 'LIVES LEFT', 0
str_complete    db 'LEVEL COMPLETE!', 0
str_time_bonus  db 'TIME BONUS', 0
str_times50     db '*50=', 0
str_final       db 'FINAL SCORE', 0
str_press_enter db 'PRESS ENTER', 0
str_game_over   db 'GAME OVER', 0
