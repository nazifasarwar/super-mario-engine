;=============================================================================
; FILE    : draw.asm
; PURPOSE : Sprites, tiles, the scrolling map and every object of the world
;           drawn into the frame buffer (Modules 3, 4 and 6 - drawing part).
;           World x -> screen x is always  screen_x = world_x - camera_x.
;=============================================================================

;-----------------------------------------------------------------------------
; DrawSprite
; Purpose : draw a 16-wide bitmap (16 or 32 rows) into the frame buffer
;           - colour 0 is transparent (never drawn)
;           - SPR_MIRROR : columns read right-to-left (faces left)
;           - SPR_TALL   : 32 rows instead of 16
;           - SPR_HALF   : only every second pixel (checkerboard) is drawn
;           - clipped on all four screen edges: only the visible rows and
;             columns are touched, so nothing outside the buffer is written
; Inputs  : push x      -> [bp+10]   screen x (signed)
;           push y      -> [bp+8]    screen y (signed)
;           push addr   -> [bp+6]    bitmap address
;           push flags  -> [bp+4]
; Outputs : frame buffer
; Changes : nothing
; Locals  : [bp-2] first visible column   [bp-4] last visible column + 1
;           [bp-6] current row            [bp-8] last visible row + 1
;-----------------------------------------------------------------------------
DrawSprite:
        push bp
        mov  bp, sp
        sub  sp, 8                  ; room for 4 local words
        push ax
        push bx
        push cx
        push dx
        push si
        push di
        push es

        ; ---- visible columns: c0 = max(0,-x), c1 = min(16, 320-x) ----
        xor  ax, ax
        cmp  word [bp+10], 0
        jge  ds_c0
        mov  ax, [bp+10]
        neg  ax
ds_c0:  mov  [bp-2], ax
        mov  ax, SCREEN_W
        sub  ax, [bp+10]
        cmp  ax, 16
        jle  ds_c1
        mov  ax, 16
ds_c1:  mov  [bp-4], ax
        cmp  ax, [bp-2]
        jle  ds_done                ; completely left or right of the screen

        ; ---- visible rows: r0 = max(0,-y), r1 = min(h, 200-y) ----
        mov  cx, 16                 ; cx = height
        test word [bp+4], SPR_TALL
        jz   ds_h
        mov  cx, 32
ds_h:   xor  ax, ax
        cmp  word [bp+8], 0
        jge  ds_r0
        mov  ax, [bp+8]
        neg  ax
ds_r0:  mov  [bp-6], ax
        mov  ax, SCREEN_H
        sub  ax, [bp+8]
        cmp  ax, cx
        jle  ds_r1
        mov  ax, cx
ds_r1:  mov  [bp-8], ax
        cmp  ax, [bp-6]
        jle  ds_done                ; completely above or below the screen

        mov  es, [fb_seg]

ds_row:
        ; di = offset of (x, y+row) ; si = bitmap row start
        mov  ax, [bp+8]
        add  ax, [bp-6]             ; screen y of this row
        push word [bp+10]
        push ax
        call PixelOffset            ; works for negative x too: the
        mov  di, ax                 ; visible columns add back to >= 0
        mov  si, [bp-6]
        shl  si, 4                  ; row * 16 bytes
        add  si, [bp+6]

        mov  cx, [bp-2]             ; cx = column
ds_col:
        mov  bx, cx
        test word [bp+4], SPR_MIRROR
        jz   ds_read
        mov  bx, 15
        sub  bx, cx                 ; mirrored column
ds_read:
        mov  al, [si+bx]            ; based-indexed: bitmap row + column
        cmp  al, 0
        je   ds_next                ; transparent
        test word [bp+4], SPR_HALF
        jz   ds_put
        mov  dx, [bp+8]             ; checkerboard: skip when
        add  dx, [bp-6]             ; (screen x + screen y) is odd
        add  dx, [bp+10]
        add  dx, cx
        test dx, 1
        jnz  ds_next
ds_put:
        mov  bx, di
        add  bx, cx
        mov  [es:bx], al
ds_next:
        inc  cx
        cmp  cx, [bp-4]
        jl   ds_col

        inc  word [bp-6]
        mov  ax, [bp-6]
        cmp  ax, [bp-8]
        jl   ds_row

ds_done:
        pop  es
        pop  di
        pop  si
        pop  dx
        pop  cx
        pop  bx
        pop  ax
        mov  sp, bp                 ; drop the locals
        pop  bp
        ret  8

