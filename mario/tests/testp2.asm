;=============================================================================
; FILE    : testp2.asm   (test program, not part of MARIO.COM)
; PURPOSE : Part 2 logic tests: ResetMap, enemies, shells, blocks, mushroom,
;           drawing safety (clipping never writes outside the buffer) and
;           register preservation of every new procedure.
; Build   : nasm -f bin -I src\ -I tests\ tests\testp2.asm -o TESTP2.COM
; Run     : TESTP2 > RESULT2.TXT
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

; slot address shortcuts
E0      equ enemy_table
E1      equ enemy_table+ENEMY_SIZE

;=============================================================================
start:
        call AllocFrameBuffer
        EXPECT 0, "AllocFrameBuffer gets 64000 bytes"
        call Fresh2

;---------------- ResetMap ----------------
        push word 9
        push word 6
        push word T_SKY
        call SetTile
        push word 17
        push word 8
        push word T_SKY
        call SetTile
        call ResetMap
        mov  si, level_orig
        mov  di, work_map
        mov  cx, MAP_SIZE
        xor  ax, ax
t_rm:   mov  bl, [si]
        cmp  bl, [di]
        jne  t_rm_bad
        inc  si
        inc  di
        loop t_rm
        mov  ax, 1
t_rm_bad:
        EXPECT 1, "ResetMap restores all 720 tiles"

;---------------- ResetEnemies ----------------
        call ResetEnemies
        mov  ax, [E0+EN_TYPE]
        EXPECT E_GOOMBA, "ResetEnemies slot 0 = Goomba"
        mov  ax, [E0+EN_X]
        EXPECT 320, "ResetEnemies slot 0 x"
        mov  ax, [E0+EN_VX]
        EXPECT -GOOMBA_SPEED, "Goomba starts walking left 0.5"
        mov  ax, [E1+EN_VX]
        EXPECT -KOOPA_SPEED, "Koopa speed 0.75"
        mov  ax, [enemy_table+7*ENEMY_SIZE+EN_TYPE]
        EXPECT E_NONE, "Unused slot 7 empty"
        mov  ax, [E0+EN_STATE]
        EXPECT ES_WAIT, "Enemies wait until near the screen"

        call UpdateEnemies          ; camera 0: x=320 is within 1 tile
        mov  ax, [E0+EN_STATE]
        EXPECT ES_WALK, "Goomba at screen x 320 activates"
        mov  ax, [E1+EN_STATE]
        EXPECT ES_WAIT, "Koopa at screen x 416 still waits"
        mov  ax, [E1+EN_X]
        EXPECT 26*16, "Waiting enemy does not move"

;---------------- Goomba walking, wall, pit ----------------
        call Fresh2
        push word 0
        push word E_GOOMBA
        push word ES_WALK
        push word 20*16
        push word 144
        push word -GOOMBA_SPEED
        call PlaceEnemy
        call UpdateEnemies
        mov  ax, [E0+EN_X]
        EXPECT 319, "Goomba moves 0.5 px (whole part)"
        mov  ax, [E0+EN_Y]
        EXPECT 144, "Goomba stays on the ground"
        mov  cx, 160
t_gw:   call UpdateEnemies
        loop t_gw
        mov  ax, [E0+EN_VX]
        EXPECT GOOMBA_SPEED, "Goomba turned round at the pipe"
        mov  cx, 400
t_gp:   call UpdateEnemies
        loop t_gp
        mov  ax, [E0+EN_TYPE]
        EXPECT E_NONE, "Goomba walks off into the pit and is removed"

;---------------- Koopa turns at platform edges ----------------
        call Fresh2
        push word 0
        push word E_KOOPA
        push word ES_WALK
        push word 25*16
        push word 144
        push word -KOOPA_SPEED
        call PlaceEnemy
        mov  cx, 300
        mov  dx, 7FFFh               ; smallest x seen
t_kl:   call UpdateEnemies
        mov  ax, [E0+EN_X]
        cmp  ax, dx
        jge  t_kl2
        mov  dx, ax
