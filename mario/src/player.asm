;=============================================================================
; FILE    : player.asm
; PURPOSE : Mario's movement, physics (Section 5.2), tile collision
;           (Section 5.6) and health / form changes (Sections 5.1, 5.7).
;
; Per-frame order inside UpdateMario (Section 5.13, step 3):
;   horizontal speed -> gravity -> jump -> move X (+walls) -> move Y
;   (+floor/head) -> pose.  One axis at a time, and no speed is ever more
;   than 16 px/frame, so Mario cannot pass through a tile.
;=============================================================================

;-----------------------------------------------------------------------------
; ResetMario
; Purpose : put Mario at the level start as Small Mario, camera at 0
; Inputs  : none     Outputs: hero variables, camera_x     Changes: nothing
;-----------------------------------------------------------------------------
ResetMario:
        mov  byte [mario_xf], 0
        mov  word [mario_x], MARIO_START_X
        mov  byte [mario_yf], 0
        mov  word [mario_y], MARIO_START_Y
        mov  word [mario_vx], 0
        mov  word [mario_vy], 0
        mov  word [mario_form], FORM_SMALL
        mov  word [mario_hp], HP_SMALL
        mov  word [mario_h], SMALL_H
        mov  word [on_ground], 1
        mov  word [facing], FACE_RIGHT
        mov  word [pose], POSE_STAND
        mov  word [invuln_timer], 0
        mov  word [stomp_chain], 0
        mov  word [jump_prev], 1    ; a Space still held from the menu
                                    ; must be released before a jump
        mov  word [mario_dead], DEATH_NONE
        mov  word [head_hit], 0
        mov  word [camera_x], 0
        ret

;-----------------------------------------------------------------------------
; UpdateMarioSpeed
; Purpose : horizontal speed from the keys (walk, run, brake, friction)
; Inputs  : push inputs -> [bp+4]   (IN_LEFT / IN_RIGHT / IN_RUN bits)
; Outputs : mario_vx, facing
; Changes : nothing
; Rules   : right held: speed < 0 -> brake (BRAKE), else accelerate up to
;           the limit (walk 1.5 or run 2.5). If Shift was released while
;           faster than walk speed, slow down gently to the walk limit.
;           Left held: the mirror image. Both or none held: friction.
;-----------------------------------------------------------------------------
UpdateMarioSpeed:
        push bp
        mov  bp, sp
        push ax
        push bx
        push cx

        mov  cx, MAX_WALK           ; cx = speed limit
        test word [bp+4], IN_RUN
        jz   us_have_limit
        mov  cx, MAX_RUN
us_have_limit:
        mov  bx, [bp+4]
        and  bx, IN_LEFT | IN_RIGHT ; only the direction bits
        mov  ax, [mario_vx]
        cmp  bx, IN_RIGHT
        je   us_right
        cmp  bx, IN_LEFT
        je   us_left

        ; ---- no direction (or both): friction towards 0 ----
        push ax
        push word FRICTION
        call ApproachZero
        jmp  us_store

us_right:
        mov  word [facing], FACE_RIGHT
        cmp  ax, 0
        jge  us_r_forward
        add  ax, BRAKE              ; moving left: brake hard
        jmp  us_store
us_r_forward:
        cmp  ax, cx
        jle  us_r_accel
        sub  ax, FRICTION           ; above the limit (Shift released)
        cmp  ax, cx
        jge  us_store
        mov  ax, cx
        jmp  us_store
us_r_accel:
        add  ax, ACCEL
        cmp  ax, cx
        jle  us_store
        mov  ax, cx                 ; limit reached
        jmp  us_store

us_left:
        mov  word [facing], FACE_LEFT
        neg  cx                     ; cx = -limit
        cmp  ax, 0
        jle  us_l_forward
        sub  ax, BRAKE              ; moving right: brake hard
        jmp  us_store
us_l_forward:
        cmp  ax, cx
        jge  us_l_accel
        add  ax, FRICTION           ; faster than the limit
        cmp  ax, cx
        jle  us_store
        mov  ax, cx
        jmp  us_store
us_l_accel:
        sub  ax, ACCEL
        cmp  ax, cx
        jge  us_store
        mov  ax, cx

us_store:
        mov  [mario_vx], ax
        pop  cx
        pop  bx
        pop  ax
        pop  bp
        ret  2

