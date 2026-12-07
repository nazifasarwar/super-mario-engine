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
