# Super Mario Engine - COAL Semester Project (EL2003)

A 16-bit side-scrolling platform game in x86 assembly (NASM), running in
real mode under DOSBox as `MARIO.COM`.

## Team

| Name | Roll number | Modules designed |
|---|---|---|
| Student 1 (edit) | 25F-XXXX | 1, 2, 3, 4, 5, 6, 7, 8 (engine) |
| Student 2 (edit) | 25F-XXXX | 9, 10, 11, 12, 13, 14, 15 (game) |

The title screen shows the names from `str_team1` / `str_team2` at the end
of `src/states.asm`. Edit them there.

## Build

Needs NASM (2.x) on Windows, or NASM inside DOSBox.

```
build.bat
```
which runs
```
nasm -f bin -I src\ src\mario.asm -o MARIO.COM
```
The single-file copy `MARIOALL.ASM` (all modules pasted into one file)
builds the identical program on its own:
```
nasm -f bin MARIOALL.ASM -o MARIO.COM
```

## Run (DOSBox 0.74-3 or later)

```
mount c C:\path\to\this\folder
c:
MARIO
```
At DOSBox's default speed (3000 cycles) the game draws 18-20 frames per
second; game speed stays correct because the timer drives the updates. For
a smooth 30 fps press **Ctrl+F12** a few times, or set `cycles=max` (or
`cycles=20000`) in the `[cpu]` section of the DOSBox config file.

## Controls

| Key | Action |
|---|---|
| Left / Right arrow | Move |
| Left Shift | Run (hold) |
| Space | Jump (hold = higher jump) |
| Up / Down arrow | Move the menu highlight |
| Enter | Select / continue on end screens |
| P | Pause / resume |
| Esc | Back to title / exit from the title |

**Debug keys** (allowed by Section 7.7): **T** sets the clock to 5 seconds,
**C** sets the coins to 99 (the next coin gives a life).

## Files

| File | Module(s) | Contents |
|---|---|---|
| `src/mario.asm` | 1 | Entry point, main loop, exit, all `%include`s |
| `src/const.inc` | 1 | Constants (EQU) |
| `src/engdata.inc` | 1 | Engine variables (frame buffer, keys, timer) |
| `src/gamedata.inc` | 1 | Game variables (hero, enemies, score, states) |
| `src/level.inc` | 3 | Level map 60x12, enemy start table, clouds |
| `src/gfx.inc` | 4 | Original pixel art and 8x8 font |
| `src/video.asm` | 2, 5 | Mode 13h, frame buffer, PutPixel, FillRect |
| `src/tilemap.asm` | 3 | GetTile, SetTile, IsSolid, ResetMap |
| `src/draw.asm` | 3, 4, 6 | DrawSprite, DrawTile, DrawMap, world drawing |
| `src/camera.asm` | 6 | Camera rule, world to screen |
| `src/kbd.asm` | 7 | INT 09h handler, key table |
| `src/timer.asm` | 8 | INT 08h handler (30 Hz), WaitTick, speaker |
| `src/math.asm` | 9 | 8.8 fixed-point helpers |
| `src/player.asm` | 9 | Movement, jump, tile collision, health |
| `src/collide.asm` | 10 | Rectangle overlap, stomp test, coins, flag |
| `src/enemy.asm` | 11 | Goomba, Koopa, shells |
| `src/items.asm` | 12 | Bricks, "?" blocks, mushroom |
| `src/score.asm` | 13 | Score (32-bit), coins, lives, clock, digits |
| `src/hud.asm` | 13 | Text, numbers, HUD |
| `src/states.asm` | 14, 15 | State machine, screens, death, win, reset |
| `tests/*.asm` | - | Test programs (not part of the game) |

## Memory

`MARIO.COM` is one 64 KB segment: code from 100h, then data, and the stack
at the top (SP = FFFEh). The 64,000-byte frame buffer cannot fit beside
them. At start the program shrinks its own memory block to 64 KB
(INT 21h AH=4Ah) and asks DOS for 4000 paragraphs (INT 21h AH=48h). The
segment DOS returns is kept in `fb_seg`. Everything is drawn there, then
copied to A000h with one `REP MOVSW` per frame. The block is freed on exit
(AH=49h). If DOS cannot give the memory, the program prints a message and
exits before changing anything.

## Game states

