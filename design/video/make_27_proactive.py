#!/usr/bin/python3
"""The 2.7 App Preview about being proactive (2026-11-23): tell your agent what you're up to and it
works out how to help, follows through, and stays quiet until something needs you. Full frame
(store_cut.py's rule: the screen capture edge to edge, the words laid over it), a shot on the bars
of the deep song, as make_27's.

  make_27_proactive.py        redde-27-proactive-app-preview-iphone.mp4 (886×1920), in design/
  make_27_proactive.py ipad   redde-27-proactive-app-preview-ipad.mp4 (1200×1600), v27p_ipad_cuts.py

The takes (take_27p.sh <name> <test>, then `ffmpeg -i <name>.mov -vf fps=30 -c:v libx264 -crf 12
-preset fast -pix_fmt yuv420p cfr-<name>.mov`), from `-echo.demoDay plan|followthrough|films`:
  p27-plan    PromoVideoUITests.testProactivePlan
  p27-follow  PromoVideoUITests.testProactiveFollowThrough
  p27-films   PromoVideoUITests.testProactiveFilms (the closing's footage, at the default text size)
(`ipad-` before the name for the iPad's.) The agent's replies are canned and the bills, people,
trips and films made up, as the closing's small print says; the plan card, the idea deck and the
film list are the app's own.
"""
import os, sys
from PIL import Image, ImageDraw

IPAD = 'ipad' in sys.argv[1:]
sys.argv = sys.argv[:1]
import make_preview as mp
import make_cool as mc
import make_day as md
import store_cut as sc

V, FPS = mp.V, mp.FPS
W, H = (1200, 1600) if IPAD else (mp.W, mp.H)
S = 1.2 if IPAD else 1.0
BAR, BEAT, SLIDE = md.BAR, md.BEAT, md.SLIDE
WHITE, MIST, YELLOW = mc.WHITE, mc.MIST, mc.YELLOW
PURPLE, ORANGE, CORAL, GREEN, TEAL = mc.PURPLE, mc.ORANGE, mc.CORAL, mc.GREEN, mc.TEAL

PLAN = ('It works out how to help', 'A few things it can do, now or later.')
PICK = ('You pick', 'Tick what you want, tap Do These.')
DONE = ('It gets to work', 'What’s for later comes back when it’s time.')
FOLLOW = ('It follows through', 'Bills, renewals and meetings.')


def spans(*kept):
    """A take's stretches run together (the still waits between swipes left out): where it starts,
    where it would end with them gone, and the filter (`store_cut.shot`'s `fix`)."""
    a = kept[0][0]
    keep = '+'.join(f'between(t,{s - a:.3f},{e - a:.3f})' for s, e in kept)
    return a, a + sum(e - s for s, e in kept), f"select='{keep}',setpts=N/{FPS}/TB"


# The deck, three cards: each read, then taken with Do It (swiped right, under its green stamp). Left
# out: the trip to the chat and back between cards, part of each drag's hold, and the wait for the
# last answer.
DECK = spans((48.70, 50.80), (51.12, 51.59), (63.55, 65.50), (65.78, 66.25),
             (76.75, 78.90), (79.13, 79.62), (82.30, 83.35))

# (take, start, end, caption, colour, bars, fix): start and end in cfr-<take>.mov, set from frames.
SHOTS = [
    ('p27-plan', 32.6, 35.4, PLAN, PURPLE, 1, None),
    ('p27-plan', 37.2, 42.9, PICK, YELLOW, 2, None),
    ('p27-plan', 50.3, 56.1, DONE, GREEN, 2, None),
    ('p27-follow', DECK[0], DECK[1], FOLLOW, ORANGE, 3, DECK[2]),
]
TITLE_TAKE = ('p27-plan', 27.4, 31.4)
END_TAKE = ('p27-films', 43.1)      # the film list (retaken 11-24), Northbound ticked 0.9 s in, into Watched
END_SPANS = None                    # or the closing's stretches of that take, run together
if IPAD:
    exec(open(os.path.join(V, 'v27p_ipad_cuts.py')).read())   # SHOTS, TITLE_TAKE, END_TAKE for ipad-p27-*

TITLE_BARS, END_BARS = 2, 2
END_WORDS = SLIDE + 1.1     # the stamp lands first, then the closing's words
LANDS_AT = [BAR * (TITLE_BARS + sum(s[5] for s in SHOTS[:i])) for i in range(len(SHOTS))]
END_AT = BAR * (TITLE_BARS + sum(s[5] for s in SHOTS)) - SLIDE
TOTAL = END_AT + SLIDE + BAR * END_BARS - 0.6
P = 'v27p-ipad' if IPAD else 'v27p'
OUT = f'redde-27-proactive-app-preview-{"ipad" if IPAD else "iphone"}.mp4'
SMALL_PRINT = 'Sample data; replies scripted for this video.'
md.P, md.TOTAL = P, TOTAL             # the soundtrack reads these from its own module