;-----------------------------------------------------------------------------
; DrawTile
; Purpose : draw tile 'code' at a screen position (sky = nothing to draw)
;           Fast path: an opaque tile that is completely on screen is copied
;           with REP MOVSW, 8 words per row (most of the map is ground).
;           Otherwise DrawSprite (transparency + clipping) is used.
; Inputs  : push sx   -> [bp+8]
;           push sy   -> [bp+6]
;           push code -> [bp+4]
; Outputs : frame buffer
; Changes : nothing
;-----------------------------------------------------------------------------
DrawTile:
        push bp
        mov  bp, sp
        push ax
        push bx
        push cx
        push dx
        push si
        push di
        push es

        mov  bx, [bp+4]
        cmp  bx, T_SKY
        je   dt_done
        cmp  bx, T_LAST
        ja   dt_done                ; unknown code: draw nothing
        mov  si, bx
        shl  si, 1
        mov  si, [tile_gfx_table+si] ; si -> bitmap

        cmp  byte [tile_opaque+bx], 0
        je   dt_slow
        mov  ax, [bp+8]             ; completely on screen?
        cmp  ax, 0
        jl   dt_slow
        cmp  ax, SCREEN_W-TILE_SIZE
        jg   dt_slow
        mov  ax, [bp+6]
        cmp  ax, 0
        jl   dt_slow
        cmp  ax, SCREEN_H-TILE_SIZE
        jg   dt_slow

        ; ---- fast path: 16 rows of REP MOVSW ----
        push word [bp+8]
        push word [bp+6]
        call PixelOffset
        mov  di, ax                 ; ES:DI -> screen position
        mov  es, [fb_seg]
        cld
        mov  dx, TILE_SIZE          ; rows
dt_row:
        mov  cx, TILE_SIZE/2        ; 8 words = 16 pixels
        rep  movsw                  ; DS:SI (bitmap) -> ES:DI (buffer)
        add  di, SCREEN_W-TILE_SIZE ; next row of the buffer
        dec  dx
        jnz  dt_row
        jmp  dt_done

dt_slow:
        push word [bp+8]
        push word [bp+6]
        push si
        push word 0
        call DrawSprite
dt_done:
        pop  es
        pop  di
        pop  si
        pop  dx
        pop  cx
        pop  bx
        pop  ax
        pop  bp
        ret  6

;-----------------------------------------------------------------------------
; DrawMap
; Purpose : draw the visible part of the working map (Section 5.3):
;           first column = camera_x / 16, it starts at screen x =
;           -(camera_x mod 16); 20 columns + 1 partial column, rows 1..11
;           (row 0 is under the HUD)
; Inputs  : none     Outputs: frame buffer     Changes: nothing
;-----------------------------------------------------------------------------
DrawMap:
        push ax
        push bx
        push cx
        push dx
        push si
        push di

        mov  ax, [camera_x]
        mov  cx, ax
        shr  cx, TILE_SHIFT         ; cx = first column
        and  ax, 15
        neg  ax
        mov  dx, ax                 ; dx = screen x of the first column

        mov  si, 1                  ; si = row
dm_row:
        xor  di, di                 ; di = column counter 0..20
dm_col:
        mov  bx, cx
        add  bx, di                 ; map column
        cmp  bx, MAP_COLS
        jge  dm_next_row            ; past the end of the level
        push bx
        push si
        call MapOffset
        mov  bx, ax
        mov  al, [work_map+bx]
        xor  ah, ah                 ; ax = tile code

        mov  bx, di
        shl  bx, TILE_SHIFT
        add  bx, dx                 ; screen x
        push bx
        mov  bx, si
        shl  bx, TILE_SHIFT
        push bx                     ; screen y = row*16
        push ax
        call DrawTile

        inc  di
        cmp  di, SCREEN_W/TILE_SIZE+1
        jb   dm_col
dm_next_row:
        inc  si
        cmp  si, MAP_ROWS
        jb   dm_row

        pop  di
        pop  si
        pop  dx
        pop  cx
        pop  bx
        pop  ax
        ret

;-----------------------------------------------------------------------------
; DrawClouds
; Purpose : background clouds that scroll at HALF the camera speed
;           (depth effect): screen x = world x - camera_x / 2
; Inputs  : none     Outputs: frame buffer     Changes: nothing
;-----------------------------------------------------------------------------
DrawClouds:
        push ax
        push bx
        push si

        mov  bx, [camera_x]
        shr  bx, 1                  ; half speed
        mov  si, cloud_table
dc_loop:
        mov  ax, [si]
        cmp  ax, -1
        je   dc_done                ; end of the list
        sub  ax, bx                 ; screen x
        push ax
        push word [si+2]
        push word gfx_cloud_l
        push word 0
        call DrawSprite
        add  ax, 16
        push ax
        push word [si+2]
        push word gfx_cloud_r
        push word 0
        call DrawSprite
        add  si, 4
        jmp  dc_loop
dc_done:
        pop  si
        pop  bx
        pop  ax
        ret

;-----------------------------------------------------------------------------
; DrawFlag
; Purpose : flag cloth on the pole, at height flag_y. Drawn mirrored so the
;           cloth hangs on the right of the pole and Mario (who holds the
;           left side while sliding down) never hides it.
; Inputs  : none     Outputs: frame buffer     Changes: nothing
;-----------------------------------------------------------------------------
DrawFlag:
        push ax
        mov  ax, FLAG_COL*TILE_SIZE
        sub  ax, [camera_x]
        push ax
        push word [flag_y]
        push word gfx_flag
        push word SPR_MIRROR
        call DrawSprite
        pop  ax
        ret