t_kl2:  loop t_kl
        mov  ax, [E0+EN_TYPE]
        EXPECT E_KOOPA, "Koopa does not fall into the pit"
        mov  ax, dx
        EXPECT 24*16, "Koopa turns exactly at the pit edge"

;---------------- enemies turn at each other ----------------
        call Fresh2
        push word 0
        push word E_GOOMBA
        push word ES_WALK
        push word 100
        push word 144
        push word GOOMBA_SPEED
        call PlaceEnemy
        push word 1
        push word E_GOOMBA
        push word ES_WALK
        push word 130
        push word 144
        push word -GOOMBA_SPEED
        call PlaceEnemy
        mov  cx, 40
t_tw:   call UpdateEnemies
        loop t_tw
        mov  ax, [E0+EN_VX]
        EXPECT -GOOMBA_SPEED, "Goomba A turned at Goomba B"
        mov  ax, [E1+EN_VX]
        EXPECT GOOMBA_SPEED, "Goomba B turned at Goomba A"

;---------------- removal far left / activation ----------------
        call Fresh2
        mov  word [camera_x], 200
        push word 0
        push word E_GOOMBA
        push word ES_WALK
        push word 160                ; screen x -40: still kept
        push word 144
        push word 0
        call PlaceEnemy
        push word 1
        push word E_GOOMBA
        push word ES_WALK
        push word 150                ; screen x -50: more than 32 px left
        push word 144
        push word 0
        call PlaceEnemy
        call UpdateEnemies
        mov  ax, [E0+EN_TYPE]
        EXPECT E_GOOMBA, "Enemy at screen x -40 kept"
        mov  ax, [E1+EN_TYPE]
        EXPECT E_NONE, "Enemy at screen x -50 removed"

;---------------- stomp a Goomba ----------------
        call Fresh2
        push word 0
        push word E_GOOMBA
        push word ES_WALK
        push word 100
        push word 144
        push word 0
        call PlaceEnemy
        mov  word [mario_x], 100
        mov  word [mario_y], 110
        mov  word [mario_vy], 200h
        mov  word [on_ground], 0
        mov  cx, 20
t_st1:  push word 0
        call GameFrame
        cmp  word [E0+EN_STATE], ES_FLAT
        je   t_st1_done
        loop t_st1
t_st1_done:
        mov  ax, [E0+EN_STATE]
        EXPECT ES_FLAT, "Stomped Goomba is flat"
        EXPECTW score_lo, 100, "Stomp +100"
        EXPECTW mario_vy, STOMP_BOUNCE, "Mario bounces -3"
        EXPECTW mario_dead, DEATH_NONE, "Stomp does not hurt Mario"
        push word 0
        push word FLAT_FRAMES
        call Frames
        mov  ax, [E0+EN_TYPE]
        EXPECT E_NONE, "Flat Goomba removed after ~1 s"

        call Fresh2                  ; higher bounce with Space held
        push word 0
        push word E_GOOMBA
        push word ES_WALK
        push word 100
        push word 144
        push word 0
        call PlaceEnemy
        mov  word [mario_x], 100
        mov  word [mario_y], 110
        mov  word [mario_vy], 200h
        mov  word [on_ground], 0
        mov  word [jump_prev], 1
        mov  cx, 20
t_st2:  push word IN_JUMP
        call GameFrame
        cmp  word [E0+EN_STATE], ES_FLAT
        je   t_st2_done
        loop t_st2
t_st2_done:
        EXPECTW mario_vy, STOMP_BOUNCE_HI, "Stomp with Space held bounces higher"

;---------------- two Goombas in one jump ----------------
        call Fresh2
        push word 0
        push word E_GOOMBA
        push word ES_WALK
        push word 100
        push word 144
        push word 0
        call PlaceEnemy
        push word 1
        push word E_GOOMBA
        push word ES_WALK
        push word 106
        push word 144
        push word 0
        call PlaceEnemy
        mov  word [mario_x], 102
        mov  word [mario_y], 110
        mov  word [mario_vy], 200h
        mov  word [on_ground], 0
        mov  cx, 20
