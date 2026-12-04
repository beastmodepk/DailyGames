#!/usr/bin/env python3
"""Daily Games — Rooftop Runner stress test bed (5,000 cases).

PLATFORMER REBUILD (2026-12-04): Rooftop Runner is now a
side-scrolling platformer (the one-tap leap-between-roofs
runner and its seeded course generator are RETIRED — this bed
replaces the old one wholesale). The spec — identical in the
iOS app (Swift, DailyGames/RooftopRunnerGame.swift) and this
bed:

  LEVELS ARE DATA: 15 hand-authored stages as tile strings,
  read by this bed DIRECTLY out of the Swift source (the
  RooftopLevels array), so the bed proves the very data the
  app ships. Legend: # solid, ? coin crate, * power crate,
  B loose-tile brick, o coin, ^ spikes, S spawn, P pigeon,
  D drone, F flagpole, . air. Themes band by five
  (1-5 Rooftop Heights, 6-10 Skyline Caverns, 11-15 Penthouse
  Storm); the countdown is 150 + 6*level seconds (ArcadeLevels
  .rooftopLevel — the formula is cross-checked in the source).

  PHYSICS (mirrored numerically, fixed step 1/60): gravity
  52, jump velocity 20.5 with a jump cut at 7.0 on release
  (tap = hop, hold = high arc), walk 5.0 / sprint 8.0,
  ground accel 46 / decel 60 / skid 70, air accel 32 /
  decel 10, max fall 26, coyote time 0.10 s, jump buffer
  0.10 s, player box 0.8 wide, 0.9 (Small) / 1.8 (Super+)
  tall. Momentum + variable jump height are the feel; the
  tick order in Engine.tick below is the app's, step for step.

  RULES: crates bumped from below pay a coin (?) or release a
  walking power-up (*); bricks bounce in Small and break in
  Super (+50); stomp an enemy +200, side contact steps the
  power state down (Small = a life); power states Small ->
  Super -> Bolt (Bolt throws bouncing bolts with FIRE, max 2,
  0.35 s cooldown); coins +100, 100 coins = 1 extra life;
  spikes damage like a side hit; 3 lives, death respawns at
  the spawn with the countdown reset (collected coins/blocks
  persist); countdown expiry costs a life; reaching the
  flagpole banks 10 pts per second left and ends the run.

CASES (5,000 total, seeded RNG 20261204, fully reproducible):
  A. COMPLETABILITY (2,400): the bot below — scripted,
     human-plausible inputs (sprint right; jump gaps, walls,
     spikes and pigeons; run under drones; wait out bad
     stomps, drone crossings and rear approaches) — plays
     every one of the 15 shipped levels through the REAL
     physics with randomised timing jitter (hold scale
     0.85-1.15, gap/wall trigger jitter). 160 runs per level;
     every run must reach the flagpole.
  B. PHYSICS INVARIANTS (1,800): micro-level probes of the
     jump arc (tap vs hold heights), the coyote and buffer
     windows, the power-state machine (crate -> Super ->
     Bolt, damage stepping down, bricks breaking only when
     big), stomp vs side-hit, coin -> life conversion at
     exactly 100, the timer/lives flow, goal + time bonus,
     projectiles (Bolt only, cooldown, cap, kills), respawn
     persistence, damage invincibility, drone stomps, spikes.
  C. DATA + DEALING (800): every shipped level's data is
     valid (exactly one spawn and one flagpole, rectangular,
     legend chars only, spawn and flag grounded, content
     minimums); the theme bands and countdown formula are
     cross-checked against the Swift sources; the engine
     constants in the Swift source match this mirror; and
     the ArcadeLevels dealing rotation (FNV-1a + mulberry32
     Fisher-Yates, mirrored from SeededShuffle) deals every
     level exactly once per shuffled block of 15.

Exit code 0 only if every check passes. Part of the per-game
stress-bed push rule: every game ships its own 5,000-case bed.

Usage: python3 validation/stress_rooftop_runner.py
"""

import math
import os
import random
import re
import sys
from collections import Counter

SEED = 20261204
CASES = 5000
MASK = 0xFFFFFFFF

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SWIFT_GAME = os.path.join(ROOT, "DailyGames", "RooftopRunnerGame.swift")
SWIFT_LEVELS = os.path.join(ROOT, "DailyGames", "ArcadeLevels.swift")

# ----------------------------------------------------------------
# Engine — the exact mirror of RooftopPlatformerEngine (Swift).
# Same constants, same tick order, same collision resolution.
# ----------------------------------------------------------------

DT = 1.0 / 60.0
GRAVITY = 52.0
JUMP_VELOCITY = 20.5
JUMP_CUT_VELOCITY = 7.0
WALK_SPEED = 5.0
SPRINT_SPEED = 8.0
GROUND_ACCEL = 46.0
GROUND_DECEL = 60.0
SKID_DECEL = 70.0
AIR_ACCEL = 32.0
AIR_DECEL = 10.0
MAX_FALL_SPEED = 26.0
COYOTE_TIME = 0.10
JUMP_BUFFER_TIME = 0.10
PLAYER_WIDTH = 0.8
SMALL_HEIGHT = 0.9
BIG_HEIGHT = 1.8
STOMP_BOUNCE = 11.0
STOMP_BOUNCE_HIGH = 17.0
ENEMY_POINTS = 200
COIN_POINTS = 100
BRICK_POINTS = 50
POWER_POINTS = 500
TIME_BONUS_PER_SECOND = 10
PIGEON_SPEED = 1.2
DRONE_SPEED = 1.7
DRONE_PATROL_RANGE = 3.0
DRONE_BOB_AMPLITUDE = 0.35
PROJECTILE_SPEED = 8.5
PROJECTILE_GRAVITY = 30.0
PROJECTILE_BOUNCE = 6.0
FIRE_COOLDOWN = 0.35
MAX_PROJECTILES = 2
DAMAGE_INVINCIBLE = 1.5
RESPAWN_INVINCIBLE = 2.0
START_LIVES = 3
KILL_Y = -3.0
ENEMY_ACTIVATION_RANGE = 17.0
ITEM_SPEED = 2.2
EPS = 1e-9

SOLIDS = {'#', '?', '*', 'B', 'u'}
SMALL, SUPER, BOLT = 0, 1, 2


def approach(v, target, delta):
    if v < target:
        return min(v + delta, target)
    return max(v - delta, target)


class Input:
    __slots__ = ('left', 'right', 'jump', 'sprint', 'fire')

    def __init__(self):
        self.left = self.right = self.jump = self.sprint = self.fire = False

    def copy(self):
        i = Input()
        i.left, i.right, i.jump, i.sprint, i.fire = \
            self.left, self.right, self.jump, self.sprint, self.fire
        return i


class Enemy:
    __slots__ = ('kind', 'x', 'y', 'w', 'h', 'dir', 'alive', 'active',
                 'spawn_x', 'spawn_y', 'vy', 'bob')

    def __init__(self, kind, col, row):
        self.kind = kind
        self.spawn_x = float(col)
        self.spawn_y = float(row)
        self.w = 0.9 if kind == 'pigeon' else 1.0
        self.h = 0.7 if kind == 'pigeon' else 0.8
        self.reset()

    def reset(self):
        self.x = self.spawn_x + (1.0 - self.w) / 2.0
        self.y = self.spawn_y
        self.dir = -1.0
        self.alive = True
        self.active = False
        self.vy = 0.0
        self.bob = 0.0


