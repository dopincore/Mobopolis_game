"""Synthesize the car's sounds (assets/sounds/car/*.wav, 44.1 kHz mono, 16-bit). Plain Python, no packages:

    python3 tools/make_car_sounds.py

Loops (seamless; the loop points are written into the WAV so Godot imports them as looping):
  engine_low   the engine at 1020 rpm: a 4-cylinder's firing pulses, each a dull exhaust thump with a
               little noise, the cylinders slightly uneven so it burbles. Played pitched up and down.
  engine_high  the same engine at 3600 rpm, harder and brighter. scripts/car.gd crossfades the two.
  skid         tyres screaming: noise rung through two narrow bands that wander a little.
  brake        the squeal of pads as a car stops: a high whistle with a slow wobble, and some grind.
One-shots:
  start        the starter motor whirring, then the engine catching.
  shift        a gear change: the lever's clack and the gearbox clunk.
  handbrake    the ratchet clicking as the lever comes up.
  door_open    the handle clicks, the latch lets go, the door swings out and hits its stop.
  door_close   the slam: a heavy thud, the latch, the panels rattling, the cabin booming.
  crash_light  a bump: a knock, a short crunch, the panels ringing briefly.
  crash_heavy  a real crash: the blow, metal folding in a run of crunches, the panels ringing on, bits
               of glass and trim tinkling down and bigger pieces landing.
  glass        a window shattering: the snap, then shards raining down, thick at first.
  glass_crack  a window starring (a bullet): a sharp snap and the cracks running out.
  tyre_burst   a blowout: the bang, the air rushing out, the torn rubber flapping.
  explosion    the tank going up: a crack, a deep falling boom, the fireball rumbling and the body tearing,
               echoes off the buildings, the fire roaring on, metal and glass raining down.

Every loop is built circularly (pulses and filters wrap round the end of the buffer), so the end
runs straight into the start with no click.
"""
import math, os, random, struct, sys

RATE = 44100
OUT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(
    os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "assets", "sounds", "car")
TAU = 2.0 * math.pi


# ---------- filters ----------

def lowpass(x, hz):
    a = 1.0 - math.exp(-TAU * hz / RATE)
    y, out = 0.0, []
    for v in x:
        y += a * (v - y)
        out.append(y)
    return out


def highpass(x, hz):
    low = lowpass(x, hz)
    return [a - b for a, b in zip(x, low)]


def bandpass(x, hz, q):
    w = TAU * hz / RATE
    al = math.sin(w) / (2.0 * q)
    a0, a1, a2 = 1 + al, -2 * math.cos(w), 1 - al
    b0, b2 = al / a0, -al / a0
    a1, a2 = a1 / a0, a2 / a0
    x1 = x2 = y1 = y2 = 0.0
    out = []
    for v in x:
        y = b0 * v + b2 * x2 - a1 * y1 - a2 * y2
        x2, x1, y2, y1 = x1, v, y1, y
        out.append(y)
    return out


def circ(fn, x, *args):
    """run a filter round a loop: twice through, keep the second pass (its state is already warm)"""
    n = len(x)
    return fn(x + x, *args)[n:]


def norm(x, peak=0.9):
    m = max(abs(v) for v in x) or 1.0
    return [v * peak / m for v in x]


def soft(x, drive):
    return [math.tanh(v * drive) / math.tanh(drive) for v in x]


def fade_out(x, sec):
    f = int(sec * RATE)
    for k in range(min(f, len(x))):
        x[len(x) - 1 - k] *= k / f
    return x


def add(dst, src, at, gain=1.0):
    s = int(at * RATE)
    for k, v in enumerate(src):
        if 0 <= s + k < len(dst):
            dst[s + k] += v * gain


def burst(rnd, sec, decay):
    return [rnd.uniform(-1, 1) * math.exp(-k / RATE / decay) for k in range(int(sec * RATE))]


def click(rnd, hz, decay, q=5.0):
    """a short metallic tick: a noise burst rung through a band"""
    return bandpass(burst(rnd, decay * 10, decay), hz, q)


def thud(hz_from, hz_to, decay, sec):
    out, ph = [], 0.0
    for k in range(int(sec * RATE)):
        t = k / RATE
        ph += TAU * (hz_to + (hz_from - hz_to) * math.exp(-t / (decay * 0.6))) / RATE
        out.append(math.sin(ph) * (1 - math.exp(-t / 0.002)) * math.exp(-t / decay))
    return out


