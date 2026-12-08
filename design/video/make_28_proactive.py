#!/usr/bin/python3
"""The Reddit video for 2.7 going out and 2.8 coming (2026-12-08): the proactive features, the whole
app in the Code theme (dark). make_27_proactive's shots and song, longer: Plan For It, Follow-Through
from the drawer's ideas line, a sign-in in the mail, the traffic and a delivery; then, tagged
"Coming in 2.8", the drawer's four places, Due Today and Edit Job… on a briefing; the film list to end.

  make_28_proactive.py         redde-28-proactive-reddit.mp4 (886×1920), in design/
  make_28_proactive.py small   that, then redde-28-proactive-reddit-small.mp4 (664×1440, under 5 MB)

The takes (take_28p.sh <name> <test> [HH:MM], then `ffmpeg -i <name>.mov -vf fps=30 -c:v libx264
-crf 12 -preset fast -pix_fmt yuv420p cfr-<name>.mov`), all PromoVideoUITests, the status bar at
9:41 but for the two notes that name the afternoon:
  p28-plan      testProactivePlan
  p28-follow    testProactiveFollowThrough  (TEST_RUNNER_PROMO_PAGE=line: from the drawer's ideas line)
  p28-security  testProactiveSecurity
  p28-traffic   testV28Traffic 13:45       (TEST_RUNNER_PROMO_EXPAND=1)
  p28-shipped   testV28Shipped 16:20       (TEST_RUNNER_PROMO_EXPAND=1)
  p28-places    testV28Places
  p28-today     testV28Today
  p28-edit      testV28EditJob
  p28-films     testProactiveFilms
take_28p.sh sets TEST_RUNNER_PROMO_THEME=claudeCode and TEST_RUNNER_PROMO_APPEARANCE=dark. The
agent's replies are canned and the bills, people, places and films made up, as the closing says.
"""
import os, subprocess, sys
from PIL import Image, ImageDraw

SMALL = 'small' in sys.argv[1:]
# `v27`: the cut for 2.7's Reddit post (asked 2026-12-08): no "Coming in 2.8" tags, nor 2.8 at the
# end, and the films left out ("not a core proactive function"): it ends on Due Today, the second
# bill ticked off under the closing words. redde-27-proactive-reddit.mp4 (+ -small).
V27 = 'v27' in sys.argv[1:]
sys.argv = sys.argv[:1]
import make_preview as mp
import make_cool as mc
import make_day as md
import store_cut as sc
import make_27_proactive as m27

V, FPS = mp.V, mp.FPS
W, H = mp.W, mp.H
BAR, BEAT, SLIDE = md.BAR, md.BEAT, md.SLIDE
WHITE, MIST, YELLOW = mc.WHITE, mc.MIST, mc.YELLOW
PURPLE, ORANGE, CORAL, GREEN, TEAL = mc.PURPLE, mc.ORANGE, mc.CORAL, mc.GREEN, mc.TEAL
BLUE, PERIWINKLE = mc.BLUE, mc.PERIWINKLE
spans, laid = m27.spans, m27.laid

NEXT = 'Coming in 2.8'

def sh(take, cut, words, colour, bars, at='bottom', mark=None):
    """A shot: `cut` the take's (start, end) in cfr-<take>.mov, set from frames, or `spans`' (start,
    end, filter); the caption at the foot or the top; `mark` a clock by its bar or the 2.8 tag."""
    a, b, fix = cut if len(cut) == 3 else (*cut, None)
    return take, a, b, words, colour, bars, fix, at, mark