t_st3:  push word 0
        call GameFrame
        cmp  word [E0+EN_STATE], ES_FLAT
        je   t_st3_done
        loop t_st3
t_st3_done:
        mov  ax, [E1+EN_STATE]
        EXPECT ES_FLAT, "Both Goombas stomped in the same frame"
        EXPECTW score_lo, 300, "Chain 100 + 200"
        EXPECTW mario_dead, DEATH_NONE, "Second Goomba is not a side hit"

        call Fresh2                  ; chain resets on landing
        mov  word [stomp_chain], 3
        push word 0
        push word 3
        call Frames
        EXPECTW stomp_chain, 0, "Landing resets the stomp chain"

;---------------- side contact ----------------
        call Fresh2
        push word 0
        push word E_GOOMBA
        push word ES_WALK
        push word 120
        push word 144
        push word 0
        call PlaceEnemy
        mov  word [mario_x], 100
        push word IN_RIGHT
        push word 30
        call Frames
        EXPECTW mario_dead, DEATH_ENEMY, "Small Mario walking into a Goomba dies"

        call Fresh2
        push word FORM_SUPER
        call ChangeForm
        push word 0
        push word E_GOOMBA
        push word ES_WALK
        push word 120
        push word 128+16
        push word 0
        call PlaceEnemy
        mov  word [mario_x], 100
        push word IN_RIGHT
        push word 30
        call Frames
        EXPECTW mario_form, FORM_SMALL, "Super Mario touched -> Small"
        EXPECTW mario_dead, DEATH_NONE, "Super Mario touched -> not dead"
        mov  ax, [invuln_timer]
        cmp  ax, 0
        mov  ax, 0
        je   t_inv
        mov  ax, 1
t_inv:  EXPECT 1, "Blinking after the hit"
        push word 0
        push word 20
        call Frames
        EXPECTW mario_dead, DEATH_NONE, "No damage while blinking"

        call Fresh2                  ; stomp works while blinking
        mov  word [invuln_timer], 40
        push word 0
        push word E_GOOMBA
        push word ES_WALK
        push word 100
        push word 144
        push word 0
        call PlaceEnemy
        mov  word [mario_x], 100
        mov  word [mario_y], 110
        mov  word [mario_vy], 200h
        mov  word [on_ground], 0
        push word 0
        push word 10
        call Frames
        mov  ax, [E0+EN_STATE]
        EXPECT ES_FLAT, "Stomp still works while blinking"

;---------------- Koopa: stomp, kick, shell kill ----------------
        call Fresh2
        push word 0
        push word E_KOOPA
        push word ES_WALK
        push word 100
        push word 144
        push word 0
        call PlaceEnemy
        push word 1
        push word E_GOOMBA
        push word ES_WALK
        push word 190
        push word 144
        push word 0
        call PlaceEnemy
        mov  word [mario_x], 100
        mov  word [mario_y], 110
        mov  word [mario_vy], 200h
        mov  word [on_ground], 0
        mov  cx, 20
t_k1:   push word 0
        call GameFrame
        cmp  word [E0+EN_STATE], ES_SHELL
        je   t_k1_done
        loop t_k1
t_k1_done:
        mov  ax, [E0+EN_STATE]
        EXPECT ES_SHELL, "Stomped Koopa becomes a shell"
        EXPECTW score_lo, 100, "Koopa stomp +100"
        ; move Mario away, let the kick grace run out, then walk into it
        mov  word [mario_x], 40
        mov  word [mario_y], 144
        mov  word [mario_vy], 0
        push word 0
        push word 20
        call Frames
        mov  word [mario_x], 80
        mov  word [mario_y], 144
        mov  word [mario_vx], 0
        mov  cx, 30
t_k2:   push word IN_RIGHT
        call GameFrame
        cmp  word [E0+EN_STATE], ES_SLIDE
        je   t_k2_done
        loop t_k2
