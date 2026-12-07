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