;-----------------------------------------------------------------------------
; MarioJump
; Purpose : start a jump and cut it short (variable jump height)
; Inputs  : push inputs -> [bp+4]
; Outputs : mario_vy, on_ground, jump_prev
; Changes : nothing
; Rules   : a jump starts only if Space was just pressed (not held from
;           before) AND Mario is on the ground -> no double jump, no
;           automatic re-jump when landing with Space held.
;           Space not held and rising faster than JUMP_CUT -> vy = JUMP_CUT.
;-----------------------------------------------------------------------------
MarioJump:
        push bp
        mov  bp, sp
        push ax

        xor  ax, ax                 ; ax = 1 if Space held now
        test word [bp+4], IN_JUMP
        jz   mj_not_held
        mov  ax, 1

        cmp  word [jump_prev], 0
        jne  mj_save                ; held since before: no new jump
        cmp  word [on_ground], 0
        je   mj_save                ; in the air: no double jump
        mov  word [mario_vy], JUMP_SPEED
        mov  word [on_ground], 0
        jmp  mj_save

mj_not_held:
        cmp  word [mario_vy], JUMP_CUT
        jge  mj_save                ; signed: -5.5 < -2.0 -> rising fast
        mov  word [mario_vy], JUMP_CUT

mj_save:
        mov  [jump_prev], ax
        pop  ax
        pop  bp
        ret  2

;-----------------------------------------------------------------------------
; ProbeColumn
; Purpose : 1 if any tile at x = px is solid along Mario's height
;           (tests y, y+h/2, y+h-1 - covers every row a 16/32 px body touches)
; Inputs  : push px -> [bp+4]
; Outputs : AX = 1 / 0
; Changes : AX
;-----------------------------------------------------------------------------
ProbeColumn:
        push bp
        mov  bp, sp
        push bx

        mov  bx, [mario_y]          ; top
        push word [bp+4]
        push bx
        call IsSolidAt
        cmp  ax, 0
        jne  pc_done

        mov  ax, [mario_h]
        shr  ax, 1
        add  bx, ax                 ; middle
        push word [bp+4]
        push bx
        call IsSolidAt
        cmp  ax, 0
        jne  pc_done

        mov  bx, [mario_y]
        add  bx, [mario_h]
        dec  bx                     ; bottom pixel row
        push word [bp+4]
        push bx
        call IsSolidAt
pc_done:
        pop  bx
        pop  bp
        ret  2

;-----------------------------------------------------------------------------
; ProbeRow
; Purpose : 1 if the tile under the hitbox's left (x+2) or right (x+13)
;           edge is solid at y = py
; Inputs  : push py -> [bp+4]
; Outputs : AX = 1 / 0
; Changes : AX
;-----------------------------------------------------------------------------
ProbeRow:
        push bp
        mov  bp, sp
        push bx

        mov  bx, [mario_x]
        add  bx, HITBOX_OFF
        push bx
        push word [bp+4]
        call IsSolidAt
        cmp  ax, 0
        jne  pr_done
        add  bx, HITBOX_W-1
        push bx
        push word [bp+4]
        call IsSolidAt
pr_done:
        pop  bx
        pop  bp
        ret  2

;-----------------------------------------------------------------------------
; MoveMarioX
; Purpose : x = x + vx, then stop at the level ends and at solid walls
; Inputs  : none     Outputs: mario_x, mario_xf, mario_vx     Changes: nothing
; Wall test: the pixel just OUTSIDE the hitbox in the moving direction is
;            tested (x+14 going right, x+1 going left). So Mario touching a
;            wall gets speed 0 every frame, instead of creeping into it
;            by fractions of a pixel.
; Wall snap: wall in column c on the right -> x = 16c - 14 (x+13 = 16c-1)
;            wall in column c on the left  -> x = 16c + 14 (x+2  = 16c+16)
;            16c is found by masking the low 4 bits: px AND 0FFF0h
;-----------------------------------------------------------------------------
MoveMarioX:
        push ax
        push bx

        push word mario_xf
        push word [mario_vx]
        call AddVelocity

        ; ---- level ends: past an end, or at an end and still pushing ----
        cmp  word [mario_x], 0
        jl   mx_left_end
        jg   mx_check_right
        cmp  word [mario_vx], 0     ; x = 0 exactly
        jge  mx_check_right
mx_left_end:
        mov  word [mario_x], 0
        jmp  mx_stop
mx_check_right:
        cmp  word [mario_x], LEVEL_W-MARIO_W
        jg   mx_right_end
        jl   mx_walls
        cmp  word [mario_vx], 0     ; x = 944 exactly
        jle  mx_walls
mx_right_end:
        mov  word [mario_x], LEVEL_W-MARIO_W
        jmp  mx_stop

