;=============================================================================
; FILE    : enemy.asm
; PURPOSE : Enemies of Section 5.5: Goomba, Koopa and its shell.
;           Enemies live in enemy_table: MAX_ENEMIES fixed-size records
;           (layout EN_... in const.inc). A procedure gets the ADDRESS of a
;           record in BX and reaches the fields with based addressing,
;           e.g. [bx+EN_X].
;           MoveEntity is shared with the mushroom (items.asm).
;=============================================================================

;-----------------------------------------------------------------------------
; EntityWallAt
; Purpose : 1 if a 16 px tall body whose top is 'top' touches a solid tile
;           at x = px (tests top row and bottom row)
; Inputs  : push px  -> [bp+6]
;           push top -> [bp+4]
; Outputs : AX = 1 / 0
; Changes : AX
;-----------------------------------------------------------------------------
EntityWallAt:
        push bp
        mov  bp, sp
        push bx

        push word [bp+6]
        push word [bp+4]
        call IsSolidAt
        cmp  ax, 0
        jne  ew_done
        mov  bx, [bp+4]
        add  bx, ENEMY_H-1          ; bottom pixel row
        push word [bp+6]
        push bx
        call IsSolidAt
ew_done:
        pop  bx
        pop  bp
        ret  4

;-----------------------------------------------------------------------------
; EntityFloorAt
; Purpose : 1 if a 16 px wide body whose left edge is 'left' has a solid
;           tile at y = py under it (tests x+1 and x+14)
; Inputs  : push left -> [bp+6]
;           push py   -> [bp+4]
; Outputs : AX = 1 / 0
; Changes : AX
;-----------------------------------------------------------------------------
EntityFloorAt:
        push bp
        mov  bp, sp
        push bx

        mov  bx, [bp+6]
        inc  bx                     ; x+1
        push bx
        push word [bp+4]
        call IsSolidAt
        cmp  ax, 0
        jne  ef_done
        add  bx, ENEMY_W-3          ; x+14
        push bx
        push word [bp+4]
        call IsSolidAt
ef_done:
        pop  bx
        pop  bp
        ret  4

;-----------------------------------------------------------------------------
; MoveEntity
; Purpose : move a 16x16 entity record one frame (enemy, shell, mushroom):
;           1. x += vx. A solid tile just outside the moving side -> stand
;              against it and turn round (vx = -vx).
;           2. ledgeTurn = 1 (walking Koopa): if it was on the ground and
;              the tile under its front foot is not solid, undo the step and
;              turn round, so it never walks off a platform.
;           3. gravity, y += vy, land on a solid tile.
; Inputs  : push recPtr    -> [bp+6]   address of the record
;           push ledgeTurn -> [bp+4]   1 = turn at platform edges
; Outputs : record updated
; Changes : nothing
;-----------------------------------------------------------------------------
MoveEntity:
        push bp
        mov  bp, sp
        push ax
        push bx
        push cx
        push dx
        push si
        push di

        mov  bx, [bp+6]             ; bx -> record

        ; ---- was it standing on something before the step? (cx) ----
        mov  ax, [bx+EN_Y]
        add  ax, ENEMY_H
        push word [bx+EN_X]
        push ax
        call EntityFloorAt
        mov  cx, ax                 ; cx = 1 on the ground

        mov  dl, [bx+EN_XF]         ; remember the old position (to undo)
        mov  si, [bx+EN_X]

        lea  ax, [bx+EN_XF]
        push ax
        push word [bx+EN_VX]
        call AddVelocity            ; x += vx

        mov  ax, [bx+EN_VX]
        cmp  ax, 0
        je   me_vertical
        jl   me_left

        ; ---------------- moving right ----------------
        mov  di, [bx+EN_X]
        add  di, ENEMY_W            ; first pixel right of the body
        push di
        push word [bx+EN_Y]
        call EntityWallAt
        cmp  ax, 0
        je   me_right_ledge
        and  di, 0FFF0h             ; left side of the wall tile
        sub  di, ENEMY_W
        mov  [bx+EN_X], di
        jmp  me_turn