# ---------- loops ----------

def engine(fire_hz, length, boom, bright, rough, seed):
    rnd = random.Random(seed)
    n = int(round(length * RATE))
    fires = int(round(fire_hz * length))                  # a whole number of firings: the loop closes
    out = [0.0] * n
    uneven = [1.0, 0.84, 0.95, 0.88]                      # the cylinders are not quite equal: the burble
    plen = int(2.2 / fire_hz * RATE)
    for k in range(fires):
        start = int(k * n / fires) + rnd.randint(-int(RATE * rough), int(RATE * rough))
        g = uneven[k % 4] * rnd.uniform(0.9, 1.0)
        f1, f2 = fire_hz * boom, fire_hz * boom * 1.57
        dec = 0.55 / fire_hz
        for j in range(plen):
            t = j / RATE
            env = (1 - math.exp(-t / 0.0015)) * math.exp(-t / dec)
            v = g * env * (math.sin(TAU * f1 * t) + 0.45 * math.sin(TAU * f2 * t + 1.0))
            v += g * rnd.uniform(-1, 1) * math.exp(-t / (dec * 0.35)) * bright
            out[(start + j) % n] += v
    out = circ(lowpass, out, 380 + 1400 * bright)
    hiss = circ(lowpass, circ(highpass, [rnd.uniform(-1, 1) for _ in range(n)], 900), 3500)   # intake and mechanics
    m = max(abs(v) for v in out) or 1.0
    out = [v / m + h * 0.05 * (0.5 + bright) for v, h in zip(out, hiss)]
    return norm(soft(out, 1.8), 0.85)


def skid(length, seed):
    rnd = random.Random(seed)
    n = int(round(length * RATE))
    noise = [rnd.uniform(-1, 1) for _ in range(n)]
    a = circ(bandpass, noise, 1150, 14)
    b = circ(bandpass, noise, 2350, 10)
    c = circ(bandpass, noise, 620, 3)
    wob = circ(lowpass, circ(lowpass, [rnd.uniform(-1, 1) for _ in range(n)], 6), 6)    # rubber grabbing and letting go
    wm = max(abs(v) for v in wob) or 1.0
    out = []
    for i in range(n):
        g = 1.0 + 0.45 * wob[i] / wm
        out.append(a[i] * g + b[i] * 0.6 * (2 - g) + c[i] * 0.35)
    return norm(soft(norm(out, 1.0), 1.5), 0.8)


def brake(length, seed):
    rnd = random.Random(seed)
    n = int(round(length * RATE))
    out, ph = [], 0.0
    base = 3200.0                                         # wobbles below have whole cycles in the loop
    for i in range(n):
        t = i / RATE
        f = base + 45.0 * math.sin(TAU * round(4 * length) / length * t)
        ph += TAU * f / RATE
        amp = 0.75 + 0.25 * math.sin(TAU * round(2 * length) / length * t + 0.7)
        out.append(amp * (math.sin(ph) + 0.18 * math.sin(2 * ph + 0.3)))
    grind = circ(lowpass, circ(highpass, [rnd.uniform(-1, 1) for _ in range(n)], 200), 900)
    gm = max(abs(v) for v in grind) or 1.0
    out = [v * 0.55 + g / gm * 0.25 for v, g in zip(out, grind)]
    return norm(out, 0.7)


# ---------- one-shots ----------

