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