me_right_ledge:
        cmp  word [bp+4], 0
        je   me_vertical
        cmp  cx, 0
        je   me_vertical            ; in the air: no ledge rule
        mov  ax, [bx+EN_X]
        add  ax, ENEMY_W-1          ; front foot
        jmp  me_test_ledge

        ; ---------------- moving left ----------------
me_left:
        mov  di, [bx+EN_X]
        dec  di                     ; first pixel left of the body
        push di
        push word [bx+EN_Y]
        call EntityWallAt
        cmp  ax, 0
        je   me_left_ledge
        and  di, 0FFF0h
        add  di, TILE_SIZE          ; right side of the wall tile
        mov  [bx+EN_X], di
        jmp  me_turn
me_left_ledge:
        cmp  word [bp+4], 0
        je   me_vertical
        cmp  cx, 0
        je   me_vertical
        mov  ax, [bx+EN_X]          ; front foot

me_test_ledge:
        mov  di, [bx+EN_Y]
        add  di, ENEMY_H            ; row under the feet
        push ax
        push di
        call IsSolidAt
        cmp  ax, 0
        jne  me_vertical            ; still ground ahead
        mov  [bx+EN_XF], dl         ; undo the step
        mov  [bx+EN_X], si
        neg  word [bx+EN_VX]
        jmp  me_vertical

me_turn:
        mov  byte [bx+EN_XF], 0
        neg  word [bx+EN_VX]        ; turn round

        ; ---------------- vertical: gravity + floor ----------------
me_vertical:
        push word [bx+EN_VY]
        call ApplyGravity
        mov  [bx+EN_VY], ax
        lea  ax, [bx+EN_YF]
        push ax
        push word [bx+EN_VY]
        call AddVelocity            ; y += vy

        cmp  word [bx+EN_VY], 0
        jl   me_done
        mov  di, [bx+EN_Y]
        add  di, ENEMY_H            ; first row under the body
        push word [bx+EN_X]
        push di
        call EntityFloorAt
        cmp  ax, 0
        je   me_done
        and  di, 0FFF0h
        sub  di, ENEMY_H
        mov  [bx+EN_Y], di          ; stand on the tile
        mov  byte [bx+EN_YF], 0
        mov  word [bx+EN_VY], 0

me_done:
        pop  di
        pop  si
        pop  dx
        pop  cx
        pop  bx
        pop  ax
        pop  bp
        ret  4

;-----------------------------------------------------------------------------
; ResetEnemies
; Purpose : clear the enemy table (REP STOSW) and fill it from enemy_start:
;           every enemy waits (ES_WAIT) at its start position facing left
; Inputs  : none     Outputs: enemy_table     Changes: nothing
;-----------------------------------------------------------------------------
ResetEnemies:
        push ax
        push bx
        push cx
        push si
        push di
        push es

        push ds
        pop  es
        mov  di, enemy_table
        mov  cx, MAX_ENEMIES*ENEMY_SIZE/2
        xor  ax, ax
        cld
        rep  stosw                  ; all slots = E_NONE

        mov  cx, [enemy_start]      ; number of enemies
        cmp  cx, MAX_ENEMIES
        jbe  re_count_ok
        mov  cx, MAX_ENEMIES        ; never write past the table
re_count_ok:
        jcxz re_done
        mov  si, enemy_start+2      ; si -> first (type, x, y)
        mov  bx, enemy_table        ; bx -> first record
re_loop:
        mov  ax, [si]
        mov  [bx+EN_TYPE], ax
        mov  word [bx+EN_STATE], ES_WAIT
        mov  ax, [si+2]
        mov  [bx+EN_X], ax
        mov  ax, [si+4]
        mov  [bx+EN_Y], ax
        mov  word [bx+EN_VX], -GOOMBA_SPEED
        cmp  word [bx+EN_TYPE], E_KOOPA
        jne  re_next
        mov  word [bx+EN_VX], -KOOPA_SPEED