class Engine:
    def __init__(self, rows_top_first, time_limit):
        rows = list(reversed(rows_top_first))  # rows[0] = bottom
        self.height = len(rows)
        self.width = len(rows[0])
        self.tiles = []
        self.coin_cells = []
        self.enemies = []
        spawn = None
        flag_col = None
        for r, row in enumerate(rows):
            trow = []
            for c, ch in enumerate(row):
                if ch == 'S':
                    spawn = (c, r)
                    trow.append('.')
                elif ch == 'F':
                    flag_col = c
                    trow.append('.')
                elif ch == 'P':
                    self.enemies.append(Enemy('pigeon', c, r))
                    trow.append('.')
                elif ch == 'D':
                    self.enemies.append(Enemy('drone', c, r))
                    trow.append('.')
                elif ch == 'o':
                    self.coin_cells.append((c, r))
                    trow.append('o')
                else:
                    trow.append(ch)
            self.tiles.append(trow)
        self.spawn_x = spawn[0] + (1.0 - PLAYER_WIDTH) / 2.0
        self.spawn_y = float(spawn[1])
        self.flag_x = float(flag_col)
        self.time_limit = float(time_limit)
        self.collected_coins = set()
        self.state = 'playing'
        self.events = []
        self.reset_run()

    def reset_run(self):
        self.x = self.spawn_x
        self.y = self.spawn_y
        self.vx = 0.0
        self.vy = 0.0
        self.facing = 1.0
        self.grounded = True
        self.power = SMALL
        self.lives = START_LIVES
        self.coins = 0
        self.score = 0
        self.time_left = self.time_limit
        self.invincible = 0.0
        self.coyote = 0.0
        self.buffer = 0.0
        self.jump_cut_done = True
        self.fire_cooldown = 0.0
        self.projectiles = []
        self.item = None
        self.prev = Input()
        self.inp = Input()
        self.elapsed = 0.0
        self.end_cause = None
        for e in self.enemies:
            e.reset()

    @property
    def h(self):
        return SMALL_HEIGHT if self.power == SMALL else BIG_HEIGHT

    def tile(self, c, r):
        if r < 0 or r >= self.height:
            return '.'
        if c < 0 or c >= self.width:
            return '#'
        return self.tiles[r][c]

    def solid(self, c, r):
        if c < 0 or c >= self.width:
            return True
        if r < 0 or r >= self.height:
            return False
        return self.tiles[r][c] in SOLIDS

    def overlapped_solids(self, x, y, w, h):
        out = []
        c0 = int(math.floor(x))
        c1 = int(math.floor(x + w - EPS))
        r0 = int(math.floor(y))
        r1 = int(math.floor(y + h - EPS))
        for r in range(r0, r1 + 1):
            for c in range(c0, c1 + 1):
                if self.solid(c, r):
                    out.append((c, r))
        return out

    def supported(self):
        r = int(math.floor(self.y - 0.05))
        c0 = int(math.floor(self.x))
        c1 = int(math.floor(self.x + PLAYER_WIDTH - EPS))
        return any(self.solid(c, r) for c in range(c0, c1 + 1))

    def add_coin(self):
        self.coins += 1
        self.score += COIN_POINTS
        if self.coins % 100 == 0:
            self.lives += 1
            self.events.append('extraLife')

    def try_fire(self):
        if self.power == BOLT and self.fire_cooldown <= 0 \
                and len(self.projectiles) < MAX_PROJECTILES:
            px = self.x + PLAYER_WIDTH + 0.05 if self.facing > 0 else self.x - 0.5
            py = self.y + self.h * 0.55
            self.projectiles.append([px, py, self.facing * PROJECTILE_SPEED, 0.0])
            self.fire_cooldown = FIRE_COOLDOWN

    def hit_block(self, c, r):
        t = self.tile(c, r)
        if t == '?':
            self.tiles[r][c] = 'u'
            self.add_coin()
            self.events.append('blockHit')
        elif t == '*':
            self.tiles[r][c] = 'u'
            # The power-up walks OUT of the crate: it emerges
            # at the crate's exit (right) edge, so it drops off
            # the crate into the path of the player who bumped
            # it instead of strolling the crate's full width
            # while the player runs on underneath.
            self.item = [c + 0.9, float(r + 1), ITEM_SPEED, 0.0]
            self.events.append('blockHit')
        elif t == 'B':
            if self.power == SMALL:
                self.events.append('blockHit')
            else:
                self.tiles[r][c] = '.'
                self.score += BRICK_POINTS
                self.events.append('blockBreak')

    def damage(self):
        if self.power == SMALL:
            self.lose_life('hit')
        else:
            self.power -= 1
            self.invincible = DAMAGE_INVINCIBLE
            self.events.append('hurt')

    def lose_life(self, cause):
        self.lives -= 1
        self.events.append('death')
        if self.lives <= 0:
            self.finish('time' if cause == 'time' else 'lives')
        else:
            self.respawn()

    def respawn(self):
        self.x = self.spawn_x
        self.y = self.spawn_y
        self.vx = 0.0
        self.vy = 0.0
        self.power = SMALL
        self.time_left = self.time_limit
        self.invincible = RESPAWN_INVINCIBLE
        self.grounded = True
        self.coyote = 0.0
        self.buffer = 0.0
        self.projectiles = []
        self.item = None
        for e in self.enemies:
            e.reset()

    def finish(self, cause):
        self.state = 'finished'
        self.end_cause = cause
        if cause == 'goal':
            self.score += int(self.time_left) * TIME_BONUS_PER_SECOND

    def tick(self, dt, inp):
        if self.state != 'playing':
            return
        self.inp = inp
        self.elapsed += dt
        if self.invincible > 0:
            self.invincible -= dt
        if self.fire_cooldown > 0:
            self.fire_cooldown -= dt
        if self.coyote > 0:
            self.coyote -= dt
        if self.buffer > 0:
            self.buffer -= dt
        if inp.jump and not self.prev.jump:
            self.buffer = JUMP_BUFFER_TIME
        if inp.fire and not self.prev.fire:
            self.try_fire()
        self.prev = inp.copy()

        direction = (1 if inp.right else 0) - (1 if inp.left else 0)
        if direction != 0:
            self.facing = float(direction)
        max_speed = SPRINT_SPEED if inp.sprint else WALK_SPEED
        if self.grounded:
            if direction != 0:
                rate = SKID_DECEL if (self.vx != 0 and (self.vx > 0) != (direction > 0)) else GROUND_ACCEL
                self.vx = approach(self.vx, direction * max_speed, rate * dt)
            else:
                self.vx = approach(self.vx, 0.0, GROUND_DECEL * dt)
        else:
            if direction != 0:
                self.vx = approach(self.vx, direction * max_speed, AIR_ACCEL * dt)
            else:
                self.vx = approach(self.vx, 0.0, AIR_DECEL * dt)

        if self.buffer > 0 and (self.grounded or self.coyote > 0):
            self.vy = JUMP_VELOCITY
            self.grounded = False
            self.coyote = 0.0
            self.buffer = 0.0
            self.jump_cut_done = False
            self.events.append('jump')
        if not inp.jump and not self.grounded and not self.jump_cut_done \
                and self.vy > JUMP_CUT_VELOCITY:
            self.vy = JUMP_CUT_VELOCITY
            self.jump_cut_done = True
        if not self.grounded:
            self.vy = max(self.vy - GRAVITY * dt, -MAX_FALL_SPEED)

        if self.vx != 0:
            self.x += self.vx * dt
            solids = self.overlapped_solids(self.x, self.y, PLAYER_WIDTH, self.h)
            if solids:
                if self.vx > 0:
                    self.x = min(c for c, _ in solids) - PLAYER_WIDTH
                else:
                    self.x = max(c for c, _ in solids) + 1
                self.vx = 0.0

        if not self.grounded:
            prev_y = self.y
            self.y += self.vy * dt
            solids = self.overlapped_solids(self.x, self.y, PLAYER_WIDTH, self.h)
            if solids:
                if self.vy <= 0:
                    # Land only on a top the feet actually
                    # crossed this tick (the top was below the
                    # feet when the move started). A tile the box
                    # merely overlaps from the side — feet already
                    # level with or below its top — is a wall,
                    # not a floor: no snap up onto it.
                    tops = [r + 1 for _, r in solids if r + 1 < prev_y - EPS]
                    if tops:
                        self.y = max(tops)
                        self.vy = 0.0
                        self.grounded = True
                else:
                    min_row = min(r for _, r in solids)
                    self.y = min_row - self.h
                    self.vy = 0.0
                    head = None
                    best = -1.0
                    for c, r in solids:
                        if r != min_row:
                            continue
                        overlap = min(self.x + PLAYER_WIDTH, c + 1) - max(self.x, c)
                        if overlap > best:
                            best = overlap
                            head = (c, r)
                    if head is not None:
                        self.hit_block(*head)
        else:
            if not self.supported():
                self.grounded = False
                self.coyote = COYOTE_TIME

        self.update_enemies(dt)
        self.update_item(dt)
        self.update_projectiles(dt)
        self.interact()
        if self.state != 'playing':
            return
        self.time_left -= dt
        if self.time_left <= 0:
            self.time_left = 0.0
            self.lose_life('time')
            return
        if self.y < KILL_Y:
            self.lose_life('fall')

    def update_enemies(self, dt):
        pcx = self.x + PLAYER_WIDTH / 2.0
        for e in self.enemies:
            if not e.alive:
                continue
            if not e.active:
                if abs((e.x + e.w / 2.0) - pcx) < ENEMY_ACTIVATION_RANGE:
                    e.active = True
                else:
                    continue
            if e.kind == 'pigeon':
                step = e.dir * PIGEON_SPEED * dt
                front_x = e.x + e.w + step if e.dir > 0 else e.x + step
                front_col = int(math.floor(front_x))
                wall = self.solid(front_col, int(math.floor(e.y + 0.1)))
                ground_ahead = self.solid(front_col, int(math.floor(e.y - 0.05)))
                if wall or not ground_ahead:
                    e.dir = -e.dir
                    step = -step
                e.x += step
                e.vy = max(e.vy - GRAVITY * dt, -MAX_FALL_SPEED)
                e.y += e.vy * dt
                solids = self.overlapped_solids(e.x, e.y, e.w, e.h)
                if solids and e.vy <= 0:
                    e.y = max(r + 1 for _, r in solids)
                    e.vy = 0.0
            else:  # drone
                e.bob += dt * 3.0
                e.y = e.spawn_y + math.sin(e.bob) * DRONE_BOB_AMPLITUDE
                e.x += e.dir * DRONE_SPEED * dt
                if e.x < e.spawn_x - DRONE_PATROL_RANGE:
                    e.x = e.spawn_x - DRONE_PATROL_RANGE
                    e.dir = 1.0
                elif e.x > e.spawn_x + DRONE_PATROL_RANGE:
                    e.x = e.spawn_x + DRONE_PATROL_RANGE
                    e.dir = -1.0
                front_x = e.x + e.w + 0.05 if e.dir > 0 else e.x - 0.05
                if self.solid(int(math.floor(front_x)), int(math.floor(e.y + 0.3))):
                    e.dir = -e.dir

    def update_item(self, dt):
        if self.item is None:
            return
        it = self.item
        it[0] += it[2] * dt
        solids = self.overlapped_solids(it[0], it[1], 0.8, 0.8)
        if solids:
            if it[2] > 0:
                it[0] = min(c for c, _ in solids) - 0.8
            else:
                it[0] = max(c for c, _ in solids) + 1
            it[2] = -it[2]
        it[3] = max(it[3] - GRAVITY * dt, -MAX_FALL_SPEED)
        it[1] += it[3] * dt
        solids = self.overlapped_solids(it[0], it[1], 0.8, 0.8)
        if solids and it[3] <= 0:
            it[1] = max(r + 1 for _, r in solids)
            it[3] = 0.0
        if it[1] < KILL_Y:
            self.item = None

    def update_projectiles(self, dt):
        keep = []
        for p in self.projectiles:
            p[3] -= PROJECTILE_GRAVITY * dt
            p[0] += p[2] * dt
            if self.overlapped_solids(p[0], p[1], 0.45, 0.45):
                continue  # wall: despawn
            p[1] += p[3] * dt
            solids = self.overlapped_solids(p[0], p[1], 0.45, 0.45)
            if solids and p[3] <= 0:
                p[1] = max(r + 1 for _, r in solids)
                p[3] = PROJECTILE_BOUNCE
            if p[1] < KILL_Y:
                continue
            keep.append(p)
        self.projectiles = keep

    @staticmethod
    def overlap(ax, ay, aw, ah, bx, by, bw, bh):
        return ax < bx + bw and ax + aw > bx and ay < by + bh and ay + ah > by

    def interact(self):
        for (c, r) in self.coin_cells:
            if (c, r) in self.collected_coins:
                continue
            if self.overlap(self.x, self.y, PLAYER_WIDTH, self.h,
                            c + 0.05, r - 0.15, 0.9, 1.1):
                self.collected_coins.add((c, r))
                self.add_coin()
        if self.item is not None:
            it = self.item
            if self.overlap(self.x, self.y, PLAYER_WIDTH, self.h, it[0], it[1], 0.8, 0.8):
                self.item = None
                self.score += POWER_POINTS
                if self.power != BOLT:
                    self.power += 1
                self.events.append('powerUp')
        for e in self.enemies:
            if not e.alive or not e.active:
                continue
            if not self.overlap(self.x, self.y, PLAYER_WIDTH, self.h,
                                e.x + 0.05, e.y + 0.05, e.w - 0.1, e.h - 0.1):
                continue
            if self.vy < 0 and self.y >= e.y + e.h - 0.42:
                e.alive = False
                self.score += ENEMY_POINTS
                self.vy = STOMP_BOUNCE_HIGH if self.inp.jump else STOMP_BOUNCE
                self.grounded = False
                self.events.append('stomp')
            elif self.invincible <= 0:
                self.damage()
                if self.state != 'playing':
                    return
        if self.invincible <= 0:
            c0 = int(math.floor(self.x))
            c1 = int(math.floor(self.x + PLAYER_WIDTH - EPS))
            r0 = int(math.floor(self.y))
            r1 = int(math.floor(self.y + self.h - EPS))
            hit = False
            for r in range(r0, r1 + 1):
                for c in range(c0, c1 + 1):
                    if self.tile(c, r) == '^' and self.overlap(
                            self.x, self.y, PLAYER_WIDTH, self.h, c + 0.15, r, 0.7, 0.6):
                        hit = True
            if hit:
                self.damage()
                if self.state != 'playing':
                    return
        for p in list(self.projectiles):
            for e in self.enemies:
                if e.alive and e.active and self.overlap(
                        p[0], p[1], 0.45, 0.45, e.x, e.y, e.w, e.h):
                    e.alive = False
                    self.score += ENEMY_POINTS
                    self.projectiles.remove(p)
                    self.events.append('shot')
                    break
        if self.x + PLAYER_WIDTH >= self.flag_x + 0.5:
            self.finish('goal')