t_k2_done:
        mov  ax, [E0+EN_STATE]
        EXPECT ES_SLIDE, "Touching a still shell kicks it"
        mov  ax, [E0+EN_VX]
        EXPECT SHELL_SPEED, "Shell slides away from Mario (right)"
        EXPECTW score_lo, 500, "Kick +400"
        EXPECTW mario_dead, DEATH_NONE, "The kick does not hurt Mario"
        mov  cx, 40
t_k3:   push word 0
        call GameFrame
        loop t_k3
        mov  ax, [E1+EN_TYPE]
        EXPECT E_NONE, "Sliding shell removes the Goomba"
        EXPECTW score_lo, 1000, "Shell kill +500"
        EXPECTW mario_dead, DEATH_NONE, "Mario safe behind the shell"

        call Fresh2                  ; shell bounces off the pipe
        push word 0
        push word E_KOOPA
        push word ES_SLIDE
        push word 160
        push word 144
        push word SHELL_SPEED
        call PlaceEnemy
        mov  cx, 40
t_k4:   call UpdateEnemies
        loop t_k4
        mov  ax, [E0+EN_VX]
        EXPECT -SHELL_SPEED, "Sliding shell bounces off a wall"

        call Fresh2                  ; sliding shell hurts Mario
        push word 0
        push word E_KOOPA
        push word ES_SLIDE
        push word 140
        push word 144
        push word -SHELL_SPEED
        call PlaceEnemy
        mov  word [mario_x], 100
        push word 0
        push word 20
        call Frames
        EXPECTW mario_dead, DEATH_ENEMY, "Sliding shell kills Small Mario"

        call Fresh2                  ; stomping a sliding shell stops it
        push word 0
        push word E_KOOPA
        push word ES_SLIDE
        push word 100
        push word 144
        push word 0
        call PlaceEnemy
        mov  word [mario_x], 100
        mov  word [mario_y], 110
        mov  word [mario_vy], 200h
        mov  word [on_ground], 0
        mov  cx, 20
t_k5:   push word 0
        call GameFrame
        cmp  word [E0+EN_STATE], ES_SHELL
        je   t_k5_done
        loop t_k5
t_k5_done:
        mov  ax, [E0+EN_STATE]
        EXPECT ES_SHELL, "Stomping a sliding shell stops it"
        mov  ax, [E0+EN_VX]
        EXPECT 0, "Stopped shell speed 0"

;---------------- blocks ----------------
        call Fresh2
        push word 9
        push word 6
        call HitBlock
        EXPECT HIT_BUMP, "Small Mario bumps a brick"
        push word 9*16
        push word 6*16
        call GetTile
        EXPECT T_BRICK, "Brick stays for Small Mario"
        EXPECTW score_lo, 0, "Bump gives no points"
        push word FORM_SUPER
        call ChangeForm
        push word 9
        push word 6
        call HitBlock
        EXPECT HIT_BRICK, "Super Mario breaks a brick"
        push word 9*16
        push word 6*16
        call GetTile
        EXPECT T_SKY, "Broken brick becomes sky"
        EXPECTW score_lo, 50, "Brick +50"
        push word 12
        push word 6
        call HitBlock
        EXPECT HIT_COIN, "? block releases a coin"
        EXPECTW coins, 1, "? coin: coins +1"
        EXPECTW score_lo, 250, "? coin: +200"
        EXPECTW pop_timer, COIN_POP_FRAMES, "Coin pops out"
        push word 12
        push word 6
        call HitBlock
        EXPECT HIT_NOTHING, "Empty block: nothing"
        EXPECTW coins, 1, "Each block gives its coin once"
        mov  al, [level_orig+6*60+12]
        xor  ah, ah
        EXPECT T_QCOIN, "Original map unchanged"
        push word 1
        push word 10
        call HitBlock
        EXPECT HIT_NOTHING, "Ground: nothing"

        call Fresh2                  ; full jump into a ? block
        mov  word [mario_x], 12*16
        push word IN_JUMP
        push word 30
        call Frames
        push word 12*16
        push word 6*16
        call GetTile
        EXPECT T_EMPTY, "Jumping into ? block empties it"
        EXPECTW coins, 1, "Jump into ? block: coin"