def start(seed):
    rnd = random.Random(seed)
    n = int(1.6 * RATE)
    out = [0.0] * n
    crank = 0.75                                          # the starter turns for this long
    ph = 0.0
    for i in range(int(crank * RATE)):
        t = i / RATE
        rev = 9.0 + 4.0 * min(t / 0.3, 1.0)               # compressions per second as it spins up
        ph += TAU * rev / RATE
        pulse = 0.5 + 0.5 * math.sin(ph)
        whine = math.sin(TAU * (190 + 60 * min(t / 0.3, 1.0)) * t)
        out[i] = (pulse ** 3) * 0.7 * rnd.uniform(0.7, 1.0) * math.sin(TAU * 70 * t) + whine * 0.18 + rnd.uniform(-1, 1) * 0.08 * pulse
    out = lowpass(out, 2500)
    # it catches: a flurry of firings racing up, then settling to idle
    t0, t = crank, crank
    k = 0
    while t < 1.6:
        x = t - t0
        if x < 0.2:                                       # flaring up to ~2300 rpm ...
            rpm = 400 + (2350 - 400) * x / 0.2
        else:                                             # ... and dropping back to idle
            rpm = 850 + 1500 * math.exp(-((x - 0.2) / 0.35) ** 2)
        fire_hz = rpm / 30.0
        g = [1.0, 0.84, 0.95, 0.88][k % 4] * min(1.0, x / 0.04 + 0.3)
        p = [g * (1 - math.exp(-j / RATE / 0.0015)) * math.exp(-j / RATE / (0.55 / fire_hz))
             * (math.sin(TAU * fire_hz * 2.2 * j / RATE) + rnd.uniform(-0.3, 0.3)) for j in range(int(2.2 / fire_hz * RATE))]
        add(out, p, t, 0.9)
        t += 1.0 / fire_hz
        k += 1
    out = lowpass(out, 1800)
    for i in range(n):                                     # fade into the idle loop that takes over
        tt = i / RATE
        if tt > 1.25:
            out[i] *= max(0.0, 1 - (tt - 1.25) / 0.35)
    return norm(soft(norm(out, 1.0), 1.6), 0.85)


def shift(seed):
    rnd = random.Random(seed)
    out = [0.0] * int(0.4 * RATE)
    add(out, click(rnd, 2400, 0.004, 6), 0.0, 0.5)         # the lever leaves the gate
    add(out, click(rnd, 1700, 0.006, 5), 0.07, 0.7)        # and clacks into the next one
    add(out, click(rnd, 650, 0.018, 3), 0.075, 0.9)        # the gearbox takes it
    add(out, thud(110, 70, 0.04, 0.3), 0.075, 0.8)
    return norm(fade_out(out, 0.05), 0.8)


def handbrake(seed):
    rnd = random.Random(seed)
    out = [0.0] * int(0.45 * RATE)
    for k in range(7):                                    # the ratchet, faster as the lever comes up
        add(out, click(rnd, 3000 + rnd.uniform(-200, 200), 0.0025, 7), 0.02 + k * 0.032 - k * k * 0.0012, 0.45 + 0.05 * k)
    add(out, click(rnd, 1200, 0.01, 4), 0.25, 0.6)         # it holds
    add(out, thud(160, 120, 0.02, 0.1), 0.25, 0.3)
    return norm(fade_out(out, 0.04), 0.75)


def door_open(seed):
    rnd = random.Random(seed)
    out = [0.0] * int(0.9 * RATE)
    add(out, click(rnd, 2600, 0.004, 6), 0.0, 0.45)        # the handle
    add(out, click(rnd, 900, 0.012, 3), 0.05, 1.0)         # the latch lets go
    add(out, click(rnd, 2100, 0.005, 5), 0.055, 0.5)
    add(out, thud(140, 95, 0.03, 0.15), 0.05, 0.6)
    swish = lowpass(lowpass([rnd.uniform(-1, 1) for _ in range(int(0.5 * RATE))], 500), 500)
    sm = max(abs(v) for v in swish) or 1.0
    swish = [v / sm * math.sin(math.pi * k / len(swish)) * 0.12 for k, v in enumerate(swish)]
    add(out, swish, 0.1)                                   # the door swinging out
    add(out, click(rnd, 420, 0.03, 2.5), 0.56, 0.6)        # the check strap stops it
    add(out, thud(95, 75, 0.04, 0.2), 0.56, 0.35)
    return norm(fade_out(out, 0.08), 0.8)


def door_close(seed):
    rnd = random.Random(seed)
    out = [0.0] * int(1.0 * RATE)
    add(out, thud(85, 55, 0.11, 0.6), 0.0, 1.0)            # the slam
    body = lowpass(burst(rnd, 0.25, 0.04), 900)
    add(out, body, 0.0, 2.2)
    add(out, click(rnd, 1900, 0.008, 4), 0.004, 0.9)       # the latch catches
    add(out, click(rnd, 3100, 0.004, 6), 0.012, 0.4)
    add(out, bandpass(burst(rnd, 0.5, 0.11), 340, 7), 0.01, 1.6)   # the panels and glass rattle
    add(out, [math.sin(TAU * 160 * k / RATE) * math.exp(-k / RATE / 0.07) for k in range(int(0.4 * RATE))], 0.0, 0.3)   # the cabin booms
    return norm(soft(norm(fade_out(out, 0.15), 1.0), 1.8), 0.9)


