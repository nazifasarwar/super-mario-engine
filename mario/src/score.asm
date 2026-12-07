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
