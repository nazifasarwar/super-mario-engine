;=============================================================================
; FILE    : tilemap.asm
; PURPOSE : Reading and writing the working level map. Every collision and
;           block rule in the game asks the map through these procedures.
;=============================================================================

;-----------------------------------------------------------------------------
; MapOffset  (internal helper)
; Purpose : offset of tile (col,row) inside a map = row*60 + col
;           row*60 is done with shifts: row*64 - row*4
; Inputs  : push col -> [bp+6]
;           push row -> [bp+4]
; Outputs : AX = offset (0..719). Caller must pass a valid col/row.
; Changes : AX
;-----------------------------------------------------------------------------
MapOffset:
        push bp
        mov  bp, sp
        push dx

        mov  ax, [bp+4]             ; ax = row
        mov  dx, ax                 ; dx = row
        shl  ax, 6                  ; ax = row*64
        shl  dx, 2                  ; dx = row*4
        sub  ax, dx                 ; ax = row*60
        add  ax, [bp+6]             ; + col

        pop  dx
        pop  bp
        ret  4

;-----------------------------------------------------------------------------
; GetTile
; Purpose : tile code at a world pixel position
; Inputs  : push px -> [bp+6]   world x in pixels (signed)
;           push py -> [bp+4]   world y in pixels (signed)
; Outputs : AX = tile code (0..12)
; Changes : AX
; Edge cases (so nothing can walk off the ends or read outside the map):
;   px < 0 or col >= 60  -> T_GROUND  (an invisible wall at both level ends)
;   py < 0 (above map)   -> T_SKY     (Mario may jump above row 0)
;   row >= 12 (below)    -> T_SKY     (falls on into the pit)
;-----------------------------------------------------------------------------
GetTile:
        push bp
        mov  bp, sp
        push bx
        push cx

        mov  ax, [bp+6]             ; ax = px
        cmp  ax, 0
        jl   gt_wall                ; left of the level
        sar  ax, TILE_SHIFT         ; col = px / 16
        cmp  ax, MAP_COLS
        jge  gt_wall                ; right of the level
        mov  cx, ax                 ; cx = col

        mov  ax, [bp+4]             ; ax = py
        cmp  ax, 0
        jl   gt_sky                 ; above the map
        sar  ax, TILE_SHIFT         ; row = py / 16
        cmp  ax, MAP_ROWS
        jge  gt_sky                 ; below the map

        push cx                     ; col
        push ax                     ; row
        call MapOffset              ; ax = row*60 + col
        mov  bx, ax
        mov  al, [work_map + bx]    ; indexed addressing into the map
        xor  ah, ah                 ; ax = tile code
        jmp  gt_done

gt_wall:
        mov  ax, T_GROUND
        jmp  gt_done
gt_sky:
        mov  ax, T_SKY
gt_done:
        pop  cx
        pop  bx
        pop  bp
        ret  4

;-----------------------------------------------------------------------------
; SetTile
; Purpose : change one tile of the working map (coin taken, block used...)
; Inputs  : push col  -> [bp+8]
;           push row  -> [bp+6]
;           push code -> [bp+4]
; Outputs : work_map updated. Out-of-range col/row is ignored (no write),
;           so a bad call can never corrupt other memory.
; Changes : nothing
;-----------------------------------------------------------------------------
SetTile:
        push bp
        mov  bp, sp
        push ax
        push bx

        mov  ax, [bp+8]             ; col
        cmp  ax, 0
        jl   st_done
        cmp  ax, MAP_COLS
        jge  st_done
        mov  ax, [bp+6]             ; row
        cmp  ax, 0
        jl   st_done
        cmp  ax, MAP_ROWS
        jge  st_done

        push word [bp+8]            ; col
        push word [bp+6]            ; row
        call MapOffset
        mov  bx, ax
        mov  al, [bp+4]             ; new tile code
        mov  [work_map + bx], al

st_done:
        pop  bx
        pop  ax
        pop  bp
        ret  6

;-----------------------------------------------------------------------------
; IsSolid
; Purpose : 1 if a tile code blocks movement, else 0 (table lookup)
; Inputs  : push code -> [bp+4]
; Outputs : AX = 1 solid, 0 not solid. Unknown codes (> T_LAST) count as
;           solid so a bad map byte can never let Mario fall through.
; Changes : AX
;-----------------------------------------------------------------------------
IsSolid:
        push bp
        mov  bp, sp
        push bx

        mov  bx, [bp+4]             ; bx = code
        mov  ax, 1
        cmp  bx, T_LAST
        ja   is_done                ; unsigned: also catches "negative" codes
        mov  al, [solid_table + bx]
        xor  ah, ah
is_done:
        pop  bx
        pop  bp
        ret  2

;-----------------------------------------------------------------------------
; IsSolidAt
; Purpose : 1 if the tile under a world pixel is solid
; Inputs  : push px -> [bp+6]
;           push py -> [bp+4]
; Outputs : AX = 1 / 0
; Changes : AX
;-----------------------------------------------------------------------------
IsSolidAt:
        push bp
        mov  bp, sp

        push word [bp+6]
        push word [bp+4]
        call GetTile                ; ax = tile code
        push ax
        call IsSolid                ; ax = 1 / 0

        pop  bp
        ret  4

;-----------------------------------------------------------------------------
; ResetMap
; Purpose : copy the original level into the working map with one block
;           move (REP MOVSB), so every coin and block comes back
; Inputs  : none
; Outputs : work_map = level_orig
; Changes : nothing
;-----------------------------------------------------------------------------
ResetMap:
        push cx
        push si
        push di
        push es

        push ds
        pop  es                     ; ES = DS (both maps are in our segment)
        mov  si, level_orig         ; DS:SI -> original
        mov  di, work_map           ; ES:DI -> working copy
        mov  cx, MAP_SIZE           ; 720 bytes
        cld                         ; copy forwards
        rep  movsb

        pop  es
        pop  di
        pop  si
        pop  cx
        ret
