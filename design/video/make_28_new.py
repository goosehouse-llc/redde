#!/usr/bin/python3
"""What's new in 2.8 (2026-12-08), in the Code theme (dark): the drawer's four places, the lists'
new looks, a film looked up, goals as a trail, Work's tabs, Due Today, designs drawn in the chat,
what waits on you in one list, a message made a routine, and Settings searched to the Default bot.
make_28_proactive's captions and song.

  make_28_new.py          redde-28-reddit.mp4 (886×1920, about 57 s), in design/
  make_28_new.py small    that, then redde-28-reddit-small.mp4 (664×1440, under 5 MB)
  make_28_new.py store    redde-28-app-preview-iphone.mp4 (886×1920, under 30 s, full frame: the
                          README's App Store rules, so no drawn icon at the end)

The takes, as make_28_proactive's (take_28p.sh <name> <test>, at 9:41, then the CFR copy), all
PromoVideoUITests:
  p28-places    testV28Places         n28-shelf     testV28Shelf        n28-film      testV28FilmLookUp
  n28-house     testV28House          n28-goal      testV28Goal         n28-work      testV28Work
  p28-today     testV28Today          n28-design    testV28Design       n28-waiting   testV28Waiting
  n28-routine   testV28Routine        n28-settings  testV28Settings
n28-work was taken at 11:02 (take_28p.sh n28-work testV28Work 11:02): Planned's times and "in 10 min"
count from the real clock, so the status bar there matches the time the take was made.
The lists, goals, films, bills and chats are made up, as the closing's small print says.
"""
import os, sys
from PIL import Image, ImageDraw

MODES = set(sys.argv[1:])
sys.argv = sys.argv[:1]
import make_preview as mp
import make_cool as mc
import make_day as md
import store_cut as sc
import make_28_proactive as m28

V, FPS = mp.V, mp.FPS
W, H = mp.W, mp.H
BAR, BEAT, SLIDE = md.BAR, md.BEAT, md.SLIDE
WHITE, MIST, YELLOW = mc.WHITE, mc.MIST, mc.YELLOW
PURPLE, ORANGE, CORAL, GREEN, TEAL, BLUE, PERIWINKLE = mc.PURPLE, mc.ORANGE, mc.CORAL, mc.GREEN, mc.TEAL, mc.BLUE, mc.PERIWINKLE
spans, laid, sh = m28.spans, m28.laid, m28.sh
STORE = 'store' in MODES

PLACES = ('Four places', 'Today, Lists, Goals and Work, in the drawer.')
SHELF = ('A shelf of posters', 'Swipe through your watch list.')
STUBS = ('Or ticket stubs', 'Tear one off when you’ve seen it.')
FILM = ('Look a film up', 'TMDb, Wikipedia, or where to watch it.')
HOUSE = ('To-dos your way', 'By day, on a notepad, or as a week.')
GOAL = ('Goals as a trail', 'How far you’ve come, and what’s next.')
WORK = ('Work', 'What’s planned, the board, and what they made.')
TODAY = ('Due Today', 'Bills and list items. Tick them off right there.')
DESIGN = ('Designs in the chat', 'Drawn right there. Flip it, save it, print it.')
WAITING = ('All that waits on you', 'From every chat, in one place.')
ROUTINE = ('Make it a routine', 'Long-press something you asked.')
SEARCH = ('Search Settings', 'Land right on the row, like Default bot.')

# The shots: (take, cut, caption, colour, bars), cut points set from frames.
def cut(name):
    return {
        'places': sh('p28-places', (29.9, 32.7), PLACES, BLUE, 1),
        'shelf': sh('n28-shelf', (28.8, 34.0), SHELF, PURPLE, 2),
        'stubs': sh('n28-shelf', spans((45.6, 46.4), (49.4, 51.5)), STUBS, ORANGE, 1),
        'film': sh('n28-film', (29.6, 32.4), FILM, YELLOW, 1),
        'house': sh('n28-house', spans((27.0, 29.2), (41.9, 44.1), (58.9, 60.7)), HOUSE, GREEN, 2),
        'house1': sh('n28-house', spans((27.6, 29.0), (42.0, 43.4)), ('To-dos your way', 'By day, or on a notepad.'), GREEN, 1),
        'goal': sh('n28-goal', GOAL_CUT, GOAL, TEAL, 2),
        'work': sh('n28-work', WORK_CUT, WORK, PERIWINKLE, 2),
        'today': sh('p28-today', spans((29.0, 31.9), (34.4, 35.6), (37.5, 38.8)), TODAY, GREEN, 2),
        'today1': sh('p28-today', spans((29.7, 31.3), (34.4, 35.6)), TODAY, GREEN, 1),
        'design': sh('n28-design', spans((27.0, 28.6), (29.7, 31.6), (32.7, 33.8), (35.4, 36.8)), DESIGN, CORAL, 2),
        'waiting': sh('n28-waiting', WAITING_CUT, WAITING, ORANGE, 1),
        'routine': sh('n28-routine', ROUTINE_CUT, ROUTINE, YELLOW, 1),
        'search': sh('n28-settings', spans((31.4, 33.6), (38.1, 39.9), (42.4, 43.0), (45.7, 46.8)), SEARCH, BLUE, 2),
    }[name]


