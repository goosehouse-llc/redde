# make_27_proactive.py ipad: the iPad's cut points (exec'd by it). The same three tests on the 13" iPad
# simulator "Redde proactive video 11-23 iPad" (2026-11-23), each cut set from its marks and frames.
TI = 'ipad-p27-'
DECK = spans((47.90, 50.35), (58.75, 61.05), (69.45, 71.75), (74.85, 75.75))
SHOTS = [
    (TI + 'plan', 72.3, 75.1, PLAN, PURPLE, 1, None),
    (TI + 'plan', 77.2, 83.2, PICK, YELLOW, 2, None),
    (TI + 'plan', 93.2, 99.0, DONE, GREEN, 2, None),
    (TI + 'follow', DECK[0], DECK[1], FOLLOW, ORANGE, 3, DECK[2]),
]
TITLE_TAKE = (TI + 'plan', 66.5, 70.5)
# The film list (retaken 11-24): Northbound ticked 0.9 s in, into Watched, which shows without a scroll.
END_TAKE = (TI + 'films', 33.1)
END_SPANS = None