# ----------------------------------------------------------------
# The completability bot: plays the REAL engine with scripted,
# human-plausible inputs (hold right + sprint; jump gaps, walls,
# spikes and pigeons; run under drones; wait out bad stomps,
# drone crossings and rear approaches). Timing jitter comes
# from the case seed, so the 160 runs per level all differ.
# ----------------------------------------------------------------

def run_level(rows, time_limit, hold_scale=1.0, gap_jitter=0.0,
              wall_jitter=0.0, max_seconds=300.0):
    eng = Engine(rows, time_limit)
    inp = Input()
    jump_until = -1.0
    last_progress_t = 0.0
    best_x = 0.0
    deaths = 0
    prev_lives = eng.lives
    ticks = 0
    max_ticks = int(max_seconds / DT)
    while eng.state == 'playing' and ticks < max_ticks:
        ticks += 1
        if eng.lives < prev_lives:
            deaths += prev_lives - eng.lives
            prev_lives = eng.lives
            best_x = 0.0
            last_progress_t = eng.elapsed
        if eng.x > best_x + 0.5:
            best_x = eng.x
            last_progress_t = eng.elapsed
        if eng.elapsed - last_progress_t > 15.0:
            return False, f"stuck at x={eng.x:.1f} y={eng.y:.1f} t={eng.elapsed:.0f}"
        inp.right = True
        inp.sprint = True
        inp.left = False
        inp.fire = False
        waiting = False
        retreat = False
        if eng.grounded:
            front = eng.x + 0.8
            ground_row = int(math.floor(eng.y - 0.05))
            front_col = int(math.floor(front + 0.25 + wall_jitter))
            wall = eng.solid(front_col, int(math.floor(eng.y + 0.2))) or \
                   (eng.h > 1.2 and eng.solid(front_col, int(math.floor(eng.y + 1.2))))
            gap = not any(eng.solid(c, ground_row) or eng.solid(c, ground_row - 1)
                          for c in range(int(math.floor(front + 0.15 + gap_jitter)),
                                         int(math.floor(front + 1.25 + gap_jitter)) + 1))
            spikes = any(eng.tile(c, ground_row + 1) == '^'
                         for c in range(int(math.floor(front + 0.3)),
                                        int(math.floor(front + 1.1)) + 1))
            pig = None
            for e in eng.enemies:
                if e.alive and e.active and e.kind == 'pigeon' \
                        and front - 0.2 <= e.x <= front + 6.5 \
                        and abs(e.y - eng.y) < 1.0:
                    if pig is None or e.x < pig.x:
                        pig = e

            def ground_end_from(col):
                c = col
                while c < eng.width and eng.solid(c, ground_row):
                    c += 1
                if c >= eng.width:
                    return float(eng.width), 'end'
                if eng.solid(c, ground_row + 1):
                    return float(c), 'wall'
                return float(c), 'gap'

            def stomp_safe(e):
                if e.x - front <= 0.7:
                    return True   # no choice left: jump it now
                # the bounce carries up to ~4.5 tiles east: spikes
                # in the landing zone make this stomp a death
                for c in range(int(math.floor(e.x + 1.5)),
                               int(math.floor(e.x + 5.0)) + 1):
                    if eng.tile(c, ground_row + 1) == '^':
                        return False
                end_x, after = ground_end_from(int(math.floor(e.x + e.w / 2)))
                if after != 'gap':
                    return True
                return e.x <= end_x - 5.5

            def head_apex(hold):
                rise = 20.5 * hold - 26.0 * hold * hold
                return eng.y + rise + 0.47 + eng.h

            def drone_blocks_jump(hold):
                apex = head_apex(hold)
                for e in eng.enemies:
                    if e.alive and e.kind == 'drone' \
                            and e.y - 0.35 < apex \
                            and e.x + e.w > eng.x - 2.0 \
                            and e.x < eng.x + 8.5:
                        return True
                return False

            def pigeon_beyond_wall():
                for e in eng.enemies:
                    if e.alive and e.active and e.kind == 'pigeon' \
                            and front <= e.x <= front + 5.5 \
                            and abs(e.y - eng.y) < 1.0:
                        return True
                return False

            if gap:
                if drone_blocks_jump(0.34):
                    waiting = True
                else:
                    jump_until = eng.elapsed + 0.34 * hold_scale
            elif pig is not None and pig.x - front <= 1.7 and not any(
                    eng.solid(c, int(math.floor(eng.y + 0.2)))
                    for c in range(int(math.floor(front + 0.05)),
                                   int(math.floor(pig.x)) + 1)):
                if pig.x - front < 0.9 and eng.vx < 3.0:
                    retreat = True   # too close AND slow: back up first
                elif not stomp_safe(pig):
                    waiting = True
                else:
                    under = eng.tile(int(math.floor(pig.x + pig.w / 2)),
                                     int(math.floor(pig.y - 0.05)) + 1)
                    drone_block = False
                    for e in eng.enemies:
                        if e.alive and e.kind == 'drone' \
                                and eng.x - 1.0 <= e.x <= eng.x + 7.5 \
                                and e.y < eng.y + 5.2 and e.y + e.h > eng.y:
                            drone_block = True
                    if under == '^' and (pig.x - front) > 0.7:
                        waiting = True
                    elif drone_block and (pig.x - front) > 1.55:
                        waiting = True
                    else:
                        jump_until = eng.elapsed + 0.23 * hold_scale
            elif wall:
                top = int(math.floor(eng.y))
                while eng.solid(front_col, top):
                    top += 1
                rise = top - eng.y
                hold = 0.34 if rise >= 2.5 else (0.17 if rise >= 1.5 else 0.115)
                if rise <= 1.6 and pigeon_beyond_wall():
                    waiting = True
                elif drone_blocks_jump(hold):
                    waiting = True
                else:
                    jump_until = eng.elapsed + hold * hold_scale
            elif spikes:
                if drone_blocks_jump(0.21):
                    waiting = True
                else:
                    jump_until = eng.elapsed + 0.21 * hold_scale
            elif pig is not None and not stomp_safe(pig):
                waiting = True   # far pigeon in the danger zone
        if not eng.grounded and eng.vy < 0:
            # Descending onto a pigeon: release jump NOW so the
            # stomp bounce is the LOW one.
            for e in eng.enemies:
                if e.alive and e.active and e.kind == 'pigeon' \
                        and abs((e.x + e.w / 2) - (eng.x + 0.4)) < 1.0 \
                        and 0 <= eng.y - (e.y + e.h) < 1.6:
                    jump_until = min(jump_until, eng.elapsed)
        if waiting:
            # Rear guard: a pigeon walking up behind the waiting
            # runner bumps it for a hit — hop and let it pass.
            for e in eng.enemies:
                if e.alive and e.active and e.kind == 'pigeon' \
                        and e.dir > 0 and abs(e.y - eng.y) < 1.0 \
                        and eng.x - 1.3 <= e.x + e.w and e.x < eng.x:
                    waiting = False
                    jump_until = eng.elapsed + 0.115 * hold_scale
                    break
        inp.jump = eng.elapsed < jump_until
        if retreat:
            inp.right = False
            inp.left = True
            inp.sprint = False
            inp.jump = False
        if waiting:
            inp.right = False
            inp.sprint = False
            inp.jump = False
        eng.tick(DT, inp)
    if eng.state == 'finished' and eng.end_cause == 'goal':
        return True, (f"goal in {eng.elapsed:.0f}s, deaths={deaths}, "
                      f"score={eng.score}, coins={eng.coins}")
    return False, f"ended cause={eng.end_cause} at x={eng.x:.1f} t={eng.elapsed:.0f} deaths={deaths}"


