"""Makes every sound of the app from nothing: standard library only, no recordings, no downloaded audio.

One family. Every sound is played on the same few instruments (moonlit glass, felt, wood), in one scale (D major
pentatonic, so any two of them sound well together) and in the same small room. The app's name is two syllables, and its
signature is two notes: a rising fifth, A to E. It opens the app, says that something was saved, and falls back when
something is taken away. Money in is a bright triad, a reached goal climbs the whole scale.

Usage: python scripts/generate_sounds.py [--only NAME] [--out FOLDER]
"""
import argparse, json, math, random, struct, wave
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1] / 'YueJi'
RATE = 44100
NOTE = {'A3': 220.00, 'D4': 293.66, 'E4': 329.63, 'F4': 369.99, 'A4': 440.00, 'B4': 493.88,
        'D5': 587.33, 'E5': 659.26, 'F5': 739.99, 'A5': 880.00, 'B5': 987.77,
        'D6': 1174.66, 'E6': 1318.51, 'F6': 1479.98, 'A6': 1760.00, 'B6': 1975.53, 'D7': 2349.32, 'E7': 2637.02}  # F is F sharp

# What each instrument is made of: (times the note, how loud, how long it rings beside the note itself).
GLASS = [(1, 1, 1), (2, .17, .55), (2.756, .12, .20), (4, .05, .26), (5.404, .055, .09)]
FELT = [(1, 1, 1), (2, .30, .5), (3, .10, .34), (4, .035, .25)]
WOOD = [(1, 1, 1), (3.93, .20, .16), (9.24, .045, .05)]
GLINT = [(1, 1, 1), (2.756, .20, .3)]


def strike(out, at, hz, level=1.0, ring=1.0, made=GLASS, soft=.003, beat=.7):
    """One struck note. `ring` is the time it takes to fade away (60 dB), `soft` how gently it starts, `beat` the slow
    shimmer between its two strings."""
    first = int(at * RATE)
    for times, loud, long in made:
        for side in ((-.5, .5) if beat else (0,)):
            w = 2 * math.pi * (hz * times + side * beat) / RATE
            if w > math.pi * .9: continue
            fade = math.exp(-6.91 / (ring * long * RATE))
            a1, a2 = 2 * fade * math.cos(w), -fade * fade
            y1, y2 = 0.0, -math.sin(w) / fade  # a decaying sine from zero, without calling sin for each sample
            gain = level * loud / (2 if beat else 1)
            rise = max(1, int(soft * RATE))
            for i in range(min(len(out) - first, int(ring * long * RATE))):
                y = a1 * y1 + a2 * y2
                y2, y1 = y1, y
                out[first + i] += gain * y * (.5 - .5 * math.cos(math.pi * i / rise) if i < rise else 1)


def swell(out, at, hz, level, rise, hold, fall, made=FELT, beat=1.3):
    """A bowed note: it grows, stays and leaves."""
    first, up, stay, down = int(at * RATE), int(rise * RATE), int(hold * RATE), int(fall * RATE)
    for times, loud, _ in made:
        for side in (-.5, .5):
            w = 2 * math.pi * (hz * times + side * beat) / RATE
            for i in range(min(len(out) - first, up + stay + down)):
                if i < up: shape = .5 - .5 * math.cos(math.pi * i / up)
                elif i < up + stay: shape = 1
                else: shape = (.5 + .5 * math.cos(math.pi * (i - up - stay) / down)) ** 1.6
                out[first + i] += level * loud * .5 * shape * math.sin(w * i)


def air(out, at, length, level, low, high, shape=lambda x: math.sin(math.pi * x), seed=7):
    """Breath: noise between two pitches that may move, for a page turning or a star going by."""
    rnd = random.Random(seed)
    first, count = int(at * RATE), int(length * RATE)
    x1 = x2 = y1 = y2 = 0.0
    for i in range(min(count, len(out) - first)):
        along = i / count
        w = 2 * math.pi * (low + (high - low) * along) / RATE
        alpha = math.sin(w) / (2 * 1.1)
        b0, a0, a1, a2 = alpha, 1 + alpha, -2 * math.cos(w), 1 - alpha
        x0 = rnd.uniform(-1, 1)
        y0 = (b0 * x0 - b0 * x2 - a1 * y1 - a2 * y2) / a0
        x2, x1, y2, y1 = x1, x0, y1, y0
        out[first + i] += level * shape(along) * y0


