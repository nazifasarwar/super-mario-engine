;=============================================================================
; FILE    : testkit.inc  (test programs only, not part of MARIO.COM)
; PURPOSE : PASS/FAIL printing and helpers shared by the test programs.
;=============================================================================
;------------------------------ test helpers ---------------------------------
pass_count  dw 0
fail_count  dw 0
min_y       dw 0
saved_sp    dw 0
pos_test_f  db 0
pos_test_w  dw 0
hexdigits   db '0123456789ABCDEF'
msg_pass    db 'PASS $'
msg_fail    db 'FAIL $'
msg_got     db '  got=$'
msg_exp     db ' expected=$'
msg_crlf    db 13,10,'$'
msg_total   db 13,10,'TOTAL PASS=$'
msg_tfail   db ' FAIL=$'

; EXPECT value, "name"  - compares AX with value
%macro EXPECT 2
        push ax
        push word %1
        push word %%name
        call Check
        jmp  %%skip
%%name: db %2, '$'
%%skip:
%endmacro

; EXPECTW variable, value, "name" - compares a word in memory
%macro EXPECTW 3
        mov  ax, [%1]
        EXPECT %2, %3
%endmacro

; PRESERVE "name", proc, params...  - registers other than AX and SP must
; come back unchanged (checks register preservation and the RET n count)
%macro PRESERVE 2-*
        mov  [saved_sp], sp
        mov  bx, 0B0Bh
        mov  cx, 0C0Ch
        mov  dx, 0D0Dh
        mov  si, 5151h
        mov  di, 0D1D1h
  %xdefine PR_NAME %1
  %xdefine PR_PROC %2
  %rotate 2
  %rep %0-2
        push word %1
    %rotate 1
  %endrep
        call PR_PROC
        cmp  sp, [saved_sp]
        jne  %%bad
        cmp  bx, 0B0Bh
        jne  %%bad
        cmp  cx, 0C0Ch
        jne  %%bad
        cmp  dx, 0D0Dh
        jne  %%bad
        cmp  si, 5151h
        jne  %%bad
        cmp  di, 0D1D1h
        jne  %%bad
        mov  ax, 1
        jmp  %%chk
%%bad:  mov  sp, [saved_sp]
        xor  ax, ax
%%chk:  EXPECT 1, PR_NAME
%endmacro

; Check(actual, expected, namePtr)
Check:
        push bp
        mov  bp, sp
        push ax
        push dx
        mov  ax, [bp+8]
        cmp  ax, [bp+6]
        jne  ck_fail
        inc  word [pass_count]
        mov  dx, msg_pass
        mov  ah, 9
        int  21h
        mov  dx, [bp+4]
        int  21h
        jmp  ck_end
ck_fail:
        inc  word [fail_count]
        mov  dx, msg_fail
        mov  ah, 9
        int  21h
        mov  dx, [bp+4]
        int  21h
        mov  dx, msg_got
        int  21h
        push word [bp+8]
        call PrintHex
        mov  dx, msg_exp
        mov  ah, 9
        int  21h
        push word [bp+6]
        call PrintHex
ck_end:
        mov  dx, msg_crlf
        mov  ah, 9
        int  21h
        pop  dx
        pop  ax
        pop  bp
        ret  6

; PrintHex(value) - 4 hex digits
PrintHex:
        push bp
        mov  bp, sp
        push ax
        push bx
        push cx
        push dx
        mov  cx, 4
        mov  dx, [bp+4]
ph_loop:
        rol  dx, 4
        mov  bx, dx
        and  bx, 0Fh
        push dx
        mov  dl, [hexdigits+bx]
        mov  ah, 2
        int  21h
        pop  dx
        loop ph_loop
        pop  dx
        pop  cx
        pop  bx
        pop  ax
        pop  bp
        ret  2

; RunFrames(inputs, n) - n frames of UpdateMario, tracks the lowest y
RunFrames:
        push bp
        mov  bp, sp
        push ax
        push cx
        mov  cx, [bp+4]
rf_loop:
        push word [bp+6]
        call UpdateMario
        mov  ax, [mario_y]
        cmp  ax, [min_y]
        jge  rf_next
        mov  [min_y], ax
rf_next:
        loop rf_loop
        pop  cx
        pop  ax
        pop  bp
        ret  4

; Fresh - level, Mario and score back to the start
Fresh:
        call ResetMap
        call ResetMario
        mov  word [jump_prev], 0
        mov  word [score_lo], 0
        mov  word [score_hi], 0
        mov  word [coins], 0
        mov  word [lives], 3
        mov  word [min_y], 7FFFh
        ret


;------------------------------ part 2 helpers (need enemy/items modules) --------------------------------
; ClearEnemies - empty enemy table (tests place enemies by hand)
ClearEnemies:
        push bx
        mov  bx, enemy_table
ce_loop:
        mov  word [bx+EN_TYPE], E_NONE
        add  bx, ENEMY_SIZE
        cmp  bx, enemy_table+MAX_ENEMIES*ENEMY_SIZE
        jb   ce_loop
        pop  bx
        ret

; PlaceEnemy(slot, type, state, x, y, vx) - writes one record
PlaceEnemy:
        push bp
        mov  bp, sp
        push ax
        push bx
        mov  bx, [bp+14]
        shl  bx, ENEMY_SHIFT
        add  bx, enemy_table
        mov  ax, [bp+12]
        mov  [bx+EN_TYPE], ax
        mov  ax, [bp+10]
        mov  [bx+EN_STATE], ax
        mov  ax, [bp+8]
        mov  [bx+EN_X], ax
        mov  byte [bx+EN_XF], 0
        mov  ax, [bp+6]
        mov  [bx+EN_Y], ax
        mov  byte [bx+EN_YF], 0
        mov  ax, [bp+4]
        mov  [bx+EN_VX], ax
        mov  word [bx+EN_VY], 0
        mov  word [bx+EN_TIMER], 0
        pop  bx
        pop  ax
        pop  bp
        ret  12

; GameFrame(inputs) - the playing-frame order of Section 5.13 steps 3-8
GameFrame:
        push bp
        mov  bp, sp
        push word [bp+4]
        call UpdateMario
        call ProcessHeadHit
        call UpdateEnemies
        call UpdateMushroom
        call UpdateCoinPop
        push word [bp+4]
        call MarioVsEnemies
        call CollectMapCoins
        call UpdateInvuln
        call UpdateCamera
        pop  bp
        ret  2

; Frames(inputs, n) - n game frames
Frames:
        push bp
        mov  bp, sp
        push cx
        mov  cx, [bp+4]
fr2_loop:
        push word [bp+6]
        call GameFrame
        loop fr2_loop
        pop  cx
        pop  bp
        ret  4

; Fresh2 - Fresh + empty enemy table + no items + clock 300
Fresh2:
        call Fresh
        call ClearEnemies
        call ResetItems
        mov  word [time_left], START_TIME
        mov  word [clock_frames], 0
        ret