;---------------- mushroom ----------------
        call Fresh2
        push word 6
        push word 6
        call HitBlock
        EXPECT HIT_MUSH, "? block releases the mushroom"
        mov  ax, [mush_rec+EN_Y]
        EXPECT 5*16, "Mushroom appears on top of the block"
        mov  ax, [mush_rec+EN_VX]
        EXPECT MUSH_SPEED, "Mushroom moves right 1 px/frame"
        mov  word [mario_x], 0       ; out of the way
        mov  cx, 60
t_mu:   call UpdateMushroom
        loop t_mu
        mov  ax, [mush_rec+EN_Y]
        EXPECT 144, "Mushroom falls off the block onto the ground"
        mov  cx, 160
t_mu2:  call UpdateMushroom
        loop t_mu2
        mov  ax, [mush_rec+EN_VX]
        EXPECT -MUSH_SPEED, "Mushroom turns at the pipe"
        mov  ax, [mush_rec+EN_X]
        sub  ax, 4
        mov  [mario_x], ax
        call UpdateMushroom
        EXPECTW mario_form, FORM_SUPER, "Mushroom makes Mario Super"
        EXPECTW mario_y, 128, "Grows upward (feet fixed)"
        EXPECTW score_lo, 1000, "Mushroom +1000"
        mov  ax, [mush_rec+EN_TYPE]
        EXPECT 0, "Mushroom removed after collecting"

        call Fresh2                  ; mushroom into a pit
        push word 21
        push word 10
        call SpawnMushroom
        mov  word [mush_rec+EN_X], 22*16
        mov  word [mush_rec+EN_Y], 140
        mov  cx, 40
t_mp:   call UpdateMushroom
        loop t_mp
        mov  ax, [mush_rec+EN_TYPE]
        EXPECT 0, "Mushroom falling in a pit disappears"

        call Fresh2                  ; mushroom leaves the screen left
        push word 2
        push word 10
        call SpawnMushroom
        mov  word [mush_rec+EN_X], 120
        mov  word [mush_rec+EN_VX], -MUSH_SPEED
        mov  word [camera_x], 140
        call UpdateMushroom
        mov  ax, [mush_rec+EN_TYPE]
        EXPECT 0, "Mushroom off the left of the screen disappears"

;---------------- drawing safety ----------------
; fill the memory just after the frame buffer (fb_seg:FA00..FFFF) with a
; pattern, draw sprites/text far off every edge, check nothing changed
        mov  es, [fb_seg]
        mov  di, 64000
        mov  cx, 1536/2
        mov  ax, 5A5Ah
        cld
        rep  stosw
        push ds
        pop  es
        push word COL_SKY
        call ClearBuffer
%macro DS_AT 3
        push word %1
        push word %2
        push word gfx_mb_stand
        push word %3
        call DrawSprite
%endmacro
        DS_AT -15, 100, SPR_TALL
        mov  es, [fb_seg]
        mov  al, [es:103*320+0]      ; column 15 of row 3 lands on x = 0
        xor  ah, ah
        push ds
        pop  es
        EXPECT COL_RED, "Sprite at x=-15 shows its last column at x=0"
        DS_AT -16, 100, SPR_TALL
        DS_AT 319, 100, SPR_TALL|SPR_MIRROR
        DS_AT 320, 100, SPR_TALL
        DS_AT 100, -31, SPR_TALL
        DS_AT 100, -32, SPR_TALL
        DS_AT 100, 199, SPR_TALL
        DS_AT 100, 200, SPR_TALL
        DS_AT 310, 190, SPR_TALL|SPR_HALF
        DS_AT -32000, -32000, SPR_TALL
        DS_AT 32000, 32000, SPR_TALL
        DS_AT 32760, 190, SPR_TALL
        push word 316
        push word 196
        push word 'A'
        push word COL_WHITE
        call DrawChar
        push word -500
        push word -500
        push word 2000
        push word 2000
        push word COL_RED
        call FillRect
        push word 300
        push word 180
        push word 100
        push word 100
        push word COL_RED
        call FillRect
        push word 400
        push word 50
        push word -50
        push word 10
        push word COL_RED
        call FillRect
        mov  es, [fb_seg]
        mov  di, 64000
        mov  cx, 1536/2
        mov  ax, 5A5Ah
        repe scasw
        mov  ax, 0
        jne  t_guard
        mov  ax, 1