def room(dry, wet=.16, size=.76, dark=.38):
    """A small room (Schroeder's combs and all-passes, as in Freeverb)."""
    total = [0.0] * len(dry)
    for delay in (1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617):
        line, at, low = [0.0] * delay, 0, 0.0
        for i, x in enumerate(dry):
            y = line[at]
            low = y * (1 - dark) + low * dark
            line[at] = x * .015 + low * size
            total[i] += y
            at = at + 1 if at + 1 < delay else 0
    for delay in (556, 441, 341, 225):
        line, at = [0.0] * delay, 0
        for i, x in enumerate(total):
            y = line[at]
            line[at] = x + y * .5
            total[i] = y - x
            at = at + 1 if at + 1 < delay else 0
    return [a * (1 - wet * .4) + b * wet * 6 for a, b in zip(dry, total)]


def biquad(data, b, a):
    x1 = x2 = y1 = y2 = 0.0
    result = []
    for x in data:
        y = b[0] * x + b[1] * x1 + b[2] * x2 - a[0] * y1 - a[1] * y2
        x2, x1, y2, y1 = x1, x, y1, y
        result.append(y)
    return result


def heard(data):
    """How loud the loudest tenth of a second is to an ear, in decibels (the weighting of ITU-R BS.1770)."""
    k = math.tan(math.pi * 1681.97 / RATE); q = .70718; high = 10 ** (3.99984 / 20); low = high ** .49967
    a0 = 1 + k / q + k * k
    shelf = ([(high + low * k / q + k * k) / a0, 2 * (k * k - high) / a0, (high - low * k / q + k * k) / a0],
             [2 * (k * k - 1) / a0, (1 - k / q + k * k) / a0])
    k = math.tan(math.pi * 38.135 / RATE); q = .50033; a0 = 1 + k / q + k * k
    floor = ([1, -2, 1], [2 * (k * k - 1) / a0, (1 - k / q + k * k) / a0])
    squares = [v * v for v in biquad(biquad(data, *shelf), *floor)]
    window = min(len(squares), RATE // 10)
    now = most = sum(squares[:window])
    for i in range(window, len(squares)):
        now += squares[i] - squares[i - window]
        most = max(most, now)
    return 10 * math.log10(max(most / window, 1e-12))


def run(out, notes, step, at=0.0, **how):
    for i, (name, level) in enumerate(notes): strike(out, at + i * step, NOTE[name], level, **how)


# MARK: The sounds. Each fills `o`; the numbers beside its name are its length and how loud it is heard.

def launch(o):  # The moon rises, then its name appears 0.66 s later: the two notes.
    for name, level in (('D4', .30), ('A4', .22), ('E5', .10)): swell(o, 0, NOTE[name], level, .62, .12, .84)
    strike(o, .02, NOTE['A5'], .62, 1.3, soft=.012)
    strike(o, .66, NOTE['E6'], .74, 1.25, soft=.006); strike(o, .66, NOTE['D5'], .26, .9, FELT, .01)
    run(o, [('B6', .035), ('D7', .03), ('E7', .025)], .085, .74, ring=.5, made=GLINT)
def landed(o):  # The moon takes its place beside the total.
    strike(o, 0, NOTE['D6'], .8, .7, soft=.006); strike(o, .012, NOTE['A6'], .22, .5); strike(o, 0, NOTE['D5'], .4, .35, FELT, .006)
def flight(o):  # A star goes by.
    air(o, 0, .62, .5, 2600, 6800, lambda x: x ** 1.4 * (1 - x) ** .5 * 1.9)
    run(o, [('A6', .10), ('B6', .13), ('D7', .15), ('E7', .18)], .13, .06, ring=.34, made=GLINT, soft=.008)
def saved(low, high, ring, body):
    def made(o):
        strike(o, 0, NOTE[low], .52, ring * .7, soft=.004)
        strike(o, .078, NOTE[high], 1, ring, soft=.004)
        strike(o, .078, NOTE[low] / 2, body, ring * .6, FELT, .008)
    return made
def deposit(o):  # Money in: three small bells, close together and bright.
    run(o, [('D6', .62), ('F6', .74), ('A6', .92)], .072, ring=.85, soft=.002)
    strike(o, .144, NOTE['D5'], .34, .6, FELT, .006); run(o, [('D7', .10), ('E7', .07)], .09, .25, ring=.45, made=GLINT)
def goal(o):  # Up the whole scale, then the chord it was heading for.
    run(o, [('D5', .5), ('F5', .55), ('A5', .62), ('D6', .72), ('E6', .8)], .082, ring=.7, soft=.003)
    for name, level in (('D5', .34), ('A5', .42), ('D6', .5), ('F6', .74), ('A6', .3)): strike(o, .43, NOTE[name], level, 1.0, soft=.004)
    run(o, [('B6', .07), ('D7', .07), ('E7', .06)], .07, .52, ring=.5, made=GLINT)
def delete(o):  # The two notes fall back, on wood, and a page is turned over.
    air(o, 0, .2, .34, 2400, 700, lambda x: (1 - x) ** 1.3 * min(1, x * 9))
    strike(o, .02, NOTE['E5'], .55, .26, WOOD, .003, 0); strike(o, .115, NOTE['A4'], .9, .34, WOOD, .003, 0)
def restore(o):  # And here they are again.
    air(o, 0, .17, .22, 800, 3000, lambda x: x ** 1.3 * min(1, (1 - x) * 9))
    strike(o, .03, NOTE['A4'], .6, .3, WOOD, .003, 0); strike(o, .13, NOTE['E5'], .7, .5, soft=.003); strike(o, .2, NOTE['A5'], .55, .6, soft=.003)
def moon(o):  # A finger on the moon: its light fills it.
    for name, level, late in (('D5', .5, 0), ('A5', .46, .05), ('E6', .24, .13)): swell(o, late, NOTE[name], level, .5, .04, .5, beat=2.1)
    run(o, [('B6', .03), ('E7', .025)], .12, .56, ring=.45, made=GLINT)
def ready(o):  # What you were waiting for is here: a doorbell, far away.
    strike(o, 0, NOTE['D6'], .8, .8, soft=.004); strike(o, .15, NOTE['A5'], .9, .9, soft=.004); strike(o, .15, NOTE['D5'], .3, .6, FELT, .008)
def caution(o):  # Mind this: two felt notes going down, never sharp.
    strike(o, 0, NOTE['F5'], .8, .5, FELT, .009); strike(o, .13, NOTE['D5'], .95, .62, FELT, .009); strike(o, .13, NOTE['D4'], .3, .5, FELT, .01)
def refused(o):  # Not yet: a knuckle on wood, twice.
    strike(o, 0, NOTE['A4'], .9, .13, WOOD, .002, 0); strike(o, .095, NOTE['A4'], .75, .15, WOOD, .002, 0)
def festive(o):  # A festival: a handful of small bells, shaken once.
    for i, (name, level) in enumerate((('A6', .42), ('D7', .5), ('B6', .36), ('E7', .46), ('D7', .3), ('A6', .26), ('E7', .2))):
        strike(o, .055 * i + (.012 if i % 2 else 0), NOTE[name], level, .42, GLINT, .002)
    strike(o, .12, NOTE['D6'], .3, .8, soft=.01)
def breeze(o):  # The day's sky stirs: a breath of wind, and a few bells hung in it.
    air(o, 0, 1.7, .5, 700, 2600, lambda x: math.sin(math.pi * x ** .8) ** 1.8)
    for at, name, level in ((.24, 'A5', .34), (.45, 'D6', .36), (.66, 'E6', .32), (.92, 'B6', .18), (1.2, 'A6', .12)):
        strike(o, at, NOTE[name], level, 1.1, GLINT, .012)
    swell(o, .1, NOTE['D5'], .2, .7, .05, .8)
def pluck(name):
    return lambda o: (strike(o, 0, NOTE[name], .9, .42, soft=.002), strike(o, 0, NOTE[name] / 2, .16, .2, FELT, .004))
def drop(o):  # A notice from outside the app: the signature, with time around it.
    strike(o, 0, NOTE['A5'], .7, .9, soft=.004); strike(o, .17, NOTE['E6'], .9, 1.1, soft=.004); strike(o, .17, NOTE['A4'], .3, .8, FELT, .01)
def incoming(o):
    run(o, [('A5', .62), ('E6', .74), ('A6', .8)], .105, ring=.85, soft=.003); strike(o, .21, NOTE['D5'], .3, .6, FELT, .008)
def outgoing(o):
    run(o, [('E6', .75), ('A5', .85)], .125, ring=.72, soft=.003); strike(o, .125, NOTE['A4'], .3, .5, FELT, .008)


LADDER = ['D5', 'E5', 'F5', 'A5', 'B5', 'D6', 'E6', 'F6']
# name: (what it is, seconds, heard at decibels)
CUES = {
    'LaunchChime': (launch, 1.66, -19.5), 'LandedCue': (landed, .62, -30), 'FlightCue': (flight, .72, -36),
    'SavedChime': (saved('A5', 'E6', .95, .10), .82, -24), 'SavedMid': (saved('E5', 'B5', 1.0, .22), .88, -23.5),
    'SavedDeep': (saved('A4', 'E5', 1.15, .42), 1.0, -23),
    'DepositCue': (deposit, .96, -23), 'GoalChime': (goal, 1.18, -21), 'DeleteCue': (delete, .46, -26), 'RestoreCue': (restore, .66, -25),
    'MoonCue': (moon, 1.15, -27), 'ReadyCue': (ready, 1.0, -23), 'CautionCue': (caution, .72, -24), 'RefusedCue': (refused, .3, -27),
    'FestiveCue': (festive, .95, -29), 'BreezeCue': (breeze, 2.2, -32),
    **{f'Pluck{i + 1}': (pluck(name), .42, -30) for i, name in enumerate(LADDER)},
}
# The notices iOS plays: their lengths and peaks are fixed by scripts/check_project.py and LedgerTests.
NOTICES = {'YueJiMoonDrop': (drop, 1.08, 12000), 'YueJiIncoming': (incoming, 1.02, 11000), 'YueJiOutgoing': (outgoing, .84, 11000)}


def finish(o, wet):
    o = room(o, wet)
    fade = int(.09 * RATE)
    for i in range(fade): o[-1 - i] *= .5 - .5 * math.cos(math.pi * i / fade)
    o[0] = o[-1] = 0.0
    return o


def write(path, samples):
    path.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(path), 'wb') as f:
        f.setnchannels(1); f.setsampwidth(2); f.setframerate(RATE); f.writeframes(struct.pack('<%dh' % len(samples), *samples))


