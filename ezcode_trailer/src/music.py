"""Procedural chiptune soundtrack for the EZCode trailer. 120 BPM, 60s, stereo 44.1k."""
import numpy as np, wave, os

SR = 44100
BPM = 120
BEAT = 60 / BPM          # 0.5s
BAR = BEAT * 4           # 2s
DUR = 60.0
N = int(SR * DUR)
rng = np.random.default_rng(7)

NOTE = {'C':0,'C#':1,'Db':1,'D':2,'D#':3,'Eb':3,'E':4,'F':5,'F#':6,'Gb':6,'G':7,'G#':8,'Ab':8,'A':9,'A#':10,'Bb':10,'B':11}
def hz(name, octave):
    return 440.0 * 2 ** ((NOTE[name] + (octave - 4) * 12 - 9) / 12)

def t_axis(dur):
    return np.arange(int(SR * dur)) / SR

def env_adsr(n, a=0.01, d=0.1, s=0.6, r=0.1):
    a_n, d_n, r_n = int(a*SR), int(d*SR), int(r*SR)
    s_n = max(0, n - a_n - d_n - r_n)
    env = np.concatenate([
        np.linspace(0, 1, max(1, a_n)),
        np.linspace(1, s, max(1, d_n)),
        np.full(s_n, s),
        np.linspace(s, 0, max(1, r_n)),
    ])
    if len(env) < n: env = np.pad(env, (0, n - len(env)))
    return env[:n]

def square(freq, dur, duty=0.5, detune=0.0):
    t = t_axis(dur)
    ph = (freq * t) % 1.0
    w = np.where(ph < duty, 1.0, -1.0)
    if detune:
        ph2 = (freq * (1 + detune) * t) % 1.0
        w = (w + np.where(ph2 < duty, 1.0, -1.0)) / 2
    return w

def triangle(freq, dur):
    t = t_axis(dur)
    ph = (freq * t) % 1.0
    return 4 * np.abs(ph - 0.5) - 1

def saw(freq, dur, detune=0.0):
    t = t_axis(dur)
    w = 2 * ((freq * t) % 1.0) - 1
    if detune:
        w = (w + 2 * ((freq * (1+detune) * t) % 1.0) - 1) / 2
    return w

def lowpass(x, cutoff):
    # simple one-pole
    a = np.exp(-2*np.pi*cutoff/SR)
    y = np.zeros_like(x)
    acc = 0.0
    for i in range(len(x)):
        acc = (1-a)*x[i] + a*acc
        y[i] = acc
    return y

def add_note(bus, start, sig):
    i = int(start * SR)
    j = min(len(bus), i + len(sig))
    if i < len(bus):
        bus[i:j] += sig[:j-i]

def kick(dur=0.28):
    n = int(SR*dur); t = np.arange(n)/SR
    freq = 130 * np.exp(-t*28) + 42
    phase = 2*np.pi*np.cumsum(freq)/SR
    body = np.sin(phase) * np.exp(-t*13)
    click = rng.normal(0, 1, n) * np.exp(-t*180) * 0.25
    return (body + click) * 0.9

def snare(dur=0.22):
    n = int(SR*dur); t = np.arange(n)/SR
    noise = rng.normal(0, 1, n)
    tone = np.sin(2*np.pi*190*t) * np.exp(-t*30)
    return (noise * np.exp(-t*22) * 0.5 + tone * 0.35)

def hat(dur=0.06, open_=False):
    n = int(SR*(dur if not open_ else dur*3))
    t = np.arange(n)/SR
    noise = rng.normal(0, 1, n)
    hp = noise - lowpass(noise, 500)
    return hp * np.exp(-t*(60 if not open_ else 20)) * 0.22

def crash(dur=1.2):
    n = int(SR*dur); t = np.arange(n)/SR
    noise = rng.normal(0, 1, n)
    hp = noise - lowpass(noise, 300)
    return hp * np.exp(-t*3.2) * 0.32

def boom(dur=1.1):
    n = int(SR*dur); t = np.arange(n)/SR
    freq = 90*np.exp(-t*10) + 32
    phase = 2*np.pi*np.cumsum(freq)/SR
    return np.sin(phase) * np.exp(-t*3) * 0.8