GOAL_CUT = spans((27.8, 31.4), (39.5, 41.3))           # the goal opened, then down to Sol's last check-in
WORK_CUT = spans((27.2, 31.4), (33.6, 35.2))   # Planned, Board, Made (status bar at 11:02, as Planned's times are)
WAITING_CUT = (27.6, 30.6)        # the question on top, then "1 more" opened to the command
ROUTINE_CUT = spans((28.3, 29.9), (33.7, 35.5))        # the menu on your own message, then the routine's sheet
REDDIT = ['places', 'shelf', 'stubs', 'film', 'house', 'goal', 'work', 'today', 'design', 'waiting', 'routine', 'search']
STORE_SHOTS = ['places', 'shelf', 'house1', 'goal', 'today1', 'design']
TITLE_TAKE = ('p28-places', 26.0, 30.0)     # the drawer, before Lists is tapped
END_BARS = 2
END_TAKE = ('p28-today', 23.0)          # the drawer, before Today is tapped
SMALL_PRINT = 'Sample data for this video.'
ICON = os.path.normpath(f'{V}/../../Echo/Resources/Assets.xcassets/AppIconCodeBlue.appiconset/AppIcon-1024.png')


def title_words(lines):
    """A title's lines coming in a beat apiece over a scrim from the foot (the drawer above them)."""
    def draw(t):
        return sc.words_over(W, H, t, lines, start=BEAT, beat=BEAT, shown=0.15, depth=760)
    return draw


def reddit_title():
    y = H - 600
    return title_words([('What’s new', mp.font(96, 'Bold'), WHITE, y), ('in 2.8', mp.font(132, 'Bold'), YELLOW, y + 124)])


def store_title():
    y = H - 560
    return title_words([('Your day,', mp.font(96, 'Bold'), WHITE, y), ('in four places.', mp.font(96, 'Bold'), YELLOW, y + 118)])


_icon = {}


def icon(size):
    """The Code Blue app icon, `size` px, its corners rounded as the Home Screen's are."""
    if size not in _icon:
        im = Image.open(ICON).convert('RGBA').resize((size, size), Image.LANCZOS)
        mask = Image.new('L', (size * 4, size * 4), 0)
        ImageDraw.Draw(mask).rounded_rectangle((0, 0, size * 4 - 1, size * 4 - 1), round(size * 4 * 0.225), fill=255)
        im.putalpha(mask.resize((size, size), Image.LANCZOS))
        _icon[size] = im
    return _icon[size]


GROUND = {}


def reddit_ending(at):
    """The Code Blue icon dropping in, then Redde 2.8, coming soon, and the small print, from the top
    of the screen over the last shot's footage."""
    def draw(t):
        if 'scrim' not in GROUND: GROUND['scrim'] = sc.scrim(W, H, 'top', depth=1180, solid=0.97)
        y = 150 + 250
        lines = [('Redde 2.8', mp.font(120, 'Bold'), WHITE, y),
                 ('Coming soon.', mp.font(56, 'Semibold'), YELLOW, y + 168),
                 ('With a new icon: Code Blue.', mp.font(42, 'Semibold'), MIST, y + 250),
                 (SMALL_PRINT, mp.font(28, 'Regular'), MIST, y + 320)]
        im = laid(t, lines, at + BEAT, BEAT * 0.8, at - 0.3, ground=GROUND['scrim'])
        if im is None: return None
        u = mp.ease((t - at) / 0.35)
        if u > 0:
            size = 220
            pic = icon(size)
            if u < 1: pic = pic.copy(); pic.putalpha(pic.getchannel('A').point(lambda v: int(v * u)))
            im.alpha_composite(pic, (round((W - size) / 2), round(150 + 10 - 40 * (1 - u))))
        return im
    return draw


