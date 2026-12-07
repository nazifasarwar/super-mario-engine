;=============================================================================
; FILE    : collide.asm
; PURPOSE : Entity collision (rectangle overlap, stomp test) and the tests
;           of Mario's hitbox against special map tiles (coins, flag pole).
;
; Mario's hitbox: x from mario_x+2 to mario_x+13 (12 px wide),
;                 y from mario_y   to mario_y+mario_h-1.
;=============================================================================

;-----------------------------------------------------------------------------
; RectOverlap
; Purpose : 1 if rectangle A and rectangle B overlap (share any pixel)
; Inputs  : push ax_  -> [bp+18]    push bx_ -> [bp+10]
;           push ay   -> [bp+16]    push by  -> [bp+8]
;           push aw   -> [bp+14]    push bw  -> [bp+6]
;           push ah_  -> [bp+12]    push bh_ -> [bp+4]
;           (all signed pixels; push A's four values, then B's four)
; Outputs : AX = 1 overlap, 0 no overlap
; Changes : AX
; Logic   : they overlap only if all four are true:
;           ax < bx+bw,  bx < ax+aw,  ay < by+bh,  by < ay+ah
;           Rectangles that only touch at an edge do NOT overlap.
;-----------------------------------------------------------------------------
RectOverlap:
        push bp
        mov  bp, sp
        push dx

        mov  dx, [bp+10]
        add  dx, [bp+6]             ; dx = bx + bw
        cmp  [bp+18], dx
        jge  ro_no                  ; A starts right of B's end

        mov  dx, [bp+18]
        add  dx, [bp+14]            ; dx = ax + aw
        cmp  [bp+10], dx
        jge  ro_no                  ; B starts right of A's end

        mov  dx, [bp+8]
        add  dx, [bp+4]             ; dx = by + bh
        cmp  [bp+16], dx
        jge  ro_no                  ; A is below B

        mov  dx, [bp+16]
        add  dx, [bp+12]            ; dx = ay + ah
        cmp  [bp+8], dx
        jge  ro_no                  ; B is below A

        mov  ax, 1
        jmp  ro_done
ro_no:
        xor  ax, ax
ro_done:
        pop  dx
        pop  bp
        ret  16

;-----------------------------------------------------------------------------
; IsStomp
; Purpose : decide stomp or hurt once Mario overlaps an enemy (Section 5.6):
;           a stomp needs Mario moving down AND his feet, in the previous
;           frame, above the middle of the enemy (enemy top + 8).
; Inputs  : push prevFeet -> [bp+8]   Mario's feet y at start of the frame
;           push vy       -> [bp+6]   Mario's vertical speed (8.8)
;           push enemyTop -> [bp+4]   enemy's top y
; Outputs : AX = 1 stomp, 0 side/bottom contact
; Changes : AX
;-----------------------------------------------------------------------------
IsStomp:
        push bp
        mov  bp, sp

        xor  ax, ax
        cmp  word [bp+6], 0
        jle  stp_done               ; not moving down -> no stomp
        mov  ax, [bp+4]
        add  ax, 8                  ; middle of a 16 px enemy
        cmp  [bp+8], ax
        mov  ax, 0                  ; (MOV does not change flags)
        jg   stp_done               ; feet were below the middle -> hurt
        mov  ax, 1
stp_done:
        pop  bp
        ret  6

;-----------------------------------------------------------------------------
; FindTileInHitbox
; Purpose : look for a tile code under Mario's hitbox. Six points are
;           tested: left/right edge (x+2, x+13) at top, middle and bottom
;           (y, y+h/2, y+h-1). A 12 x 32 box covers at most 2 columns and
;           3 rows, so these points reach every tile it touches.
; Inputs  : push code -> [bp+4]   (use for T_COIN / T_FLAG, not T_SKY or
;                                  T_GROUND which GetTile also returns
;                                  for positions outside the map)
; Outputs : AX = 1 found, 0 not found
;           CX = column, DX = row of the first match (only when AX = 1)
; Changes : AX, CX, DX
;-----------------------------------------------------------------------------
FindTileInHitbox:
        push bp
        mov  bp, sp
        push bx
        push si
        push di

        xor  si, si                 ; si = 0,1,2 : which row point
ft_row_loop:
        ; di = y of this test point
        mov  di, [mario_y]
        cmp  si, 1
        jb   ft_have_y              ; si=0 -> top
        mov  ax, [mario_h]
        je   ft_middle
        dec  ax                     ; si=2 -> y + h - 1 (bottom)
        add  di, ax
        jmp  ft_have_y
ft_middle:
        shr  ax, 1                  ; si=1 -> y + h/2
        add  di, ax
ft_have_y:
        xor  bx, bx                 ; bx = 0 left edge, 1 right edge
ft_col_loop:
        mov  cx, [mario_x]
        add  cx, HITBOX_OFF         ; left edge x+2
        cmp  bx, 0
        je   ft_test
        add  cx, HITBOX_W-1         ; right edge x+13
ft_test:
        push cx
        push di
        call GetTile                ; ax = tile at (cx, di)
        cmp  ax, [bp+4]
        je   ft_found
        inc  bx
        cmp  bx, 2
        jb   ft_col_loop
        inc  si
        cmp  si, 3
        jb   ft_row_loop

        xor  ax, ax                 ; nothing found
        jmp  ft_done

ft_found:
        sar  cx, TILE_SHIFT         ; column
        mov  dx, di
        sar  dx, TILE_SHIFT         ; row
        mov  ax, 1
ft_done:
        pop  di
        pop  si
        pop  bx
        pop  bp
        ret  2

;-----------------------------------------------------------------------------
; CollectMapCoins
; Purpose : every free coin tile under Mario's hitbox is collected:
;           tile becomes sky in the working map, +200, coins + 1.
; Inputs  : none     Outputs: map, score, coins     Changes: nothing
; Note    : the loop ends because each coin found is removed from the map.
;-----------------------------------------------------------------------------
CollectMapCoins:
        push ax
        push cx
        push dx
cm_next:
        push word T_COIN
        call FindTileInHitbox       ; ax = found, cx = col, dx = row
        cmp  ax, 0
        je   cm_done
        push cx
        push dx
        push word T_SKY
        call SetTile                ; coin disappears from the working map
        call CollectCoin            ; +200, coins + 1, maybe +1 life
        jmp  cm_next
cm_done:
        pop  dx
        pop  cx
        pop  ax
        ret

;-----------------------------------------------------------------------------
; TouchingFlag
; Purpose : 1 if Mario's hitbox overlaps a flag pole tile
; Inputs  : none
; Outputs : AX = 1 / 0
; Changes : AX
;-----------------------------------------------------------------------------
TouchingFlag:
        push cx
        push dx
        push word T_FLAG
        call FindTileInHitbox
        pop  dx
        pop  cx
        ret

;-----------------------------------------------------------------------------
; MarioFeetRow
; Purpose : map row of Mario's bottom edge, (y + h - 1) / 16
;           (used for the flag pole points)
; Inputs  : none
; Outputs : AX = row (signed)
; Changes : AX
;-----------------------------------------------------------------------------
MarioFeetRow:
        mov  ax, [mario_y]
        add  ax, [mario_h]
        dec  ax
        sar  ax, TILE_SHIFT
        ret