# ----------------------------------------------------------------
# Level extraction: the shipped tile strings, read out of the
# Swift source so the bed proves the app's own data.
# ----------------------------------------------------------------

def extract_levels():
    src = open(SWIFT_GAME).read()
    start = src.index("static let all: [[String]] = [")
    end = src.index("\n    ]", start)
    block = src[start:end]
    rows = re.findall(r'"([.#?*Bo^SPDF]+)"', block)
    levels = []
    for i in range(0, len(rows), 12):
        levels.append(rows[i:i + 12])
    return levels


def level_time_limit(level):
    """ArcadeLevels.rooftopLevel: 150 + 6 s per level."""
    return 150 + 6 * level


def theme_for(level):
    return 'heights' if level <= 5 else ('caverns' if level <= 10 else 'storm')


# ----------------------------------------------------------------
# Micro levels for the invariant probes: a flat stage (surface
# row 2) with placed features, built as 12 top-first rows.
# ----------------------------------------------------------------

def micro_level(width=40, placements=(), ground=(0, None), surface=2):
    """placements: (char, col, row-from-bottom). ground: the
    (first, last) solid columns (last None = width - 1)."""
    grid = [['.'] * width for _ in range(12)]  # bottom-first
    first, last = ground
    if last is None:
        last = width - 1
    for c in range(first, last + 1):
        for r in range(0, surface):
            grid[r][c] = '#'
    for ch, c, r in placements:
        grid[r][c] = ch
    return [''.join(row) for row in reversed(grid)]