def make(job):
    name, folder = job
    if name in NOTICES:
        play, length, top = NOTICES[name]
        o = [0.0] * round(length * RATE); play(o); o = finish(o, .17)
        most = max(map(abs, o)); samples = [round(v * top / most) for v in o]
        path = Path(folder) / (name + '.wav') if folder else ROOT / (name + '.wav')
    else:
        play, length, loud = CUES[name]
        o = [0.0] * round(length * RATE); play(o); o = finish(o, .2 if name in ('LaunchChime', 'MoonCue', 'GoalChime') else .15)
        gain = 10 ** ((loud - heard(o)) / 20)
        gain = min(gain, 15000 / 32767 / max(map(abs, o)))
        samples = [round(v * gain * 32767) for v in o]
        path = Path(folder) / (name + '.wav') if folder else ROOT / 'Assets.xcassets' / (name + '.dataset') / 'cue.wav'
    write(path, samples)
    if name in CUES and not folder:
        (path.parent / 'Contents.json').write_text(json.dumps({'data': [{'filename': 'cue.wav', 'idiom': 'universal'}], 'info': {'author': 'xcode', 'version': 1}}, indent=2) + '\n')
    return f'{name:14} {len(samples) / RATE:.2f} s  peak {max(map(abs, samples)):5}  heard {heard([v / 32767 for v in samples]):.1f} dB'


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--only', choices=[*CUES, *NOTICES], help='Make just one sound.')
    parser.add_argument('--out', help='Write plain WAV files to this folder instead of the app.')
    args = parser.parse_args()
    names = [args.only] if args.only else [*CUES, *NOTICES]
    with ProcessPoolExecutor(4) as pool:
        for line in pool.map(make, [(name, args.out) for name in names]): print(line)
