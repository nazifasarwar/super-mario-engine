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