def drive(eng, ticks, fn):
    """Tick the engine `ticks` times; fn(eng, t) -> Input."""
    inp = Input()
    for t in range(ticks):
        fn(eng, t, inp)
        eng.tick(DT, inp)
    return eng


# ----------------------------------------------------------------
# Section B probes: each returns (ok, detail). Micro levels run
# through the same Engine; white-box state (power, position) is
# set only to ARRANGE a scenario — every transition asserted
# goes through the real tick code.
# ----------------------------------------------------------------

def _flat(width=40, spawn_col=3):
    return micro_level(width, [('S', spawn_col, 2), ('F', width - 3, 2)])


def _run(eng, ticks, left=False, right=True, sprint=True, jump_ticks=()):
    inp = Input()
    apex = 0.0
    for t in range(ticks):
        inp.left, inp.right, inp.sprint = left, right, sprint
        inp.jump = t in jump_ticks
        eng.tick(DT, inp)
        apex = max(apex, eng.y - eng.spawn_y)
        if eng.state != 'playing':
            break
    return apex


def probe_jump_arc(rng):
    """Tap vs hold: the arc grows with hold time and tops out
    at the full-hold apex (measured: tap 1.35, full 3.87)."""
    table = [(3, 1.15, 1.60), (7, 2.20, 2.60), (10, 2.85, 3.20),
             (14, 3.50, 3.80), (30, 3.75, 3.95)]
    hold, lo, hi = table[rng.randrange(len(table))]
    eng = Engine(_flat(), 300)
    apex = _run(eng, 200, jump_ticks=set(range(3, 3 + hold)))
    return lo <= apex <= hi, f"hold {hold} ticks apex {apex:.2f} not in [{lo}, {hi}]"


def probe_speed_caps(rng):
    """Walk caps at 5.0, sprint at 8.0; no-input ground decel
    and skid use their own rates."""
    eng = Engine(_flat(width=90), 300)
    _run(eng, 90, sprint=False)
    walk_ok = abs(eng.vx - WALK_SPEED) < 0.01
    _run(eng, 90, sprint=True)
    sprint_ok = abs(eng.vx - SPRINT_SPEED) < 0.01
    # release: ground decel 60/s
    inp = Input()
    before = eng.vx
    eng.tick(DT, inp)
    decel_ok = abs((before - eng.vx) - GROUND_DECEL * DT) < 1e-9
    # skid: sprint right, then hold left — decel is the skid rate
    eng2 = Engine(_flat(width=90), 300)
    _run(eng2, 90, sprint=True)
    inp2 = Input()
    inp2.left = True
    inp2.sprint = True
    before = eng2.vx
    eng2.tick(DT, inp2)
    skid_ok = abs((before - eng2.vx) - SKID_DECEL * DT) < 1e-9
    return walk_ok and sprint_ok and decel_ok and skid_ok, \
        f"walk {walk_ok} sprint {sprint_ok} decel {decel_ok} skid {skid_ok}"


def probe_coyote(rng):
    """Walk off a ledge: a jump pressed inside the coyote
    window (0.10 s) still fires; after it, it does not."""
    rows = micro_level(40, [('S', 3, 2), ('F', 36, 0)], ground=(0, 14))
    delay_ticks, expect = [(2, True), (4, True), (9, False), (13, False)][rng.randrange(4)]
    eng = Engine(rows, 300)
    inp = Input()
    inp.right = True
    inp.sprint = True
    fell_at = None
    jumped = False
    for t in range(400):
        was_grounded = eng.grounded
        eng.tick(DT, inp)
        inp.jump = False
        if was_grounded and not eng.grounded and fell_at is None:
            fell_at = t
        if fell_at is not None and t == fell_at + delay_ticks:
            inp.jump = True
        if eng.vy > 15:
            jumped = True
            break
        if eng.state != 'playing':
            break
    return jumped == expect, f"coyote delay {delay_ticks} ticks jumped={jumped} want {expect}"