def ring(hz, decay, sec, phase=0.0):
    """a struck panel's mode: a sine that rings down"""
    return [math.sin(TAU * hz * k / RATE + phase) * (1 - math.exp(-k / RATE / 0.002)) * math.exp(-k / RATE / decay)
            for k in range(int(sec * RATE))]


def crash(seed, heavy):
    rnd = random.Random(seed)
    length = 1.8 if heavy else 0.8
    out = [0.0] * int(length * RATE)
    add(out, thud(70 if heavy else 120, 38 if heavy else 75, 0.16 if heavy else 0.06, 0.9), 0.0, 1.0)   # the blow
    add(out, lowpass(burst(rnd, 0.5, 0.07 if heavy else 0.025), 1500), 0.0, 2.6)
    n, span = (16, 0.26) if heavy else (5, 0.07)
    for k in range(n):                                    # the metal folding: a run of crunches
        add(out, click(rnd, rnd.uniform(300, 2800), rnd.uniform(0.004, 0.016), rnd.uniform(1.5, 4.0)),
            span * k / n + rnd.uniform(0.0, 0.012), rnd.uniform(0.5, 1.1) * (1 - 0.5 * k / n))
    modes = [(410, 0.28), (730, 0.22), (1120, 0.17), (1860, 0.12), (2930, 0.08)]
    for hz, dec in modes:                                 # the panels ring on, out of tune with each other
        add(out, ring(hz * rnd.uniform(0.94, 1.06), dec * (1.0 if heavy else 0.5), dec * 6, rnd.uniform(0, TAU)),
            rnd.uniform(0.0, 0.01), (0.22 if heavy else 0.12))
    for k in range(12 if heavy else 3):                   # bits of glass and trim tinkling down
        add(out, click(rnd, rnd.uniform(2600, 6500), 0.003, 7), rnd.uniform(0.12, length - 0.35), rnd.uniform(0.08, 0.25))
    for k in range(5 if heavy else 1):                    # bigger pieces landing
        add(out, click(rnd, rnd.uniform(450, 1200), 0.012, 3), rnd.uniform(0.25, length - 0.4), rnd.uniform(0.2, 0.45))
    return norm(soft(norm(fade_out(out, 0.25), 1.0), 2.2), 0.92)


def glass(seed):
    rnd = random.Random(seed)
    out = [0.0] * int(1.3 * RATE)
    add(out, highpass(burst(rnd, 0.1, 0.006), 2500), 0.0, 1.3)          # it gives
    add(out, click(rnd, 4200, 0.004, 1.5), 0.0, 1.0)
    for k in range(70):                                   # shards: thick at first, thinning out
        u = rnd.random()
        t = 0.005 + 1.0 * u * u
        add(out, click(rnd, rnd.uniform(3000, 9500), rnd.uniform(0.0015, 0.005), rnd.uniform(6, 14)), t, rnd.uniform(0.25, 0.7) * (1 - 0.7 * u))
    for k in range(6):                                    # bigger pieces hitting the road
        add(out, click(rnd, rnd.uniform(1500, 2600), 0.008, 5), rnd.uniform(0.25, 0.8), rnd.uniform(0.3, 0.55))
    return norm(fade_out(out, 0.2), 0.85)


def glass_crack(seed):
    rnd = random.Random(seed)
    out = [0.0] * int(0.4 * RATE)
    add(out, highpass(burst(rnd, 0.05, 0.003), 3000), 0.0, 1.2)          # a sharp snap
    add(out, click(rnd, 3600, 0.006, 3), 0.0, 0.8)
    for k in range(6):                                    # the cracks running out
        add(out, click(rnd, rnd.uniform(4000, 8000), 0.002, 8), 0.004 + k * rnd.uniform(0.004, 0.012), 0.35)
    return norm(fade_out(out, 0.1), 0.8)


def tyre_burst(seed):
    rnd = random.Random(seed)
    out = [0.0] * int(1.1 * RATE)
    add(out, burst(rnd, 0.06, 0.004), 0.0, 1.4)           # the bang
    add(out, thud(95, 45, 0.07, 0.5), 0.0, 1.2)
    air = lowpass(highpass([rnd.uniform(-1, 1) for _ in range(int(0.7 * RATE))], 700), 5000)   # the air rushing out
    add(out, [v * math.exp(-k / RATE / 0.14) for k, v in enumerate(air)], 0.004, 0.7)
    for k in range(7):                                    # the torn rubber flapping
        add(out, click(rnd, 240, 0.016, 2), 0.13 + k * 0.065, 0.55 * (1 - k / 7))
    return norm(soft(norm(fade_out(out, 0.15), 1.0), 2.5), 0.92)