def laid(t, lines, start, beat, shown, ground=None, cx=None):
    """Lines of (text, font, colour, y) coming in a beat apiece, centred on `cx`, over `ground` (a
    scrim, faded in from `shown`) or straight on the footage. `store_cut.words_over`'s, for words
    that sit somewhere other than the foot of the whole frame."""
    a = mp.ease((t - shown) / 0.3)
    if a <= 0: return None
    im = ground.copy() if ground else Image.new('RGBA', (W, H), (0, 0, 0, 0))
    if ground and a < 1: im.putalpha(im.getchannel('A').point(lambda v: int(v * a)))
    cx = W / 2 if cx is None else cx
    for n, (text, f, colour, y) in enumerate(lines):
        u = mp.ease((t - start - n * beat) / 0.2)
        if u <= 0: continue
        layer = Image.new('RGBA', (W, H), (0, 0, 0, 0)); ld = ImageDraw.Draw(layer)
        ld.text((cx - ld.textlength(text, font=f) / 2, y + 24 * (1 - u)), text, font=f, fill=colour + (255,))
        layer.putalpha(layer.getchannel('A').point(lambda v: int(v * u)))
        im.alpha_composite(layer)
    return im


def title(t):
    """"Tell it what / you're up to.", a line a beat, the message being typed left in the clear:
    over the iPhone's keyboard, and on the iPad in the empty middle of the chat, beside the list."""
    if IPAD:
        f1, f2 = mp.font(84, 'Bold'), mp.font(98, 'Bold')
        return laid(t, [('Tell it what', f1, WHITE, 800), ('you’re up to.', f2, YELLOW, 908)], BEAT, BEAT, 0.15, cx=W * 0.665)
    f1, f2 = mp.font(92, 'Bold'), mp.font(104, 'Bold')
    y = H - 620
    return sc.words_over(W, H, t, [('Tell it what', f1, WHITE, y), ('you’re up to.', f2, YELLOW, y + 124)],
                         start=BEAT, beat=BEAT, shown=0.15, depth=700)


GROUND = {}


def ending(t):
    """Over the film list, a film ticked off into Watched first: then the name and the promise, a
    line a beat, and the small print. On the iPhone from the top of the screen, the stamped row
    being at the foot; on the iPad under the page's sheet."""
    y, k = (H - 392, 0.86) if IPAD else (150, 1.0)
    at, depth = ('bottom', 480) if IPAD else ('top', 860)
    if 'scrim' not in GROUND: GROUND['scrim'] = sc.scrim(W, H, at, depth=depth, solid=0.9 if IPAD else 0.97)   # (the list's title is under the iPhone's words)
    lines = [('Redde', mp.font(round(120 * k), 'Bold'), WHITE, y),
             ('It gets ahead of your day.', mp.font(round(56 * k), 'Semibold'), YELLOW, y + round(168 * k)),
             ('Quiet until something needs you.', mp.font(round(42 * k), 'Semibold'), MIST, y + round(250 * k)),
             (SMALL_PRINT, mp.font(round(28 * k), 'Regular'), MIST, y + round(320 * k))]
    return laid(t, lines, END_WORDS, BEAT * 0.8, END_WORDS - 0.3, ground=GROUND['scrim'])


def end_source():
    """The closing's footage and where it starts: the take, or its END_SPANS run together."""
    take, a = END_TAKE
    if not END_SPANS: return f'{V}/cfr-{take}.mov', a
    start, _, keep = spans(*END_SPANS)
    out = f'{V}/{P}-endsrc.mov'
    mp.run(['ffmpeg', '-v', 'error', '-y', '-ss', str(start), '-i', f'{V}/cfr-{take}.mov', '-vf', keep, '-an',
            '-c:v', 'libx264', '-crf', '12', '-preset', 'fast', '-pix_fmt', 'yuv420p', out])
    return out, 0


def main():
    take, a, b = TITLE_TAKE
    segs = [sc.page(f'{V}/{P}-title.mp4', f'{V}/cfr-{take}.mov', a, b, BAR * TITLE_BARS, title, W, H, f'{P}-title')]
    for i, (take, a, b, words, colour, bars, fix) in enumerate(SHOTS):
        png = f'{V}/{P}-band{i}.png'
        sc.band(png, words, colour, W, H, scale=S)
        segs.append(sc.shot(f'{V}/{P}-seg{i}.mp4', f'{V}/cfr-{take}.mov', a, b, BAR * bars + SLIDE, png, W, H, fix=fix))
    source, a = end_source()
    segs.append(sc.page(f'{V}/{P}-end.mp4', source, a, a + TOTAL - END_AT, TOTAL - END_AT, ending, W, H, f'{P}-end'))
    lands_at = LANDS_AT + [END_AT + SLIDE]
    # Within the plan's one take the shots cross-fade; a new scene slides in.
    kinds = ['fade', 'fade', 'fade', 'slideleft', 'slideleft']
    swishes = [at - SLIDE - 0.05 for at, kind in zip(lands_at, kinds) if kind != 'fade']
    lands = [(n * BEAT + 0.02, note) for n, note in ((1, 64), (2, 67))]   # the title's words
    cues = {'groove': BAR * TITLE_BARS, 'quiet': END_AT, 'back': END_AT - 0.3, 'outro': END_AT + SLIDE}
    sound = md.soundtrack([], [], cues, lands, boings=[], pops=[], swishes=swishes)
    out = os.path.normpath(f'{V}/../{OUT}')
    sc.assemble(out, segs, kinds, lands_at, sound)
    print(f'{out}  {TOTAL:.2f}s  (full frame)')
    if TOTAL > 29.8: raise SystemExit('over the App Store’s 30 s')


if __name__ == '__main__':
    main()