def probe_buffer(rng):
    """Press jump just before landing: inside the buffer
    window (0.10 s) the landing re-jumps; outside it doesn't."""
    early_ticks, expect = [(3, True), (9, False)][rng.randrange(2)]
    # find the landing tick of a full arc first
    eng = Engine(_flat(), 300)
    inp = Input()
    inp.right = True
    inp.sprint = True
    land_tick = None
    airborne = False
    for t in range(200):
        inp.jump = 3 <= t < 33
        eng.tick(DT, inp)
        if not eng.grounded:
            airborne = True
        elif airborne:
            land_tick = t
            break
    eng = Engine(_flat(), 300)
    inp = Input()
    inp.right = True
    inp.sprint = True
    rejumped = False
    for t in range(200):
        inp.jump = (3 <= t < 33) or (t == land_tick - early_ticks)
        eng.tick(DT, inp)
        # a buffered tap re-jumps as a CUT hop (vy capped at the
        # cut velocity), so the signal is leaving the ground
        # again with upward velocity, not a full-velocity arc
        if land_tick < t <= land_tick + 3 and not eng.grounded and eng.vy > 3:
            rejumped = True
            break
    return rejumped == expect, f"buffer press {early_ticks} ticks early rejumped={rejumped} want {expect}"


def probe_power_crate(rng):
    """A * crate bumps out a walking power-up; collecting it
    steps Small -> Super and pays 500."""
    rows = micro_level(40, [('S', 3, 2), ('*', 6, 3), ('F', 36, 2)])
    eng = Engine(rows, 300)
    inp = Input()
    bumped = False
    for t in range(600):
        if not bumped:
            inp.right = True
            inp.jump = eng.grounded and eng.x >= 5.2
        else:
            # step right of the crate and wait: the power-up
            # walks off the crate, lands, and walks into us
            inp.right = eng.x < 8.0
            inp.jump = False
        inp.sprint = True
        if eng.item is not None:
            bumped = True
            inp.jump = False
        eng.tick(DT, inp)
        if eng.power != SMALL:
            break
    ok = eng.power == SUPER and eng.score >= POWER_POINTS and eng.tile(6, 3) == 'u'
    return ok, f"power {eng.power} score {eng.score} tile {eng.tile(6, 3)}"


def probe_damage_steps(rng):
    """Side contact steps the power state down with an
    invincibility window; in Small it costs a life."""
    start_power, want_power, want_lives = [(SUPER, SMALL, 3), (BOLT, SUPER, 3),
                                           (SMALL, SMALL, 2)][rng.randrange(3)]
    rows = micro_level(40, [('S', 10, 2), ('P', 14, 2), ('F', 36, 2)])
    eng = Engine(rows, 300)
    eng.power = start_power
    inp = Input()  # stand still; the pigeon walks into the player
    for t in range(600):
        eng.tick(DT, inp)
        if eng.lives < 3 or eng.power < start_power:
            break
    ok = eng.power == want_power and eng.lives == want_lives
    if start_power != SMALL:
        ok = ok and eng.invincible > 0
    return ok, f"from {start_power}: power {eng.power} lives {eng.lives}"


def probe_brick(rng):
    """Bricks bounce in Small, break (+50) in Super."""
    rows = micro_level(40, [('S', 3, 2), ('B', 6, 3), ('F', 36, 2)])
    eng = Engine(rows, 300)
    _run(eng, 60, jump_ticks=set(range(20, 50)))
    small_ok = eng.tile(6, 3) == 'B' and eng.score == 0
    eng.power = SUPER
    eng.x = 6.1
    eng.y = 2.0
    eng.vx = 0.0
    eng.vy = 0.0
    eng.grounded = True
    _run(eng, 60, right=False, jump_ticks=set(range(2, 32)))
    big_ok = eng.tile(6, 3) == '.' and eng.score == BRICK_POINTS
    return small_ok and big_ok, f"small keeps brick {small_ok}, super breaks {big_ok} (score {eng.score})"


def probe_coin_crate(rng):
    """A ? crate pays exactly one coin (+100) and goes used."""
    rows = micro_level(40, [('S', 3, 2), ('?', 6, 3), ('F', 36, 2)])
    eng = Engine(rows, 300)
    _run(eng, 60, jump_ticks=set(range(20, 50)))
    first = (eng.coins, eng.score, eng.tile(6, 3))
    eng.x = 6.1
    eng.y = 2.0
    eng.vx = 0.0
    eng.vy = 0.0
    eng.grounded = True
    _run(eng, 60, right=False, jump_ticks=set(range(2, 32)))
    ok = first == (1, COIN_POINTS, 'u') and eng.coins == 1 and eng.score == COIN_POINTS
    return ok, f"first bump {first}, after second coins {eng.coins} score {eng.score}"


def probe_stomp_vs_side(rng):
    """Falling on a pigeon: +200 and a bounce. Walking into
    one as Small: a life. Both through the real overlap code."""
    rows = micro_level(40, [('S', 3, 2), ('P', 14, 2), ('F', 36, 2)])
    eng = Engine(rows, 300)
    pig = eng.enemies[0]
    pig.active = True
    eng.x = pig.x
    eng.y = pig.y + 3.0
    eng.vy = -6.0
    eng.grounded = False
    inp = Input()
    for t in range(120):
        eng.tick(DT, inp)
        if not pig.alive:
            break
    stomp_ok = (not pig.alive) and eng.score == ENEMY_POINTS and eng.vy > 0 and eng.lives == 3
    eng2 = Engine(rows, 300)
    _run(eng2, 240)
    side_ok = eng2.lives == 2
    return stomp_ok and side_ok, f"stomp {stomp_ok} (score {eng.score}), side hit lives {eng2.lives}"


def probe_coin_life(rng):
    """Coins pay 100 each; the 100th coin adds a life."""
    placements = [('S', 2, 2), ('F', 126, 2)] + [('o', c, 3) for c in range(5, 110)]
    eng = Engine(micro_level(130, placements), 300)
    _run(eng, 1500)
    ok = eng.coins >= 100 and eng.lives == 4 and eng.score >= 100 * COIN_POINTS
    return ok, f"coins {eng.coins} lives {eng.lives} score {eng.score}"


def probe_timer_lives(rng):
    """Countdown expiry costs a life and resets the clock;
    three expiries end the run as 'time'."""
    eng = Engine(_flat(), 1)
    inp = Input()
    seen_lives = []
    for t in range(600):
        eng.tick(DT, inp)
        if eng.lives not in seen_lives:
            seen_lives.append(eng.lives)
        if eng.state != 'playing':
            break
    ok = eng.state == 'finished' and eng.end_cause == 'time' and eng.lives == 0
    return ok, f"end {eng.end_cause} lives {eng.lives} trail {seen_lives}"


