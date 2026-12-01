"""Synthesize footsteps on each kind of ground (assets/sounds/steps/<surface>_<take>.wav, 44.1 kHz mono,
16-bit). Plain Python, no packages:

    python3 tools/make_step_sounds.py

One file is one foot coming down: the heel strikes, then the sole rolls onto the ball of the foot about 80 ms
later. Each surface answers that differently:

    concrete  a sharp tick of the heel, a short thud, a little grit under the sole
    asphalt   duller than concrete, with more grit and a soft scuff
    wood      a knock and the hollow ring of deck boards over a void
    metal     a clank and a long inharmonic ring, with a rattle
    grass     no tick: a soft thud, blades brushing and snapping
    dirt      a dull thud and crumbs of soil
    gravel    a crunch of hundreds of tiny stones knocking together
    sand      a muffled thud and a dry slide of grains
    snow      a compressed, squeaky crunch
    water     ankle-deep: a splash, spray and a few bubbles
    wade      shin-deep or more: a heavier slosh of the leg pushing through
    wet       laid over the hard surfaces after rain: a thin splash from the film of water

Every surface gets TAKES different takes so steps never repeat exactly (scripts/footsteps.gd also varies the
pitch and level of each one).

The shoes are soft rubber soles: the heel's tick is lower and quieter (SOLE_PITCH, SOLE_TICK), there is less
grit (GRIT), every step swells in over a few milliseconds instead of starting with a click (ATTACK) and the top
is rolled off (SOFT_HZ), so the steps sit quietly under the street instead of clicking over it.
"""
import math, os, random, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from make_gun_sounds import RATE, bandpass, lowpass, normalise, save   # the same filters and file format

OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "assets", "sounds", "steps")
TAKES = 4
TOE = 0.082           # seconds from the heel strike to the ball of the foot
SOLE_PITCH = 0.7      # the heel's tick, lower than a hard leather heel...
SOLE_TICK = 0.5       # ...and quieter
GRIT = 0.6            # how much of the grit, crumbs and blades under the sole is heard
ATTACK = 0.004        # s each step takes to swell in: no click at the start
SOFT_HZ = 3500        # the top is rolled off above this (two gentle low-pass stages)


def thud(out, at, hz, decay, gain):
    """the weight of the body arriving: a low tone that drops a little in pitch"""
    start = int(at * RATE)
    phase = 0.0
    for k in range(min(len(out) - start, int(decay * 8 * RATE))):
        t = k / RATE
        phase += 2 * math.pi * hz * (1 + 0.6 * math.exp(-t / 0.01)) / RATE
        out[start + k] += math.sin(phase) * gain * (1 - math.exp(-t / 0.0015)) * math.exp(-t / decay)


def tick(out, at, hz, q, decay, gain, rnd):
    """the hard edge of the sole meeting the ground: a short band of noise"""
    start = int(at * RATE)
    m = min(len(out) - start, int(decay * 10 * RATE))
    if m <= 0:
        return
    burst = bandpass([rnd.uniform(-1, 1) * (1 - math.exp(-k / RATE / 0.0015)) * math.exp(-k / RATE / decay)
                      for k in range(m)], hz * SOLE_PITCH, q)
    for k in range(m):
        out[start + k] += burst[k] * gain * SOLE_TICK * 4.0


def grains(out, at, length, rate, lo, hi, decay, gain, rnd, shape=lambda x: 1.0 - x):
    """many tiny impacts (stones, crumbs, blades, ice crystals), `rate` per second, each a ringing click
    somewhere between lo and hi Hz; shape(0..1) sets how their loudness runs over the length"""
    start = int(at * RATE)
    n = int(rate * length)
    ring = int(decay * 8 * RATE)
    for _ in range(n):
        x = rnd.random()
        t0 = start + int(x * length * RATE)
        hz = math.exp(rnd.uniform(math.log(lo), math.log(hi)))
        g = gain * GRIT * shape(x) * rnd.uniform(0.3, 1.0)
        w = 2 * math.pi * hz / RATE
        for k in range(min(ring, len(out) - t0)):
            out[t0 + k] += math.sin(w * k) * g * math.exp(-k / RATE / decay)


def swish(out, at, length, hz, q, gain, rnd, attack=0.25):
    """filtered noise that swells and fades: brushing, sliding, sloshing"""
    start = int(at * RATE)
    m = min(len(out) - start, int(length * RATE))
    if m <= 0:
        return
    band = bandpass([rnd.uniform(-1, 1) for _ in range(m)], hz, q)
    for k in range(m):
        x = k / m
        env = (x / attack) if x < attack else (1 - (x - attack) / (1 - attack)) ** 2
        out[start + k] += band[k] * env * gain * 3.0