re_next:
        add  si, 6
        add  bx, ENEMY_SIZE
        loop re_loop
re_done:
        pop  es
        pop  di
        pop  si
        pop  cx
        pop  bx
        pop  ax
        ret

;-----------------------------------------------------------------------------
; EnemyTurnOthers
; Purpose : a walking enemy that runs into another enemy turns round
;           (only if it is moving TOWARDS that enemy, so two enemies that
;           already turned do not keep flipping)
; Inputs  : push recPtr -> [bp+4]
; Outputs : record's vx may change sign
; Changes : nothing
;-----------------------------------------------------------------------------
EnemyTurnOthers:
        push bp
        mov  bp, sp
        push ax
        push bx
        push di

        mov  bx, [bp+4]
        mov  di, enemy_table
et_loop:
        cmp  di, bx
        je   et_next                ; not with itself
        cmp  word [di+EN_TYPE], E_NONE
        je   et_next
        cmp  word [di+EN_STATE], ES_FLAT
        je   et_next                ; flat Goombas are not in the way
        cmp  word [di+EN_STATE], ES_SLIDE
        je   et_next                ; a sliding shell kills, not blocks

        push word [bx+EN_X]
        push word [bx+EN_Y]
        push word ENEMY_W
        push word ENEMY_H
        push word [di+EN_X]
        push word [di+EN_Y]
        push word ENEMY_W
        push word ENEMY_H
        call RectOverlap
        cmp  ax, 0
        je   et_next

        mov  ax, [di+EN_X]
        cmp  word [bx+EN_VX], 0
        jl   et_moving_left
        cmp  ax, [bx+EN_X]          ; moving right: other is on the right?
        jle  et_next
        jmp  et_turn
et_moving_left:
        cmp  ax, [bx+EN_X]          ; moving left: other is on the left?
        jge  et_next
et_turn:
        neg  word [bx+EN_VX]
        jmp  et_done
et_next:
        add  di, ENEMY_SIZE
        cmp  di, enemy_table+MAX_ENEMIES*ENEMY_SIZE
        jb   et_loop
et_done:
        pop  di
        pop  bx
        pop  ax
        pop  bp
        ret  2

;-----------------------------------------------------------------------------
; ShellKills
; Purpose : a sliding shell removes every Goomba or Koopa it touches,
;           +500 points each (Section 5.4)
; Inputs  : push recPtr -> [bp+4]   (the sliding shell)
; Outputs : other records removed, score
; Changes : nothing
;-----------------------------------------------------------------------------
ShellKills:
        push bp
        mov  bp, sp
        push ax
        push bx
        push di

        mov  bx, [bp+4]
        mov  di, enemy_table
sk_loop:
        cmp  di, bx
        je   sk_next
        cmp  word [di+EN_TYPE], E_NONE
        je   sk_next
        cmp  word [di+EN_STATE], ES_FLAT
        je   sk_next                ; already defeated

        push word [bx+EN_X]
        push word [bx+EN_Y]
        push word ENEMY_W
        push word ENEMY_H
        push word [di+EN_X]
        push word [di+EN_Y]
        push word ENEMY_W
        push word ENEMY_H
        call RectOverlap
        cmp  ax, 0
        je   sk_next
        mov  word [di+EN_TYPE], E_NONE  ; enemy removed
        push word SHELL_POINTS
        call AddScore
sk_next:
        add  di, ENEMY_SIZE
        cmp  di, enemy_table+MAX_ENEMIES*ENEMY_SIZE
        jb   sk_loop

        pop  di
        pop  bx
        pop  ax
        pop  bp
        ret  2