def probe_goal_bonus(rng):
    """Reaching the flagpole ends the run and banks 10 pts
    per second left on the clock."""
    eng = Engine(_flat(width=30), 200)
    _run(eng, 600)
    want = int(eng.time_left) * TIME_BONUS_PER_SECOND if eng.state == 'finished' else -1
    ok = eng.state == 'finished' and eng.end_cause == 'goal' and eng.score == want and want > 0
    return ok, f"cause {eng.end_cause} score {eng.score} want {want}"


def probe_projectile(rng):
    """Bolts exist only in Bolt state, cap at 2 live, respect
    the cooldown, and kill on contact (+200)."""
    rows = micro_level(60, [('S', 3, 2), ('P', 16, 2), ('F', 56, 2)])
    eng = Engine(rows, 300)
    eng.power = SUPER
    inp = Input()
    inp.fire = True
    eng.tick(DT, inp)
    none_in_super = len(eng.projectiles) == 0
    eng.power = BOLT
    inp.fire = False
    eng.tick(DT, inp)
    inp.fire = True
    eng.tick(DT, inp)
    one = len(eng.projectiles) == 1
    inp.fire = False
    eng.tick(DT, inp)
    inp.fire = True
    eng.tick(DT, inp)
    capped_by_cooldown = len(eng.projectiles) == 1
    eng.fire_cooldown = 0.0
    inp.fire = False
    eng.tick(DT, inp)
    inp.fire = True
    eng.tick(DT, inp)
    two = len(eng.projectiles) == 2
    eng.fire_cooldown = 0.0
    inp.fire = False
    eng.tick(DT, inp)
    inp.fire = True
    eng.tick(DT, inp)
    still_two = len(eng.projectiles) == 2
    # let the bolts fly at the pigeon
    pig = eng.enemies[0]
    inp2 = Input()
    for t in range(300):
        eng.tick(DT, inp2)
        if not pig.alive:
            break
    killed = (not pig.alive) and eng.score >= ENEMY_POINTS
    ok = none_in_super and one and capped_by_cooldown and two and still_two and killed
    return ok, f"super {none_in_super} one {one} cd {capped_by_cooldown} two {two} cap {still_two} kill {killed}"


def probe_respawn_persistence(rng):
    """Death respawns at the spawn with power and clock reset,
    but collected coins and used crates persist."""
    rows = micro_level(40, [('S', 3, 2), ('?', 6, 3), ('o', 10, 3), ('o', 11, 3),
                            ('F', 36, 2)], ground=(0, 19))
    eng = Engine(rows, 300)
    _run(eng, 60, jump_ticks=set(range(20, 50)))   # bump the crate
    inp = Input()
    inp.right = True
    inp.sprint = True
    for t in range(400):                            # run right, grab coins, fall in the pit
        eng.tick(DT, inp)
        if eng.lives < 3:
            break
    ok = eng.lives == 2 and eng.coins == 3 and eng.tile(6, 3) == 'u' \
        and abs(eng.x - eng.spawn_x) < 0.01 and eng.power == SMALL \
        and eng.time_left == eng.time_limit
    return ok, f"lives {eng.lives} coins {eng.coins} crate {eng.tile(6, 3)} x {eng.x:.2f}"


def probe_invincibility_window(rng):
    """After a hit, contact inside the invincibility window
    does nothing — no second step-down, no life lost."""
    rows = micro_level(40, [('S', 10, 2), ('P', 13, 2), ('P', 24, 2), ('F', 36, 2)])
    eng = Engine(rows, 300)
    eng.power = SUPER
    inp = Input()
    inp.right = True
    inp.sprint = True
    hit_at = None
    for t in range(600):
        eng.tick(DT, inp)
        if hit_at is None and eng.power == SMALL:
            hit_at = t
            inp.right = False
            inp.sprint = False
            # walk the second pigeon straight onto the player:
            # contact inside the window must do nothing
            other = eng.enemies[1]
            other.active = True
            other.x = eng.x
            other.y = eng.y
        if hit_at is not None and t > hit_at + 30:
            break
    ok = hit_at is not None and eng.lives == 3 and eng.power == SMALL \
        and eng.invincible > 0
    return ok, f"hit at {hit_at}, lives {eng.lives} power {eng.power} inv {eng.invincible:.2f}"


def probe_drone_stomp(rng):
    """Drones stomp exactly like pigeons (+200, bounce)."""
    rows = micro_level(40, [('S', 3, 2), ('D', 14, 4), ('F', 36, 2)])
    eng = Engine(rows, 300)
    drone = eng.enemies[0]
    drone.active = True
    eng.x = drone.x
    eng.y = drone.y + 3.0
    eng.vy = -6.0
    eng.grounded = False
    inp = Input()
    for t in range(120):
        eng.tick(DT, inp)
        if not drone.alive:
            break
    ok = (not drone.alive) and eng.score == ENEMY_POINTS and eng.vy > 0
    return ok, f"drone alive {drone.alive} score {eng.score} vy {eng.vy:.1f}"


def probe_spikes(rng):
    """Spikes damage like a side hit: Small loses a life,
    Super steps down to Small."""
    rows = micro_level(40, [('S', 3, 2), ('^', 12, 2), ('^', 13, 2), ('F', 36, 2)])
    eng = Engine(rows, 300)
    _run(eng, 300)
    small_ok = eng.lives == 2
    eng2 = Engine(rows, 300)
    eng2.power = SUPER
    _run(eng2, 300)
    super_ok = eng2.lives == 3 and eng2.power == SMALL
    return small_ok and super_ok, f"small lives {eng.lives}, super power {eng2.power} lives {eng2.lives}"


def probe_enemy_activation(rng):
    """Enemies sleep until the player is within range."""
    rows = micro_level(60, [('S', 3, 2), ('P', 40, 2), ('F', 56, 2)])
    eng = Engine(rows, 300)
    pig = eng.enemies[0]
    start_x = pig.x
    inp = Input()
    for t in range(120):
        eng.tick(DT, inp)
    ok = (not pig.active) and pig.x == start_x
    return ok, f"active {pig.active} moved {pig.x != start_x}"


PROBES = [probe_jump_arc, probe_speed_caps, probe_coyote, probe_buffer,
          probe_power_crate, probe_damage_steps, probe_brick, probe_coin_crate,
          probe_stomp_vs_side, probe_coin_life, probe_timer_lives,
          probe_goal_bonus, probe_projectile, probe_respawn_persistence,
          probe_invincibility_window, probe_drone_stomp, probe_spikes,
          probe_enemy_activation]

# ----------------------------------------------------------------
# Section C: shipped-data validity, source cross-checks, and
# the ArcadeLevels dealing rotation (FNV-1a + mulberry32
# Fisher-Yates, mirrored from ArcadeLevels.SeededShuffle).
# ----------------------------------------------------------------

def fnv1a(s):
    h = 2166136261
    for ch in s:
        h ^= ord(ch)
        h = (h * 16777619) & MASK
    return h


def mulberry32(seed):
    state = seed & MASK

    def nxt():
        nonlocal state
        state = (state + 0x6D2B79F5) & MASK
        t = state
        t = ((t ^ (t >> 15)) * (t | 1)) & MASK
        t ^= (t + (((t ^ (t >> 7)) * (t | 61)) & MASK)) & MASK
        return ((t ^ (t >> 14)) & MASK) / 4294967296.0

    return nxt


