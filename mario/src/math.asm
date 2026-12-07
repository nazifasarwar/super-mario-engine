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