mx_walls:
        mov  ax, [mario_vx]
        cmp  ax, 0
        je   mx_done
        jl   mx_moving_left

        mov  bx, [mario_x]
        add  bx, HITBOX_OFF+HITBOX_W    ; 1 px right of the hitbox (x+14)
        push bx
        call ProbeColumn
        cmp  ax, 0
        je   mx_done
        and  bx, 0FFF0h             ; left side of the wall tile
        sub  bx, HITBOX_OFF+HITBOX_W
        mov  [mario_x], bx
        jmp  mx_stop

mx_moving_left:
        mov  bx, [mario_x]
        add  bx, HITBOX_OFF-1       ; 1 px left of the hitbox (x+1)
        push bx
        call ProbeColumn
        cmp  ax, 0
        je   mx_done
        and  bx, 0FFF0h
        add  bx, TILE_SIZE-HITBOX_OFF
        mov  [mario_x], bx

mx_stop:
        mov  byte [mario_xf], 0
        mov  word [mario_vx], 0
mx_done:
        pop  bx
        pop  ax
        ret

;-----------------------------------------------------------------------------
; MoveMarioY
; Purpose : y = y + vy, then:
;           rising  + solid above head -> stop under the tile, vy = 0,
;                     report the hit tile (head_hit/head_col/head_row);
;                     the tile under the centre of the head is preferred.
;           falling + solid under feet -> stand on the tile, vy = 0,
;                     on_ground = 1, stomp_chain = 0
;           top of Mario at y >= 192   -> mario_dead = DEATH_PIT
; Inputs  : none
; Outputs : mario_y, mario_yf, mario_vy, on_ground, stomp_chain,
;           head_hit/head_col/head_row, mario_dead
; Changes : nothing
;-----------------------------------------------------------------------------
MoveMarioY:
        push ax
        push bx
        push cx

        push word mario_yf
        push word [mario_vy]
        call AddVelocity
        mov  word [head_hit], 0

        cmp  word [mario_vy], 0
        jge  my_falling

        ; ---------------- rising: test the head ----------------
        mov  word [on_ground], 0
        push word [mario_y]
        call ProbeRow
        cmp  ax, 0
        je   my_pit

        ; which tile was hit? centre first, then left edge, then right edge
        mov  cx, [mario_x]
        add  cx, 8                  ; centre of the head
        push cx
        push word [mario_y]
        call IsSolidAt
        cmp  ax, 0
        jne  my_have_col
        mov  cx, [mario_x]
        add  cx, HITBOX_OFF
        push cx
        push word [mario_y]
        call IsSolidAt
        cmp  ax, 0
        jne  my_have_col
        mov  cx, [mario_x]
        add  cx, HITBOX_OFF+HITBOX_W-1
my_have_col:
        sar  cx, TILE_SHIFT
        mov  [head_col], cx
        mov  bx, [mario_y]
        sar  bx, TILE_SHIFT
        mov  [head_row], bx
        mov  word [head_hit], 1

        inc  bx
        shl  bx, TILE_SHIFT         ; y = bottom of the hit tile
        mov  [mario_y], bx
        mov  byte [mario_yf], 0
        mov  word [mario_vy], 0
        jmp  my_pit

        ; ---------------- falling / standing: test the feet ----------------
my_falling:
        mov  bx, [mario_y]
        add  bx, [mario_h]          ; first pixel row below Mario
        push bx
        call ProbeRow
        cmp  ax, 0
        jne  my_land
        mov  word [on_ground], 0
        jmp  my_pit
my_land:
        and  bx, 0FFF0h             ; top of the floor tile
        sub  bx, [mario_h]
        mov  [mario_y], bx
        mov  byte [mario_yf], 0
        mov  word [mario_vy], 0
        mov  word [on_ground], 1
        mov  word [stomp_chain], 0

my_pit:
        cmp  word [mario_y], PIT_Y
        jl   my_done
        cmp  word [mario_dead], DEATH_NONE
        jne  my_done
        mov  word [mario_dead], DEATH_PIT
my_done:
        pop  cx
        pop  bx
        pop  ax
        ret

;-----------------------------------------------------------------------------
; UpdatePose
; Purpose : which sprite to draw: jump in the air, run when moving on the
;           ground, stand when still
; Inputs  : none     Outputs: pose     Changes: nothing
;-----------------------------------------------------------------------------
UpdatePose:
        cmp  word [on_ground], 0
        jne  up_ground
        mov  word [pose], POSE_JUMP
        ret
up_ground:
        cmp  word [mario_vx], 0
        je   up_stand
        mov  word [pose], POSE_RUN
        ret
up_stand:
        mov  word [pose], POSE_STAND
        ret