t_guard:
        push ds
        pop  es
        EXPECT 1, "Clipped drawing never writes past the buffer"


;---------------- register preservation and RET n ----------------
        call Fresh2
        call ResetEnemies
        PRESERVE "keep regs ResetMap", ResetMap
        PRESERVE "keep regs EntityWallAt", EntityWallAt, 100, 100
        PRESERVE "keep regs EntityFloorAt", EntityFloorAt, 100, 160
        PRESERVE "keep regs MoveEntity", MoveEntity, E0, 1
        PRESERVE "keep regs ResetEnemies", ResetEnemies
        PRESERVE "keep regs EnemyTurnOthers", EnemyTurnOthers, E0
        PRESERVE "keep regs ShellKills", ShellKills, E0
        PRESERVE "keep regs UpdateOneEnemy", UpdateOneEnemy, E0
        PRESERVE "keep regs UpdateEnemies", UpdateEnemies
        PRESERVE "keep regs EnemyVsMario", EnemyVsMario, E0, 0, 0
        PRESERVE "keep regs MarioVsEnemies", MarioVsEnemies, 0
        PRESERVE "keep regs HitBlock", HitBlock, 12, 6
        PRESERVE "keep regs ProcessHeadHit", ProcessHeadHit
        PRESERVE "keep regs SpawnMushroom", SpawnMushroom, 6, 6
        PRESERVE "keep regs UpdateMushroom", UpdateMushroom
        PRESERVE "keep regs MushroomVsMario", MushroomVsMario
        PRESERVE "keep regs UpdateCoinPop", UpdateCoinPop
        PRESERVE "keep regs ResetItems", ResetItems
        PRESERVE "keep regs ClearBuffer", ClearBuffer, 1
        PRESERVE "keep regs PixelOffset", PixelOffset, 5, 5
        PRESERVE "keep regs PutPixel", PutPixel, 5, 5, 4
        PRESERVE "keep regs FillRect", FillRect, 1, 1, 9, 9, 4
        PRESERVE "keep regs DrawFrame", DrawFrame, 10, 10, 50, 50, 2, 4
        PRESERVE "keep regs DrawSprite", DrawSprite, 10, 10, gfx_goomba, 1
        PRESERVE "keep regs DrawTile", DrawTile, 10, 10, 3
        PRESERVE "keep regs DrawMap", DrawMap
        PRESERVE "keep regs DrawClouds", DrawClouds
        PRESERVE "keep regs DrawFlag", DrawFlag
        PRESERVE "keep regs DrawMario", DrawMario
        PRESERVE "keep regs DrawEnemies", DrawEnemies
        PRESERVE "keep regs DrawItems", DrawItems
        PRESERVE "keep regs DrawWorld", DrawWorld
        PRESERVE "keep regs DrawChar", DrawChar, 5, 5, 'A', 15
        PRESERVE "keep regs DrawText", DrawText, 5, 5, str_score, 15
        PRESERVE "keep regs StrLen", StrLen, str_score
        PRESERVE "keep regs DrawTextCentered", DrawTextCentered, 5, str_score, 15
        PRESERVE "keep regs DrawNumber", DrawNumber, 5, 0, 6, 5, 5, 15
        PRESERVE "keep regs DrawHUD", DrawHUD
        PRESERVE "keep regs CopyBufferToVGA", CopyBufferToVGA

;---------------- summary ----------------
        call FreeFrameBuffer
        EXPECTW fb_seg, 0, "FreeFrameBuffer"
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

;---------------- data last ----------------
%include "engdata.inc"
%include "gamedata.inc"
%include "level.inc"
%include "gfx.inc"
