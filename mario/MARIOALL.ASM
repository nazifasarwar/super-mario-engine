;#############################################################################
;  MARIOALL.ASM - SUPER MARIO ENGINE, the whole game in ONE file.
;  It is src\mario.asm with every %include'd module pasted in place,
;  so it builds with nothing else:   nasm -f bin MARIOALL.ASM -o MARIO.COM
;  The separate module files in src\ are the same code (for GitHub).
;#############################################################################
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


;=============================================================================
;                      >>>>>>>>>>>>>>>>>>>>  BEGIN CONST.INC
;=============================================================================
;=============================================================================
; FILE    : const.inc
; PURPOSE : Named constants (EQU) for the whole game. No code, no memory.
;           Values come from Appendix A of the project manual.
;=============================================================================

;----------------------------- screen and tiles ------------------------------
SCREEN_W        equ 320             ; pixels across
SCREEN_H        equ 200             ; pixels down
TILE_SIZE       equ 16              ; every tile is 16 x 16 pixels
TILE_SHIFT      equ 4               ; pixel >> 4 = tile number (divide by 16)
MAP_COLS        equ 60              ; level width in tiles
MAP_ROWS        equ 12              ; level height in tiles (row 0 = HUD)
MAP_SIZE        equ MAP_COLS*MAP_ROWS ; 720 bytes per map copy
LEVEL_W         equ MAP_COLS*TILE_SIZE ; 960 pixels
PIT_Y           equ 192             ; top of Mario >= 192 means he fell in a pit

;----------------------------- camera ----------------------------------------
CAM_FOLLOW_X    equ 160             ; Mario is kept at this screen x
CAM_MAX         equ LEVEL_W-SCREEN_W ; 640, last camera position
MARIO_START_X   equ 32              ; world x at level start
MARIO_START_Y   equ 144             ; small Mario standing on row 9

;----------------------------- tile codes (Appendix A.2) ---------------------
T_SKY           equ 0
T_GROUND        equ 1
T_BRICK         equ 2
T_QCOIN         equ 3               ; "?" block holding a coin
T_QMUSH         equ 4               ; "?" block holding a mushroom
T_EMPTY         equ 5               ; used-up block
T_PIPE_TL       equ 6
T_PIPE_TR       equ 7
T_PIPE_BL       equ 8
T_PIPE_BR       equ 9
T_STAIR         equ 10
T_COIN          equ 11              ; free coin (not solid)
T_FLAG          equ 12              ; flag pole (not solid)
T_LAST          equ 12              ; highest valid code

;----------------------------- hero ------------------------------------------
FORM_SMALL      equ 0
FORM_SUPER      equ 1
SMALL_H         equ 16              ; sprite heights
SUPER_H         equ 32
MARIO_W         equ 16              ; sprite width
HITBOX_OFF      equ 2               ; hitbox starts 2 px inside the sprite
HITBOX_W        equ 12              ; hitbox is 12 px wide (centred)
HP_SMALL        equ 1
HP_SUPER        equ 2

FACE_RIGHT      equ 0
FACE_LEFT       equ 1

POSE_STAND      equ 0
POSE_RUN        equ 1
POSE_JUMP       equ 2

;--- input bits: the game loop packs the key table into one word of flags ---
IN_LEFT         equ 1
IN_RIGHT        equ 2
IN_RUN          equ 4
IN_JUMP         equ 8

;--- how Mario died (mario_dead variable) ---
DEATH_NONE      equ 0
DEATH_ENEMY     equ 1
DEATH_PIT       equ 2
DEATH_TIME      equ 3

;----------------------------- physics, 8.8 fixed point (Appendix A.5) -------
ACCEL           equ 0020h           ; 0.125 px/frame per frame
FRICTION        equ 0010h           ; 0.0625
BRAKE           equ 0040h           ; opposite key: brakes faster than friction
MAX_WALK        equ 0180h           ; 1.5
MAX_RUN         equ 0280h           ; 2.5
GRAVITY         equ 0040h           ; 0.25
JUMP_SPEED      equ 0FA80h          ; -5.5
JUMP_CUT        equ 0FE00h          ; -2.0
MAX_FALL        equ 0400h           ; 4.0
STOMP_BOUNCE    equ 0FD00h          ; -3.0
STOMP_BOUNCE_HI equ 0FB00h          ; -5.0 (jump key held while stomping)
GOOMBA_SPEED    equ 0080h           ; 0.5
KOOPA_SPEED     equ 00C0h           ; 0.75
SHELL_SPEED     equ 0300h           ; 3.0
MUSH_SPEED      equ 0100h           ; 1.0

;----------------------------- timing (game runs at 30 frames per second) ----
FPS             equ 30
INVULN_FRAMES   equ 60              ; about 2 seconds of blinking

;----------------------------- game limits (Appendix A.4) --------------------
START_LIVES     equ 3
MAX_LIVES       equ 99
START_TIME      equ 300
COINS_FOR_LIFE  equ 100
SCORE_MAX_HI    equ 000Fh           ; 999,999 = 000F423Fh
SCORE_MAX_LO    equ 423Fh
STOMP_TABLE_LEN equ 10              ; 11th stomp onwards = 1-UP
TIME_BONUS      equ 50              ; points per second left

;----------------------------- colours (default VGA palette indexes) ---------
COL_SKY         equ 78              ; light blue background
COL_BLACK       equ 16              ; real black (index 0 is "transparent")
COL_WHITE       equ 15
COL_YELLOW      equ 44
COL_RED         equ 40
COL_HUD_BG      equ 104             ; dark blue HUD strip
COL_HEART       equ 40              ; red full heart
COL_HEART_EMPTY equ 27              ; grey empty heart

;----------------------------- video and frame buffer -------------------------
VIDEO_SEG       equ 0A000h          ; VGA mode 13h memory
MODE_13H        equ 13h             ; 320x200, 256 colours
MODE_TEXT       equ 03h             ; 80x25 text
FB_PARAS        equ 4000            ; 64000 bytes / 16 = paragraphs to allocate
PROG_PARAS      equ 1000h           ; keep 64 KB for the .COM program itself
HUD_H           equ 16              ; HUD strip height (map row 0)

;--- DrawSprite flags ---
SPR_MIRROR      equ 1               ; draw facing left (flip columns)
SPR_TALL        equ 2               ; 16 x 32 instead of 16 x 16
SPR_HALF        equ 4               ; checkerboard: half transparent

;----------------------------- enemies (Section 5.5) --------------------------
MAX_ENEMIES     equ 8
ENEMY_SIZE      equ 16              ; bytes per enemy record
ENEMY_SHIFT     equ 4               ; index << 4 = record offset
E_NONE          equ 0               ; empty slot / removed
E_GOOMBA        equ 1
E_KOOPA         equ 2

ES_WAIT         equ 0               ; not activated yet (off screen right)
ES_WALK         equ 1               ; walking
ES_FLAT         equ 2               ; stomped Goomba, removed after a while
ES_SHELL        equ 3               ; stationary Koopa shell
ES_SLIDE        equ 4               ; kicked shell

;--- enemy record layout (byte offsets). Same layout for the mushroom. ---
EN_TYPE         equ 0               ; word
EN_STATE        equ 2               ; word
EN_XF           equ 4               ; byte  x fraction   } 3-byte position,
EN_X            equ 5               ; word  x whole px   } see gamedata.inc
EN_YF           equ 7               ; byte
EN_Y            equ 8               ; word
EN_VX           equ 10              ; word  speed, 8.8; its sign = direction
EN_VY           equ 12              ; word
EN_TIMER        equ 14              ; word  flat time / kick grace frames

ENEMY_W         equ 16
ENEMY_H         equ 16
FLAT_FRAMES     equ 30              ; flat Goomba shown about 1 s
KICK_GRACE      equ 8               ; shell ignores Mario for 8 frames
ACTIVATE_X      equ SCREEN_W+TILE_SIZE ; starts walking within 1 tile of screen
REMOVE_X        equ -48             ; removed when its right edge is 32 px
                                    ; left of the screen (screen x < -48)
SHELL_POINTS    equ 500
KICK_POINTS     equ 400

;----------------------------- blocks and items (Section 5.9) ----------------
BRICK_POINTS    equ 50
MUSH_POINTS     equ 1000
COIN_POP_FRAMES equ 16              ; coin rises out of a "?" block
HIT_NOTHING     equ 0               ; HitBlock results
HIT_BUMP        equ 1               ; Small Mario bumped a brick
HIT_BRICK       equ 2               ; brick broken
HIT_COIN        equ 3               ; coin released
HIT_MUSH        equ 4               ; mushroom released

;----------------------------- flag pole --------------------------------------
FLAG_COL        equ 56              ; column of the pole
FLAG_TOP_Y      equ 2*TILE_SIZE     ; flag cloth starts at the top (row 2)

;----------------------------- keyboard (Appendix A.3) ------------------------
KBD_DATA        equ 60h             ; keyboard controller data port
SC_ESC          equ 01h
SC_ENTER        equ 1Ch
SC_SPACE        equ 39h
SC_LSHIFT       equ 2Ah
SC_RSHIFT       equ 36h
SC_LEFT         equ 4Bh
SC_RIGHT        equ 4Dh
SC_UP           equ 48h
SC_DOWN         equ 50h
SC_P            equ 19h
SC_T            equ 14h             ; debug: time = 5 s   (listed in README)
SC_C            equ 2Eh             ; debug: coins = 99   (listed in README)
SC_PREFIX       equ 0E0h            ; extended-key prefix byte
SC_RELEASE      equ 80h             ; bit 7 set = key released

;----------------------------- timer and interrupts ---------------------------
PIC_CMD         equ 20h             ; interrupt controller command port
PIC_EOI         equ 20h             ; end-of-interrupt command
PIT_CMD         equ 43h             ; timer chip command port
PIT_CH0         equ 40h             ; channel 0 = system timer (IRQ 0)
PIT_CH2         equ 42h             ; channel 2 = PC speaker
PIT_MODE_CH0    equ 36h             ; ch 0, low+high byte, mode 3
PIT_MODE_CH2    equ 0B6h            ; ch 2, low+high byte, mode 3
PIT_DIVISOR     equ 39772           ; 1,193,182 Hz / 39,772 = 30.0 ticks/s
SPEAKER_PORT    equ 61h             ; bits 0-1 switch the speaker on
INT_TIMER       equ 08h
INT_KEYBOARD    equ 09h
MAX_CATCHUP     equ 4               ; at most 4 updates per drawn frame

;----------------------------- game states (Section 5.12) ---------------------
ST_TITLE        equ 0
ST_PLAYING      equ 1
ST_PAUSED       equ 2
ST_DYING        equ 3
ST_LIFELOST     equ 4
ST_WIN          equ 5
ST_COMPLETE     equ 6
ST_GAMEOVER     equ 7
ST_EXIT         equ 8

DEATH_FRAMES    equ 45              ; death animation at least 1.5 s
DEATH_HOP       equ 0FB00h          ; -5.0: hop of about 48 px
LIFELOST_FRAMES equ 60              ; Life-lost screen 2 s
WIN_WALK_FRAMES equ 30              ; walk to the castle 1 s
SLIDE_SPEED     equ 2               ; px/frame down the pole
FLAG_BOTTOM_Y   equ 8*TILE_SIZE     ; flag cloth stops above the base block
POLE_X          equ FLAG_COL*TILE_SIZE-6 ; Mario's x while holding the pole

;----------------------------- sounds (bonus): PIT divisor, frames ------------
SND_JUMP        equ 2400
SND_COIN        equ 900
SND_STOMP       equ 4000
SND_KICK        equ 1500
SND_POWER       equ 1300
SND_HURT        equ 3000
SND_DIE         equ 6000
SND_BRICK       equ 5000
SND_FLAG        equ 1000
;                      <<<<<<<<<<<<<<<<<<<<  END CONST.INC

; ---------------------------- procedures ------------------------------------

;=============================================================================
;                      >>>>>>>>>>>>>>>>>>>>  BEGIN MATH.ASM
;=============================================================================
;=============================================================================
; FILE    : math.asm
; PURPOSE : Small arithmetic helpers for 8.8 fixed-point physics.
; CALLING : Parameters are pushed on the stack, first parameter pushed first.
;           Each procedure removes its own parameters (RET n).
;           Every register is preserved except AX when it is the result.
;=============================================================================

;-----------------------------------------------------------------------------
; AddVelocity
; Purpose : position = position + velocity
;           position is 3 bytes [frac byte][whole word] (see data.inc),
;           velocity is an 8.8 signed word.
; Inputs  : push posPtr   ; address of the fraction byte  -> [bp+6]
;           push vel      ; 8.8 signed velocity           -> [bp+4]
; Outputs : position in memory updated
; Changes : nothing (all registers preserved)
; Logic   : 1. add low byte of vel to the fraction byte (may set carry)
;           2. sign-extend high byte of vel to a word (CBW)
;           3. ADC that word to the whole part, so the carry from the
;              fraction is included. Works for negative speeds too:
;              -0.25 = FFC0h -> frac += C0h, whole += FFFFh (-1) + carry
;-----------------------------------------------------------------------------
AddVelocity:
        push bp
        mov  bp, sp
        push ax
        push bx

        mov  bx, [bp+6]             ; bx -> fraction byte
        mov  ax, [bp+4]             ; ax = velocity (ah whole, al fraction)
        add  [bx], al               ; fraction += velocity fraction
        mov  al, ah                 ; al = whole part of velocity
        cbw                         ; ax = whole part, sign extended
        adc  [bx+1], ax             ; whole += whole part + carry

        pop  bx
        pop  ax
        pop  bp
        ret  4

;-----------------------------------------------------------------------------
; ApproachZero
; Purpose : move a signed value towards 0 by 'step' without passing 0
;           (used for friction).
; Inputs  : push value   -> [bp+6]
;           push step    -> [bp+4]   (positive)
; Outputs : AX = new value
; Changes : AX
;-----------------------------------------------------------------------------
ApproachZero:
        push bp
        mov  bp, sp

        mov  ax, [bp+6]             ; ax = value
        cmp  ax, 0
        je   az_done                ; already zero
        jl   az_negative

        sub  ax, [bp+4]             ; positive: subtract the step
        jge  az_done                ; still >= 0, fine
        xor  ax, ax                 ; went past zero -> stop at 0
        jmp  az_done

az_negative:
        add  ax, [bp+4]             ; negative: add the step
        jle  az_done                ; still <= 0, fine
        xor  ax, ax                 ; went past zero -> stop at 0

az_done:
        pop  bp
        ret  4

;-----------------------------------------------------------------------------
; ClampSigned
; Purpose : limit a signed value to the range min..max
; Inputs  : push value -> [bp+8]
;           push min   -> [bp+6]
;           push max   -> [bp+4]
; Outputs : AX = clamped value
; Changes : AX
;-----------------------------------------------------------------------------
ClampSigned:
        push bp
        mov  bp, sp

        mov  ax, [bp+8]             ; ax = value
        cmp  ax, [bp+6]
        jge  cs_check_max
        mov  ax, [bp+6]             ; below min -> min
        jmp  cs_done
cs_check_max:
        cmp  ax, [bp+4]
        jle  cs_done
        mov  ax, [bp+4]             ; above max -> max
cs_done:
        pop  bp
        ret  6

;-----------------------------------------------------------------------------
; ApplyGravity
; Purpose : add gravity to a vertical speed and limit it to the max fall
;           speed. Shared by Mario, enemies and the mushroom.
; Inputs  : push vy  -> [bp+4]   (8.8 signed, + = down)
; Outputs : AX = new vy
; Changes : AX
;-----------------------------------------------------------------------------
ApplyGravity:
        push bp
        mov  bp, sp

        mov  ax, [bp+4]
        add  ax, GRAVITY            ; fall faster every frame
        cmp  ax, MAX_FALL
        jle  ag_done                ; signed compare: rising speeds are < 0
        mov  ax, MAX_FALL           ; terminal speed
