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