;-----------------------------------------------------------------------------
; UpdateOneEnemy
; Purpose : one frame of one enemy (Section 5.5)
;           - removed when far left of the screen or fallen below the map
;           - WAIT : starts walking when within one tile of the screen
;           - FLAT : counts down, then removed
;           - WALK : moves (Koopa turns at edges), turns at other enemies
;           - SHELL: only falls; kick-grace timer counts down
;           - SLIDE: moves fast, bounces off walls, kills other enemies
; Inputs  : push recPtr -> [bp+4]
; Outputs : record updated
; Changes : nothing
;-----------------------------------------------------------------------------
UpdateOneEnemy:
        push bp
        mov  bp, sp
        push ax
        push bx

        mov  bx, [bp+4]
        cmp  word [bx+EN_TYPE], E_NONE
        je   uo_done

        mov  ax, [bx+EN_X]
        sub  ax, [camera_x]         ; screen x
        cmp  ax, REMOVE_X
        jl   uo_remove              ; left behind

        mov  ax, [bx+EN_STATE]
        cmp  ax, ES_WAIT
        je   uo_wait
        cmp  ax, ES_FLAT
        je   uo_flat
        cmp  ax, ES_WALK
        je   uo_walk
        cmp  ax, ES_SHELL
        je   uo_shell
        ; ---- ES_SLIDE ----
        cmp  word [bx+EN_TIMER], 0
        je   uo_slide_move
        dec  word [bx+EN_TIMER]
uo_slide_move:
        push bx
        push word 0
        call MoveEntity
        push bx
        call ShellKills
        jmp  uo_check_fall

uo_wait:
        mov  ax, [bx+EN_X]
        sub  ax, [camera_x]
        cmp  ax, ACTIVATE_X
        jge  uo_done                ; still too far right
        mov  word [bx+EN_STATE], ES_WALK
        jmp  uo_done

uo_flat:
        dec  word [bx+EN_TIMER]
        jg   uo_done
        jmp  uo_remove

uo_walk:
        xor  ax, ax
        cmp  word [bx+EN_TYPE], E_KOOPA
        jne  uo_walk_move
        mov  ax, 1                  ; Koopas turn at platform edges
uo_walk_move:
        push bx
        push ax
        call MoveEntity
        push bx
        call EnemyTurnOthers
        jmp  uo_check_fall

uo_shell:
        cmp  word [bx+EN_TIMER], 0
        je   uo_shell_move
        dec  word [bx+EN_TIMER]
uo_shell_move:
        push bx
        push word 0
        call MoveEntity             ; vx = 0: only gravity

uo_check_fall:
        cmp  word [bx+EN_Y], PIT_Y
        jl   uo_done
uo_remove:
        mov  word [bx+EN_TYPE], E_NONE
uo_done:
        pop  bx
        pop  ax
        pop  bp
        ret  2

;-----------------------------------------------------------------------------
; UpdateEnemies
; Purpose : update every record of the table (Section 5.13 step 4)
; Inputs  : none     Outputs: enemy_table     Changes: nothing
;-----------------------------------------------------------------------------
UpdateEnemies:
        push bx
        mov  bx, enemy_table
ue_loop:
        push bx
        call UpdateOneEnemy
        add  bx, ENEMY_SIZE
        cmp  bx, enemy_table+MAX_ENEMIES*ENEMY_SIZE
        jb   ue_loop
        pop  bx
        ret