SHOTS = [
    sh('p28-plan', (60.4, 63.2), m27.PLAN, PURPLE, 1),
    sh('p28-plan', (65.2, 71.0), m27.PICK, YELLOW, 2),
    sh('p28-plan', (77.7, 83.5), m27.DONE, GREEN, 2),
    # The ideas line tapped, then the deck: the bill, the passport and the meeting each taken with Do
    # It (the trip to the chat and back between them left out), and the meeting's brief.
    sh('p28-follow', spans((29.6, 33.0), (39.5, 40.9), (55.4, 57.1), (71.6, 73.5), (76.4, 78.0)),
       ('It follows through', 'Bills, renewals and meetings, from the ideas line.'), ORANGE, 4),
    sh('p28-security', spans((30.9, 33.9), (37.7, 40.8)), ('Was this you?', 'It flags odd sign-ins in your mail.'), CORAL, 2, 'top'),
    sh('p28-traffic', spans((29.7, 31.5), (33.7, 34.7)), ('Time to go', 'It re-checks the traffic first.'), BLUE, 1, mark='1:45 PM'),
    sh('p28-shipped', spans((29.6, 31.4), (33.4, 34.4)), ('It shipped!', 'It watches your deliveries.'), TEAL, 1, mark='4:20 PM'),
    sh('p28-places', spans((29.4, 32.4), (34.8, 35.4), (36.5, 38.9)),
       ('Four places', 'Today, Lists, Goals and Work in the drawer.'), BLUE, 2, mark=NEXT),
    sh('p28-today', spans((28.7, 31.6), (34.1, 35.3), (37.2, 38.5)),
       ('Due Today', 'Bills and list items. Tick them off right there.'), GREEN, 2, mark=NEXT),
    sh('p28-edit', spans((31.6, 33.4), (36.1, 37.1)), ('Edit Job…', 'Long-press a briefing to change it.'), PERIWINKLE, 1, 'top', NEXT),
    sh('p28-edit', spans((37.4, 38.4), (43.2, 44.1), (44.8, 45.7)), ('Any day, any time', 'What it asks, too. Or pause it.'), PERIWINKLE, 1, mark=NEXT),
]
# Shots out of one take cross-fade; a new take slides in (the last, the closing).
KINDS = ['fade', 'fade', 'fade', 'slideleft', 'slideleft', 'slideleft', 'slideleft', 'slideleft', 'slideleft',
         'slideleft', 'fade', 'slideleft']
TITLE_TAKE = ('p28-plan', 55.4, 59.4)
END_TAKE = ('p28-films', 29.4)      # the film list, Northbound ticked about 0.9 s in, into Watched
if V27:
    # No 2.8 tag on any shot; Edit Job before Due Today, whose take runs on under the closing (the
    # water bill ticked at 38.0 s, 1.6 s in, as the words come), so the two cross-fade.
    SHOTS = [s[:8] + (None if s[8] == NEXT else s[8],) for s in SHOTS]
    SHOTS = SHOTS[:7] + [SHOTS[7], SHOTS[9], SHOTS[10]] + [
        sh('p28-today', spans((28.7, 31.6), (34.1, 36.9)), ('Due Today', 'Bills and list items. Tick them off right there.'), GREEN, 2)]
    KINDS = ['slideleft', 'fade', 'fade', 'slideleft', 'slideleft', 'slideleft', 'slideleft', 'slideleft', 'slideleft',
             'fade', 'slideleft', 'fade']
    END_TAKE = ('p28-today', 36.4)     # 4.65 s, to 41.05: the test closes the app at 41.3
    # It opens on the bots in the drawer (his ask, 12-08), the title's words over them, before Lists
    # is tapped (make_28_new's opening); the plan's first shot shows the message sent.
    TITLE_TAKE = ('p28-places', 26.0, 30.0)

TITLE_BARS, END_BARS = 2, 2
END_WORDS = SLIDE + 1.1
LANDS_AT = [BAR * (TITLE_BARS + sum(s[5] for s in SHOTS[:i])) for i in range(len(SHOTS))]
END_AT = BAR * (TITLE_BARS + sum(s[5] for s in SHOTS)) - SLIDE
TOTAL = END_AT + SLIDE + BAR * END_BARS - 0.6
P = 'v27r' if V27 else 'v28p'
OUT = 'redde-27-proactive-reddit.mp4' if V27 else 'redde-28-proactive-reddit.mp4'
SMALL_OUT = 'redde-27-proactive-reddit-small.mp4' if V27 else 'redde-28-proactive-reddit-small.mp4'
SMALL_PRINT = 'Sample data; replies scripted for this video.'
md.P, md.TOTAL = P, TOTAL


def band(path, words, colour, at='bottom', mark=None):
    """store_cut.band's caption, with a clock by its bar (a time of the afternoon) or, for what's in
    the next update, a small tag there instead: `NEXT` in a pill of the caption's colour."""
    clock = mark if mark and mark != NEXT else None
    sc.band(path, words, colour, W, H, clock=clock, at=at)
    im = Image.open(path).convert('RGBA')
    if at == 'top':
        # Under the status bar a pale bubble can sit where the line under the big words falls:
        # a deeper scrim there, so the words stay on dark.
        ground = sc.scrim(W, H, 'top', depth=640, solid=0.92)
        ground.alpha_composite(im)
        im = ground
    if mark != NEXT:
        im.save(path)
        return
    d = ImageDraw.Draw(im)
    size = 88                                       # where store_cut.band put the bar
    while d.textlength(words[0], font=mp.font(size, 'Bold')) > W - 112: size -= 4
    below = round(size * 1.24) + 6 + 44
    top = (H - 118 - below - 40) if at == 'bottom' else 150
    f = mp.font(26, 'Semibold')
    text = NEXT.upper()
    x0, mid = 56 + 2 + 110 + 20, top + 7
    tw = d.textlength(text, font=f) + 4 * len(text) * 0.06
    pill = tuple(round(i * 0.76 + c * 0.24) for i, c in zip(mc.INK, colour)) + (255,)   # solid: nothing shows through
    d.rounded_rectangle((x0, mid - 21, x0 + tw + 32, mid + 21), 21, fill=pill, outline=colour + (255,), width=2)
    d.text((x0 + 16, mid), text, font=f, fill=colour + (255,), anchor='lm')
    im.save(path)


