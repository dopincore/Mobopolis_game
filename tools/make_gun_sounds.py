"""Synthesize each gun's shot, its reload and the dry click of an empty gun (assets/sounds/guns/*.wav,
44.1 kHz mono, 16-bit). Plain Python, no packages:

    python3 tools/make_gun_sounds.py

A shot is built from: the crack (bright noise, gone in a few milliseconds), the body (darker noise),
a thump (a low tone falling in pitch), the tail (dull noise ringing off the street), a few echoes
off buildings, and the gun's own mechanism (the slide or bolt clacking; the sniper's bolt being
worked afterwards). Then it is soft-clipped for punch and normalised.

A reload (<gun>_reload.wav) lasts as long as the gun's reload in scripts/weapons.gd and follows the
magazine there: the release clicks and the magazine slides out, a rustle as a fresh one comes out of
the pouch, it slides in and clicks home at 80 %, then the action is worked (the pistol's slide snaps
forward, the SMG's and rifle's charging handle is pulled and let go, the sniper's bolt goes up, back,
forward and down). dry.wav is the trigger and the striker falling on an empty chamber.
"""
import math, os, random, struct, wave

RATE = 44100
OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "assets", "sounds", "guns")

# crack: (decay s, gain, high-pass Hz)   body: (decay, gain, low-pass Hz)   thump: (start Hz, decay, gain)
# tail: (decay, gain)   echoes: [(delay s, gain)]   mech: [(time s, centre Hz, decay s, gain)]
GUNS = {
    "pistol": dict(length=0.9, crack=(0.006, 1.0, 1800), body=(0.035, 0.8, 1400), thump=(130, 0.025, 0.6),
                   tail=(0.28, 0.22), echoes=[(0.11, 0.22), (0.27, 0.12)], drive=2.5,
                   mech=[(0.032, 2600, 0.006, 0.35), (0.07, 1900, 0.008, 0.25)]),
    "smg": dict(length=0.55, crack=(0.004, 0.9, 2200), body=(0.022, 0.7, 1800), thump=(160, 0.018, 0.45),
                tail=(0.16, 0.18), echoes=[(0.09, 0.15)], drive=2.2,
                mech=[(0.022, 3000, 0.005, 0.3)]),
    "rifle": dict(length=1.3, crack=(0.008, 1.0, 1600), body=(0.05, 0.9, 1100), thump=(95, 0.035, 0.7),
                  tail=(0.45, 0.28), echoes=[(0.13, 0.28), (0.34, 0.16), (0.6, 0.08)], drive=2.6,
                  mech=[(0.03, 2200, 0.007, 0.3)]),
    "sniper": dict(length=2.2, crack=(0.012, 1.0, 1300), body=(0.06, 1.0, 900), thump=(65, 0.05, 0.8),
                   tail=(1.0, 0.32), echoes=[(0.18, 0.35), (0.45, 0.22), (0.9, 0.12)], drive=2.8,
                   mech=[(0.55, 1500, 0.012, 0.12), (0.62, 2400, 0.02, 0.07),     # bolt up and back
                         (0.88, 2100, 0.02, 0.07), (0.95, 1300, 0.012, 0.14)]),   # forward and down
}


def lowpass(x, hz):
    a = 1.0 - math.exp(-2.0 * math.pi * hz / RATE)
    y, out = 0.0, []
    for v in x:
        y += a * (v - y)
        out.append(y)
    return out


def bandpass(x, hz, q):
    w = 2.0 * math.pi * hz / RATE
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


def shot(p, seed):
    rnd = random.Random(seed)
    n = int(p["length"] * RATE)
    noise = [rnd.uniform(-1, 1) for _ in range(n)]
    dc, gc, hc = p["crack"]
    db, gb, lb = p["body"]
    ft, dt, gt = p["thump"]
    dr, gr = p["tail"]
    low = lowpass(noise, hc)
    bright = [a - b for a, b in zip(noise, low)]
    body = lowpass(noise, lb)
    dull = lowpass(lowpass(noise, 500), 500)
    dry, phase = [], 0.0
    for i in range(n):
        t = i / RATE
        attack = 1.0 - math.exp(-t / 0.0004)
        phase += 2 * math.pi * ft * (1 + 2.5 * math.exp(-t / 0.012)) / RATE     # the thump falls in pitch
        v = bright[i] * gc * attack * math.exp(-t / dc)
        v += body[i] * gb * attack * math.exp(-t / db) * 2.0
        v += math.sin(phase) * gt * attack * math.exp(-t / dt)
        dry.append(v)
    out = list(dry)
    for i in range(n):                                       # the street ringing on after the shot
        t = i / RATE
        out[i] += dull[i] * gr * 3.0 * (1 - math.exp(-t / 0.01)) * math.exp(-t / dr)
    soft = lowpass(lowpass(dry, 1500), 1500)                 # echoes come back duller
    for delay, g in p["echoes"]:
        d = int(delay * RATE)
        for i in range(d, n):
            out[i] += soft[i - d] * g
    for at, hz, decay, g in p["mech"]:                       # the mechanism: short ringing clacks
        start = int(at * RATE)
        m = int(min(n - start, decay * 12 * RATE))
        if m <= 0:
            continue
        burst = [rnd.uniform(-1, 1) * math.exp(-k / RATE / decay) for k in range(m)]
        ring = bandpass(burst, hz, 4.0)
        for k in range(m):
            out[start + k] += ring[k] * g * 6.0
    drive = p["drive"]
    out = [math.tanh(v * drive) / math.tanh(drive) for v in out]
    fade = int(0.03 * RATE)                                  # no click at the end
    for k in range(fade):
        out[n - 1 - k] *= k / fade
    peak = max(abs(v) for v in out) or 1.0
    return [v * 0.9 / peak for v in out]