def explosion(seed):
    rnd = random.Random(seed)
    length = 4.0
    n = int(length * RATE)
    out = [0.0] * n
    add(out, burst(rnd, 0.08, 0.008), 0.0, 1.6)                       # the crack of the tank going
    add(out, thud(60, 24, 0.7, 3.0), 0.0, 1.4)                         # the boom
    noise = [rnd.uniform(-1, 1) for _ in range(n)]
    rumble = lowpass(lowpass(noise, 260), 260)                         # the fireball rolling out
    rm = max(abs(v) for v in rumble) or 1.0
    add(out, [v / rm * (1 - math.exp(-k / RATE / 0.03)) * math.exp(-k / RATE / 0.9) for k, v in enumerate(rumble)], 0.0, 1.1)
    crunch = lowpass(highpass(noise, 300), 2200)                       # the body tearing apart
    add(out, [v * math.exp(-k / RATE / 0.18) for k, v in enumerate(crunch[:int(1.2 * RATE)])], 0.0, 1.3)
    roar = lowpass(highpass(noise, 120), 900)                          # the fire roaring on
    add(out, [v * min(1.0, k / RATE / 0.4) * math.exp(-k / RATE / 1.4) for k, v in enumerate(roar)], 0.05, 0.35)
    dry = list(out)
    soft_echo = lowpass(lowpass(dry, 700), 700)                        # thrown back by the buildings, duller
    for delay, g in [(0.21, 0.35), (0.52, 0.22), (0.95, 0.13), (1.6, 0.07)]:
        add(out, soft_echo[:n - int(delay * RATE)], delay, g)
    for k in range(18):                                                # metal coming down
        add(out, click(rnd, rnd.uniform(400, 2200), rnd.uniform(0.006, 0.02), rnd.uniform(2, 5)), rnd.uniform(0.5, 3.2), rnd.uniform(0.12, 0.35))
    for k in range(30):                                                # glass and grit raining after it
        add(out, click(rnd, rnd.uniform(3000, 8000), 0.003, 8), rnd.uniform(0.3, 2.8), rnd.uniform(0.05, 0.16))
    return norm(soft(norm(fade_out(out, 0.6), 1.0), 3.0), 0.95)


# ---------- WAV with loop points ----------

def save(path, samples, loop=False):
    data = b"".join(struct.pack("<h", int(max(-1, min(1, v)) * 32767)) for v in samples)
    fmt = struct.pack("<HHIIHH", 1, 1, RATE, RATE * 2, 2, 16)
    chunks = b"fmt " + struct.pack("<I", len(fmt)) + fmt + b"data" + struct.pack("<I", len(data)) + data
    if loop:                                               # a 'smpl' chunk: one forward loop over the whole file
        smpl = struct.pack("<9I", 0, 0, int(1e9 / RATE), 60, 0, 0, 0, 1, 0)
        smpl += struct.pack("<6I", 0, 0, 0, len(samples) - 1, 0, 0)
        chunks += b"smpl" + struct.pack("<I", len(smpl)) + smpl
    with open(path, "wb") as f:
        f.write(b"RIFF" + struct.pack("<I", 4 + len(chunks)) + b"WAVE" + chunks)


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    sounds = [
        ("engine_low", engine(34.0, 1.0, 2.0, 0.25, 0.0004, 1), True),
        ("engine_high", engine(120.0, 1.0, 1.6, 0.6, 0.0002, 2), True),
        ("skid", skid(2.0, 3), True),
        ("brake", brake(1.5, 4), True),
        ("start", start(5), False),
        ("shift", shift(6), False),
        ("handbrake", handbrake(7), False),
        ("door_open", door_open(8), False),
        ("door_close", door_close(9), False),
        ("crash_light", crash(10, False), False),
        ("crash_heavy", crash(11, True), False),
        ("glass", glass(12), False),
        ("glass_crack", glass_crack(13), False),
        ("tyre_burst", tyre_burst(14), False),
        ("explosion", explosion(15), False),
    ]
    for name, samples, loop in sounds:
        save(os.path.join(OUT, name + ".wav"), samples, loop)
        print("wrote", name)
