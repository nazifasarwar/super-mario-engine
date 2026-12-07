;=============================================================================
; FILE    : items.asm
; PURPOSE : Blocks, coins and the mushroom (Section 5.9).
;           MoveMarioY reports a head hit in head_hit/head_col/head_row;
;           ProcessHeadHit turns that into the block's effect here.
;           Only the working map (work_map) is ever changed.
;=============================================================================

;-----------------------------------------------------------------------------
; HitBlock
; Purpose : Mario's head hit tile (col,row) from below
;           brick  : Super -> becomes sky, +50 / Small -> bump only
;           ? coin : becomes empty block, coin pops out (+200, coins+1)
;           ? mush : becomes empty block, a mushroom appears on top
;           other  : nothing (empty block, ground, pipe, stair)
; Inputs  : push col -> [bp+6]
;           push row -> [bp+4]
; Outputs : AX = HIT_NOTHING / HIT_BUMP / HIT_BRICK / HIT_COIN / HIT_MUSH
;           (also stored in last_hit)
; Changes : AX
;-----------------------------------------------------------------------------
HitBlock:
        push bp
        mov  bp, sp
        push bx
        push cx

        mov  bx, [bp+6]
        shl  bx, TILE_SHIFT         ; tile -> pixel (col*16)
        mov  cx, [bp+4]
        shl  cx, TILE_SHIFT         ; row*16
        push bx
        push cx
        call GetTile                ; ax = tile code

        cmp  ax, T_BRICK
        je   hb_brick
        cmp  ax, T_QCOIN
        je   hb_qcoin
        cmp  ax, T_QMUSH
        je   hb_qmush
        mov  ax, HIT_NOTHING
        jmp  hb_done

hb_brick:
        mov  ax, HIT_BUMP
        cmp  word [mario_form], FORM_SUPER
        jne  hb_done                ; Small Mario: the brick stays
        push word [bp+6]
        push word [bp+4]
        push word T_SKY
        call SetTile                ; brick destroyed
        push word BRICK_POINTS
        call AddScore
        mov  ax, HIT_BRICK
        jmp  hb_done

hb_qcoin:
        push word [bp+6]
        push word [bp+4]
        push word T_EMPTY
        call SetTile                ; block used up
        call CollectCoin            ; +200, coins + 1
        mov  [pop_x], bx            ; coin pops out above the block
        sub  cx, TILE_SIZE
        mov  [pop_y], cx
        mov  word [pop_timer], COIN_POP_FRAMES
        mov  ax, HIT_COIN
        jmp  hb_done

hb_qmush:
        push word [bp+6]
        push word [bp+4]
        push word T_EMPTY
        call SetTile
        push word [bp+6]
        push word [bp+4]
        call SpawnMushroom
        mov  ax, HIT_MUSH

hb_done:
        mov  [last_hit], ax
        pop  cx
        pop  bx
        pop  bp
        ret  4

;-----------------------------------------------------------------------------
; ProcessHeadHit
; Purpose : if MoveMarioY reported a head hit this frame, trigger that block
; Inputs  : none     Outputs: map, score, items     Changes: nothing
;-----------------------------------------------------------------------------
ProcessHeadHit:
        push ax
        cmp  word [head_hit], 0
        je   phh_done
        push word [head_col]
        push word [head_row]
        call HitBlock
        mov  word [head_hit], 0     ; handled
phh_done:
        pop  ax
        ret

;-----------------------------------------------------------------------------
; SpawnMushroom
; Purpose : mushroom appears on top of block (col,row) and moves right
; Inputs  : push col -> [bp+6]
;           push row -> [bp+4]
; Outputs : mush_rec active
; Changes : nothing
;-----------------------------------------------------------------------------
SpawnMushroom:
        push bp
        mov  bp, sp
        push ax

        mov  word [mush_rec+EN_TYPE], 1         ; active
        mov  word [mush_rec+EN_STATE], ES_WALK
        mov  ax, [bp+6]
        shl  ax, TILE_SHIFT
        mov  [mush_rec+EN_X], ax                ; same column as the block
        mov  byte [mush_rec+EN_XF], 0
        mov  ax, [bp+4]
        dec  ax
        shl  ax, TILE_SHIFT
        mov  [mush_rec+EN_Y], ax                ; one tile above the block
        mov  byte [mush_rec+EN_YF], 0
        mov  word [mush_rec+EN_VX], MUSH_SPEED
        mov  word [mush_rec+EN_VY], 0

        pop  ax
        pop  bp
        ret  4

;-----------------------------------------------------------------------------
; UpdateMushroom
; Purpose : move the mushroom (gravity, turns at walls), remove it when it
;           falls into a pit or leaves the screen on the left, collect it
;           when Mario overlaps it (+1000, Small -> Super)
; Inputs  : none     Outputs: mush_rec, Mario, score     Changes: nothing
;-----------------------------------------------------------------------------
UpdateMushroom:
        push ax
        cmp  word [mush_rec+EN_TYPE], 0
        je   um_done

        push word mush_rec
        push word 0
        call MoveEntity

        cmp  word [mush_rec+EN_Y], PIT_Y
        jge  um_remove              ; fell into a pit
        mov  ax, [mush_rec+EN_X]
        sub  ax, [camera_x]
        cmp  ax, -ENEMY_W
        jle  um_remove              ; left the screen on the left

        call MushroomVsMario
        jmp  um_done
um_remove:
        mov  word [mush_rec+EN_TYPE], 0
um_done:
        pop  ax
        ret

;-----------------------------------------------------------------------------
; MushroomVsMario
; Purpose : collect the mushroom on overlap with Mario's hitbox
; Inputs  : none     Outputs: Mario, score, mush_rec     Changes: nothing
;-----------------------------------------------------------------------------
MushroomVsMario:
        push ax
        cmp  word [mush_rec+EN_TYPE], 0
        je   mm_done
        cmp  word [mario_dead], DEATH_NONE
        jne  mm_done

        mov  ax, [mario_x]
        add  ax, HITBOX_OFF
        push ax
        push word [mario_y]
        push word HITBOX_W
        push word [mario_h]
        push word [mush_rec+EN_X]
        push word [mush_rec+EN_Y]
        push word ENEMY_W
        push word ENEMY_H
        call RectOverlap
        cmp  ax, 0
        je   mm_done
        mov  word [mush_rec+EN_TYPE], 0     ; collected
        call GrowMario                      ; +1000, Small -> Super
mm_done:
        pop  ax
        ret

;-----------------------------------------------------------------------------
; UpdateCoinPop
; Purpose : the coin released by a "?" block rises for a few frames, then
;           disappears (points were already given by HitBlock)
; Inputs  : none     Outputs: pop_timer, pop_y     Changes: nothing
;-----------------------------------------------------------------------------
UpdateCoinPop:
        cmp  word [pop_timer], 0
        je   up_pop_done
        dec  word [pop_timer]
        sub  word [pop_y], 2
up_pop_done:
        ret

;-----------------------------------------------------------------------------
; ResetItems
; Purpose : no mushroom, no popping coin, flag back at the top
; Inputs  : none     Outputs: item variables     Changes: nothing
;-----------------------------------------------------------------------------
ResetItems:
        mov  word [mush_rec+EN_TYPE], 0
        mov  word [pop_timer], 0
        mov  word [last_hit], HIT_NOTHING
        mov  word [flag_y], FLAG_TOP_Y
        ret