def modes(out, at, partials, gain):
    """a struck body ringing: (Hz, decay s, level) for each mode, each a little detuned per take"""
    start = int(at * RATE)
    longest = max(d for _, d, _ in partials)
    for k in range(min(len(out) - start, int(longest * 7 * RATE))):
        t = k / RATE
        v = 0.0
        for hz, d, a in partials:
            v += a * math.sin(2 * math.pi * hz * t) * math.exp(-t / d)
        out[start + k] += v * gain * (1 - math.exp(-t / 0.0007))


def bubbles(out, at, length, count, gain, rnd):
    """air pulled under: small sine chirps rising in pitch as each bubble closes"""
    for _ in range(count):
        t0 = int((at + rnd.random() * length) * RATE)
        f0 = rnd.uniform(450, 1700)
        d = rnd.uniform(0.012, 0.035)
        phase = 0.0
        g = gain * rnd.uniform(0.4, 1.0)
        for k in range(min(int(d * 7 * RATE), len(out) - t0)):
            t = k / RATE
            phase += 2 * math.pi * f0 * (1 + 7.0 * t) / RATE
            out[t0 + k] += math.sin(phase) * g * math.exp(-t / d)


def highpass(x, hz):
    low = lowpass(x, hz)
    return [a - b for a, b in zip(x, low)]


def concrete(out, rnd, foot):
    tick(out, 0.0, 2600 * foot, 1.3, 0.006, 1.0, rnd)
    thud(out, 0.0, 110 * foot, 0.022, 0.5)
    tick(out, TOE, 3300 * foot, 1.5, 0.004, 0.55, rnd)
    grains(out, 0.004, 0.09, 140, 3500, 8000, 0.0012, 0.05, rnd)


def asphalt(out, rnd, foot):
    tick(out, 0.0, 1700 * foot, 1.0, 0.008, 0.8, rnd)
    thud(out, 0.0, 100 * foot, 0.026, 0.55)
    tick(out, TOE, 2100 * foot, 1.0, 0.006, 0.42, rnd)
    grains(out, 0.003, 0.12, 320, 2200, 6500, 0.0012, 0.07, rnd)
    swish(out, TOE - 0.01, 0.07, 2600, 0.8, 0.08, rnd)


def wood(out, rnd, foot):
    tick(out, 0.0, 1900 * foot, 1.2, 0.005, 0.7, rnd)
    thud(out, 0.0, 95 * foot, 0.03, 0.7)
    deck = [(170 * foot * rnd.uniform(0.95, 1.05), 0.085, 1.0), (395 * foot * rnd.uniform(0.95, 1.05), 0.06, 0.55),
            (770 * foot, 0.035, 0.35), (1320 * foot, 0.022, 0.2)]
    modes(out, 0.0, deck, 0.42)
    tick(out, TOE, 2300 * foot, 1.2, 0.004, 0.4, rnd)
    modes(out, TOE, [(hz * 1.04, d * 0.8, a) for hz, d, a in deck], 0.18)


def metal(out, rnd, foot):
    tick(out, 0.0, 3200 * foot, 1.5, 0.004, 0.7, rnd)
    thud(out, 0.0, 120 * foot, 0.02, 0.45)
    plate = [(430 * foot * rnd.uniform(0.97, 1.03), 0.24, 1.0), (1110 * foot, 0.17, 0.6),
             (1985 * foot * rnd.uniform(0.98, 1.02), 0.11, 0.4), (3150 * foot, 0.07, 0.25)]
    modes(out, 0.0, plate, 0.3)
    grains(out, 0.01, 0.06, 320, 2000, 5000, 0.002, 0.06, rnd)       # the grating rattling in its frame
    tick(out, TOE, 3600 * foot, 1.5, 0.003, 0.4, rnd)
    modes(out, TOE, plate, 0.13)


def grass(out, rnd, foot):
    thud(out, 0.0, 85 * foot, 0.03, 0.4)
    swish(out, 0.0, 0.17, 4800 * foot, 0.7, 0.32, rnd, attack=0.15)
    grains(out, 0.0, 0.14, 420, 3500, 9000, 0.0012, 0.09, rnd)
    swish(out, TOE, 0.12, 5500 * foot, 0.7, 0.2, rnd, attack=0.2)


def dirt(out, rnd, foot):
    thud(out, 0.0, 80 * foot, 0.04, 0.75)
    tick(out, 0.0, 900 * foot, 0.8, 0.01, 0.5, rnd)
    grains(out, 0.005, 0.11, 160, 900, 3200, 0.002, 0.13, rnd)
    tick(out, TOE, 1100 * foot, 0.8, 0.008, 0.3, rnd)
    grains(out, TOE, 0.07, 120, 1200, 3500, 0.0015, 0.08, rnd)