;-----------------------------------------------------------------------------
; UpdateMario
; Purpose : one frame of Mario (Section 5.13 step 3)
; Inputs  : push inputs -> [bp+4]
; Outputs : hero variables
; Changes : nothing
;-----------------------------------------------------------------------------
UpdateMario:
        push bp
        mov  bp, sp
        push ax

        mov  ax, [mario_y]
        add  ax, [mario_h]
        mov  [prev_feet], ax        ; for the stomp test later this frame

        push word [bp+4]
        call UpdateMarioSpeed

        push word [mario_vy]
        call ApplyGravity
        mov  [mario_vy], ax

        push word [bp+4]
        call MarioJump

        call MoveMarioX
        call MoveMarioY
        call UpdatePose

        pop  ax
        pop  bp
        ret  2

;-----------------------------------------------------------------------------
; MarioBounce
; Purpose : bounce up after a stomp (higher if Space is held)
; Inputs  : push inputs -> [bp+4]
; Outputs : mario_vy, on_ground
; Changes : nothing
;-----------------------------------------------------------------------------
MarioBounce:
        push bp
        mov  bp, sp

        mov  word [mario_vy], STOMP_BOUNCE
        test word [bp+4], IN_JUMP
        jz   mb_done
        mov  word [mario_vy], STOMP_BOUNCE_HI
mb_done:
        mov  word [on_ground], 0
        pop  bp
        ret  2

;-----------------------------------------------------------------------------
; ChangeForm
; Purpose : switch Small <-> Super keeping the feet in place:
;           y_top = y_feet - new height  (Section 5.1)
; Inputs  : push newForm -> [bp+4]   (FORM_SMALL / FORM_SUPER)
; Outputs : mario_form, mario_hp, mario_h, mario_y
; Changes : nothing
;-----------------------------------------------------------------------------
ChangeForm:
        push bp
        mov  bp, sp
        push ax
        push bx

        mov  ax, [mario_y]
        add  ax, [mario_h]          ; ax = feet

        cmp  word [bp+4], FORM_SUPER
        je   cf_super
        mov  word [mario_form], FORM_SMALL
        mov  word [mario_hp], HP_SMALL
        mov  bx, SMALL_H
        jmp  cf_set
cf_super:
        mov  word [mario_form], FORM_SUPER
        mov  word [mario_hp], HP_SUPER
        mov  bx, SUPER_H
cf_set:
        mov  [mario_h], bx
        sub  ax, bx                 ; new top = feet - height
        mov  [mario_y], ax

        pop  bx
        pop  ax
        pop  bp
        ret  2

;-----------------------------------------------------------------------------
; HurtMario
; Purpose : Mario touched an enemy / moving shell without stomping it
;           (Section 5.7)
; Inputs  : none
; Outputs : AX = 0 nothing happened (blinking or already dead)
;                1 Super -> Small, 2 s of invulnerability
;                2 Small Mario dies (mario_dead = DEATH_ENEMY)
; Changes : AX
;-----------------------------------------------------------------------------
HurtMario:
        xor  ax, ax
        cmp  word [mario_dead], DEATH_NONE
        jne  hm_done
        cmp  word [invuln_timer], 0
        jne  hm_done

        cmp  word [mario_hp], HP_SUPER
        jb   hm_die
        push word FORM_SMALL
        call ChangeForm             ; HP 2 -> 1, sprite shrinks
        mov  word [invuln_timer], INVULN_FRAMES
        mov  ax, 1
        ret
hm_die:
        mov  word [mario_dead], DEATH_ENEMY
        mov  ax, 2
hm_done:
        ret

;-----------------------------------------------------------------------------
; GrowMario
; Purpose : mushroom collected: +1000, Small -> Super. Already Super: only
;           the points (HP never above 2)
; Inputs  : none     Outputs: score, form     Changes: nothing
;-----------------------------------------------------------------------------
GrowMario:
        push word 1000
        call AddScore
        cmp  word [mario_form], FORM_SUPER
        je   gm_done
        push word FORM_SUPER
        call ChangeForm
gm_done:
        ret

;-----------------------------------------------------------------------------
; UpdateInvuln
; Purpose : count the blinking timer down once per frame
; Inputs  : none     Outputs: invuln_timer     Changes: nothing
;-----------------------------------------------------------------------------
UpdateInvuln:
        cmp  word [invuln_timer], 0
        je   ui_done
        dec  word [invuln_timer]
ui_done:
        ret

;-----------------------------------------------------------------------------
; MarioVisible
; Purpose : blinking: while invulnerable draw Mario only on even frames
; Inputs  : none
; Outputs : AX = 1 draw Mario this frame, 0 skip
; Changes : AX
;-----------------------------------------------------------------------------
MarioVisible:
        mov  ax, [invuln_timer]
        and  ax, 1                  ; odd timer value -> hidden
        xor  ax, 1                  ; flip: 1 = visible
        ret