ag_done:
        pop  bp
        ret  2
;                      <<<<<<<<<<<<<<<<<<<<  END MATH.ASM

;=============================================================================
;                      >>>>>>>>>>>>>>>>>>>>  BEGIN TILEMAP.ASM
;=============================================================================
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
;                      <<<<<<<<<<<<<<<<<<<<  END TILEMAP.ASM

;=============================================================================
;                      >>>>>>>>>>>>>>>>>>>>  BEGIN CAMERA.ASM
;=============================================================================
;=============================================================================
; FILE    : camera.asm
; PURPOSE : Camera rule of Section 5.3 and world -> screen conversion.
;           Only whole pixels are used, so the picture never jitters.
;=============================================================================

;-----------------------------------------------------------------------------
; UpdateCamera
; Purpose : once per frame, after Mario has moved:
;           1. screen_x = mario_x - camera_x
;           2. if screen_x > 160: new = mario_x - 160
;           3. new is limited to CAM_MAX (640)
;           4. camera only moves right: camera = max(camera, new)
;           5. left wall: if mario_x < camera, mario_x = camera, vx = 0
; Inputs  : none (Mario's position, camera_x)
; Outputs : camera_x, and mario_x / mario_xf / mario_vx at the left wall
; Changes : nothing
;-----------------------------------------------------------------------------
UpdateCamera:
        push ax

        mov  ax, [mario_x]
        sub  ax, [camera_x]         ; ax = Mario's screen x
        cmp  ax, CAM_FOLLOW_X
        jle  uc_left_wall           ; left of the middle: no scrolling

        mov  ax, [mario_x]
        sub  ax, CAM_FOLLOW_X       ; camera that keeps Mario at x = 160
        cmp  ax, CAM_MAX
        jle  uc_not_end
        mov  ax, CAM_MAX            ; end of the level reached
uc_not_end:
        cmp  ax, [camera_x]
        jle  uc_left_wall           ; never move the camera back
        mov  [camera_x], ax

uc_left_wall:
        mov  ax, [camera_x]
        cmp  [mario_x], ax
        jge  uc_done
        mov  [mario_x], ax          ; invisible wall at the screen's left
        mov  byte [mario_xf], 0
        mov  word [mario_vx], 0
uc_done:
        pop  ax
        ret

;-----------------------------------------------------------------------------
; WorldToScreenX
; Purpose : screen x of a world x
; Inputs  : push worldX -> [bp+4]
; Outputs : AX = worldX - camera_x (may be negative or >= 320)
; Changes : AX
;-----------------------------------------------------------------------------
WorldToScreenX:
        push bp
        mov  bp, sp
        mov  ax, [bp+4]
        sub  ax, [camera_x]
        pop  bp
        ret  2

;-----------------------------------------------------------------------------
; IsVisibleX
; Purpose : 1 if a 16 px wide object at worldX is (partly) on screen,
;           i.e. -16 < screen_x < 320
; Inputs  : push worldX -> [bp+4]
; Outputs : AX = 1 visible, 0 not visible
; Changes : AX
;-----------------------------------------------------------------------------
IsVisibleX:
        push bp
        mov  bp, sp

        push word [bp+4]
        call WorldToScreenX         ; ax = screen x
        cmp  ax, -16
        jle  iv_no
        cmp  ax, SCREEN_W
        jge  iv_no
        mov  ax, 1
        jmp  iv_done
iv_no:
        xor  ax, ax
iv_done:
        pop  bp
        ret  2
;                      <<<<<<<<<<<<<<<<<<<<  END CAMERA.ASM

;=============================================================================
;                      >>>>>>>>>>>>>>>>>>>>  BEGIN PLAYER.ASM
;=============================================================================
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
;                      <<<<<<<<<<<<<<<<<<<<  END PLAYER.ASM

;=============================================================================
;                      >>>>>>>>>>>>>>>>>>>>  BEGIN COLLIDE.ASM
;=============================================================================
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
;                      <<<<<<<<<<<<<<<<<<<<  END COLLIDE.ASM

;=============================================================================
;                      >>>>>>>>>>>>>>>>>>>>  BEGIN SCORE.ASM
;=============================================================================
;=============================================================================
; FILE    : score.asm
; PURPOSE : Every scoring and life rule of Section 5.4, the game clock of
;           Section 5.10 and number -> decimal digits for the HUD.
;           All points go through ONE procedure: AddScore.
;=============================================================================

;-----------------------------------------------------------------------------
; AddScore
; Purpose : score = score + points (32-bit), never above 999,999
; Inputs  : push points -> [bp+4]   (unsigned 0..65535)
; Outputs : score_hi:score_lo updated
; Changes : nothing
; Logic   : ADD the low words, ADC 0 into the high word (carry), then clamp.
;-----------------------------------------------------------------------------
AddScore:
        push bp
        mov  bp, sp
        push ax

        mov  ax, [bp+4]
        add  [score_lo], ax         ; low word
        adc  word [score_hi], 0     ; carry into the high word

        ; clamp: if score > 000F423Fh then score = 000F423Fh
        cmp  word [score_hi], SCORE_MAX_HI
        jb   as_done                ; high word smaller -> fine
        ja   as_clamp               ; high word bigger  -> too big
        cmp  word [score_lo], SCORE_MAX_LO
        jbe  as_done                ; equal high, low not bigger -> fine
as_clamp:
        mov  word [score_hi], SCORE_MAX_HI
        mov  word [score_lo], SCORE_MAX_LO
as_done:
        pop  ax
        pop  bp
        ret  2

;-----------------------------------------------------------------------------
; AddLife
; Purpose : lives + 1, never above 99
; Inputs  : none     Outputs: lives updated     Changes: nothing
;-----------------------------------------------------------------------------
AddLife:
        cmp  word [lives], MAX_LIVES
        jae  al_done
        inc  word [lives]
al_done:
        ret

;-----------------------------------------------------------------------------
; CollectCoin
; Purpose : a coin was taken (from the map or from a "?" block):
;           +200 points, coins + 1, at 100 coins: +1 life and coins = 0
; Inputs  : none     Outputs: score, coins, lives     Changes: nothing
;-----------------------------------------------------------------------------
CollectCoin:
        push word 200
        call AddScore
        inc  word [coins]
        cmp  word [coins], COINS_FOR_LIFE
        jb   cc_done
        mov  word [coins], 0        ; 100 coins -> back to 0
        call AddLife                ; ... and one more life
cc_done:
        ret

;-----------------------------------------------------------------------------
; AwardStomp
; Purpose : points for a stomp using the stomp-chain table.
;           1st stomp in a jump = 100, 2nd = 200 ... 10th = 8000,
;           11th and later = 1-UP (no points). Chain counter + 1.
;           The counter is reset to 0 when Mario lands (MoveMarioY).
; Inputs  : none (uses stomp_chain)
; Outputs : AX = points given (0 means a 1-UP was given instead)
; Changes : AX
;-----------------------------------------------------------------------------
AwardStomp:
        push bx

        mov  bx, [stomp_chain]
        cmp  bx, STOMP_TABLE_LEN
        jb   aw_points
        call AddLife                ; 11th+ stomp
        xor  ax, ax
        jmp  aw_done                ; counter stays at 10 (cannot overflow)

aw_points:
        shl  bx, 1                  ; word table: index * 2
        mov  ax, [stomp_table + bx]
        push ax
        call AddScore
        inc  word [stomp_chain]

aw_done:
        pop  bx
        ret

;-----------------------------------------------------------------------------
; FlagPoints
; Purpose : points for touching the flag pole, from the map row of
;           Mario's feet (bottom edge) at the moment of contact
; Inputs  : push feetRow -> [bp+4]
; Outputs : AX = points (row<=3: 5000, 4: 2000, 5: 800, 6-7: 400, 8+: 100)
; Changes : AX
;-----------------------------------------------------------------------------
FlagPoints:
        push bp
        mov  bp, sp

        mov  ax, [bp+4]
        cmp  ax, 3
        jle  fp_5000                ; signed: rows above the pole also = top
        cmp  ax, 4
        je   fp_2000
        cmp  ax, 5
        je   fp_800
        cmp  ax, 7
        jle  fp_400
        mov  ax, 100                ; row 8 or lower
        jmp  fp_done
fp_5000: mov ax, 5000
         jmp fp_done
fp_2000: mov ax, 2000
         jmp fp_done
fp_800:  mov ax, 800
         jmp fp_done
fp_400:  mov ax, 400
fp_done:
        pop  bp
        ret  2

;-----------------------------------------------------------------------------
; TimeBonusPoints
; Purpose : seconds left x 50, using shifts: t*50 = t*32 + t*16 + t*2
; Inputs  : push seconds -> [bp+4]   (0..300, so the result fits 16 bits)
; Outputs : AX = bonus points
; Changes : AX
;-----------------------------------------------------------------------------
TimeBonusPoints:
        push bp
        mov  bp, sp
        push dx

        mov  ax, [bp+4]
        shl  ax, 1                  ; t*2
        mov  dx, ax                 ; dx = t*2
        shl  ax, 3                  ; t*16
        add  dx, ax                 ; dx = t*18
        shl  ax, 1                  ; t*32
        add  ax, dx                 ; t*50

        pop  dx
        pop  bp
        ret  2

;-----------------------------------------------------------------------------
; CountClock
; Purpose : call once per playing frame. Every FPS frames one second is
;           taken off the clock. When the clock reaches 0 Mario dies.
; Inputs  : none
; Outputs : time_left, clock_frames, mario_dead (DEATH_TIME at 0)
; Changes : nothing
;-----------------------------------------------------------------------------
CountClock:
        cmp  word [time_left], 0
        je   ck_dead                ; already 0 (never goes negative)
        inc  word [clock_frames]
        cmp  word [clock_frames], FPS
        jb   ck_done
        mov  word [clock_frames], 0
        dec  word [time_left]
        jnz  ck_done
ck_dead:
        cmp  word [mario_dead], DEATH_NONE
        jne  ck_done                ; keep the first cause of death
        mov  word [mario_dead], DEATH_TIME
ck_done:
        ret

;-----------------------------------------------------------------------------
; NumToDigits
; Purpose : write a 32-bit number as 'count' ASCII digits, zero padded
;           (e.g. 1234 with count 6 -> "001234")
; Inputs  : push lo     -> [bp+10]  low word of the number
;           push hi     -> [bp+8]   high word
;           push count  -> [bp+6]   digits to write (1..8)
;           push buf    -> [bp+4]   address of the output buffer
; Outputs : buffer filled with count characters
; Changes : nothing
; Logic   : repeat count times: divide the 32-bit number by 10 in two
;           steps (high word first, its remainder goes into DX for the low
;           word), push the remainder. Then pop the digits back: they come
;           out in reverse, i.e. most significant first.
;           DX is always < 10 before each DIV, so DIV can never overflow.
;-----------------------------------------------------------------------------
NumToDigits:
        push bp
        mov  bp, sp
        push ax
        push bx
        push cx
        push dx
        push si
        push di

        mov  si, [bp+8]             ; si = high word
        mov  di, [bp+10]            ; di = low word
        mov  cx, [bp+6]             ; cx = count
        jcxz nd_done                ; count 0: write nothing (LOOP would
                                    ; otherwise run 65536 times)
        mov  bx, 10
nd_divide:
        xor  dx, dx
        mov  ax, si
        div  bx                     ; high / 10 -> ax, remainder dx
        mov  si, ax
        mov  ax, di
        div  bx                     ; (rem:low) / 10 -> ax, digit in dx
        mov  di, ax
        push dx                     ; save digit
        loop nd_divide

        mov  cx, [bp+6]
        mov  bx, [bp+4]             ; bx -> buffer
nd_store:
        pop  dx                     ; most significant digit first
        add  dl, '0'
        mov  [bx], dl
        inc  bx
        loop nd_store

nd_done:
        pop  di
        pop  si
        pop  dx
        pop  cx
        pop  bx
        pop  ax
        pop  bp
        ret  8
;                      <<<<<<<<<<<<<<<<<<<<  END SCORE.ASM

;=============================================================================
;                      >>>>>>>>>>>>>>>>>>>>  BEGIN ENEMY.ASM
;=============================================================================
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
;                      <<<<<<<<<<<<<<<<<<<<  END ENEMY.ASM

;=============================================================================
;                      >>>>>>>>>>>>>>>>>>>>  BEGIN ITEMS.ASM
;=============================================================================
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
;                      <<<<<<<<<<<<<<<<<<<<  END ITEMS.ASM

;=============================================================================
;                      >>>>>>>>>>>>>>>>>>>>  BEGIN VIDEO.ASM
;=============================================================================
;=============================================================================
; FILE    : video.asm
; PURPOSE : VGA mode 13h, the off-screen frame buffer and the basic drawing
;           procedures (Modules 2 and 5).
;           Everything is drawn into the frame buffer (segment fb_seg);
;           CopyBufferToVGA puts the finished frame on screen in one block
;           move, so the player never sees a half-drawn frame (no flicker).
;           Pixel offset in a 320-wide screen: y*320 + x = y*256 + y*64 + x
;=============================================================================

;-----------------------------------------------------------------------------
; SetVideoMode
; Purpose : switch the screen mode with BIOS INT 10h, AH = 00h
; Inputs  : push mode -> [bp+4]   (MODE_13H or MODE_TEXT)
; Outputs : screen mode changed
; Changes : nothing
;-----------------------------------------------------------------------------
SetVideoMode:
        push bp
        mov  bp, sp
        push ax

        mov  ax, [bp+4]             ; al = mode
        xor  ah, ah                 ; ah = 00h: set video mode
        int  10h

        pop  ax
        pop  bp
        ret  2

;-----------------------------------------------------------------------------
; AllocFrameBuffer
; Purpose : get 64,000 bytes outside our 64 KB segment for the frame buffer
;           1. a .COM program owns all free memory when it starts, so first
;              shrink our own block to 64 KB (INT 21h AH = 4Ah, ES = our PSP)
;           2. ask DOS for 4000 paragraphs (INT 21h AH = 48h)
; Inputs  : none
; Outputs : AX = 0 ok (fb_seg = segment) / 1 not enough memory
; Changes : AX
;-----------------------------------------------------------------------------
AllocFrameBuffer:
        push bx
        push es

        push cs
        pop  es                     ; .COM: CS = DS = our PSP segment
        mov  bx, PROG_PARAS         ; keep 64 KB (code, data, stack)
        mov  ah, 4Ah
        int  21h
        jc   af_fail

        mov  bx, FB_PARAS           ; 4000 paragraphs = 64,000 bytes
        mov  ah, 48h
        int  21h
        jc   af_fail
        mov  [fb_seg], ax           ; segment of the new block
        xor  ax, ax
        jmp  af_done
af_fail:
        mov  word [fb_seg], 0
        mov  ax, 1
af_done:
        pop  es
        pop  bx
        ret

;-----------------------------------------------------------------------------
; FreeFrameBuffer
; Purpose : give the frame buffer back to DOS (INT 21h AH = 49h)
; Inputs  : none     Outputs: fb_seg = 0     Changes: nothing
;-----------------------------------------------------------------------------
FreeFrameBuffer:
        push ax
        push es
        mov  ax, [fb_seg]
        cmp  ax, 0
        je   ff_done                ; nothing allocated
        mov  es, ax
        mov  ah, 49h
        int  21h
        mov  word [fb_seg], 0
ff_done:
        pop  es
        pop  ax
        ret

;-----------------------------------------------------------------------------
; ClearBuffer
; Purpose : fill the whole frame buffer with one colour using REP STOSW
;           (32,000 words = 64,000 bytes, two pixels per store)
; Inputs  : push colour -> [bp+4]
; Outputs : frame buffer filled
; Changes : nothing
;-----------------------------------------------------------------------------
ClearBuffer:
        push bp
        mov  bp, sp
        push ax
        push cx
        push di
        push es

        mov  es, [fb_seg]
        xor  di, di
        mov  al, [bp+4]
        mov  ah, al                 ; same colour in both bytes of the word
        mov  cx, SCREEN_W*SCREEN_H/2
        cld
        rep  stosw

        pop  es
        pop  di
        pop  cx
        pop  ax
        pop  bp
        ret  2

;-----------------------------------------------------------------------------
; CopyBufferToVGA
; Purpose : copy the finished frame to video memory with REP MOVSW
;           DS:SI = fb_seg:0  ->  ES:DI = A000h:0, 32,000 words
; Inputs  : none     Outputs: picture on screen     Changes: nothing
; Note    : DS is changed during the copy, so fb_seg is read BEFORE that and
;           DS is restored before any variable is used again.
;-----------------------------------------------------------------------------
CopyBufferToVGA:
        push ax
        push cx
        push si
        push di
        push ds
        push es

        mov  ax, VIDEO_SEG
        mov  es, ax
        xor  di, di
        mov  ax, [fb_seg]           ; read while DS is still our segment
        mov  ds, ax
        xor  si, si
        mov  cx, SCREEN_W*SCREEN_H/2
        cld
        rep  movsw

        pop  es
        pop  ds
        pop  di
        pop  si
        pop  cx
        pop  ax
        ret

;-----------------------------------------------------------------------------
; PixelOffset
; Purpose : y*320 + x using shifts: (y << 8) + (y << 6) + x
; Inputs  : push x -> [bp+6]
;           push y -> [bp+4]   (caller makes sure 0 <= y < 200)
; Outputs : AX = offset in the frame buffer
; Changes : AX
;-----------------------------------------------------------------------------
PixelOffset:
        push bp
        mov  bp, sp
        push dx

        mov  ax, [bp+4]
        mov  dx, ax
        shl  ax, 8                  ; y*256
        shl  dx, 6                  ; y*64
        add  ax, dx                 ; y*320
        add  ax, [bp+6]             ; + x

        pop  dx
        pop  bp
        ret  4

;-----------------------------------------------------------------------------
; PutPixel
; Purpose : one pixel into the frame buffer. Off-screen pixels are ignored.
; Inputs  : push x      -> [bp+8]
;           push y      -> [bp+6]
;           push colour -> [bp+4]
; Outputs : frame buffer
; Changes : nothing
;-----------------------------------------------------------------------------
PutPixel:
        push bp
        mov  bp, sp
        push ax
        push di
        push es

        mov  ax, [bp+8]
        cmp  ax, 0
        jl   pp_done
        cmp  ax, SCREEN_W
        jge  pp_done
        mov  ax, [bp+6]
        cmp  ax, 0
        jl   pp_done
        cmp  ax, SCREEN_H
        jge  pp_done

        push word [bp+8]
        push word [bp+6]
        call PixelOffset
        mov  di, ax
        mov  es, [fb_seg]
        mov  al, [bp+4]
        mov  [es:di], al
pp_done:
        pop  es
        pop  di
        pop  ax
        pop  bp
        ret  6

;-----------------------------------------------------------------------------
; FillRect
; Purpose : filled rectangle, clipped to the screen; each row is written
;           with REP STOSB
; Inputs  : push x      -> [bp+12]
;           push y      -> [bp+10]
;           push w      -> [bp+8]
;           push h      -> [bp+6]
;           push colour -> [bp+4]
; Outputs : frame buffer
; Changes : nothing
; Logic   : x2 = x+w, y2 = y+h, then clip x..x2 to 0..320, y..y2 to 0..200.
;           Nothing is drawn if the rectangle is empty after clipping.
;-----------------------------------------------------------------------------
FillRect:
        push bp
        mov  bp, sp
        push ax
        push bx
        push cx
        push dx
        push si
        push di
        push es

        mov  bx, [bp+12]            ; bx = left
        mov  si, bx
        add  si, [bp+8]             ; si = right (exclusive)
        mov  dx, [bp+10]            ; dx = top
        mov  cx, dx
        add  cx, [bp+6]             ; cx = bottom (exclusive)

        cmp  bx, 0                  ; ---- clip ----
        jge  fr_l_ok
        xor  bx, bx
fr_l_ok:
        cmp  si, SCREEN_W
        jle  fr_r_ok
        mov  si, SCREEN_W
fr_r_ok:
        cmp  dx, 0
        jge  fr_t_ok
        xor  dx, dx
fr_t_ok:
        cmp  cx, SCREEN_H
        jle  fr_b_ok
        mov  cx, SCREEN_H
fr_b_ok:
        sub  si, bx                 ; si = clipped width
        jle  fr_done
        sub  cx, dx                 ; cx = clipped height (rows)
        jle  fr_done

        mov  es, [fb_seg]
        mov  al, [bp+4]
        cld
fr_row:
        push cx
        push bx
        push dx
        call PixelOffset            ; ax = offset of (left, row)
        mov  di, ax
        mov  al, [bp+4]
        mov  cx, si
        rep  stosb                  ; one row
        pop  cx
        inc  dx                     ; next row
        loop fr_row

fr_done:
        pop  es
        pop  di
        pop  si
        pop  dx
        pop  cx
        pop  bx
        pop  ax
        pop  bp
        ret  10

;-----------------------------------------------------------------------------
; DrawFrame
; Purpose : rectangle outline, 'thick' pixels wide (for menus and screens)
; Inputs  : push x -> [bp+14]   push h      -> [bp+8]
;           push y -> [bp+12]   push thick  -> [bp+6]
;           push w -> [bp+10]   push colour -> [bp+4]
; Outputs : frame buffer
; Changes : nothing
;-----------------------------------------------------------------------------
DrawFrame:
        push bp
        mov  bp, sp
        push ax

        ; top edge
        push word [bp+14]
        push word [bp+12]
        push word [bp+10]
        push word [bp+6]
        push word [bp+4]
        call FillRect
        ; bottom edge
        push word [bp+14]
        mov  ax, [bp+12]
        add  ax, [bp+8]
        sub  ax, [bp+6]
        push ax
        push word [bp+10]
        push word [bp+6]
        push word [bp+4]
        call FillRect
        ; left edge
        push word [bp+14]
        push word [bp+12]
        push word [bp+6]
        push word [bp+8]
        push word [bp+4]
        call FillRect
        ; right edge
        mov  ax, [bp+14]
        add  ax, [bp+10]
        sub  ax, [bp+6]
        push ax
        push word [bp+12]
        push word [bp+6]
        push word [bp+8]
        push word [bp+4]
        call FillRect

        pop  ax
        pop  bp
        ret  12
;                      <<<<<<<<<<<<<<<<<<<<  END VIDEO.ASM

;=============================================================================
;                      >>>>>>>>>>>>>>>>>>>>  BEGIN DRAW.ASM
;=============================================================================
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
;                      <<<<<<<<<<<<<<<<<<<<  END DRAW.ASM

;=============================================================================
;                      >>>>>>>>>>>>>>>>>>>>  BEGIN HUD.ASM
;=============================================================================
;=============================================================================
; FILE    : hud.asm
; PURPOSE : Text with our own 8x8 bitmap font, numbers, and the HUD of
;           Section 5.14 (score, coins, world, time, lives, health hearts).
;           Font: gfx.inc, ASCII 32..95, lowercase is drawn as uppercase.
;           Special characters: '*' small x,  '[' full heart,  ']' empty heart
;=============================================================================

;-----------------------------------------------------------------------------
; DrawChar
; Purpose : one 8x8 character into the frame buffer. Each font byte is one
;           row; bit 7 is the left pixel. SHL moves the next bit into CF.
;           A character not completely on screen is skipped.
; Inputs  : push x      -> [bp+10]
;           push y      -> [bp+8]
;           push char   -> [bp+6]   (ASCII)
;           push colour -> [bp+4]
; Outputs : frame buffer
; Changes : nothing
;-----------------------------------------------------------------------------
DrawChar:
        push bp
        mov  bp, sp
        push ax
        push bx
        push cx
        push dx
        push si
        push di
        push es

        mov  ax, [bp+6]             ; ax = character
        cmp  ax, 'a'
        jb   dch_case_ok
        cmp  ax, 'z'
        ja   dch_case_ok
        sub  ax, 'a'-'A'            ; lowercase -> uppercase
dch_case_ok:
        cmp  ax, 32
        jb   dch_done               ; no glyph
        cmp  ax, 95
        ja   dch_done

        cmp  word [bp+10], 0        ; whole character on screen?
        jl   dch_done
        cmp  word [bp+10], SCREEN_W-8
        jg   dch_done
        cmp  word [bp+8], 0
        jl   dch_done
        cmp  word [bp+8], SCREEN_H-8
        jg   dch_done

        sub  ax, 32
        shl  ax, 3                  ; 8 bytes per character
        mov  si, font_8x8
        add  si, ax                 ; si -> glyph

        push word [bp+10]
        push word [bp+8]
        call PixelOffset
        mov  di, ax                 ; di -> top-left pixel
        mov  es, [fb_seg]
        mov  al, [bp+4]             ; al = colour

        mov  dx, 8                  ; 8 rows
dch_row:
        mov  ah, [si]               ; row bits
        mov  bx, di
        mov  cx, 8                  ; 8 pixels
dch_pixel:
        shl  ah, 1                  ; next bit -> carry
        jnc  dch_skip
        mov  [es:bx], al
dch_skip:
        inc  bx
        loop dch_pixel
        inc  si
        add  di, SCREEN_W           ; next screen row
        dec  dx
        jnz  dch_row

dch_done:
        pop  es
        pop  di
        pop  si
        pop  dx
        pop  cx
        pop  bx
        pop  ax
        pop  bp
        ret  8

;-----------------------------------------------------------------------------
; DrawText
; Purpose : a 0-terminated string, 8 px per character
; Inputs  : push x      -> [bp+10]
;           push y      -> [bp+8]
;           push strPtr -> [bp+6]
;           push colour -> [bp+4]
; Outputs : frame buffer
; Changes : nothing
;-----------------------------------------------------------------------------
DrawText:
        push bp
        mov  bp, sp
        push ax
        push bx
        push si

        mov  si, [bp+6]
        mov  bx, [bp+10]            ; bx = current x
dtx_loop:
        mov  al, [si]
        cmp  al, 0
        je   dtx_done
        xor  ah, ah
        push bx
        push word [bp+8]
        push ax
        push word [bp+4]
        call DrawChar
        add  bx, 8
        inc  si
        jmp  dtx_loop
dtx_done:
        pop  si
        pop  bx
        pop  ax
        pop  bp
        ret  8

;-----------------------------------------------------------------------------
; StrLen
; Purpose : length of a 0-terminated string
; Inputs  : push strPtr -> [bp+4]
; Outputs : AX = number of characters
; Changes : AX
;-----------------------------------------------------------------------------
StrLen:
        push bp
        mov  bp, sp
        push si
        mov  si, [bp+4]
        xor  ax, ax
sl_loop:
        cmp  byte [si], 0
        je   sl_done
        inc  ax
        inc  si
        jmp  sl_loop
sl_done:
        pop  si
        pop  bp
        ret  2

;-----------------------------------------------------------------------------
; DrawTextCentered
; Purpose : a string centred across the screen: x = (320 - len*8) / 2
; Inputs  : push y      -> [bp+8]
;           push strPtr -> [bp+6]
;           push colour -> [bp+4]
; Outputs : frame buffer
; Changes : nothing
;-----------------------------------------------------------------------------
DrawTextCentered:
        push bp
        mov  bp, sp
        push ax
        push bx

        push word [bp+6]
        call StrLen
        shl  ax, 3                  ; width in pixels
        mov  bx, SCREEN_W
        sub  bx, ax
        sar  bx, 1                  ; left x
        push bx
        push word [bp+8]
        push word [bp+6]
        push word [bp+4]
        call DrawText

        pop  bx
        pop  ax
        pop  bp
        ret  6

;-----------------------------------------------------------------------------
; DrawNumber
; Purpose : a 32-bit number as 'digits' zero-padded digits
; Inputs  : push lo     -> [bp+14]
;           push hi     -> [bp+12]
;           push digits -> [bp+10]  (1..8)
;           push x      -> [bp+8]
;           push y      -> [bp+6]
;           push colour -> [bp+4]
; Outputs : frame buffer
; Changes : nothing
;-----------------------------------------------------------------------------
DrawNumber:
        push bp
        mov  bp, sp
        push ax
        push bx
        push cx
        push si

        mov  cx, [bp+10]
        cmp  cx, 8
        jbe  dn_ok
        mov  cx, 8                  ; digit_buf holds 8 characters
dn_ok:
        jcxz dn_done
        push word [bp+14]
        push word [bp+12]
        push cx
        push word digit_buf
        call NumToDigits

        mov  si, digit_buf
        mov  bx, [bp+8]
dn_loop:
        mov  al, [si]
        xor  ah, ah
        push bx
        push word [bp+6]
        push ax
        push word [bp+4]
        call DrawChar
        add  bx, 8
        inc  si
        loop dn_loop
dn_done:
        pop  si
        pop  cx
        pop  bx
        pop  ax
        pop  bp
        ret  12

;-----------------------------------------------------------------------------
; DrawChar2x
; Purpose : one character at double size (16x16): every font pixel becomes
;           a 2x2 block (for titles)
; Inputs  : push x      -> [bp+10]
;           push y      -> [bp+8]
;           push char   -> [bp+6]
;           push colour -> [bp+4]
; Outputs : frame buffer
; Changes : nothing
;-----------------------------------------------------------------------------
DrawChar2x:
        push bp
        mov  bp, sp
        push ax
        push bx
        push cx
        push dx
        push si
        push di
        push es

        mov  ax, [bp+6]
        cmp  ax, 'a'
        jb   d2_case_ok
        cmp  ax, 'z'
        ja   d2_case_ok
        sub  ax, 'a'-'A'
d2_case_ok:
        cmp  ax, 32
        jb   d2_done
        cmp  ax, 95
        ja   d2_done
        cmp  word [bp+10], 0
        jl   d2_done
        cmp  word [bp+10], SCREEN_W-16
        jg   d2_done
        cmp  word [bp+8], 0
        jl   d2_done
        cmp  word [bp+8], SCREEN_H-16
        jg   d2_done

        sub  ax, 32
        shl  ax, 3
        mov  si, font_8x8
        add  si, ax
        push word [bp+10]
        push word [bp+8]
        call PixelOffset
        mov  di, ax
        mov  es, [fb_seg]
        mov  al, [bp+4]

        mov  dx, 8
d2_row:
        mov  ah, [si]
        mov  bx, di
        mov  cx, 8
d2_pixel:
        shl  ah, 1
        jnc  d2_skip
        mov  [es:bx], al                ; 2x2 block
        mov  [es:bx+1], al
        mov  [es:bx+SCREEN_W], al
        mov  [es:bx+SCREEN_W+1], al
d2_skip:
        add  bx, 2
        loop d2_pixel
        inc  si
        add  di, 2*SCREEN_W
        dec  dx
        jnz  d2_row
d2_done:
        pop  es
        pop  di
        pop  si
        pop  dx
        pop  cx
        pop  bx
        pop  ax
        pop  bp
        ret  8

;-----------------------------------------------------------------------------
; DrawTextBig
; Purpose : a 0-terminated string at double size, centred on the screen
; Inputs  : push y      -> [bp+8]
;           push strPtr -> [bp+6]
;           push colour -> [bp+4]
; Outputs : frame buffer
; Changes : nothing
;-----------------------------------------------------------------------------
DrawTextBig:
        push bp
        mov  bp, sp
        push ax
        push bx
        push si

        push word [bp+6]
        call StrLen
        shl  ax, 4                      ; 16 px per character
        mov  bx, SCREEN_W
        sub  bx, ax
        sar  bx, 1                      ; left x
        mov  si, [bp+6]
dtb_loop:
        mov  al, [si]
        cmp  al, 0
        je   dtb_done
        xor  ah, ah
        push bx
        push word [bp+8]
        push ax
        push word [bp+4]
        call DrawChar2x
        add  bx, 16
        inc  si
        jmp  dtb_loop
dtb_done:
        pop  si
        pop  bx
        pop  ax
        pop  bp
        ret  6

;-----------------------------------------------------------------------------
; DrawHUD
; Purpose : the HUD strip at the top (map row 0, 16 px), Section 5.14:
;             SCORE    COINS   WORLD   TIME   LIVES   HEALTH
;             000000    *05     1-1    300     *3     [ ]
;           Bonus: when time < 100 the TIME digits blink ("hurry").
; Inputs  : none     Outputs: frame buffer     Changes: nothing
;-----------------------------------------------------------------------------
HUD_LABEL_Y     equ 1
HUD_VALUE_Y     equ 8
HUD_X_SCORE     equ 4
HUD_X_COINS     equ 60
HUD_X_WORLD     equ 108
HUD_X_TIME      equ 156
HUD_X_LIVES     equ 196
HUD_X_HEALTH    equ 244

DrawHUD:
        push ax

        push word 0                 ; background strip
        push word 0
        push word SCREEN_W
        push word HUD_H
        push word COL_HUD_BG
        call FillRect

        push word HUD_X_SCORE       ; labels
        push word HUD_LABEL_Y
        push word str_score
        push word COL_YELLOW
        call DrawText
        push word HUD_X_COINS
        push word HUD_LABEL_Y
        push word str_coins
        push word COL_YELLOW
        call DrawText
        push word HUD_X_WORLD
        push word HUD_LABEL_Y
        push word str_world
        push word COL_YELLOW
        call DrawText
        push word HUD_X_TIME
        push word HUD_LABEL_Y
        push word str_time
        push word COL_YELLOW
        call DrawText
        push word HUD_X_LIVES
        push word HUD_LABEL_Y
        push word str_lives
        push word COL_YELLOW
        call DrawText
        push word HUD_X_HEALTH
        push word HUD_LABEL_Y
        push word str_health
        push word COL_YELLOW
        call DrawText

        ; ---- SCORE: 6 digits of the 32-bit score ----
        push word [score_lo]
        push word [score_hi]
        push word 6
        push word HUD_X_SCORE
        push word HUD_VALUE_Y
        push word COL_WHITE
        call DrawNumber

        ; ---- COINS: *nn ----
        push word HUD_X_COINS
        push word HUD_VALUE_Y
        push word '*'
        push word COL_WHITE
        call DrawChar
        push word [coins]
        push word 0
        push word 2
        push word HUD_X_COINS+8
        push word HUD_VALUE_Y
        push word COL_WHITE
        call DrawNumber

        ; ---- WORLD ----
        push word HUD_X_WORLD+4
        push word HUD_VALUE_Y
        push word str_world_no
        push word COL_WHITE
        call DrawText

        ; ---- TIME (blinks below 100: hidden in the 2nd half of a second) ----
        cmp  word [time_left], 100
        jae  dh_time_show
        cmp  word [clock_frames], FPS/2
        jae  dh_time_done
dh_time_show:
        push word [time_left]
        push word 0
        push word 3
        push word HUD_X_TIME
        push word HUD_VALUE_Y
        push word COL_WHITE
        call DrawNumber
dh_time_done:

        ; ---- LIVES: *nn ----
        push word HUD_X_LIVES
        push word HUD_VALUE_Y
        push word '*'
        push word COL_WHITE
        call DrawChar
        push word [lives]
        push word 0
        push word 2
        push word HUD_X_LIVES+8
        push word HUD_VALUE_Y
        push word COL_WHITE
        call DrawNumber

        ; ---- HEALTH: two hearts, the second is full only for HP 2 ----
        push word HUD_X_HEALTH
        push word HUD_VALUE_Y
        push word '['
        push word COL_HEART
        call DrawChar
        cmp  word [mario_hp], HP_SUPER
        jb   dh_second_empty
        push word HUD_X_HEALTH+12
        push word HUD_VALUE_Y
        push word '['
        push word COL_HEART
        call DrawChar
        jmp  dh_done
dh_second_empty:
        push word HUD_X_HEALTH+12
        push word HUD_VALUE_Y
        push word ']'
        push word COL_HEART_EMPTY
        call DrawChar
dh_done:
        pop  ax
        ret

;--- HUD strings (0-terminated) ---
str_score       db 'SCORE', 0
str_coins       db 'COINS', 0
str_world       db 'WORLD', 0
str_time        db 'TIME', 0
str_lives       db 'LIVES', 0
str_health      db 'HEALTH', 0
str_world_no    db '1-1', 0
;                      <<<<<<<<<<<<<<<<<<<<  END HUD.ASM

;=============================================================================
;                      >>>>>>>>>>>>>>>>>>>>  BEGIN KBD.ASM
;=============================================================================
;=============================================================================
; FILE    : kbd.asm
; PURPOSE : Our own keyboard interrupt (INT 09h, Module 7).
;           Every key press / release makes the keyboard raise IRQ 1. The
;           handler reads the scan code from port 60h and keeps a 128-byte
;           key-state table (1 = held), so several keys work together
;           (Left + Shift + Space). BIOS never sees these keys while the
;           game runs, so nothing piles up in the DOS keyboard buffer.
;=============================================================================

;-----------------------------------------------------------------------------
; KeyboardISR   (interrupt handler - entered by the CPU, never CALLed)
; Purpose : 1. read the scan code from port 60h
;           2. E0h = prefix of the extended keys (arrows): remember it and
;              ignore the byte; the code that follows is processed normally
;           3. after an E0h, codes 2Ah/36h are "fake shifts" that some
;              keyboards send with the arrows: ignore them
;           4. bit 7 set = key released -> table[code AND 7Fh] = 0
;              bit 7 clear = key pressed -> table[code] = 1
;           5. send End-Of-Interrupt to the PIC and return with IRET
; Inputs  : port 60h        Outputs: key_table
; Changes : nothing (every register used is saved; flags restored by IRET)
; Note    : DS can be anything when an interrupt arrives, so the handler
;           sets DS = CS (our .COM segment) before touching variables.
;-----------------------------------------------------------------------------
KeyboardISR:
        push ax
        push bx
        push ds

        push cs
        pop  ds                     ; DS = our segment

        in   al, KBD_DATA           ; scan code
        cmp  al, SC_PREFIX
        jne  kb_not_prefix
        mov  byte [kbd_prefix], 1   ; extended key follows
        jmp  kb_eoi

kb_not_prefix:
        mov  bl, al
        and  bl, 7Fh                ; code without the release bit
        cmp  byte [kbd_prefix], 0
        je   kb_store
        mov  byte [kbd_prefix], 0
        cmp  bl, SC_LSHIFT          ; fake shift after E0h?
        je   kb_eoi
        cmp  bl, SC_RSHIFT
        je   kb_eoi

kb_store:
        xor  bh, bh                 ; bx = 0..127 (index into the table)
        test al, SC_RELEASE
        jnz  kb_release
        mov  byte [key_table+bx], 1 ; pressed
        jmp  kb_eoi
kb_release:
        mov  byte [key_table+bx], 0 ; released

kb_eoi:
        mov  al, PIC_EOI
        out  PIC_CMD, al            ; tell the PIC we are done
        pop  ds
        pop  bx
        pop  ax
        iret

;-----------------------------------------------------------------------------
; InstallKeyboard
; Purpose : save the old INT 09h vector (INT 21h AH=35h) and install ours
;           (INT 21h AH=25h). The key table starts empty.
; Inputs  : none     Outputs: old_kbd_off/seg, kbd_hooked     Changes: nothing
;-----------------------------------------------------------------------------
InstallKeyboard:
        push ax
        push bx
        push cx
        push dx
        push di
        push es

        push ds
        pop  es
        mov  di, key_table          ; clear both tables (256 bytes)
        mov  cx, 128
        xor  ax, ax
        cld
        rep  stosw

        mov  ax, 3500h+INT_KEYBOARD ; AH=35h get vector, AL=09h
        int  21h                    ; -> ES:BX
        mov  [old_kbd_off], bx
        mov  [old_kbd_seg], es

        mov  ax, 2500h+INT_KEYBOARD ; AH=25h set vector, DS:DX = handler
        mov  dx, KeyboardISR
        int  21h
        mov  word [kbd_hooked], 1

        pop  es
        pop  di
        pop  dx
        pop  cx
        pop  bx
        pop  ax
        ret

;-----------------------------------------------------------------------------
; RemoveKeyboard
; Purpose : put the original INT 09h vector back (safe to call twice)
; Inputs  : none     Outputs: vector restored     Changes: nothing
;-----------------------------------------------------------------------------
RemoveKeyboard:
        push ax
        push dx
        push ds

        cmp  word [kbd_hooked], 0
        je   rk_done
        mov  word [kbd_hooked], 0
        mov  dx, [old_kbd_off]
        mov  ax, [old_kbd_seg]
        mov  ds, ax                 ; DS:DX = old handler
        mov  ax, 2500h+INT_KEYBOARD
        int  21h
rk_done:
        pop  ds
        pop  dx
        pop  ax
        ret

;-----------------------------------------------------------------------------
; KeyHeld
; Purpose : 1 while a key is held down
; Inputs  : push scan -> [bp+4]
; Outputs : AX = 1 / 0
; Changes : AX
;-----------------------------------------------------------------------------
KeyHeld:
        push bp
        mov  bp, sp
        push bx
        mov  bx, [bp+4]
        and  bx, 7Fh                ; stay inside the 128-byte table
        mov  al, [key_table+bx]
        xor  ah, ah
        pop  bx
        pop  bp
        ret  2

;-----------------------------------------------------------------------------
; KeyHit
; Purpose : 1 only in the update where a key goes from up to down
;           (menus, P, Esc, Enter react once per press, not every frame)
; Inputs  : push scan -> [bp+4]
; Outputs : AX = 1 / 0
; Changes : AX
;-----------------------------------------------------------------------------
KeyHit:
        push bp
        mov  bp, sp
        push bx
        mov  bx, [bp+4]
        and  bx, 7Fh
        xor  ax, ax
        cmp  byte [key_table+bx], 0
        je   kh_done                ; not held now
        cmp  byte [key_prev+bx], 0
        jne  kh_done                ; was already held before
        mov  ax, 1
kh_done:
        pop  bx
        pop  bp
        ret  2

;-----------------------------------------------------------------------------
; UpdateKeyEdges
; Purpose : remember the current key table for the next KeyHit test
;           (one block move, REP MOVSB)
; Inputs  : none     Outputs: key_prev     Changes: nothing
;-----------------------------------------------------------------------------
UpdateKeyEdges:
        push cx
        push si
        push di
        push es
        push ds
        pop  es
        mov  si, key_table
        mov  di, key_prev
        mov  cx, 128
        cld
        rep  movsb
        pop  es
        pop  di
        pop  si
        pop  cx
        ret

;-----------------------------------------------------------------------------
; ReadInputs
; Purpose : pack the game keys into the input bits used by the hero code
;           Left arrow -> IN_LEFT, Right arrow -> IN_RIGHT,
;           Left Shift -> IN_RUN,  Space -> IN_JUMP
; Inputs  : none
; Outputs : AX = input bits
; Changes : AX
;-----------------------------------------------------------------------------
ReadInputs:
        push bx
        xor  bx, bx
        cmp  byte [key_table+SC_LEFT], 0
        je   ri_right
        or   bx, IN_LEFT
ri_right:
        cmp  byte [key_table+SC_RIGHT], 0
        je   ri_run
        or   bx, IN_RIGHT
ri_run:
        cmp  byte [key_table+SC_LSHIFT], 0
        je   ri_jump
        or   bx, IN_RUN
ri_jump:
        cmp  byte [key_table+SC_SPACE], 0
        je   ri_done
        or   bx, IN_JUMP
ri_done:
        mov  ax, bx
        pop  bx
        ret
;                      <<<<<<<<<<<<<<<<<<<<  END KBD.ASM

;=============================================================================
;                      >>>>>>>>>>>>>>>>>>>>  BEGIN TIMER.ASM
;=============================================================================
;=============================================================================
; FILE    : timer.asm
; PURPOSE : Our own timer interrupt (INT 08h, Module 8) and the PC speaker.
;           The timer chip (PIT) is set to 30 interrupts per second, so the
;           game runs at the same speed on every computer: one game update
;           per tick, never a delay loop.
;           The original handler (DOS clock, floppy motor ...) still has to
;           run 18.2 times per second. It is called only when the running
;           sum chain_acc + 39772 passes 65536 (carry). 65536 is the BIOS
;           divisor, so the old handler is called at exactly its old rate.
;=============================================================================

;-----------------------------------------------------------------------------
; TimerISR   (interrupt handler - entered by the CPU, never CALLed)
; Purpose : tick_count + 1; call the original handler at 18.2 Hz, otherwise
;           send End-Of-Interrupt ourselves
; Inputs  : none     Outputs: tick_count     Changes: nothing
;-----------------------------------------------------------------------------
TimerISR:
        push ax
        push ds
        push cs
        pop  ds                     ; DS = our segment

        inc  word [tick_count]
        add  word [chain_acc], PIT_DIVISOR
        jc   ti_chain               ; 65536 reached: old handler's turn

        mov  al, PIC_EOI
        out  PIC_CMD, al
        pop  ds
        pop  ax
        iret

ti_chain:
        pushf                       ; the old handler ends with IRET, so
        call far [old_timer_off]    ; give it flags + far return address;
        pop  ds                     ; it also sends the EOI itself
        pop  ax
        iret

;-----------------------------------------------------------------------------
; SetTimerRate
; Purpose : program PIT channel 0 (port 43h command, port 40h low/high byte)
; Inputs  : push divisor -> [bp+4]   (0 = 65536 = the normal 18.2 Hz)
; Outputs : timer rate changed       Changes: nothing
;-----------------------------------------------------------------------------
SetTimerRate:
        push bp
        mov  bp, sp
        push ax
        pushf
        cli                         ; no interrupt between the two bytes
        mov  al, PIT_MODE_CH0
        out  PIT_CMD, al
        mov  ax, [bp+4]
        out  PIT_CH0, al            ; low byte
        mov  al, ah
        out  PIT_CH0, al            ; high byte
        popf                        ; interrupts back as they were
        pop  ax
        pop  bp
        ret  2

;-----------------------------------------------------------------------------
; InstallTimer
; Purpose : save the INT 08h vector, install TimerISR, set 30 Hz
; Inputs  : none     Outputs: vector, rate, timer_hooked     Changes: nothing
;-----------------------------------------------------------------------------
InstallTimer:
        push ax
        push bx
        push dx
        push es

        mov  word [tick_count], 0
        mov  word [last_tick], 0
        mov  word [chain_acc], 0

        mov  ax, 3500h+INT_TIMER
        int  21h                    ; ES:BX = old handler
        mov  [old_timer_off], bx
        mov  [old_timer_seg], es

        mov  ax, 2500h+INT_TIMER
        mov  dx, TimerISR           ; DS:DX = our handler
        int  21h
        mov  word [timer_hooked], 1

        push word PIT_DIVISOR
        call SetTimerRate           ; 30 ticks per second

        pop  es
        pop  dx
        pop  bx
        pop  ax
        ret

;-----------------------------------------------------------------------------
; RemoveTimer
; Purpose : normal timer rate, original INT 08h vector, speaker off
;           (safe to call twice)
; Inputs  : none     Outputs: everything as before the game     Changes: nothing
;-----------------------------------------------------------------------------
RemoveTimer:
        push ax
        push dx
        push ds

        call SpeakerOff
        cmp  word [timer_hooked], 0
        je   rt_done
        mov  word [timer_hooked], 0
        push word 0
        call SetTimerRate           ; back to 18.2 Hz first
        mov  dx, [old_timer_off]
        mov  ax, [old_timer_seg]
        mov  ds, ax                 ; DS:DX = old handler
        mov  ax, 2500h+INT_TIMER
        int  21h
rt_done:
        pop  ds
        pop  dx
        pop  ax
        ret

;-----------------------------------------------------------------------------
; WaitTick
; Purpose : wait for the next timer tick (Section 5.13 step 1). HLT sleeps
;           until the next interrupt instead of spinning.
; Inputs  : none
; Outputs : AX = ticks that passed since the last call (1..MAX_CATCHUP).
;           If drawing was slow and several ticks passed, the game loop runs
;           that many updates, so the game speed stays correct even when the
;           frame rate drops (e.g. a slow DOSBox setting).
; Changes : AX
;-----------------------------------------------------------------------------
WaitTick:
wt_loop:
        mov  ax, [tick_count]
        sub  ax, [last_tick]
        jnz  wt_got
        sti
        hlt                         ; sleep until an interrupt
        jmp  wt_loop
wt_got:
        add  [last_tick], ax
        cmp  ax, MAX_CATCHUP
        jbe  wt_done
        mov  ax, MAX_CATCHUP        ; far behind: drop the extra time
wt_done:
        ret

;-----------------------------------------------------------------------------
; StartSound   (bonus: sound effects)
; Purpose : beep on the PC speaker: PIT channel 2 square wave, gate on
; Inputs  : push divisor -> [bp+6]   (1,193,182 / frequency)
;           push frames  -> [bp+4]   (length in updates)
; Outputs : speaker on, sound_timer
; Changes : nothing
;-----------------------------------------------------------------------------
StartSound:
        push bp
        mov  bp, sp
        push ax

        mov  al, PIT_MODE_CH2
        out  PIT_CMD, al
        mov  ax, [bp+6]
        out  PIT_CH2, al
        mov  al, ah
        out  PIT_CH2, al
        in   al, SPEAKER_PORT
        or   al, 3                  ; bit 0 gate, bit 1 speaker data
        out  SPEAKER_PORT, al
        mov  ax, [bp+4]
        mov  [sound_timer], ax

        pop  ax
        pop  bp
        ret  4

;-----------------------------------------------------------------------------
; UpdateSound
; Purpose : count the beep down once per update, switch it off at 0
; Inputs  : none     Outputs: sound_timer, speaker     Changes: nothing
;-----------------------------------------------------------------------------
UpdateSound:
        cmp  word [sound_timer], 0
        je   us2_done
        dec  word [sound_timer]
        jnz  us2_done
        call SpeakerOff
us2_done:
        ret

;-----------------------------------------------------------------------------
; SpeakerOff
; Purpose : silence the PC speaker (bits 0-1 of port 61h = 0)
; Inputs  : none     Outputs: speaker off     Changes: nothing
;-----------------------------------------------------------------------------
SpeakerOff:
        push ax
        in   al, SPEAKER_PORT
        and  al, 0FCh
        out  SPEAKER_PORT, al
        mov  word [sound_timer], 0
        pop  ax
        ret
;                      <<<<<<<<<<<<<<<<<<<<  END TIMER.ASM

;=============================================================================
;                      >>>>>>>>>>>>>>>>>>>>  BEGIN STATES.ASM
;=============================================================================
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
str_team1       db 'STUDENT ONE  25F-0000', 0     ; <-- put your names
str_team2       db 'STUDENT TWO  25F-0000', 0     ; <-- and roll numbers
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
;                      <<<<<<<<<<<<<<<<<<<<  END STATES.ASM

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

;=============================================================================
;                      >>>>>>>>>>>>>>>>>>>>  BEGIN ENGDATA.INC
;=============================================================================
;=============================================================================
; FILE    : engdata.inc
; PURPOSE : Engine variables: frame buffer, keyboard table, timer ticks,
;           saved interrupt vectors, speaker.
;=============================================================================

;----------------------------- frame buffer ----------------------------------
fb_seg          dw 0                ; segment of the 64,000-byte off-screen
                                    ; buffer (from DOS, INT 21h AH=48h)
                                    ; 0 = not allocated
msg_no_memory   db 'Not enough memory for the frame buffer.', 13, 10, '$'

;----------------------------- keyboard (Module 7) ---------------------------
key_table       times 128 db 0      ; key_table[scan code] = 1 while held
key_prev        times 128 db 0      ; copy from the previous update, to see
                                    ; keys that were JUST pressed (KeyHit)
kbd_prefix      db 0                ; 1 = last byte was the E0h prefix
old_kbd_off     dw 0                ; original INT 09h vector (restored on
old_kbd_seg     dw 0                ;  every exit path)

;----------------------------- timer (Module 8) ------------------------------
tick_count      dw 0                ; +1 on every timer interrupt (30 / s)
last_tick       dw 0                ; tick_count seen by the last WaitTick
chain_acc       dw 0                ; decides when to call the old handler
old_timer_off   dw 0                ; original INT 08h vector
old_timer_seg   dw 0
timer_hooked    dw 0                ; 1 while our handler is installed
kbd_hooked      dw 0

;----------------------------- speaker (bonus) -------------------------------
sound_timer     dw 0                ; frames left of the current beep
;                      <<<<<<<<<<<<<<<<<<<<  END ENGDATA.INC

;=============================================================================
;                      >>>>>>>>>>>>>>>>>>>>  BEGIN GAMEDATA.INC
;=============================================================================
;=============================================================================
; FILE    : gamedata.inc
; PURPOSE : All game variables, grouped by purpose (hero, camera, score,
;           clock, tables, map). Every counter/flag is a word so it can be
;           loaded straight into a 16-bit register and compared.
;
; POSITION FORMAT (used by Mario, and later by enemies and the mushroom):
;   A position is 3 bytes:   [frac (byte)] [whole pixels (word)]
;   The level is 960 px wide, which does not fit in the 8-bit whole part of
;   a plain 8.8 word, so the whole part is a full signed word. Velocities
;   are true 8.8 signed words. AddVelocity (math.asm) adds them together.
;=============================================================================

;----------------------------- hero ------------------------------------------
mario_xf        db 0                ; x fraction (1/256 px)
mario_x         dw MARIO_START_X    ; x of sprite left edge, world pixels
mario_yf        db 0                ; y fraction
mario_y         dw MARIO_START_Y    ; y of sprite top edge (signed: may go <0)
mario_vx        dw 0                ; horizontal speed, 8.8 signed
mario_vy        dw 0                ; vertical speed, 8.8 signed (+ = down)
mario_form      dw FORM_SMALL       ; FORM_SMALL / FORM_SUPER
mario_hp        dw HP_SMALL         ; 1 or 2 (always equal to form+1)
mario_h         dw SMALL_H          ; current sprite height (16 or 32)
on_ground       dw 1                ; 1 = standing on a solid tile
facing          dw FACE_RIGHT       ; last direction pressed
pose            dw POSE_STAND       ; which sprite to draw
invuln_timer    dw 0                ; frames of blinking left after a hit
stomp_chain     dw 0                ; stomps since Mario last touched ground
jump_prev       dw 0                ; 1 = jump key was held last frame
prev_feet       dw 0                ; y of Mario's feet at start of frame
mario_dead      dw DEATH_NONE       ; why Mario died this frame (0 = alive)

;--- head-hit report written by MoveMarioY, read by the block logic ---------
head_hit        dw 0                ; 1 = Mario's head hit a solid tile
head_col        dw 0                ; which tile was hit
head_row        dw 0

;----------------------------- camera ----------------------------------------
camera_x        dw 0                ; world x of the screen's left edge

;----------------------------- score, coins, lives, clock --------------------
score_lo        dw 0                ; 32-bit score = score_hi:score_lo
score_hi        dw 0
coins           dw 0                ; 0..99
lives           dw START_LIVES      ; 0..99
time_left       dw START_TIME       ; seconds on the clock
clock_frames    dw 0                ; frames counted towards the next second

;----------------------------- tables ----------------------------------------
; points for the 1st..10th stomp in one jump (11th onwards = 1-UP)
stomp_table     dw 100, 200, 400, 500, 800, 1000, 2000, 4000, 5000, 8000

; solid_table[tile code] = 1 if the tile blocks movement
;                  sky grd brk  q?c  q?m emp ptl ptr pbl pbr str coin flag
solid_table     db 0,  1,  1,   1,   1,  1,  1,  1,  1,  1,  1,  0,   0

;----------------------------- scratch ---------------------------------------
digit_buf       times 8 db '0'      ; NumToDigits writes ASCII digits here
                db '$'              ; terminator so DOS can print it

;----------------------------- enemies (Module 11) ---------------------------
; MAX_ENEMIES records of ENEMY_SIZE bytes, layout in const.inc (EN_...).
; Filled from enemy_start (level.inc) by ResetEnemies.
enemy_table     times MAX_ENEMIES*ENEMY_SIZE db 0

;----------------------------- items (Module 12) -----------------------------
; one mushroom, same record layout as an enemy (EN_TYPE <> 0 = active)
mush_rec        times ENEMY_SIZE db 0
pop_timer       dw 0                ; > 0 while a coin pops out of a block
pop_x           dw 0                ; world position of the popping coin
pop_y           dw 0
last_hit        dw HIT_NOTHING      ; result of the last block hit
flag_y          dw FLAG_TOP_Y       ; y of the flag cloth (slides in Part 3)

;----------------------------- game states (Module 14, 15) ------------------
game_state      dw ST_TITLE         ; index into the state jump tables
menu_sel        dw 0                ; title menu: 0 = START GAME, 1 = EXIT
state_timer     dw 0                ; frames left in timed states
win_phase       dw 0                ; 0 = slide down the pole, 1 = walk
flag_points     dw 0                ; points given for the flag height
score_before_lo dw 0                ; score before the time bonus
score_before_hi dw 0
time_at_end     dw 0                ; seconds left when the flag was touched
bonus_points    dw 0                ; time_at_end x 50

;--- snapshot taken before each update, compared after it for sounds ---
snap_coins      dw 0
snap_chain      dw 0
snap_form       dw 0
snap_ground     dw 0
snap_score      dw 0

;----------------------------- working copy of the map -----------------------
; Changed during play (coins taken, blocks used). Restored from level_orig.
work_map        times MAP_SIZE db 0
;                      <<<<<<<<<<<<<<<<<<<<  END GAMEDATA.INC

;=============================================================================
;                      >>>>>>>>>>>>>>>>>>>>  BEGIN LEVEL.INC
;=============================================================================
;=============================================================================
; FILE    : level.inc
; PURPOSE : Level 1-1 as a table of tile codes, 60 columns x 12 rows,
;           one byte per tile, stored row by row (row 0 first).
;           Address of tile (col,row) = level_orig + row*60 + col
;
; What is in the level (Section 5.15 minimums):
;   pits        : cols 22-23 (2 wide), cols 38-40 (3 wide)
;   pipes       : cols 16-17 (2 high), cols 30-31 (3 high)
;   "?" coin    : (12,6) (26,6) (34,6)
;   "?" mushroom: (6,6) early, (45,6)
;   bricks      : cols 9-11 + 13 on row 6, cols 43,44,46 on row 6
;   free coins  : 10 -> (19..21,8) (22..23,7 over pit) (38..40,7 over pit)
;                       (30..31,5 above the tall pipe)
;   stairs      : cols 50-53, heights 1,2,3,4
;   flag pole   : col 56, rows 2-8, base block at row 9
; Row 0 is the HUD strip and is always sky. Ground = rows 10 and 11.
;=============================================================================
level_orig:
        db  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0   ; row 0
        db  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0   ; row 1
        db  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,12, 0, 0, 0   ; row 2
        db  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,12, 0, 0, 0   ; row 3
        db  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,12, 0, 0, 0   ; row 4
        db  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,11,11, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,12, 0, 0, 0   ; row 5
        db  0, 0, 0, 0, 0, 0, 4, 0, 0, 2, 2, 2, 3, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 3, 0, 0, 0, 0, 0, 0, 0, 3, 0, 0, 0, 0, 0, 0, 0, 0, 2, 2, 4, 2, 0, 0, 0, 0, 0, 0,10, 0, 0,12, 0, 0, 0   ; row 6
        db  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,11,11, 0, 0, 0, 0, 0, 0, 6, 7, 0, 0, 0, 0, 0, 0,11,11,11, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,10,10, 0, 0,12, 0, 0, 0   ; row 7
        db  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 6, 7, 0,11,11,11, 0, 0, 0, 0, 0, 0, 0, 0, 8, 9, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,10,10,10, 0, 0,12, 0, 0, 0   ; row 8
        db  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 8, 9, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 8, 9, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,10,10,10,10, 0, 0,10, 0, 0, 0   ; row 9
        db  1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0, 0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0, 0, 0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1   ; row 10
        db  1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0, 0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0, 0, 0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1   ; row 11

;-----------------------------------------------------------------------------
; Enemy start table: count, then (type, x, y) for every enemy.
; All stand on the ground (y = 144, row 9) and start walking left.
;   K at col 26 shares the ground between pit 1 and the tall pipe with the
;   Goomba at col 28, so a kicked shell can hit it (+500).
;   Goombas at cols 33 and 35 walk together: two stomps in one jump.
;   K at col 46 + Goomba at col 48 on the ground before the stairs.
;-----------------------------------------------------------------------------
enemy_start:
        dw 7                                ; number of enemies (<= 8)
        dw E_GOOMBA, 20*16, 144
        dw E_KOOPA,  26*16, 144
        dw E_GOOMBA, 28*16, 144
        dw E_GOOMBA, 33*16, 144
        dw E_GOOMBA, 35*16, 144
        dw E_KOOPA,  46*16, 144
        dw E_GOOMBA, 48*16, 144

;-----------------------------------------------------------------------------
; Clouds: world x, screen y. They scroll at half the camera speed.
; The list ends with -1.
;-----------------------------------------------------------------------------
cloud_table:
        dw   40, 24
        dw  200, 40
        dw  330, 20
        dw  470, 36
        dw  600, 28
        dw -1
;                      <<<<<<<<<<<<<<<<<<<<  END LEVEL.INC

;=============================================================================
;                      >>>>>>>>>>>>>>>>>>>>  BEGIN GFX.INC
;=============================================================================
;=============================================================================
; FILE    : gfx.inc
; PURPOSE : Original pixel art for tiles, sprites and the 8x8 font.
;           Sprites/tiles: 16 pixels wide, one byte per pixel (VGA colour
;           index from the default palette), row by row. 0 = transparent.
;           Font: 8 bytes per character, 1 bit per pixel, bit 7 = left.
;=============================================================================

; tile 1 ground (16x16)
gfx_ground:
        db   6, 42, 42, 42, 42, 42, 42, 42, 42, 42, 42, 42, 42, 42, 42,  6
        db  42,  6,  6,  6,  6,  6,  6,  6,  6,  6,  6,  6,  6,  6,  6,114
        db  42,  6,  6,  6,  6,  6,  6,  6,  6,  6,  6,  6,  6,  6,  6,114
        db  42,  6,  6,  6,114,  6,  6,  6,  6,  6,  6,  6,  6,  6,  6,114
        db  42,  6,  6,  6,  6,114,114,  6,  6,  6,  6,  6, 42,  6,  6,114
        db  42,  6,  6,  6,  6,  6,  6,114,  6,  6,  6,  6,  6,  6,  6,114
        db  42,  6,  6,  6,  6,  6,  6,  6,114,114,  6,  6,  6,  6,  6,114
        db 114,114,114,  6,  6,  6,  6,  6,  6,  6,114,114,114,114,114,114
        db  42,  6,  6,  6,114,  6,  6,  6,  6,  6,  6,  6, 42,  6,  6,114
        db  42,  6,  6,  6,  6,114,  6,  6,  6,  6,  6,  6,  6,  6,  6,114
        db  42,  6,  6,  6,  6,  6,114,  6,  6,  6,  6,  6,  6,  6,  6,114
        db  42,  6,  6,  6,  6,  6,  6,114,114,  6,  6,  6,  6,  6,  6,114
        db  42,  6,  6,  6,  6,  6,  6,  6,  6,114,  6,  6,  6,  6,  6,114
        db  42,  6,  6, 42,  6,  6,  6,  6,  6,  6,114,  6,  6,  6,  6,114
        db  42,  6,  6,  6,  6,  6,  6,  6,  6,  6,  6,114,  6,  6,  6,114
        db 114,114,114,114,114,114,114,114,114,114,114,114,114,114,114,114

; tile 2 brick (16x16)
gfx_brick:
        db  42, 42, 42, 42, 42, 42, 42, 42, 42, 42, 42, 42, 42, 42, 42, 42
        db   6,  6,  6,  6,  6,  6,  6,186,114,  6,  6,  6,  6,  6,  6,186
        db   6,  6,  6,  6,  6,  6,  6,186,114,  6,  6,  6,  6,  6,  6,186
        db   6,  6,  6,  6,  6,  6,  6,186,114,  6,  6,  6,  6,  6,  6,186
        db 186,186,186,186,186,186,186,186,186,186,186,186,186,186,186,186
        db   6,  6,  6,186,114,  6,  6,  6,  6,  6,  6,  6,186,114,  6,  6
        db   6,  6,  6,186,114,  6,  6,  6,  6,  6,  6,  6,186,114,  6,  6
        db   6,  6,  6,186,114,  6,  6,  6,  6,  6,  6,  6,186,114,  6,  6
        db 186,186,186,186,186,186,186,186,186,186,186,186,186,186,186,186
        db   6,  6,  6,  6,  6,  6,  6,186,114,  6,  6,  6,  6,  6,  6,186
        db   6,  6,  6,  6,  6,  6,  6,186,114,  6,  6,  6,  6,  6,  6,186
        db   6,  6,  6,  6,  6,  6,  6,186,114,  6,  6,  6,  6,  6,  6,186
        db 186,186,186,186,186,186,186,186,186,186,186,186,186,186,186,186
        db   6,  6,  6,186,114,  6,  6,  6,  6,  6,  6,  6,186,114,  6,  6
        db   6,  6,  6,186,114,  6,  6,  6,  6,  6,  6,  6,186,114,  6,  6
        db 186,186,186,186,186,186,186,186,186,186,186,186,186,186,186,186

; tiles 3,4 "?" block (16x16)
gfx_qblock:
        db  16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16
        db  16, 44, 44, 44, 44, 44, 44, 44, 44, 44, 44, 44, 44, 44, 44, 16
        db  16, 44,114, 43, 43, 43, 43, 43, 43, 43, 43, 43, 43,114, 43, 16
        db  16, 44, 43, 43, 43, 43,114,114,114,114, 43, 43, 43, 43, 43, 16
        db  16, 44, 43, 43, 43,114,114, 43, 43,114,114, 43, 43, 43, 43, 16
        db  16, 44, 43, 43, 43,114,114, 43, 43,114,114, 43, 43, 43, 43, 16
        db  16, 44, 43, 43, 43, 43, 43, 43,114,114,114, 43, 43, 43, 43, 16
        db  16, 44, 43, 43, 43, 43, 43,114,114,114, 43, 43, 43, 43, 43, 16
        db  16, 44, 43, 43, 43, 43, 43,114,114, 43, 43, 43, 43, 43, 43, 16
        db  16, 44, 43, 43, 43, 43, 43,114,114, 43, 43, 43, 43, 43, 43, 16
        db  16, 44, 43, 43, 43, 43, 43, 43, 43, 43, 43, 43, 43, 43, 43, 16
        db  16, 44, 43, 43, 43, 43, 43,114,114, 43, 43, 43, 43, 43, 43, 16
        db  16, 44, 43, 43, 43, 43, 43,114,114, 43, 43, 43, 43, 43, 43, 16
        db  16, 44,114, 43, 43, 43, 43, 43, 43, 43, 43, 43, 43,114, 43, 16
        db  16, 44, 43, 43, 43, 43, 43, 43, 43, 43, 43, 43, 43, 43, 43, 16
        db  16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16

; tile 5 empty block (16x16)
gfx_empty:
        db  16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16
        db  16,114,114,114,114,114,114,114,114,114,114,114,114,114,114, 16
        db  16,114,186,  6,114,114,114,114,114,114,114,114,  6,186,114, 16
        db  16,114,  6,114,114,114,114,114,114,114,114,114,114,  6,114, 16
        db  16,114,114,114,114,114,114,114,114,114,114,114,114,114,114, 16
        db  16,114,114,114,114,114,114,114,114,114,114,114,114,114,114, 16
        db  16,114,114,114,114,114,114,114,114,114,114,114,114,114,114, 16
        db  16,114,114,114,114,114,114,114,114,114,114,114,114,114,114, 16
        db  16,114,114,114,114,114,114,114,114,114,114,114,114,114,114, 16
        db  16,114,114,114,114,114,114,114,114,114,114,114,114,114,114, 16
        db  16,114,114,114,114,114,114,114,114,114,114,114,114,114,114, 16
        db  16,114,114,114,114,114,114,114,114,114,114,114,114,114,114, 16
        db  16,114,  6,114,114,114,114,114,114,114,114,114,114,  6,114, 16
        db  16,114,186,  6,114,114,114,114,114,114,114,114,  6,186,114, 16
        db  16,114,114,114,114,114,114,114,114,114,114,114,114,114,114, 16
        db  16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16

; tile 6 pipe top-left (16x16)
gfx_pipe_tl:
        db  16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16
        db  16, 10, 10,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2
        db  16, 10, 10,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2
        db  16, 10, 10,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2
        db  16, 10, 10,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2
        db  16, 10, 10,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2
        db  16, 10, 10,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2
        db  16, 10, 10,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2
        db  16, 10, 10,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2
        db  16, 10, 10,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2
        db  16, 10, 10,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2
        db  16, 10, 10,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2
        db  16, 10, 10,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2
        db  16, 10, 10,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2
        db  16, 10, 10,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2
        db  16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16

; tile 7 pipe top-right (16x16)
gfx_pipe_tr:
        db  16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16
        db   2,  2,  2,  2,  2,  2,  2,  2,120,120,120,120,120,192,192, 16
        db   2,  2,  2,  2,  2,  2,  2,  2,120,120,120,120,120,192,192, 16
        db   2,  2,  2,  2,  2,  2,  2,  2,120,120,120,120,120,192,192, 16
        db   2,  2,  2,  2,  2,  2,  2,  2,120,120,120,120,120,192,192, 16
        db   2,  2,  2,  2,  2,  2,  2,  2,120,120,120,120,120,192,192, 16
        db   2,  2,  2,  2,  2,  2,  2,  2,120,120,120,120,120,192,192, 16
        db   2,  2,  2,  2,  2,  2,  2,  2,120,120,120,120,120,192,192, 16
        db   2,  2,  2,  2,  2,  2,  2,  2,120,120,120,120,120,192,192, 16
        db   2,  2,  2,  2,  2,  2,  2,  2,120,120,120,120,120,192,192, 16
        db   2,  2,  2,  2,  2,  2,  2,  2,120,120,120,120,120,192,192, 16
        db   2,  2,  2,  2,  2,  2,  2,  2,120,120,120,120,120,192,192, 16
        db   2,  2,  2,  2,  2,  2,  2,  2,120,120,120,120,120,192,192, 16
        db   2,  2,  2,  2,  2,  2,  2,  2,120,120,120,120,120,192,192, 16
        db   2,  2,  2,  2,  2,  2,  2,  2,120,120,120,120,120,192,192, 16
        db  16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16

; tile 8 pipe body-left (16x16)
gfx_pipe_bl:
        db   0,  0, 16, 10, 10,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2
        db   0,  0, 16, 10, 10,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2
        db   0,  0, 16, 10, 10,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2
        db   0,  0, 16, 10, 10,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2
        db   0,  0, 16, 10, 10,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2
        db   0,  0, 16, 10, 10,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2
        db   0,  0, 16, 10, 10,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2
        db   0,  0, 16, 10, 10,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2
        db   0,  0, 16, 10, 10,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2
        db   0,  0, 16, 10, 10,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2
        db   0,  0, 16, 10, 10,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2
        db   0,  0, 16, 10, 10,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2
        db   0,  0, 16, 10, 10,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2
        db   0,  0, 16, 10, 10,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2
        db   0,  0, 16, 10, 10,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2
        db   0,  0, 16, 10, 10,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2,  2

; tile 9 pipe body-right (16x16)
gfx_pipe_br:
        db   2,  2,  2,  2,  2,  2,120,120,120,120,192,192, 16,  0,  0,  0
        db   2,  2,  2,  2,  2,  2,120,120,120,120,192,192, 16,  0,  0,  0
        db   2,  2,  2,  2,  2,  2,120,120,120,120,192,192, 16,  0,  0,  0
        db   2,  2,  2,  2,  2,  2,120,120,120,120,192,192, 16,  0,  0,  0
        db   2,  2,  2,  2,  2,  2,120,120,120,120,192,192, 16,  0,  0,  0
        db   2,  2,  2,  2,  2,  2,120,120,120,120,192,192, 16,  0,  0,  0
        db   2,  2,  2,  2,  2,  2,120,120,120,120,192,192, 16,  0,  0,  0
        db   2,  2,  2,  2,  2,  2,120,120,120,120,192,192, 16,  0,  0,  0
        db   2,  2,  2,  2,  2,  2,120,120,120,120,192,192, 16,  0,  0,  0
        db   2,  2,  2,  2,  2,  2,120,120,120,120,192,192, 16,  0,  0,  0
        db   2,  2,  2,  2,  2,  2,120,120,120,120,192,192, 16,  0,  0,  0
        db   2,  2,  2,  2,  2,  2,120,120,120,120,192,192, 16,  0,  0,  0
        db   2,  2,  2,  2,  2,  2,120,120,120,120,192,192, 16,  0,  0,  0
        db   2,  2,  2,  2,  2,  2,120,120,120,120,192,192, 16,  0,  0,  0
        db   2,  2,  2,  2,  2,  2,120,120,120,120,192,192, 16,  0,  0,  0
        db   2,  2,  2,  2,  2,  2,120,120,120,120,192,192, 16,  0,  0,  0

; tile 10 stair block (16x16)
gfx_stair:
        db  42, 42, 42, 42, 42, 42, 42, 42, 42, 42, 42, 42, 42, 42, 42,114
        db  42, 42,  6,  6,  6,  6,  6,  6,  6,  6,  6,  6,  6,  6,114,186
        db  42,  6, 42,  6,  6,  6,  6,  6,  6,  6,  6,  6,  6,114,186,186
        db  42,  6,  6, 42,  6,  6,  6,  6,  6,  6,  6,  6,114,186,  6,186
        db  42,  6,  6,  6, 42, 42, 42, 42, 42, 42, 42, 42,114,  6,  6,186
        db  42,  6,  6,  6, 42,  6,  6,  6,  6,  6,  6,114,  6,  6,  6,186
        db  42,  6,  6,  6, 42,  6,  6,  6,  6,  6,  6,114,  6,  6,  6,186
        db  42,  6,  6,  6, 42,  6,  6,  6,  6,  6,  6,114,  6,  6,  6,186
        db  42,  6,  6,  6, 42,  6,  6,  6,  6,  6,  6,114,  6,  6,  6,186
        db  42,  6,  6,  6, 42,  6,  6,  6,  6,  6,  6,114,  6,  6,  6,186
        db  42,  6,  6,  6, 42,  6,  6,  6,  6,  6,  6,114,  6,  6,  6,186
        db  42,  6,  6,  6, 42,114,114,114,114,114,114,114,  6,  6,  6,186
        db  42,  6,  6,114,  6,  6,  6,  6,  6,  6,  6,  6,186,  6,  6,186
        db  42,  6,114,  6,  6,  6,  6,  6,  6,  6,  6,  6,  6,186,  6,186
        db  42,114,  6,  6,  6,  6,  6,  6,  6,  6,  6,  6,  6,  6,186,186
        db 114,186,186,186,186,186,186,186,186,186,186,186,186,186,186,186

; tile 11 coin (also the coin popping out of a block) (16x16)
gfx_coin:
        db   0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0, 16, 16, 16, 16, 16, 16,  0,  0,  0,  0,  0
        db   0,  0,  0,  0, 16, 44, 44, 44, 44, 44, 44, 16,  0,  0,  0,  0
        db   0,  0,  0, 16, 44, 44, 15, 15, 44, 44, 44, 43, 16,  0,  0,  0
        db   0,  0,  0, 16, 44, 15, 44, 44, 44, 44, 44, 43, 16,  0,  0,  0
        db   0,  0,  0, 16, 44, 15, 44, 44, 43, 44, 44, 43, 16,  0,  0,  0
        db   0,  0,  0, 16, 44, 44, 44, 44, 43, 44, 44, 43, 16,  0,  0,  0
        db   0,  0,  0, 16, 44, 44, 44, 44, 43, 44, 44, 43, 16,  0,  0,  0
        db   0,  0,  0, 16, 44, 44, 44, 44, 43, 44, 44, 43, 16,  0,  0,  0
        db   0,  0,  0, 16, 44, 44, 44, 44, 43, 44, 44, 43, 16,  0,  0,  0
        db   0,  0,  0, 16, 44, 44, 44, 44, 43, 44, 44, 43, 16,  0,  0,  0
        db   0,  0,  0, 16, 44, 44, 44, 44, 44, 44, 44, 43, 16,  0,  0,  0
        db   0,  0,  0, 16, 44, 44, 44, 44, 44, 43, 43, 43, 16,  0,  0,  0
        db   0,  0,  0,  0, 16, 43, 43, 43, 43, 43, 43, 16,  0,  0,  0,  0
        db   0,  0,  0,  0,  0, 16, 16, 16, 16, 16, 16,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0

; tile 12 flag pole (16x16)
gfx_pole:
        db   0,  0,  0,  0,  0,  0,  0, 29, 29,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0, 29, 29,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0, 29, 29,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0, 29, 29,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0, 29, 29,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0, 29, 29,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0, 29, 29,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0, 29, 29,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0, 29, 29,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0, 29, 29,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0, 29, 29,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0, 29, 29,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0, 29, 29,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0, 29, 29,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0, 29, 29,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0, 29, 29,  0,  0,  0,  0,  0,  0,  0

; flag cloth + ball, drawn over the top pole tile (16x16)
gfx_flag:
        db   0,  0,  0,  0,  0,  0, 16, 10, 10, 16,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0, 16, 10,  2, 16,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0, 29, 29,  0,  0,  0,  0,  0,  0,  0
        db  15, 15, 15, 15, 15, 15, 15, 29, 29,  0,  0,  0,  0,  0,  0,  0
        db   0, 15, 15, 15, 15, 15, 15, 29, 29,  0,  0,  0,  0,  0,  0,  0
        db   0,  0, 15,  2, 15, 15, 15, 29, 29,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0, 15,  2,  2, 15, 29, 29,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0, 15, 15, 15, 29, 29,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0, 15, 15, 29, 29,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0, 15, 29, 29,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0, 29, 29,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0, 29, 29,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0, 29, 29,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0, 29, 29,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0, 29, 29,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0, 29, 29,  0,  0,  0,  0,  0,  0,  0

; small hero standing (faces right) (16x16)
gfx_ms_stand:
        db   0,  0,  0,  0,  0, 40, 40, 40, 40, 40,  0,  0,  0,  0,  0,  0
        db   0,  0,  0, 40, 40, 40, 40, 40, 40, 40, 40, 40,  0,  0,  0,  0
        db   0,  0,  0, 40, 40, 40, 40, 40, 40, 40, 40, 40, 40, 40,  0,  0
        db   0,  0,  0,114,114, 90, 90, 90, 16, 90, 90,  0,  0,  0,  0,  0
        db   0,  0,114, 90, 90, 90, 90, 90, 16, 90, 90, 90, 90,  0,  0,  0
        db   0,  0,114, 90,114, 90, 90, 90, 90, 90, 90, 90, 90, 90,  0,  0
        db   0,  0,114,114, 90, 90, 90, 90, 16, 16, 16, 16, 16,  0,  0,  0
        db   0,  0,  0,  0, 90, 90, 90, 90, 90, 90, 90, 90,  0,  0,  0,  0
        db   0,  0,  0, 40, 40, 32, 32, 40, 40, 40, 40,  0,  0,  0,  0,  0
        db   0,  0, 40, 40, 40, 32, 32, 32, 32, 40, 40, 40, 40,  0,  0,  0
        db   0, 90, 90, 40, 32, 44, 32, 32, 32, 44, 32, 40, 90, 90,  0,  0
        db   0, 90, 90, 90, 32, 32, 32, 32, 32, 32, 32, 32, 90, 90,  0,  0
        db   0, 90, 90,  0, 32, 32, 32, 32, 32, 32, 32, 32,  0, 90,  0,  0
        db   0,  0,  0,  0, 32, 32, 32, 32,  0, 32, 32, 32, 32,  0,  0,  0
        db   0,  0,  0,114,114,114,114,  0,  0,  0,114,114,114,114,  0,  0
        db   0,  0,114,114,114,114,114,  0,  0,  0,114,114,114,114,114,  0

; small hero running (16x16)
gfx_ms_run:
        db   0,  0,  0,  0,  0, 40, 40, 40, 40, 40,  0,  0,  0,  0,  0,  0
        db   0,  0,  0, 40, 40, 40, 40, 40, 40, 40, 40, 40,  0,  0,  0,  0
        db   0,  0,  0, 40, 40, 40, 40, 40, 40, 40, 40, 40, 40, 40,  0,  0
        db   0,  0,  0,114,114, 90, 90, 90, 16, 90, 90,  0,  0,  0,  0,  0
        db   0,  0,114, 90, 90, 90, 90, 90, 16, 90, 90, 90, 90,  0,  0,  0
        db   0,  0,114, 90,114, 90, 90, 90, 90, 90, 90, 90, 90, 90,  0,  0
        db   0,  0,114,114, 90, 90, 90, 90, 16, 16, 16, 16, 16,  0,  0,  0
        db   0,  0,  0,  0, 90, 90, 90, 90, 90, 90, 90, 90,  0,  0,  0,  0
        db   0,  0, 40, 40, 40, 32, 32, 40, 40, 40,  0,  0, 90, 90,  0,  0
        db   0, 90, 40, 40, 40, 32, 32, 32, 32, 40, 40, 40, 90, 90,  0,  0
        db  90, 90, 40, 40, 32, 44, 32, 32, 32, 44, 32,  0,  0,  0,  0,  0
        db  90, 90,  0, 32, 32, 32, 32, 32, 32, 32, 32,  0,  0,  0,  0,  0
        db   0,  0,  0, 32, 32, 32, 32, 32, 32, 32, 32, 32,  0,  0,  0,  0
        db   0,  0,114, 32, 32, 32, 32,  0,  0, 32, 32, 32,114,  0,  0,  0
        db   0,114,114,114,114,  0,  0,  0,  0,  0,114,114,114,114,  0,  0
        db   0,114,114,114,  0,  0,  0,  0,  0,  0,  0,114,114,114,  0,  0

; small hero jumping (16x16)
gfx_ms_jump:
        db   0,  0,  0,  0,  0, 40, 40, 40, 40, 40,  0,  0,  0, 90, 90,  0
        db   0,  0,  0, 40, 40, 40, 40, 40, 40, 40, 40, 40,  0, 90, 90,  0
        db   0,  0,  0, 40, 40, 40, 40, 40, 40, 40, 40, 40, 40, 40, 40,  0
        db   0,  0,  0,114,114, 90, 90, 90, 16, 90, 90,  0,  0, 40, 40,  0
        db   0,  0,114, 90, 90, 90, 90, 90, 16, 90, 90, 90, 90, 40, 40,  0
        db   0,  0,114, 90,114, 90, 90, 90, 90, 90, 90, 90, 90, 40, 40,  0
        db   0,  0,114,114, 90, 90, 90, 90, 16, 16, 16, 16, 16, 40,  0,  0
        db   0,  0,  0,  0, 90, 90, 90, 90, 90, 90, 90, 90, 40,  0,  0,  0
        db   0, 90, 90, 40, 40, 32, 32, 40, 40, 40, 40, 40,  0,  0,  0,  0
        db  90, 90, 40, 40, 40, 32, 32, 32, 32, 40, 40, 40,  0,  0,  0,  0
        db  90, 90,  0, 40, 32, 44, 32, 32, 32, 44, 32,  0,  0,  0,  0,  0
        db   0,  0,  0, 32, 32, 32, 32, 32, 32, 32, 32, 32,  0,114,114,  0
        db   0,  0, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32,114,114,  0
        db   0,114,114, 32, 32, 32, 32,  0,  0,  0, 32, 32, 32,114,114,  0
        db   0,114,114,114,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0
        db 114,114,114,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0

; super hero standing (16x32)
gfx_mb_stand:
        db   0,  0,  0,  0,  0,  0, 40, 40, 40, 40, 40,  0,  0,  0,  0,  0
        db   0,  0,  0,  0, 40, 40, 40, 40, 40, 40, 40, 40, 40,  0,  0,  0
        db   0,  0,  0, 40, 40, 40, 40, 40, 40, 40, 40, 40, 40, 40,  0,  0
        db   0,  0,  0, 40, 40, 40, 40, 40, 40, 40, 40, 40, 40, 40, 40, 40
        db   0,  0,  0,114,114,114, 90, 90, 90, 16, 90, 90,  0,  0,  0,  0
        db   0,  0,114, 90, 90,114, 90, 90, 90, 16, 90, 90, 90, 90,  0,  0
        db   0,  0,114, 90, 90,114,114, 90, 90, 90, 90, 90, 90, 90, 90,  0
        db   0,  0,114,114, 90, 90, 90, 90, 90, 16, 16, 16, 16, 16, 90,  0
        db   0,  0,  0,114, 90, 90, 90, 90, 16, 16, 16, 16, 16, 16,  0,  0
        db   0,  0,  0,  0, 90, 90, 90, 90, 90, 90, 90, 90, 90, 90,  0,  0
        db   0,  0,  0,  0,  0, 90, 90, 90, 90, 90, 90, 90, 90,  0,  0,  0
        db   0,  0,  0,  0, 40, 40, 40, 32, 32, 40, 40, 40,  0,  0,  0,  0
        db   0,  0,  0, 40, 40, 40, 40, 32, 32, 40, 40, 40, 40, 40,  0,  0
        db   0,  0, 40, 40, 40, 40, 40, 32, 32, 32, 40, 40, 40, 40, 40,  0
        db   0, 40, 40, 40, 40, 40, 40, 32, 32, 32, 32, 40, 40, 40, 40, 40
        db   0, 90, 90, 40, 40, 40, 32, 44, 32, 32, 44, 32, 40, 40, 90, 90
        db   0, 90, 90, 90, 40, 32, 32, 32, 32, 32, 32, 32, 40, 90, 90, 90
        db   0, 90, 90, 90, 90, 32, 32, 32, 32, 32, 32, 32, 32, 90, 90, 90
        db   0, 90, 90, 90,  0, 32, 32, 32, 32, 32, 32, 32, 32, 90, 90,  0
        db   0,  0,  0,  0,  0, 32, 32, 32, 32, 32, 32, 32, 32,  0,  0,  0
        db   0,  0,  0,  0, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32,  0,  0
        db   0,  0,  0,  0, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32,  0,  0
        db   0,  0,  0,  0, 32, 32, 32, 32,  0,  0, 32, 32, 32, 32,  0,  0
        db   0,  0,  0,  0, 32, 32, 32, 32,  0,  0, 32, 32, 32, 32,  0,  0
        db   0,  0,  0,  0, 32, 32, 32, 32,  0,  0, 32, 32, 32, 32,  0,  0
        db   0,  0,  0,  0, 32, 32, 32, 32,  0,  0, 32, 32, 32, 32,  0,  0
        db   0,  0,  0,  0, 32, 32, 32, 32,  0,  0, 32, 32, 32, 32,  0,  0
        db   0,  0,  0,114,114,114,114,114,  0,  0,114,114,114,114,114,  0
        db   0,  0,114,114,114,114,114,114,  0,  0,114,114,114,114,114,114
        db   0,  0,114,114,114,114,114,114,  0,  0,114,114,114,114,114,114
        db   0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0

; super hero running (16x32)
gfx_mb_run:
        db   0,  0,  0,  0,  0,  0, 40, 40, 40, 40, 40,  0,  0,  0,  0,  0
        db   0,  0,  0,  0, 40, 40, 40, 40, 40, 40, 40, 40, 40,  0,  0,  0
        db   0,  0,  0, 40, 40, 40, 40, 40, 40, 40, 40, 40, 40, 40,  0,  0
        db   0,  0,  0, 40, 40, 40, 40, 40, 40, 40, 40, 40, 40, 40, 40, 40
        db   0,  0,  0,114,114,114, 90, 90, 90, 16, 90, 90,  0,  0,  0,  0
        db   0,  0,114, 90, 90,114, 90, 90, 90, 16, 90, 90, 90, 90,  0,  0
        db   0,  0,114, 90, 90,114,114, 90, 90, 90, 90, 90, 90, 90, 90,  0
        db   0,  0,114,114, 90, 90, 90, 90, 90, 16, 16, 16, 16, 16, 90,  0
        db   0,  0,  0,114, 90, 90, 90, 90, 16, 16, 16, 16, 16, 16,  0,  0
        db   0,  0,  0,  0, 90, 90, 90, 90, 90, 90, 90, 90, 90, 90,  0,  0
        db   0,  0,  0,  0,  0, 90, 90, 90, 90, 90, 90, 90, 90,  0,  0,  0
        db   0,  0,  0,  0, 40, 40, 40, 32, 32, 40, 40, 40,  0,  0,  0,  0
        db   0,  0,  0, 40, 40, 40, 40, 32, 32, 40, 40, 40, 40, 90, 90,  0
        db   0,  0, 40, 40, 40, 40, 40, 32, 32, 32, 40, 40, 40, 90, 90,  0
        db   0, 40, 40, 40, 40, 40, 40, 32, 32, 32, 32,  0,  0,  0,  0,  0
        db  90, 90, 40, 40, 40, 40, 32, 44, 32, 32, 44, 32,  0,  0,  0,  0
        db  90, 90, 90, 40, 40, 32, 32, 32, 32, 32, 32, 32,  0,  0,  0,  0
        db  90, 90,  0,  0, 32, 32, 32, 32, 32, 32, 32, 32, 32,  0,  0,  0
        db   0,  0,  0,  0, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32,  0,  0
        db   0,  0,  0, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32,  0,  0
        db   0,  0,  0, 32, 32, 32, 32, 32,  0,  0, 32, 32, 32, 32, 32,  0
        db   0,  0, 32, 32, 32, 32, 32,  0,  0,  0,  0, 32, 32, 32, 32,  0
        db   0,  0, 32, 32, 32, 32,  0,  0,  0,  0,  0,  0, 32, 32, 32,  0
        db   0, 32, 32, 32, 32,  0,  0,  0,  0,  0,  0,  0, 32, 32, 32,  0
        db   0, 32, 32, 32,  0,  0,  0,  0,  0,  0,  0,  0,  0, 32, 32,  0
        db 114,114,114,114,  0,  0,  0,  0,  0,  0,  0,  0,114,114,114,  0
        db 114,114,114,114,  0,  0,  0,  0,  0,  0,  0,  0,114,114,114,114
        db 114,114,114,  0,  0,  0,  0,  0,  0,  0,  0,  0,114,114,114,114
        db   0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0

; super hero jumping (16x32)
gfx_mb_jump:
        db   0,  0,  0,  0,  0,  0, 40, 40, 40, 40, 40,  0,  0,  0,  0,  0
        db   0,  0,  0,  0, 40, 40, 40, 40, 40, 40, 40, 40, 40,  0,  0,  0
        db   0,  0,  0, 40, 40, 40, 40, 40, 40, 40, 40, 40, 40, 40,  0,  0
        db   0,  0,  0, 40, 40, 40, 40, 40, 40, 40, 40, 40, 40, 40, 40, 40
        db   0,  0,  0,114,114,114, 90, 90, 90, 16, 90, 90,  0,  0,  0,  0
        db   0,  0,114, 90, 90,114, 90, 90, 90, 16, 90, 90, 90, 90,  0,  0
        db   0,  0,114, 90, 90,114,114, 90, 90, 90, 90, 90, 90, 90, 90,  0
        db   0,  0,114,114, 90, 90, 90, 90, 90, 16, 16, 16, 16, 16, 90,  0
        db   0,  0,  0,114, 90, 90, 90, 90, 16, 16, 16, 16, 16, 16,  0,  0
        db   0,  0,  0,  0, 90, 90, 90, 90, 90, 90, 90, 90, 90, 90,  0,  0
        db   0,  0,  0,  0,  0, 90, 90, 90, 90, 90, 90, 90, 90,  0,  0,  0
        db   0,  0,  0,  0, 40, 40, 40, 32, 32, 40, 40, 40,  0, 90, 90,  0
        db   0,  0,  0, 40, 40, 40, 40, 32, 32, 40, 40, 40, 40, 90, 90,  0
        db   0,  0, 40, 40, 40, 40, 40, 32, 32, 32, 40, 40, 40, 40, 40,  0
        db  90, 90, 40, 40, 40, 40, 40, 32, 32, 32, 32, 40, 40, 40,  0,  0
        db  90, 90, 90, 40, 40, 40, 32, 44, 32, 32, 44, 32,  0,  0,  0,  0
        db  90, 90,  0,  0, 40, 32, 32, 32, 32, 32, 32, 32,  0,  0,  0,  0
        db   0,  0,  0,  0, 32, 32, 32, 32, 32, 32, 32, 32, 32,  0,  0,  0
        db   0,  0,  0,  0, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32,  0,  0
        db   0,  0,  0,  0, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32,  0
        db   0,  0,  0, 32, 32, 32, 32, 32,  0,  0, 32, 32, 32, 32, 32,  0
        db   0,  0,  0, 32, 32, 32, 32,  0,  0,  0,  0, 32, 32, 32,114,114
        db   0,  0, 32, 32, 32, 32,  0,  0,  0,  0,  0,  0, 32,114,114,114
        db   0,114,114, 32, 32,  0,  0,  0,  0,  0,  0,  0,  0,114,114,114
        db   0,114,114,114,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0
        db 114,114,114,114,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0
        db 114,114,114,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0

; walker enemy (Goomba) (16x16)
gfx_goomba:
        db   0,  0,  0,  0,  0,  0,  6,  6,  6,  6,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  6,  6,  6,  6,  6,  6,  6,  6,  0,  0,  0,  0
        db   0,  0,  0,  6,  6,  6,  6,  6,  6,  6,  6,  6,  6,  0,  0,  0
        db   0,  0,  6,  6, 16, 16,  6,  6,  6,  6, 16, 16,  6,  6,  0,  0
        db   0,  6,  6,  6,  6, 15, 16,  6,  6, 16, 15,  6,  6,  6,  6,  0
        db   0,  6,  6,  6,  6, 15, 16,  6,  6, 16, 15,  6,  6,  6,  6,  0
        db   6,  6,  6,  6,  6, 15, 16,  6,  6, 16, 15,  6,  6,  6,  6,  6
        db   6,  6,  6,  6,  6,  6,  6,  6,  6,  6,  6,  6,  6,  6,  6,  6
        db   6,  6,  6,  6,  6,  6,  6,  6,  6,  6,  6,  6,  6,  6,  6,  6
        db   0,  6,  6,  6,  6, 90, 90, 90, 90, 90, 90,  6,  6,  6,  6,  0
        db   0,  0,  0,  0, 90, 90, 90, 90, 90, 90, 90, 90,  0,  0,  0,  0
        db   0,  0,  0,  0, 90, 90, 90, 90, 90, 90, 90, 90,  0,  0,  0,  0
        db   0,  0,  0, 16, 16, 90, 90, 90, 90, 90, 90, 90, 16,  0,  0,  0
        db   0,  0, 16, 16, 16, 16, 90, 90, 90, 90,  0, 16, 16, 16,  0,  0
        db   0,  0, 16, 16, 16, 16, 16,  0,  0,  0, 16, 16, 16, 16, 16,  0
        db   0,  0,  0, 16, 16, 16, 16,  0,  0,  0, 16, 16, 16, 16,  0,  0

; flattened Goomba (16x16)
gfx_goomba_flat:
        db   0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  6,  6,  6,  6,  6,  6,  6,  6,  0,  0,  0,  0
        db   0,  0,  6,  6,  6,  6,  6,  6,  6,  6,  6,  6,  6,  6,  0,  0
        db   0,  6,  6, 16, 15,  6,  6,  6,  6,  6,  6, 15, 16,  6,  6,  0
        db   6,  6,  6,  6,  6,  6,  6,  6,  6,  6,  6,  6,  6,  6,  6,  6
        db   0, 16, 16, 16, 90, 90, 90, 90, 90, 90, 90, 90, 16, 16, 16,  0
        db   0, 16, 16, 16, 16, 16,  0,  0,  0,  0, 16, 16, 16, 16, 16,  0

; turtle enemy (Koopa), faces right (16x16)
gfx_koopa:
        db   0,  0,  0,  0,  0,  0,  0,  0,  0,  0, 68, 68, 68, 68,  0,  0
        db   0,  0,  0,  0,  0,  0,  0,  0,  0, 68, 68, 68, 68, 68, 68,  0
        db   0,  0,  0,  0,  0,  0,  0,  0,  0, 68, 68, 16, 15, 68, 68,  0
        db   0,  0,  0,  0,  0,  0,  0,  0,  0, 68, 68, 16, 15, 68, 68,  0
        db   0,  0,  0,  0,  0,  0,  0,  0,  0,  0, 68, 68, 68, 68, 68,  0
        db   0,  0,  0,  0,  2,  2,  2,  2,  0,  0, 68, 68, 68, 68,  0,  0
        db   0,  0,  2, 10, 10,  2,  2,  2,  2, 68, 68, 68, 68,  0,  0,  0
        db   0,  2, 10,  2,  2, 10,  2,  2,  2, 68, 68, 68,  0,  0,  0,  0
        db   2, 10,  2,  2,  2, 10, 10,  2,  2,  2, 68, 68,  0,  0,  0,  0
        db   2,  2,  2, 10, 10,  2,  2, 10,  2,  2,  2,  2,  0,  0,  0,  0
        db   2, 10, 10,  2,  2,  2,  2, 10, 10,  2,  2,  2,  0,  0,  0,  0
        db  15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15,  0,  0,  0,  0
        db   0, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15,  0,  0,  0,  0,  0
        db   0,  0, 68, 68, 68, 68,  0,  0, 68, 68, 68, 68,  0,  0,  0,  0
        db   0, 68, 68, 68, 68, 68,  0,  0, 68, 68, 68, 68, 68,  0,  0,  0
        db   0, 16, 16, 16, 16,  0,  0,  0, 16, 16, 16, 16, 16,  0,  0,  0

; Koopa shell (16x16)
gfx_shell:
        db   0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  2,  2,  2,  2,  2,  2,  0,  0,  0,  0,  0
        db   0,  0,  0,  2,  2,  2, 10, 10, 10, 10,  2,  2,  2,  0,  0,  0
        db   0,  0,  2,  2, 10, 10,  2,  2,  2,  2, 10, 10,  2,  2,  0,  0
        db   0,  2,  2, 10,  2,  2, 10, 10, 10, 10,  2,  2, 10,  2,  2,  0
        db   0,  2, 10,  2,  2, 10,  2,  2,  2,  2, 10,  2,  2, 10,  2,  0
        db   2, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10,  2
        db   2, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15,  2
        db   0, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15,  0
        db   0,  0, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16,  0,  0
        db   0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0

; mushroom power-up (16x16)
gfx_mushroom:
        db   0,  0,  0,  0,  0,  0, 16, 16, 16, 16,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0, 16, 16, 40, 40, 40, 40, 16, 16,  0,  0,  0,  0
        db   0,  0,  0, 16, 15, 15, 40, 40, 40, 40, 15, 15, 16,  0,  0,  0
        db   0,  0, 16, 15, 15, 15, 40, 40, 40, 40, 15, 15, 15, 16,  0,  0
        db   0,  0, 16, 40, 40, 40, 40, 40, 40, 40, 40, 40, 40, 16,  0,  0
        db   0, 16, 40, 40, 15, 15, 40, 40, 40, 40, 15, 15, 40, 40, 16,  0
        db   0, 16, 40, 15, 15, 15, 15, 40, 40, 15, 15, 15, 15, 40, 16,  0
        db   0, 16, 40, 15, 15, 15, 15, 40, 40, 15, 15, 15, 15, 40, 16,  0
        db   0, 16, 40, 40, 15, 15, 40, 40, 40, 40, 15, 15, 40, 40, 16,  0
        db   0, 16, 40, 40, 40, 40, 40, 40, 40, 40, 40, 40, 40, 40, 16,  0
        db   0,  0, 16, 16, 90, 90, 90, 90, 90, 90, 90, 90, 16, 16,  0,  0
        db   0,  0,  0, 16, 90, 90, 16, 90, 90, 16, 90, 90, 16,  0,  0,  0
        db   0,  0,  0, 16, 90, 90, 16, 90, 90, 16, 90, 90, 16,  0,  0,  0
        db   0,  0,  0, 16, 90, 90, 90, 90, 90, 90, 90, 90, 16,  0,  0,  0
        db   0,  0,  0,  0, 16, 90, 90, 90, 90, 90, 90, 16,  0,  0,  0,  0
        db   0,  0,  0,  0,  0, 16, 16, 16, 16, 16, 16,  0,  0,  0,  0,  0

; cloud, left half (16x16)
gfx_cloud_l:
        db   0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0, 16, 16, 16, 16,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0, 16, 16, 15, 15, 15, 15, 16,  0,  0,  0,  0
        db   0,  0,  0,  0, 16, 15, 15, 15, 15, 15, 15, 15, 16,  0,  0,  0
        db   0,  0, 16, 16, 15, 15, 15, 15, 15, 15, 15, 15, 15, 16,  0,  0
        db   0, 16, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 16, 16
        db   0, 16, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15
        db  16, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15
        db  16, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15
        db  16, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15
        db   0, 16, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15
        db   0,  0, 16, 16,101, 15, 15, 15, 15, 15, 15,101, 15, 15, 15, 15
        db   0,  0,  0,  0, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16
        db   0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0

; cloud, right half (16x16)
gfx_cloud_r:
        db   0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0
        db   0,  0, 16, 16, 16, 16,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0
        db  16, 16, 15, 15, 15, 15, 16, 16,  0,  0,  0,  0,  0,  0,  0,  0
        db  15, 15, 15, 15, 15, 15, 15, 15, 16,  0,  0,  0,  0,  0,  0,  0
        db  15, 15, 15, 15, 15, 15, 15, 15, 15, 16, 16,  0,  0,  0,  0,  0
        db  15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 16,  0,  0,  0,  0
        db  15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 16,  0,  0,  0
        db  15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 16,  0,  0
        db  15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 16,  0,  0
        db  15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 16,  0,  0,  0
        db  15, 15, 15,101, 15, 15, 15, 15, 15,101, 16, 16,  0,  0,  0,  0
        db  16, 16, 16, 16, 16, 16, 16, 16, 16, 16,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0
        db   0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0

; tile_gfx_table[code] = address of the bitmap for tile code 0..12
; (sky = 0: nothing is drawn, the cleared buffer is already sky)
tile_gfx_table:
        dw 0             ; 0
        dw gfx_ground    ; 1
        dw gfx_brick     ; 2
        dw gfx_qblock    ; 3
        dw gfx_qblock    ; 4
        dw gfx_empty     ; 5
        dw gfx_pipe_tl   ; 6
        dw gfx_pipe_tr   ; 7
        dw gfx_pipe_bl   ; 8
        dw gfx_pipe_br   ; 9
        dw gfx_stair     ; 10
        dw gfx_coin      ; 11
        dw gfx_pole      ; 12

; tile_opaque[code] = 1 if the tile has no transparent pixel, so DrawTile
; may copy it with REP MOVSW instead of testing every pixel
tile_opaque:    db 0,1,1,1,1,1,1,1,0,0,1,0,0

; Mario frames by pose (POSE_STAND, POSE_RUN, POSE_JUMP)
small_frames:   dw gfx_ms_stand, gfx_ms_run, gfx_ms_jump
super_frames:   dw gfx_mb_stand, gfx_mb_run, gfx_mb_jump

; 8x8 font for ASCII 32..95 (64 characters x 8 bytes)
font_8x8:
        db 00h,00h,00h,00h,00h,00h,00h,00h   ; 32 ' '
        db 30h,30h,30h,30h,30h,00h,30h,00h   ; 33 '!'
        db 00h,00h,00h,00h,00h,00h,00h,00h   ; 34 '"'
        db 00h,00h,00h,00h,00h,00h,00h,00h   ; 35 '#'
        db 00h,00h,00h,00h,00h,00h,00h,00h   ; 36 '$'
        db 00h,00h,00h,00h,00h,00h,00h,00h   ; 37 '%'
        db 00h,00h,00h,00h,00h,00h,00h,00h   ; 38 '&'
        db 00h,00h,00h,00h,00h,00h,00h,00h   ; 39 ' '
        db 18h,30h,60h,60h,60h,30h,18h,00h   ; 40 '('
        db 60h,30h,18h,18h,18h,30h,60h,00h   ; 41 ')'
        db 00h,00h,0CCh,78h,30h,78h,0CCh,00h   ; 42 '*'
        db 00h,30h,30h,0FCh,30h,30h,00h,00h   ; 43 '+'
        db 00h,00h,00h,00h,00h,30h,30h,60h   ; 44 ','
        db 00h,00h,00h,0FCh,00h,00h,00h,00h   ; 45 '-'
        db 00h,00h,00h,00h,00h,30h,30h,00h   ; 46 '.'
        db 06h,0Ch,18h,30h,60h,0C0h,00h,00h   ; 47 '/'
        db 78h,0CCh,0DCh,0FCh,0ECh,0CCh,78h,00h   ; 48 '0'
        db 30h,70h,30h,30h,30h,30h,0FCh,00h   ; 49 '1'
        db 78h,0CCh,0Ch,38h,60h,0C0h,0FCh,00h   ; 50 '2'
        db 78h,0CCh,0Ch,38h,0Ch,0CCh,78h,00h   ; 51 '3'
        db 1Ch,3Ch,6Ch,0CCh,0FCh,0Ch,0Ch,00h   ; 52 '4'
        db 0FCh,0C0h,0F8h,0Ch,0Ch,0CCh,78h,00h   ; 53 '5'
        db 38h,60h,0C0h,0F8h,0CCh,0CCh,78h,00h   ; 54 '6'
        db 0FCh,0Ch,18h,30h,60h,60h,60h,00h   ; 55 '7'
        db 78h,0CCh,0CCh,78h,0CCh,0CCh,78h,00h   ; 56 '8'
        db 78h,0CCh,0CCh,7Ch,0Ch,18h,70h,00h   ; 57 '9'
        db 00h,30h,30h,00h,30h,30h,00h,00h   ; 58 ':'
        db 00h,00h,00h,00h,00h,00h,00h,00h   ; 59 ' '
        db 18h,30h,60h,0C0h,60h,30h,18h,00h   ; 60 '<'
        db 00h,00h,00h,00h,00h,00h,00h,00h   ; 61 '='
        db 60h,30h,18h,0Ch,18h,30h,60h,00h   ; 62 '>'
        db 78h,0CCh,0Ch,18h,30h,00h,30h,00h   ; 63 '?'
        db 00h,00h,00h,00h,00h,00h,00h,00h   ; 64 '@'
        db 30h,78h,0CCh,0CCh,0FCh,0CCh,0CCh,00h   ; 65 'A'
        db 0F8h,0CCh,0CCh,0F8h,0CCh,0CCh,0F8h,00h   ; 66 'B'
        db 78h,0CCh,0C0h,0C0h,0C0h,0CCh,78h,00h   ; 67 'C'
        db 0F0h,0D8h,0CCh,0CCh,0CCh,0D8h,0F0h,00h   ; 68 'D'
        db 0FCh,0C0h,0C0h,0F8h,0C0h,0C0h,0FCh,00h   ; 69 'E'
        db 0FCh,0C0h,0C0h,0F8h,0C0h,0C0h,0C0h,00h   ; 70 'F'
        db 78h,0CCh,0C0h,0DCh,0CCh,0CCh,7Ch,00h   ; 71 'G'
        db 0CCh,0CCh,0CCh,0FCh,0CCh,0CCh,0CCh,00h   ; 72 'H'
        db 0FCh,30h,30h,30h,30h,30h,0FCh,00h   ; 73 'I'
        db 0Ch,0Ch,0Ch,0Ch,0CCh,0CCh,78h,00h   ; 74 'J'
        db 0CCh,0D8h,0F0h,0E0h,0F0h,0D8h,0CCh,00h   ; 75 'K'
        db 0C0h,0C0h,0C0h,0C0h,0C0h,0C0h,0FCh,00h   ; 76 'L'
        db 0C6h,0EEh,0FEh,0D6h,0C6h,0C6h,0C6h,00h   ; 77 'M'
        db 0CCh,0ECh,0FCh,0FCh,0DCh,0CCh,0CCh,00h   ; 78 'N'
        db 78h,0CCh,0CCh,0CCh,0CCh,0CCh,78h,00h   ; 79 'O'
        db 0F8h,0CCh,0CCh,0F8h,0C0h,0C0h,0C0h,00h   ; 80 'P'
        db 78h,0CCh,0CCh,0CCh,0DCh,0CCh,76h,00h   ; 81 'Q'
        db 0F8h,0CCh,0CCh,0F8h,0F0h,0D8h,0CCh,00h   ; 82 'R'
        db 78h,0CCh,0C0h,78h,0Ch,0CCh,78h,00h   ; 83 'S'
        db 0FCh,30h,30h,30h,30h,30h,30h,00h   ; 84 'T'
        db 0CCh,0CCh,0CCh,0CCh,0CCh,0CCh,78h,00h   ; 85 'U'
        db 0CCh,0CCh,0CCh,0CCh,0CCh,78h,30h,00h   ; 86 'V'
        db 0C6h,0C6h,0C6h,0D6h,0FEh,0EEh,0C6h,00h   ; 87 'W'
        db 0CCh,0CCh,78h,30h,78h,0CCh,0CCh,00h   ; 88 'X'
        db 0CCh,0CCh,0CCh,78h,30h,30h,30h,00h   ; 89 'Y'
        db 0FCh,0Ch,18h,30h,60h,0C0h,0FCh,00h   ; 90 'Z'
        db 6Ch,0FEh,0FEh,0FEh,7Ch,38h,10h,00h   ; 91 '['
        db 00h,00h,00h,00h,00h,00h,00h,00h   ; 92 '\'
        db 6Ch,92h,82h,82h,44h,28h,10h,00h   ; 93 ']'
        db 00h,00h,00h,00h,00h,00h,00h,00h   ; 94 '^'
        db 00h,00h,00h,00h,00h,00h,00h,00h   ; 95 '_'
;                      <<<<<<<<<<<<<<<<<<<<  END GFX.INC