# ---------------------------------------------------------------- structure
# chords as (root, octave, [triad])
CH = {
 'Am': ('A',3,['A','C','E']),
 'F':  ('F',3,['F','A','C']),
 'C':  ('C',3,['C','E','G']),
 'G':  ('G',3,['G','B','D']),
 'Fmaj7': ('F',3,['F','A','C','E']),
 'Em': ('E',3,['E','G','B']),
}
PROG = ['Am','F','C','G'] * 30  # per bar, 30 bars

lead   = np.zeros(N)
arp    = np.zeros(N)
bass   = np.zeros(N)
pad    = np.zeros(N)
drums  = np.zeros(N)
fx     = np.zeros(N)

def section_gain(t):
    # intensity by time
    if t < 4: return 0.35
    if t < 12: return 0.55
    if t < 20: return 0.75
    if t < 28: return 0.85
    if t < 34: return 0.95
    if t < 42: return 1.0
    if t < 47: return 0.7
    if t < 52: return 0.85
    return 0.9

# melody phrases (start beat, note, octave, beats)
MEL = [
    (8, 'E',5,1),(10,'A',5,1),(11,'G',5,1),(12,'E',5,2),(15,'C',5,1),
    (16,'D',5,1),(17,'E',5,1),(18,'G',5,2),(20,'E',5,1),(21,'D',5,1),(22,'C',5,2),
    (24,'A',4,1),(25,'C',5,1),(26,'E',5,1),(27,'G',5,1),(28,'A',5,2),(30,'G',5,1),(31,'E',5,1),
    (32,'F',5,2),(34,'E',5,1),(35,'C',5,1),(36,'D',5,2),(38,'G',4,2),
]

# drums per bar
for bar in range(30):
    t0 = bar * BAR
    intensity = section_gain(t0)
    # kicks: four-on-floor when intense
    if t0 >= 4:
        for b in range(4):
            tt = t0 + b*BEAT
            add_note(drums, tt, kick() * (0.7 if intensity < 0.9 else 0.9))
        # extra syncopated kick in rapids
        if 34 <= t0 < 42:
            add_note(drums, t0 + 3.5*BEAT, kick()*0.5)
    # snare on 2 and 4
    if t0 >= 8:
        for b in (1,3):
            add_note(drums, t0 + b*BEAT, snare() * (0.55 + 0.3*intensity))
    # hats 8ths / 16ths
    hat_step = BEAT/2 if t0 < 34 else BEAT/4
    if t0 >= 4:
        k = 0
        tt = t0
        while tt < t0 + BAR - 1e-6:
            add_note(drums, tt, hat(open_=(k % 4 == 2)) * (0.5 + 0.4*intensity))
            tt += hat_step; k += 1
    # crashes on phrase boundaries
    if bar % 4 == 0 and t0 >= 4:
        add_note(fx, t0, crash() * (0.5 + 0.4*intensity))

# bass: 8th notes on chord root
for bar in range(30):
    name = PROG[bar]
    root, octv, triad = CH[name]
    f = hz(root, octv)
    t0 = bar * BAR
    inten = section_gain(t0)
    if t0 < 4:
        continue
    for k in range(8):
        tt = t0 + k*BEAT/2
        dur = BEAT/2*0.9
        sig = triangle(f, dur) * env_adsr(int(SR*dur), 0.002, 0.05, 0.5, 0.05)
        add_note(bass, tt, sig * (0.30 + 0.2*inten))
    # octave pop at end of bar
    add_note(bass, t0 + 3.5*BEAT, triangle(f*2, 0.2)*env_adsr(int(SR*0.2),0.002,0.05,0.4,0.05)*0.18)

# pad: chord tones sustained per bar
for bar in range(30):
    name = PROG[bar]
    root, octv, triad = CH[name]
    t0 = bar * BAR
    inten = section_gain(t0)
    if 34 <= t0 < 42:
        continue
    for k, nm in enumerate(triad):
        f = hz(nm, octv + (1 if k == 2 else 0))
        sig = saw(f, BAR*0.98, detune=0.004) * env_adsr(int(SR*BAR*0.98), 0.05, 0.2, 0.5, 0.3)
        add_note(pad, t0, lowpass(sig, 1200 + 400*inten) * (0.12 + 0.06*inten))

