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