;-----------------------------------------------------------------------------
; EnemyVsMario
; Purpose : Mario against one enemy (Section 5.6, in this order):
;           stationary shell touched -> kick (+400), never hurts
;           stomp                    -> Goomba flat / Koopa or moving
;                                       shell -> still shell; chain points;
;                                       Mario bounces
;           other contact            -> Mario hurt (not during the kick
;                                       grace of a shell he just kicked)
; Inputs  : push recPtr  -> [bp+8]
;           push inputs  -> [bp+6]   (for the higher bounce)
;           push vyStart -> [bp+4]   Mario's vy before any stomp this frame
; Outputs : record, score, Mario
; Changes : nothing
;-----------------------------------------------------------------------------
EnemyVsMario:
        push bp
        mov  bp, sp
        push ax
        push bx
        push cx

        mov  bx, [bp+8]
        cmp  word [bx+EN_TYPE], E_NONE
        je   ev_done
        cmp  word [mario_dead], DEATH_NONE
        jne  ev_done
        mov  ax, [bx+EN_STATE]
        cmp  ax, ES_WAIT
        je   ev_done
        cmp  ax, ES_FLAT
        je   ev_done

        ; ---- do the rectangles overlap? (Mario's 12 px hitbox) ----
        mov  ax, [mario_x]
        add  ax, HITBOX_OFF
        push ax
        push word [mario_y]
        push word HITBOX_W
        push word [mario_h]
        push word [bx+EN_X]
        push word [bx+EN_Y]
        push word ENEMY_W
        push word ENEMY_H
        call RectOverlap
        cmp  ax, 0
        je   ev_done

        ; ---- stomp test (cx = 1 stomp) ----
        push word [prev_feet]
        push word [bp+4]
        push word [bx+EN_Y]
        call IsStomp
        mov  cx, ax

        cmp  word [bx+EN_STATE], ES_SHELL
        jne  ev_not_still_shell

        ; ---------- stationary shell: kick it away from Mario ----------
        cmp  word [bx+EN_TIMER], 0
        jne  ev_done                ; just stopped: ignore for a moment
        mov  ax, [mario_x]
        cmp  ax, [bx+EN_X]
        mov  word [bx+EN_VX], SHELL_SPEED   ; Mario on the left -> right
        jle  ev_kicked
        mov  word [bx+EN_VX], -SHELL_SPEED  ; Mario on the right -> left
ev_kicked:
        mov  word [bx+EN_STATE], ES_SLIDE
        mov  word [bx+EN_TIMER], KICK_GRACE
        push word KICK_POINTS
        call AddScore
        cmp  cx, 0
        je   ev_done
        push word [bp+6]
        call MarioBounce            ; kicked by jumping on it
        jmp  ev_done

ev_not_still_shell:
        cmp  cx, 0
        je   ev_contact

        ; ---------- stomp ----------
        cmp  word [bx+EN_TYPE], E_GOOMBA
        jne  ev_stomp_koopa
        mov  word [bx+EN_STATE], ES_FLAT
        mov  word [bx+EN_TIMER], FLAT_FRAMES
        jmp  ev_stomp_common
ev_stomp_koopa:                     ; walking Koopa or sliding shell
        mov  word [bx+EN_STATE], ES_SHELL
        mov  word [bx+EN_TIMER], KICK_GRACE
ev_stomp_common:
        mov  word [bx+EN_VX], 0
        call AwardStomp             ; chain points (or 1-UP)
        push word [bp+6]
        call MarioBounce
        jmp  ev_done

        ; ---------- side / bottom contact ----------
ev_contact:
        cmp  word [bx+EN_STATE], ES_SLIDE
        jne  ev_hurt
        cmp  word [bx+EN_TIMER], 0
        jne  ev_done                ; kick grace: the kick cannot hurt
ev_hurt:
        call HurtMario              ; ignores it while blinking

ev_done:
        pop  cx
        pop  bx
        pop  ax
        pop  bp
        ret  6

;-----------------------------------------------------------------------------
; MarioVsEnemies
; Purpose : test Mario against every enemy (Section 5.13 step 5). Mario's
;           vy is saved first, so two enemies stomped in the same frame are
;           both stomps (the first bounce must not turn the second into a
;           side hit).
; Inputs  : push inputs -> [bp+4]
; Outputs : enemies, score, Mario
; Changes : nothing
;-----------------------------------------------------------------------------
MarioVsEnemies:
        push bp
        mov  bp, sp
        push bx
        push cx

        mov  cx, [mario_vy]         ; vy at the start of the tests
        mov  bx, enemy_table
mv_loop:
        push bx
        push word [bp+4]
        push cx
        call EnemyVsMario
        add  bx, ENEMY_SIZE
        cmp  bx, enemy_table+MAX_ENEMIES*ENEMY_SIZE
        jb   mv_loop

        pop  cx
        pop  bx
        pop  bp
        ret  2