# arpeggio: 16ths through chord tones
for bar in range(30):
    name = PROG[bar]
    root, octv, triad = CH[name]
    t0 = bar * BAR
    inten = section_gain(t0)
    if t0 < 8: continue
    seq = triad + [triad[0]]
    for k in range(16):
        tt = t0 + k*BEAT/4
        nm = seq[k % len(seq)]
        oct_ = octv + 2 + (1 if k % 8 >= 4 else 0)
        f = hz(nm, oct_)
        dur = BEAT/4*0.8
        sig = square(f, dur, 0.25 if k % 2 else 0.125) * env_adsr(int(SR*dur), 0.002, 0.04, 0.25, 0.03)
        add_note(arp, tt, sig * (0.08 + 0.05*inten))

# lead melody
for (b, nm, octv, dur_beats) in MEL:
    t0 = b * BEAT
    f = hz(nm, octv)
    dur = dur_beats * BEAT
    sig = square(f, dur*0.9, 0.4, detune=0.003) * env_adsr(int(SR*dur*0.9), 0.01, 0.08, 0.5, 0.12)
    sig = lowpass(sig, 2600)
    add_note(lead, t0, sig * 0.22)

# title flourish at 52s: big chord + high lead
T_TITLE = 52.0
add_note(fx, T_TITLE, boom(1.4))
add_note(fx, T_TITLE, crash(1.6))
for nm, octv in [('A',4),('C',5),('E',5),('A',5)]:
    sig = square(hz(nm,octv), 1.2, 0.35) * env_adsr(int(SR*1.2), 0.005, 0.1, 0.4, 0.6)
    add_note(lead, T_TITLE + 0.0, sig*0.16)
# FREE stamp hit at 55.1 (title lt 3.1 + 52)
T_FREE = 55.1
add_note(fx, T_FREE, boom(0.7)*0.7)
add_note(fx, T_FREE, snare(0.3)*0.8)
# final hit at 57.5
T_END = 57.5
add_note(fx, T_END, boom(1.8))
add_note(fx, T_END, crash(2.0))
for nm, octv in [('A',3),('E',4),('A',4),('C',5),('E',5)]:
    sig = saw(hz(nm,octv), 2.2, detune=0.005) * env_adsr(int(SR*2.2), 0.01, 0.2, 0.45, 1.2)
    add_note(pad, T_END, lowpass(sig, 2000)*0.10)

# riser into 52 and 34
for (t0, t1) in [(50.0, 52.0), (32.0, 34.0)]:
    n = int(SR*(t1-t0)); t = np.arange(n)/SR
    noise = rng.normal(0, 1, n)
    band = lowpass(noise, 1200) - lowpass(noise, 300)
    sig = band * np.linspace(0, 1, n)**2 * 0.22
    add_note(fx, t0, sig)

# echo on lead
def delay(x, sec, fb=0.35, mix=0.3):
    d = int(sec*SR)
    y = x.copy()
    for k in range(1, 4):
        sh = np.zeros_like(x)
        sh[d*k:] = x[:-d*k] * (fb ** (k-1)) * mix
        y += sh
    return y
lead = delay(lead, BEAT*0.75)
arp = delay(arp, BEAT*0.5, fb=0.25, mix=0.2)

# mix
mono = lead*0.9 + arp*0.8 + bass*0.9 + pad*1.0 + drums*0.95 + fx*0.9
# gentle master compression via tanh
mono = mono / max(1e-6, np.max(np.abs(mono)))
mono = np.tanh(mono * 1.6) / 1.6
# fade in/out
fade_in = int(SR*0.15); fade_out = int(SR*1.2)
mono[:fade_in] *= np.linspace(0,1,fade_in)
mono[-fade_out:] *= np.linspace(1,0,fade_out)**1.5
mono *= 0.92 / max(1e-6, np.max(np.abs(mono)))
# stereo: slight widening of arp/pad via tiny delays
left = mono.copy(); right = mono.copy()
d = int(0.008*SR)
right[d:] = 0.85*mono[d:] + 0.15*mono[:-d]
left[:-d] = 0.85*mono[:-d] + 0.15*mono[d:]
stereo = np.stack([left, right], axis=1)
pcm = np.clip(stereo, -1, 1)
data = (pcm * 32767).astype('<i2')

out = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'audio', 'music.wav')
os.makedirs(os.path.dirname(out), exist_ok=True)
with wave.open(out, 'wb') as w:
    w.setnchannels(2); w.setsampwidth(2); w.setframerate(SR)
    w.writeframes(data.tobytes())
print('wrote', out, f'{DUR}s')