The state number in `game_state` indexes two jump tables in `states.asm`:
one update procedure, run once per timer tick, and one draw procedure, run
once per drawn frame.

- **TITLE**: program start, after Game Over or Level Complete. Up/Down
  move the highlight. Enter on START GAME starts a new game; Enter on EXIT
  or Esc goes to EXIT.
- **PLAYING**: the game, following the frame order of Section 5.13.
  P goes to PAUSED, Esc to TITLE, a death to DYING, touching the flag pole
  to WIN.
- **PAUSED**: the picture stays visible with "PAUSED"; updates and the
  clock are frozen. P goes back to PLAYING, Esc to TITLE.
- **DYING**: jump pose, a hop up (no hop for a pit death), then a fall off
  the screen (at least 1.5 s). Lives - 1, then LIFE LOST, or GAME OVER if
  no lives are left.
- **LIFE LOST**: world name, Mario icon and lives for 2 s. Then the level
  is reset (map, enemies, items, Mario, camera, clock 300; score and coins
  are kept) and play goes back to PLAYING.
- **WIN**: flag points by the height of Mario's feet; Mario and the flag
  slide down the pole, Mario walks right for 1 s, then LEVEL COMPLETE.
- **LEVEL COMPLETE**: score, coins, time bonus (time x 50, added to the
  score), final score. Enter goes to TITLE.
- **GAME OVER**: final score. Enter goes to TITLE.
- **EXIT**: restores the timer rate, the INT 08h and INT 09h vectors and
  text mode, frees the frame buffer and returns to DOS. This is the only
  way out, so every exit restores everything.

## Main loop

1. `WaitTick` sleeps (HLT) until our timer interrupt counts a tick (30 per
   second).
2. Run one update of the current state for every tick that passed (1 to 4).
3. Draw the current state into the frame buffer.
4. Copy the frame buffer to video memory.

## Deviations from the manual (with reasons)

- **Positions** are a 16-bit whole-pixel word plus a fraction byte, not a
  plain 8.8 word. The level is 960 px wide and does not fit in 8 bits.
  Speeds are true 8.8 words, as specified.
- **Braking** (opposite key while moving) uses 0.25 px/frame per frame. The
  manual says only "faster than friction".
- **Stomp bounce with Space held** is -5.0 (normal -3.0), and the **death
  hop** is -5.0, which gives about 48 px. The manual gives no values for
  these.
- **A new jump** needs Space to be pressed again after landing (no
  automatic re-jump while Space is held).
- **Only one mushroom** can be on screen at a time; the level has its two
  mushroom blocks far apart.
- An enemy's **direction** is stored as the sign of its speed field.
- **Frame rate:** with DOSBox at its default 3000 cycles the drawing runs at
  18-20 fps (still inside the required 18-30). The game logic always runs
  at 30 updates per second.

## Bonus features

- Sound effects on the PC speaker: jump, coin, stomp, kick, power-up,
  hurt, brick, death, flag.
- Walking animation (two frames) for Mario and the Goombas.
- "Hurry" blink: the TIME digits blink when time < 100.
- Clouds scroll at half the camera speed (depth effect).
- A coin pops out of "?" blocks; flag points are shown next to the pole.

## Known limitations

1. Super Mario cannot duck. Ducking would need a new pose and hitbox.
2. Small Mario hitting a brick gives no bump animation. It could be done
   with a short y-offset timer on the hit tile.
3. There is no wait for vertical retrace before the copy, so slight
   tearing is possible on fast scrolls. Polling port 3DAh before
   `CopyBufferToVGA` would remove it.
4. Sounds are single beeps. A small note table played by the timer would
   allow short tunes.
5. The game draws below 30 fps at DOSBox's default speed. Copying only the
   changed parts of the screen would speed it up.

## Tests

`test.bat` builds the test programs. Run them in DOSBox:

- `TESTLOG > R1.TXT`: Part 1 logic (physics, collision, camera, score),
  181 checks.
- `TESTP2 > R2.TXT`: enemies, blocks, mushroom, drawing safety,
  119 checks.
- `TESTP3 > R3.TXT`: state machine, death/win, interrupts, timer rate,
  113 checks.
- `DEMO2`: a bot plays the level, so you can watch it.

Every check passes (`FAIL=0000`). The programs also check that every
procedure keeps all registers except its result, and that its `RET n`
leaves SP correct.
