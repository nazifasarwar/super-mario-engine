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