def title(t):
    """"Tell it what / you're up to.", a line a beat, over the iPhone's keyboard (the message being
    typed left in the clear)."""
    f1, f2 = mp.font(92, 'Bold'), mp.font(104, 'Bold')
    y = H - 620
    return sc.words_over(W, H, t, [('Tell it what', f1, WHITE, y), ('you’re up to.', f2, YELLOW, y + 124)],
                         start=BEAT, beat=BEAT, shown=0.15, depth=700)


GROUND = {}


def ending(t):
    """Over the film list, a film ticked off into Watched first: the name, the promise, which
    version has what, a line a beat, and the small print, from the top of the screen."""
    y = 150
    if 'scrim' not in GROUND: GROUND['scrim'] = sc.scrim(W, H, 'top', depth=900, solid=0.97)
    lines = [('Redde', mp.font(120, 'Bold'), WHITE, y),
             ('It gets ahead of your day.', mp.font(56, 'Semibold'), YELLOW, y + 168),
             ('Version 2.7 is out now.' if V27 else '2.7 is out now. 2.8 is next.', mp.font(42, 'Semibold'), MIST, y + 250),
             (SMALL_PRINT, mp.font(28, 'Regular'), MIST, y + 320)]
    return laid(t, lines, END_WORDS, BEAT * 0.8, END_WORDS - 0.3, ground=GROUND['scrim'])


def small(src, out):
    """The same at 664×1440 and a set rate, two passes, to come in under 5 MB."""
    log = f'{V}/{P}-2pass'
    base = ['ffmpeg', '-v', 'error', '-y', '-i', src, '-vf', 'scale=664:1440:flags=lanczos', '-c:v', 'libx264',
            '-preset', 'slow', '-b:v', '560k', '-pix_fmt', 'yuv420p', '-passlogfile', log]
    subprocess.run(base + ['-pass', '1', '-an', '-f', 'mp4', '/dev/null'], check=True)
    subprocess.run(base + ['-pass', '2', '-c:a', 'aac', '-b:a', '64k', '-movflags', '+faststart', out], check=True)
    for f in os.listdir(V):
        if f.startswith(f'{P}-2pass'): os.remove(os.path.join(V, f))


def main():
    take, a, b = TITLE_TAKE
    segs = [sc.page(f'{V}/{P}-title.mp4', f'{V}/cfr-{take}.mov', a, b, BAR * TITLE_BARS, title, W, H, f'{P}-title')]
    for i, (take, a, b, words, colour, bars, fix, at, mark) in enumerate(SHOTS):
        png = f'{V}/{P}-band{i}.png'
        band(png, words, colour, at, mark)
        segs.append(sc.shot(f'{V}/{P}-seg{i}.mp4', f'{V}/cfr-{take}.mov', a, b, BAR * bars + SLIDE, png, W, H, fix=fix))
    take, a = END_TAKE
    segs.append(sc.page(f'{V}/{P}-end.mp4', f'{V}/cfr-{take}.mov', a, a + TOTAL - END_AT, TOTAL - END_AT, ending, W, H, f'{P}-end'))
    lands_at = LANDS_AT + [END_AT + SLIDE]
    swishes = [at - SLIDE - 0.05 for at, kind in zip(lands_at, KINDS) if kind != 'fade']
    lands = [(n * BEAT + 0.02, note) for n, note in ((1, 64), (2, 67))]   # the title's words
    cues = {'groove': BAR * TITLE_BARS, 'quiet': END_AT, 'back': END_AT - 0.3, 'outro': END_AT + SLIDE}
    sound = md.soundtrack([], [], cues, lands, boings=[], pops=[], swishes=swishes)
    out = os.path.normpath(f'{V}/../{OUT}')
    sc.assemble(out, segs, KINDS, lands_at, sound)
    print(f'{out}  {TOTAL:.2f}s')
    if SMALL:
        small_out = os.path.normpath(f'{V}/../{SMALL_OUT}')
        small(out, small_out)
        print(f'{small_out}  {os.path.getsize(small_out) / 1e6:.2f} MB')


if __name__ == '__main__':
    main()