def gravel(out, rnd, foot):
    thud(out, 0.0, 90 * foot, 0.03, 0.5)
    grains(out, 0.0, 0.19, 1500, 1400, 6000, 0.0018, 0.2, rnd, shape=lambda x: math.exp(-x * 3.0))
    grains(out, TOE, 0.13, 900, 1600, 6500, 0.0015, 0.14, rnd, shape=lambda x: math.exp(-x * 3.5))


def sand(out, rnd, foot):
    thud(out, 0.0, 70 * foot, 0.05, 0.6)
    swish(out, 0.0, 0.22, 950 * foot, 0.6, 0.38, rnd, attack=0.12)
    grains(out, 0.01, 0.18, 700, 1800, 4500, 0.0009, 0.04, rnd)
    swish(out, TOE, 0.14, 1300 * foot, 0.6, 0.2, rnd, attack=0.2)


def snow(out, rnd, foot):
    thud(out, 0.0, 75 * foot, 0.04, 0.45)
    squeeze = lambda x: math.sin(math.pi * min(1.0, x * 1.4)) ** 0.7     # the snow packs, then gives
    grains(out, 0.0, 0.24, 1100, 900, 3400, 0.003, 0.16, rnd, shape=squeeze)
    swish(out, 0.0, 0.2, 1800 * foot, 0.9, 0.12, rnd, attack=0.4)
    grains(out, TOE + 0.02, 0.14, 700, 1000, 3800, 0.0025, 0.1, rnd, shape=squeeze)


def water(out, rnd, foot):
    thud(out, 0.0, 60 * foot, 0.06, 0.3)
    swish(out, 0.0, 0.2, 1500 * foot, 0.5, 0.55, rnd, attack=0.04)
    spray = highpass([rnd.uniform(-1, 1) for _ in range(int(0.3 * RATE))], 4000)
    for k, v in enumerate(spray):
        t = k / RATE
        out[k] += v * 0.3 * (1 - math.exp(-t / 0.004)) * math.exp(-t / 0.06)
    bubbles(out, 0.02, 0.3, 9, 0.22, rnd)
    grains(out, 0.08, 0.3, 120, 3000, 7000, 0.002, 0.06, rnd)       # droplets falling back


def wade(out, rnd, foot):
    swish(out, 0.0, 0.55, 700 * foot, 0.5, 0.6, rnd, attack=0.35)     # the leg pushing through
    swish(out, 0.1, 0.45, 1900 * foot, 0.6, 0.35, rnd, attack=0.3)
    bubbles(out, 0.05, 0.55, 16, 0.2, rnd)
    grains(out, 0.2, 0.45, 160, 2500, 7000, 0.002, 0.05, rnd)


def wet(out, rnd, foot):
    spray = highpass([rnd.uniform(-1, 1) for _ in range(int(0.12 * RATE))], 3000)
    for k, v in enumerate(spray):
        t = k / RATE
        out[k] += v * 0.5 * (1 - math.exp(-t / 0.002)) * math.exp(-t / 0.025)
    bubbles(out, 0.005, 0.08, 3, 0.15, rnd)
    for k, v in enumerate(highpass([rnd.uniform(-1, 1) for _ in range(int(0.06 * RATE))], 3500)):
        t = k / RATE
        out[int(TOE * RATE) + k] += v * 0.25 * math.exp(-t / 0.015)


# surface: (how it is made, length s, peak level)
SURFACES = {
    "concrete": (concrete, 0.32, 0.8),
    "asphalt": (asphalt, 0.32, 0.75),
    "wood": (wood, 0.45, 0.85),
    "metal": (metal, 0.8, 0.8),
    "grass": (grass, 0.32, 0.6),
    "dirt": (dirt, 0.32, 0.7),
    "gravel": (gravel, 0.36, 0.8),
    "sand": (sand, 0.36, 0.6),
    "snow": (snow, 0.4, 0.7),
    "water": (water, 0.45, 0.8),
    "wade": (wade, 0.75, 0.8),
    "wet": (wet, 0.2, 0.55),
}


def step(make, length, level, seed):
    rnd = random.Random(seed)
    out = [0.0] * int(length * RATE)
    make(out, rnd, rnd.uniform(0.94, 1.06))     # each foot, shoe and step a little different
    out = lowpass(lowpass(out, SOFT_HZ), SOFT_HZ)   # soft soles: the top rolled off
    for k in range(min(len(out), int(ATTACK * 3 * RATE))):
        out[k] *= 1 - math.exp(-k / RATE / ATTACK)  # swells in rather than clicking
    return normalise(out, level)


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    for s, (name, (make, length, level)) in enumerate(SURFACES.items()):
        for take in range(TAKES):
            save(os.path.join(OUT, "%s_%d.wav" % (name, take + 1)), step(make, length, level, 5000 + s * 100 + take))
        print("wrote", name)