# Reloads: the gun's reload time (s), then its events at a fraction of that time:
# ("clank", at, Hz, ring decay s, gain)   ("scrape", at, length s, Hz, gain)   ("rustle", at, length s, gain)
MAG = [("clank", 0.03, 2000, 0.015, 0.45), ("scrape", 0.04, 0.12, 2600, 0.2), ("rustle", 0.3, 0.25, 0.25),
       ("scrape", 0.72, 0.08, 2300, 0.22), ("clank", 0.8, 1300, 0.03, 0.85)]
RELOADS = {
    "pistol": (1.3, MAG + [("clank", 0.92, 2100, 0.04, 1.0)]),
    "smg": (1.6, MAG + [("scrape", 0.86, 0.05, 3000, 0.2), ("clank", 0.88, 1700, 0.03, 0.7),
                        ("clank", 0.95, 1900, 0.035, 0.9)]),
    "rifle": (2.0, MAG + [("scrape", 0.86, 0.06, 2600, 0.2), ("clank", 0.88, 1500, 0.03, 0.7),
                          ("clank", 0.95, 1700, 0.04, 1.0)]),
    "sniper": (2.4, MAG + [("clank", 0.83, 1200, 0.03, 0.6), ("scrape", 0.85, 0.07, 2200, 0.25),
                           ("clank", 0.9, 1500, 0.03, 0.6), ("scrape", 0.92, 0.06, 2000, 0.25),
                           ("clank", 0.96, 1100, 0.035, 0.8)]),
}


def clank(out, at, hz, decay, gain, rnd):
    """a metal part hitting home: a sharp tick and a short inharmonic ring"""
    start = int(at * RATE)
    m = int(min(len(out) - start, decay * 8 * RATE))
    if m <= 0:
        return
    tick = bandpass([rnd.uniform(-1, 1) * math.exp(-k / RATE / 0.003) for k in range(m)], hz * 2.0, 2.0)
    for k in range(m):
        t = k / RATE
        ring = sum(a * math.sin(2 * math.pi * hz * r * t) for r, a in ((1.0, 1.0), (2.76, 0.55), (5.4, 0.3)))
        out[start + k] += (tick[k] * 5.0 + 0.5 * ring * math.exp(-t / decay)) * gain


def scrape(out, at, length, hz, gain, rnd):
    """metal sliding on metal: band-limited noise that rises and falls, with a little chatter"""
    start = int(at * RATE)
    m = int(min(len(out) - start, length * RATE))
    if m <= 0:
        return
    band = bandpass([rnd.uniform(-1, 1) for _ in range(m)], hz, 1.5)
    for k in range(m):
        env = math.sin(math.pi * k / m) ** 0.6 * (0.75 + 0.25 * math.sin(k / RATE * 2 * math.pi * 90))
        out[start + k] += band[k] * env * gain * 4.0


def rustle(out, at, length, gain, rnd):
    """the pouch: soft, dull noise swelling and dying away"""
    start = int(at * RATE)
    m = int(min(len(out) - start, length * RATE))
    if m <= 0:
        return
    soft = lowpass(lowpass([rnd.uniform(-1, 1) for _ in range(m)], 1200), 1200)
    for k in range(m):
        out[start + k] += soft[k] * math.sin(math.pi * k / m) ** 1.5 * gain * 6.0


def reload(seconds, events, seed):
    rnd = random.Random(seed)
    out = [0.0] * int((seconds + 0.25) * RATE)
    for e in events:
        kind, at = e[0], e[1] * seconds
        if kind == "clank":
            clank(out, at, e[2], e[3], e[4], rnd)
        elif kind == "scrape":
            scrape(out, at, e[2], e[3], e[4], rnd)
        else:
            rustle(out, at, e[2], e[3], rnd)
    return normalise(out, 0.8)


def dry(seed):
    rnd = random.Random(seed)
    out = [0.0] * int(0.25 * RATE)
    clank(out, 0.0, 3200, 0.006, 0.5, rnd)       # the trigger breaks
    clank(out, 0.012, 1700, 0.018, 1.0, rnd)     # the striker falls on nothing
    return normalise(out, 0.8)


def normalise(out, level):
    fade = int(0.02 * RATE)
    for k in range(fade):
        out[len(out) - 1 - k] *= k / fade
    peak = max(abs(v) for v in out) or 1.0
    return [v * level / peak for v in out]


def save(path, samples):
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(b"".join(struct.pack("<h", int(max(-1, min(1, v)) * 32767)) for v in samples))


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    for i, (name, p) in enumerate(GUNS.items()):
        save(os.path.join(OUT, name + ".wav"), shot(p, 1000 + i))
        print("wrote", name)
    for i, (name, (seconds, events)) in enumerate(RELOADS.items()):
        save(os.path.join(OUT, name + "_reload.wav"), reload(seconds, events, 2000 + i))
        print("wrote", name + "_reload")
    save(os.path.join(OUT, "dry.wav"), dry(3000))
    print("wrote dry")