def store_ending(at):
    """The name and the promise over the app's own footage, a line a beat (no drawn icon: the App
    Store's rule)."""
    def draw(t):
        if 'scrim' not in GROUND: GROUND['scrim'] = sc.scrim(W, H, 'top', depth=860, solid=0.97)
        y = 150
        lines = [('Redde', mp.font(120, 'Bold'), WHITE, y),
                 ('Every AI agent, one app.', mp.font(56, 'Semibold'), YELLOW, y + 168),
                 ('With your lists, goals and day.', mp.font(42, 'Semibold'), MIST, y + 250),
                 (SMALL_PRINT, mp.font(28, 'Regular'), MIST, y + 320)]
        return laid(t, lines, at, BEAT * 0.8, at - 0.3, ground=GROUND['scrim'])
    return draw


def build(shots, kinds, title_bars, title_take, title, end_take, ending, out, limit=None):
    """The title, the shots on their bars and the closing, with make_28_proactive's song."""
    lands_at = [BAR * (title_bars + sum(s[5] for s in shots[:i])) for i in range(len(shots))]
    end_at = BAR * (title_bars + sum(s[5] for s in shots)) - SLIDE
    total = end_at + SLIDE + BAR * END_BARS - 0.6
    if limit and total > limit: raise SystemExit(f'{total:.2f}s: over {limit} s')
    P = 'v28n-store' if STORE else 'v28n'
    md.P, md.TOTAL = P, total
    take, a, b = title_take
    segs = [sc.page(f'{V}/{P}-title.mp4', f'{V}/cfr-{take}.mov', a, b, BAR * title_bars, title, W, H, f'{P}-title')]
    for i, (take, a, b, words, colour, bars, fix, at, mark) in enumerate(shots):
        png = f'{V}/{P}-band{i}.png'
        m28.band(png, words, colour, at, mark)
        segs.append(sc.shot(f'{V}/{P}-seg{i}.mp4', f'{V}/cfr-{take}.mov', a, b, BAR * bars + SLIDE, png, W, H, fix=fix))
    take, a = end_take
    segs.append(sc.page(f'{V}/{P}-end.mp4', f'{V}/cfr-{take}.mov', a, a + total - end_at, total - end_at, ending(SLIDE + 0.3), W, H, f'{P}-end'))
    lands_at = lands_at + [end_at + SLIDE]
    swishes = [at - SLIDE - 0.05 for at, kind in zip(lands_at, kinds) if kind != 'fade']
    lands = [(n * BEAT + 0.02, note) for n, note in ((1, 64), (2, 67))]   # the title's words
    cues = {'groove': BAR * title_bars, 'quiet': end_at, 'back': end_at - 0.3, 'outro': end_at + SLIDE}
    sound = md.soundtrack([], [], cues, lands, boings=[], pops=[], swishes=swishes)
    out = os.path.normpath(f'{V}/../{out}')
    sc.assemble(out, segs, kinds, lands_at, sound)
    print(f'{out}  {total:.2f}s')
    return out


def kinds_for(names):
    """A new take slides in; the next stretch of the same take cross-fades (the closing slides)."""
    takes = ['title'] + [cut(n)[0] for n in names]
    first = 'fade' if takes[1] == TITLE_TAKE[0] else 'slideleft'
    return [first] + ['fade' if a == b else 'slideleft' for a, b in zip(takes[1:], takes[2:])] + ['slideleft']


def main():
    if STORE:
        names = STORE_SHOTS
        build([cut(n) for n in names], kinds_for(names), 1, TITLE_TAKE, store_title(), END_TAKE, store_ending,
              'redde-28-app-preview-iphone.mp4', limit=29.8)
        return
    names = REDDIT
    out = build([cut(n) for n in names], kinds_for(names), 2, TITLE_TAKE, reddit_title(), END_TAKE, reddit_ending,
                'redde-28-reddit.mp4')
    if 'small' in MODES:
        small_out = os.path.normpath(f'{V}/../redde-28-reddit-small.mp4')
        m28.small(out, small_out)
        print(f'{small_out}  {os.path.getsize(small_out) / 1e6:.2f} MB')


if __name__ == '__main__':
    main()