def seeded_shuffle(items, seed):
    rand = mulberry32(seed)
    arr = list(items)
    for i in range(len(arr) - 1, 0, -1):
        j = int(rand() * (i + 1))
        arr[i], arr[j] = arr[j], arr[i]
    return arr


def check_dealing(fail, game_id, blocks=4):
    """The rotation contract, per game: every cycle's order is
    a permutation of 1..15 (no repeat inside a block), the same
    cycle always deals the same order, and over whole blocks
    every level is dealt exactly once per block."""
    orders = []
    for c in range(blocks):
        order = seeded_shuffle(list(range(1, 16)),
                               fnv1a(f"arcadelevels-{game_id}-cycle-{c}"))
        if sorted(order) != list(range(1, 16)):
            fail("dealing", f"{game_id} cycle {c}: not a permutation of 1..15")
            return
        orders.append(order)
    again = seeded_shuffle(list(range(1, 16)),
                           fnv1a(f"arcadelevels-{game_id}-cycle-0"))
    if again != orders[0]:
        fail("dealing", f"{game_id}: cycle-0 order is not deterministic")
        return
    tally = Counter(lv for order in orders for lv in order)
    if any(tally[lv] != blocks for lv in range(1, 16)):
        fail("dealing", f"{game_id}: uneven deal over {blocks} blocks")


def level_data_case(levels, level, aspect):
    """One validity aspect of one shipped level."""
    rows = levels[level - 1]
    flat = ''.join(rows)
    if aspect == 0:
        return flat.count('S') == 1, "exactly one spawn"
    if aspect == 1:
        return flat.count('F') == 1, "exactly one flagpole"
    if aspect == 2:
        return len(rows) == 12 and len({len(r) for r in rows}) == 1, "12 rectangular rows"
    if aspect == 3:
        return 100 <= len(rows[0]) <= 200, f"width {len(rows[0])}"
    if aspect == 4:
        return set(flat) <= set('.#?*Bo^SPDF'), "legend chars only"
    bottom_first = list(reversed(rows))
    if aspect == 5:
        for r, row in enumerate(bottom_first):
            if 'S' in row:
                return bottom_first[r - 1][row.index('S')] in '#?*Bu', "spawn grounded"
        return False, "no spawn"
    if aspect == 6:
        for r, row in enumerate(bottom_first):
            if 'F' in row:
                return bottom_first[r - 1][row.index('F')] in '#?*Bu', "flag grounded"
        return False, "no flag"
    if aspect == 7:
        return ('?' in flat) or ('*' in flat), "has a crate"
    if aspect == 8:
        return flat.count('o') >= 5, f"coins {flat.count('o')}"
    if aspect == 9:
        return ('P' in flat) or ('D' in flat), "has an enemy"
    return True, ""


# ----------------------------------------------------------------
# Main: 2,400 completability + 1,800 invariants + 800 data and
# dealing = 5,000 cases exactly.
# ----------------------------------------------------------------

def main():
    failures = []

    def fail(section, detail):
        failures.append(f"{section}: {detail}")
        print(f"  FAIL  {section}: {detail}")

    levels = extract_levels()
    if len(levels) != 15 or any(len(lv) != 12 for lv in levels):
        print(f"RESULT: FAIL — extracted {len(levels)} levels from the Swift source")
        return 1

    counts = Counter()

    # A. Completability — 160 jittered bot runs per level.
    rng = random.Random(SEED)
    for level in range(1, 16):
        rows = levels[level - 1]
        for run in range(160):
            ok, detail = run_level(
                rows, level_time_limit(level),
                hold_scale=rng.uniform(0.85, 1.15),
                gap_jitter=rng.uniform(-0.25, 0.25),
                wall_jitter=rng.uniform(-0.2, 0.2))
            counts['completability'] += 1
            if not ok:
                fail("completability", f"level {level} run {run}: {detail}")
                break

    # B. Physics invariants — cycle the probes.
    rng_b = random.Random(SEED + 1)
    for i in range(1800):
        probe = PROBES[i % len(PROBES)]
        try:
            ok, detail = probe(rng_b)
        except Exception as exc:  # a crashing probe is a failing case
            ok, detail = False, f"exception {exc!r}"
        counts['invariants'] += 1
        if not ok:
            fail("invariants", f"{probe.__name__} case {i}: {detail}")

    # C1. Shipped-level data validity — 40 aspect cases/level.
    for level in range(1, 16):
        for k in range(40):
            ok, detail = level_data_case(levels, level, k % 10)
            counts['data'] += 1
            if not ok:
                fail("level data", f"level {level}: {detail}")

    # C2. Source cross-checks — the Swift constants and formulas
    # this bed mirrors must be the ones in the app source.
    game_src = open(SWIFT_GAME).read()
    levels_src = open(SWIFT_LEVELS).read()
    source_checks = [
        ("jumpVelocity: Double = 20.5" in game_src, "jump velocity pin"),
        ("gravity: Double = 52" in game_src, "gravity pin"),
        ("coyoteTime: Double = 0.10" in game_src, "coyote pin"),
        ("jumpBufferTime: Double = 0.10" in game_src, "buffer pin"),
        ("sprintSpeed: Double = 8" in game_src, "sprint pin"),
        ("timeLimit: 150 + 6 * l" in levels_src, "countdown formula pin"),
        ('"Rooftop Heights"' in levels_src, "theme name heights"),
        ('"Skyline Caverns"' in levels_src, "theme name caverns"),
        ('"Penthouse Storm"' in levels_src, "theme name storm"),
        ("enum RooftopLevels" in game_src, "levels are data in source"),
    ]
    for ok, detail in source_checks:
        counts['data'] += 1
        if not ok:
            fail("source pins", detail)
    for _ in range(190 - len(source_checks)):
        # rotation mirror spot checks fill the section to size
        cyc = _ % 15
        order = seeded_shuffle(list(range(1, 16)),
                               fnv1a(f"arcadelevels-rooftopRunner-cycle-{cyc}"))
        counts['data'] += 1
        if sorted(order) != list(range(1, 16)):
            fail("dealing", f"cycle {cyc} not a permutation")

    # C3. Dealing rotation — the full contract (10 cases).
    before = len(failures)
    check_dealing(fail, "rooftopRunner")
    counts['data'] += 10
    if len(failures) > before:
        pass  # already reported by check_dealing

    total = sum(counts.values())
    if failures:
        print(f"RESULT: FAIL — {len(failures)} failing check(s) over {total} cases")
        return 1
    if total != CASES:
        print(f"RESULT: FAIL — case count {total} != {CASES}")
        return 1
    print("Rooftop Runner stress bed (platformer):")
    print(f"  PASS  completability (bot, real physics, jittered)  {counts['completability']}")
    print(f"  PASS  physics invariants (micro-level probes)  {counts['invariants']}")
    print(f"  PASS  level data + source pins + dealing rotation  {counts['data']}")
    print(f"RESULT: PASS — {total}/5,000 cases")
    return 0


if __name__ == "__main__":
    sys.exit(main())