;-----------------------------------------------------------------------------
; DrawMario
; Purpose : Mario's sprite for his form and pose, mirrored when facing left.
;           Running alternates two frames every 8 px (walking animation).
;           While invulnerable he is drawn only on alternate frames.
; Inputs  : none     Outputs: frame buffer     Changes: nothing
;-----------------------------------------------------------------------------
DrawMario:
        push ax
        push bx
        push cx

        call MarioVisible
        cmp  ax, 0
        je   dmar_done              ; blinking: skip this frame

        xor  cx, cx                 ; cx = flags
        cmp  word [facing], FACE_LEFT
        jne  dmar_pose
        or   cx, SPR_MIRROR
dmar_pose:
        mov  bx, [pose]             ; 0 stand, 1 run, 2 jump
        cmp  bx, POSE_RUN
        jne  dmar_table
        mov  ax, [mario_x]          ; running: every 8 px switch between
        shr  ax, 3                  ; the run frame and the stand frame
        test ax, 1
        jnz  dmar_table
        mov  bx, POSE_STAND
dmar_table:
        shl  bx, 1                  ; word table index
        cmp  word [mario_form], FORM_SUPER
        je   dmar_super
        mov  bx, [small_frames+bx]
        jmp  dmar_draw
dmar_super:
        or   cx, SPR_TALL
        mov  bx, [super_frames+bx]

dmar_draw:
        mov  ax, [mario_x]
        sub  ax, [camera_x]
        push ax
        push word [mario_y]
        push bx
        push cx
        call DrawSprite
dmar_done:
        pop  cx
        pop  bx
        pop  ax
        ret

;-----------------------------------------------------------------------------
; DrawEnemies
; Purpose : every enemy that is on screen (-16 < screen x < 320)
;           Goomba: walking (flips every 8 px) or flat
;           Koopa : faces its direction; shell when stomped
; Inputs  : none     Outputs: frame buffer     Changes: nothing
;-----------------------------------------------------------------------------
DrawEnemies:
        push ax
        push bx
        push cx
        push si

        mov  si, enemy_table
den_loop:
        cmp  word [si+EN_TYPE], E_NONE
        je   den_next
        push word [si+EN_X]
        call IsVisibleX
        cmp  ax, 0
        je   den_next

        xor  cx, cx                 ; flags
        cmp  word [si+EN_TYPE], E_GOOMBA
        jne  den_koopa
        mov  bx, gfx_goomba_flat
        cmp  word [si+EN_STATE], ES_FLAT
        je   den_draw
        mov  bx, gfx_goomba
        mov  ax, [si+EN_X]
        shr  ax, 3
        test ax, 1
        jz   den_draw
        mov  cx, SPR_MIRROR         ; waddle
        jmp  den_draw
den_koopa:
        mov  bx, gfx_shell
        cmp  word [si+EN_STATE], ES_SHELL
        je   den_draw
        cmp  word [si+EN_STATE], ES_SLIDE
        je   den_draw
        mov  bx, gfx_koopa
        cmp  word [si+EN_VX], 0
        jge  den_draw
        mov  cx, SPR_MIRROR         ; walking left
den_draw:
        mov  ax, [si+EN_X]
        sub  ax, [camera_x]
        push ax
        push word [si+EN_Y]
        push bx
        push cx
        call DrawSprite
den_next:
        add  si, ENEMY_SIZE
        cmp  si, enemy_table+MAX_ENEMIES*ENEMY_SIZE
        jb   den_loop

        pop  si
        pop  cx
        pop  bx
        pop  ax
        ret

;-----------------------------------------------------------------------------
; DrawItems
; Purpose : the mushroom and the coin popping out of a "?" block
; Inputs  : none     Outputs: frame buffer     Changes: nothing
;-----------------------------------------------------------------------------
DrawItems:
        push ax

        cmp  word [mush_rec+EN_TYPE], 0
        je   di_coin
        mov  ax, [mush_rec+EN_X]
        sub  ax, [camera_x]
        push ax
        push word [mush_rec+EN_Y]
        push word gfx_mushroom
        push word 0
        call DrawSprite
di_coin:
        cmp  word [pop_timer], 0
        je   di_done
        mov  ax, [pop_x]
        sub  ax, [camera_x]
        push ax
        push word [pop_y]
        push word gfx_coin
        push word 0
        call DrawSprite
di_done:
        pop  ax
        ret

;-----------------------------------------------------------------------------
; DrawWorld
; Purpose : the whole playing picture except the HUD (Section 5.13 step 9):
;           sky, clouds, tiles, flag, items, enemies, Mario, and the black
;           strip under the map (rows 192..199)
; Inputs  : none     Outputs: frame buffer     Changes: nothing
;-----------------------------------------------------------------------------
DrawWorld:
        push word COL_SKY
        call ClearBuffer
        call DrawClouds
        call DrawMap
        call DrawFlag
        call DrawItems
        call DrawEnemies
        call DrawMario
        push word 0
        push word MAP_ROWS*TILE_SIZE
        push word SCREEN_W
        push word SCREEN_H-MAP_ROWS*TILE_SIZE
        push word COL_BLACK
        call FillRect
        ret
