# Changelog

What changed in each version of the Redde plugin (`redde-push`). Redde offers an update, in
Settings › Redde Plugin, to a Hermes whose plugin is older than the one the app goes with.

## 1.67.0 (2026-12-14)

- Cards come through whole from models that keep strictly to the tool's definition. Hermes sends a
  list of objects with no fields named as objects that can hold nothing, so such a model filled a
  home card's devices as `[{}]` and could never send a conversion's amount, a recipe's ingredients
  or a flight's legs. The definition now names every field of every card (with no words about them,
  about a thousand tokens more a prompt). This is a fix first made by hand on one server on
  2026-11-21, and lost to every update since.
- A conversion between units of three letters (mph, psi, tsp, qts, min…) is no longer taken for
  money and refused for want of a rate: only real currency codes are, as in the app.
- "1,000" is a thousand, not 1, and reaches the app as a number.
- A card's list sent as one object (an agenda's `events`, `places`, an inbox's emails) is shown as
  a list of one, where the tool failed before. An inbox pile written in words ("Needs Reply") is
  shown, and a card's `type` in capitals reaches the app in small letters.
- Products sent with only a checklist's `text`, or as a choice's `options`, are shown as products,
  and a film or series in `text` is shown under its title.
- An approval asked in a Hermes Desktop chat on Hermes 1.0 can be answered from the phone again
  (GitHub issue 97). Desktop names no surface, and Hermes 1.0 names such a chat by its own process's
  platform, "cli" (1.0.3) or "local" (1.0.4), so the note came with no Approve button. Those names
  count only in the gateway or `hermes serve`; a terminal's own Hermes still can't be answered from
  the phone.
- Done on an idea's card checks off what it was about. An idea can name the to-do or reminder it is
  about (`suggest_to_user`'s `item`). Done ticks that reminder off in the phone's Reminders and that
  item on a Redde list (`ideas done`). For a week after, no idea like it is offered, and a run that
  offers ideas is told, so it ticks off one still open somewhere only the agent reaches. Before,
  Done only put the card away, and the same idea came back the next morning.

## 1.66.0 (2026-12-11)

- A map card can be a trip: a route with stops on the way (`via`, in order, up to 10), as for a
  road trip. Redde numbers the stops, draws the roads between them and how long the whole way takes,
  lists the stops with each leg's time, and Directions opens Apple Maps with every stop on the way.
- A recipe's steps keep their times and oven heat as written ("Simmer for 10 minutes"): Redde's
  cooking mode, a step at a time and hands-free if wanted, sets its timers from them.
- MCP Apps: an MCP tool with a screen of its own (`_meta.ui.resourceUri`, a `ui://` page) shows it
  under the reply that called it, as Claude does. Hermes gives the agent only the tool's text, so
  the plugin keeps each call of such a tool (what it was given and gave back, the last 40 a chat),
  hands Redde the page, and passes on what the page asks its own server for: a tool its server lets
  screens call (not one that's the agent's alone), or one of its resources. Works on both
  connections, on Hermes 0.23 and 1.0, with no change to Hermes.

## 1.65.0 (2026-12-10)

- Hermes 1.0: Redde can turn workstreams on for you. Where a Dashboard chat's workstreams can't run
  yet (the Hermes API is off, or a bot has no key of its own for it), the agent says so and Redde
  shows Turn On over that chat. It switches the API on and gives each profile that needs one a key,
  through the Dashboard's own setting for it: no restart, and a key that's already there is never
  replaced. The keys stay on the server, for the plugin; you never need them.

## 1.64.0 (2026-12-10)

- Hermes 1.0: a chat in Redde over the Dashboard can hand work off to a workstream again. Hermes
  1.0's Dashboard chats belong to the gateway, which runs the Hermes API's runs too, so the plugin
  now starts a workstream there as an API run (as it does for a chat over the API). That needs the
  Hermes API on, with a key for the profile (`API_SERVER_KEY` in its `.env`; a bot made over the
  Dashboard may need one added); without one the agent is told what to set. Its approvals are
  answered from Redde's Work sheet. When it ends, the chat that started it hears how it went with
  your next message there: Hermes 1.0 lets no one else start a turn in a Dashboard chat.

## 1.63.0 (2026-12-10)

- Hermes 1.0: Follow-Through, Keep in Mind, Ideas, Coming Up, what's waiting in the Drawer, Leave-By
  and pairing work over the Dashboard again. Hermes 1.0 hands the Dashboard to its gateway's
  session owner, which runs a plugin's command only inside a chat, and Redde asks most of these
  outside one, so each was refused as "not found". The plugin now also answers them as its own
  method on the Dashboard's socket (`plugin.redde-push.command`), which Redde uses on Hermes 1.0.

## 1.62.0 (2026-12-06)

- Bills, returns, renewals and expiries on Today: Redde's Today page lists what Follow-Through
  keeps that is due today (a bill to pay, overdue ones too until they're paid; a return's last
  day; a trial or subscription charging; something expiring), beside the dated items on your
  lists. Ticked off there, `follow done` closes it as handled by you: gone from the list, and no
  "did you pay?" check comes after.

## 1.61.0 (2026-12-05)

- Group chats on Hermes 0.23: notes for a bot's message in a group chat you follow, and for a bot
  waiting on you there, reach your phone again. Hermes 0.23 runs a group chat in its gateway and
  changed how its rooms are read, and the plugin stopped noticing them without a word. It now asks
  the Dashboard the same way Redde does, whichever process runs the room; Hermes 0.22 and earlier
  are read as before. A failure reading the group chats is now written to Hermes's log.
- Hermes's install check no longer asks you to confirm installing or updating the plugin (one
  comment's wording).

## 1.60.0 (2026-11-30)

- Everything waiting on you, in one list (issue 89): every approval, question and sudo password a
  conversation waits on, in any profile and any Hermes process (the Dashboard's, the gateway's, a
  terminal's own), is kept in the profile's home (`redde-pending.json`) while it waits, and
  `/redde-push waiting` gives them as `asks`: the conversation, its title, the command or the
  question, when it was asked and until when Hermes waits. A secret the Dashboard asks for is
  listed too. Redde shows them in its drawer's Waiting and on the Needs You widget, the same on
  every device, and takes one away as soon as it's answered anywhere, it times out, or its
  process stops. Needs Hermes 0.22.2 or later (its `on_human_input_request` and
  `on_human_input_resolved` hooks); an older Hermes leaves `asks` out.

## 1.59.0 (2026-11-30)

- Approvals and questions from every conversation (issue 89): one asked in Hermes Desktop or at a
  terminal, which the phone never took part in, now reaches every paired phone, even under
  `notify mine`. `hermes redde-push approvals mine` turns that off; `approvals all` (the default) on.
- They can be answered from the notification when they wait in the process that serves the
  Dashboard (`hermes serve`, `hermes dashboard`, or the gateway with its Webapp): Hermes
  Desktop's turns too, not only the conversations the phone follows. One asked in a terminal's
  own Hermes comes without buttons, as the phone can't reach it.
- How long Hermes waits for the answer goes with them (`a`, in seconds): `approvals.timeout` for an
  approval, the clarify timeout for a question, read as Hermes reads them. Apple keeps the note as
  long for a phone it can't reach (a minute to a day, as the relay allows), not the 10 minutes it
  was, and Redde keeps the ask on the chat list and the Needs You widget that long.

## 1.58.0 (2026-11-27)

- Agents Bring Up (`proactive.py`): one dial, kept on this Hermes for every agent and every device,
  for how much the agents bring up on their own. `/redde-push proactive` reads it,
  `/redde-push proactive set off|less|normal|more` sets it.
  - Off: no idea cards, and no Follow-Through, Days Out, usual-buy, appointment or Jellyfin cards
    (Follow-Through still keeps its list). Morning Ideas, Routine Suggestions and Gone Quiet end
    before any model is called. A card marked "now" (a sign-in that may not be them, a plan at its
    time) still comes.
  - Less: only cards marked "now" or "look" and Follow-Through's money, travel and date-bound
    kinds, at most one set of ideas a day from each agent, and the runs that offer ideas are told
    to clear a high bar or offer nothing.
  - Normal: as before.
  - More: those runs may offer up to five ideas, nice-to-know ones too, and ideas left alone go quiet
    after six sets instead of three.
  - What they asked for is never held back: replies, reminders, briefings, Heads-Ups, watches, mail
    rules, approvals and questions.
- Forget a Topic (`forget.py`): `/redde-push memory find <topic>` lists every agent's memory entries
  (USER.md and MEMORY.md) and the Things to Keep in Mind that mention a topic, and
  `/redde-push memory forget <JSON>` removes exactly the ones listed (both base64url), under the
  lock Hermes's own memory tool takes, optionally blocking ideas about the topic too. A memory
  provider's name comes back so Redde can ask the agent itself. New conversations start without it;
  open ones keep what they began with.
- A person's own message asking to forget a whole topic ("forget everything about…") tells the
  agent to let go of all of it: memory entries, Things to Keep in Mind and its long-term memory.
  "Don't forget…" is left alone.

## 1.57.0 (2026-11-27)

- Notes say how loudly they ask to be shown (`l`), for Redde's notification levels: "now" for
  a reminder the person set, a watch's find that opens URGENT:, a "Was this you?" security notice,
  and a plan's step at the time they picked; "look" for a meeting's prep and a parcel coming today.
  Everything else follows the phone's level for its kind. An older Redde leaves the mark unread.
- A watch's run is told when to open with URGENT: (it needs them today: a deadline, money, their
  security, someone waiting); the word is left off what the phone shows.
- A set of ideas asking to be heard is never quieted by the back-off for ideas left alone.
- A film or series on a watch list that Jellyfin shows played since it went on the list is ticked
  off, at any hour, with no model, by whichever of the server's users played it (or the one
  JELLYFIN_USER names), under the same switch as Jellyfin's arrivals. Before, only a planned night's
  morning check, by the model, ever looked.
- Ticking by words finds a title without its punctuation, a leading The or its year ("planes trains
  and automobiles" is "Planes, Trains & Automobiles (1987)"), and "we watched … last night" tells
  the agent to tick it off. A planned night's check asks the agent with Jellyfin by message_agent.

## 1.56.1 (2026-11-27)

- A watch whose run answers "[NOTHING NEW]" (in brackets, or in backticks) no longer sends a
  notification: it counts as a run that found nothing, as "NOTHING NEW" always did.

## 1.56.0 (2026-11-27)

- Deadlines as they really fall (`deadlines.py`):
  - A bill due on a day banks are shut (a weekend, or a US bank holiday when this Hermes's time
    zone is in the US) is to be paid by the banking day before, and its card says why
    ("Thursday is Thanksgiving: banks are closed"). Its reminder comes a day earlier for each bank
    holiday in between, and the paid-check two banking days after its day.
  - A renewal, trial end or bill written in another time zone ("renews at 00:00 UTC", "due by
    5 PM PT", "December 1 (UTC)") keeps that moment: its day is the one it falls on here, and its
    card gives the time here and as written ("At 7 PM Monday your time (12:00 AM UTC)").
  - More renewal wording is read: "renewal date", "auto-renews".

## 1.55.0 (2026-11-27)

- Three more from the mail, under Follow-Through (`mailwatch.py`):
  - Security notices: a new sign-in, a password or two-step change, a phone number or email
    changed on an account, a new payee. The ones that come together are one "Was this you?" card,
    a quarter of an hour after the first, from 7 am to 9 pm. Taken, the agent asks which were you;
    those you say were (`redde_mail` `was_me`) keep that service's sign-ins on that device quiet
    for six months. Codes you asked for aren't notices. A new Security Notices switch.
  - Bounces: mail you sent that didn't arrive gets a card two hours on, unless it has gone again
    (to that address, or with that subject), offering to find the right address. Only for someone
    you've written to or heard from, so not spam sent in your name.
  - Follow-ups: someone writing again ("just following up", "any update?") with no reply gone
    gets a card half an hour on, saying whether a draft to them is waiting, in Drafts or in
    Redde, in place of the reply-owed card.

## 1.54.0 (2026-11-26)

- Appointments that come round again (`appointments.py`): Redde on the phone reads its calendar
  for a few kinds of appointment (haircut, dentist, doctor, eye exam, dermatologist, physio, vet,
  grooming, nails, massage, car service) and sends each kind's visits, where, and the next one
  booked (`follow appts`); nothing else of the calendar. From three visits with a fairly steady gap,
  one about due with nothing booked gets a card offering times that fit; a visit to a doctor,
  dentist, vet and the like gets one the same day or the morning after, asking what to follow up.
  Follow-Through's new Appointments switch; off, what was sent is forgotten.

## 1.53.0 (2026-11-26)

- A plan for the evening (a film night, or anything from 5 pm) is now checked at 7 the next morning,
  not 10; the reminder on the day stays at 10. A check already set for an evening still ahead is
  moved to 7 once, the next time Redde looks at the lists.

## 1.52.0 (2026-11-26)

- A watch list's films and series now keep what they're about and their page with their poster:
  TMDb's overview and page with a key, else Wikipedia's summary or TVmaze's. Redde shows the plot
  under the poster on a Shelf, and its long press opens the title's TMDb page. A TMDb poster found
  before is looked up there once more for its plot.

## 1.51.0 (2026-11-26)

- Films on the calendar, one device at a time: an iPhone and an iPad opened together each put every
  film on the calendar. `lists nights on <device>` now gives the calendar to the first device that
  asks and keeps it theirs while they ask again within three days, then to whichever asks next; the
  answer says whose it is, and only that device changes the calendar. `off` from it lets it go.

## 1.50.0 (2026-11-26)

- Films on the calendar: the app can now put a watch list's films and series with a night on the
  phone's calendar itself, and keep the event in step with the list. It says so with `lists nights
  on` (again each day; `off` when switched off). While it does, a night planned on a watch list tells
  the agent to leave the calendar to Redde, and the morning-after card asks for another night on the
  list rather than on the calendar, so there's one event, not two. To-dos are as they were.

## 1.49.0 (2026-11-26)

- A reply that was only the agent's plan ("Robin's letting me know they're going mini golfing today…
  Let me respond warmly… No tools needed"), written when a model's thinking is off, no longer ends
  the turn: Hermes's own stall guard takes it up, so the plan shows as working text and the agent
  goes on to do what it said or answer. Once a turn, and only with Hermes's `agent.stall_guards` on
  (its default).
- A scheduled run that answers with its plan to say nothing ("…I'll respond [SILENT] since
  everything is handled.") is kept quiet, as a bare "[SILENT]" is, instead of sent.

## 1.48.0 (2026-11-26)

- Days out: told in passing of a day out today or tonight ("We're going mini golfing today", "Taking
  the kids to the zoo this afternoon"), the agent answers with what helps them go, briefly: the
  place's holiday hours on a holiday, the weather while they're out, somewhere near if they haven't
  said where. No plan card, reminder or list. Afterwards, at about 5 PM (the next morning for an
  evening out), Redde offers one card with the photos from it, the best few ready to share, when
  the phone's Photos tool is on. Follow-Through's Days Out switch turns the card off.

## 1.47.0 (2026-11-25)

- A goal keeps its log for Redde's goal layouts: its last 12 check-ins (how far along, what each
  said, and its report), and when each step was done.
- A check-in can ask a choice only the person can make, on one more line: "ASK: <question> |
  <choice> | <choice>" (2 to 4 choices). Redde shows the choices as buttons on the goal's page; the
  briefing still asks in words. A check-in that asks nothing ends an older question.
- What the person tells Redde about a goal, and their answer to its question, is kept with the goal
  (`/redde-push goals note|answer`) and handed to its next check-in.

## 1.46.0 (2026-11-25)

- A to-do can carry a help line: a few words of what the agent could do for it ("Find their number
  and hours"). The agent gives one with `redde_list` 'help' (list, items, help) when it adds or
  sees a to-do it could do part of, and Redde's Agent Can Help layout shows it under the to-do, for
  a tap to have the agent do it. New words for an item take its help line off.

## 1.45.0 (2026-11-24)

- Something with a day or a time put on a list (a bill due, a sale starting, an appointment) goes
  under that day, with a reminder on the day: `redde_list` 'add' takes `when`, and the agent is
  told to give it. One added with its date only in its words ("sale starts 11/26 7PM") is said back
  to the agent, so it gives the item its date instead of leaving it undated at the top of the list.
- A list item's words can be changed: Edit in its long-press menu in Redde, or `redde_list` 'edit'
  (list, items: one, title: its new words). A film's poster is looked for again under its new
  title, and a dated item's reminder and check say the new words.

## 1.44.0 (2026-11-24)

- Posters from TMDb, with your own key: put `TMDB_API_KEY=…` (or a read access token as
  `TMDB_READ_ACCESS_TOKEN=…`) in Hermes's `.env`, and a show card's and a watch list's posters come
  from TMDb first, a tap on the title opening its TMDb page. The key stays on your server: it goes
  to TMDb alone, never to the phone. Without one, or when TMDb has no match, posters come from
  Wikipedia and TVmaze as before.
- With the key there, a watch list's posters found before it are looked for on TMDb once, next
  time Redde shows the lists: TMDb's replaces the old one, and one TMDb doesn't have is kept. A
  film's stays a film's and a series' a series'. When a title could be either, the one more people
  have rated wins, not TMDb's most watched this week (a Korean show called "Home Alone" isn't the
  film).

## 1.43.0 (2026-11-24)

- A film or a series planned ("I'm going to watch Behind the Candelabra the day after
  Thanksgiving") comes with its show card, poster and where to watch it, beside the plan.

## 1.42.1 (2026-11-24)

- A watch list's posters for titles typed by hand: a film's Wikipedia page was matched letter for
  letter after its first, so "The polar express" found none. Now the title is tried with its
  words' capitals too, and then by Wikipedia's search, which takes a page only when it is named
  like the title (a slip of the keyboard, not another film: "Wiked for Good" isn't The Flying
  Ship, and Into the Spider-Verse isn't its sequel). For a title that could be either, a series of
  that name on TVmaze comes before the search. Show cards' posters are found the same way.
- A title with no poster found is looked for again 12 hours later, 4 times in all (a new film's
  page may have none yet). One missed before this version is looked for again at once.

## 1.42.0 (2026-11-23)

- Dates by hand: `redde_list` has `unplan`, which takes the date off one item with its reminder
  and check. Redde's Set Date, Change Date and Remove Date on a to-do use `plan` and `unplan`.
- The same cards on every device: with Only Where You Are, a note the app keeps (an idea, a
  goal's check-in, a briefing, what a watch saw) still goes to the devices not in use, with `z`
  "away", and Redde puts it in Notification Center there without a sound or a banner. Before,
  only the device in use heard, so the iPhone and the iPad showed different ideas and goals.

## 1.41.0 (2026-11-23)

- Plan For It (`cards.py`): told what they're about to do, with when ("We're driving to Montreal
  Friday"), and asking nothing, the agent is asked for a 'plan' card first: 3 to 6 things it could
  do for it, each now or at a time, the obvious ones ticked. Their Do These comes back as
  `plan {now, later, left}`: the agent does the ones for now; the later ones are kept
  (`followthrough.planned`) and come back as a card at their time, in the day or not. A trip's
  first card is now "Get ready for <place>", which asks for a plan for it.
- A show card with no link of its own gets the page its poster was found on (Wikipedia, TVmaze):
  the app opens it when the title is tapped.
- A bill that comes in less than three days before its day is reminded at once, not never; a trip
  booked less than three days ahead gets its card at once, a day ahead only its check-in (found in
  the lab, inside Hermes 0.23.2).
- Reminders run with no model again on Hermes 0.22.7 and later, whose cron runs have a chat's
  session id: the model was being asked to write them.
- A curly apostrophe, as an iPhone's keyboard and Mail write it ("We’re", "I’ll"), is heard like a
  straight one: plans, promises in mail, loose ends, goals and things to remember missed it.
- A plan is offered for what takes planning (a trip, a move, an occasion), not for any verb with a
  day ("I'm running late today"), and not when the message asks for one thing ("…find me a hotel").
- The show tool spells out a plan action's fields: with a bare object, a model sent empty actions
  until it had been refused three times.
- Cards a model writes out as JSON text are read, also when Hermes passes them on as a list of that
  text; broken JSON is refused as such, with where, not as a wrong card type.
- A schedule made and run within the same half minute tells the phone: the loop took any job it
  hadn't seen yet for an old one, so that first run said nothing (intermittent in the lab).
- A plan's later pick comes back at its time on a day that's used up its 8 suggestions, and doesn't
  count toward them. A compare card's rows are spelled out in the tool, as a plan's actions are.

## 1.40.0 (2026-11-23)

- Bills and renewals (`followthrough.py`): a bill with its day due, from mail or from a new
  Paperless document (`paper.py`, found from PAPERLESS_URL and a PAPERLESS_…TOKEN in any profile's
  .env), is reminded three days before (not when it's on autopay) and checked two days after; a
  payment confirmation from the same sender settles it. What runs out (a passport three months
  ahead, a policy, a registration, a warranty a month ahead) comes back in time to renew. A card's
  expiry month isn't one.
- Trips: a flight or a hotel stay in mail (a second mail about it fills in the first): a card to
  make a packing list and put the trip on the calendar three days before, check-in the day before
  a flight, the trip's receipts the day after it's over.
- Meeting prep: a calendar invitation in mail with other people in it brings a card an hour before
  (7 am to 9 pm, not kept to the hour's gap), saying what's open with them (a promise, a question,
  a reply owed, the last email), and nothing when nothing is. A cancellation drops it.
  Heads-Ups, Morning Ideas and the Week Ahead are told what's open with people, for the events
  they look at.
- Usual buys (`habits.py`): what's ticked off a shopping list again and again, at a steady gap, is
  offered back when it's about due and not on a list.
- Switches: `trips` and `habits` beside `mail`, `orders`, `arrivals`; `follow list` says whether
  Paperless was found. Cards are dated from the moment they're made.

## 1.39.0 (2026-11-23)

- Follow-through (`followthrough.py`): what the person's mail says will happen is kept and checked
  when it should have, with no model. Only what didn't happen comes back, as an idea card for the
  main agent, in the day, a set an hour, at most eight a day.
  - Promises in mail they sent ("I'll send the signed copy by Friday"): that afternoon, if nothing
    has gone to that person since, a card offering to do it and draft the mail.
  - Questions they sent: settled by an answer from that person; after four days, a card offering
    a nudge.
  - Replies owed: mail sorted Needs Reply, still in the inbox and unanswered after three days.
  - Deliveries ("Arriving Thursday"): "Arriving today" that morning, settled by "Delivered" (which
    also ticks off a gift on a gifts list the order names), a card offering a note to the shop
    two days late. Return windows five days before they close; trials and renewals three days
    before they charge.
  - Each inbox look also reads the newest sent mail (IMAP's Sent folder, Gmail's in:sent), every
    ten minutes at most, the first lines only.
- Arrivals (`arrivals.py`): a title on a watch list that has just come into Jellyfin, and a
  finished series' next season starting within a month (TVmaze). Jellyfin is found from
  JELLYFIN_URL and JELLYFIN_API_KEY in any profile's .env.
- `/redde-push follow list|set <mail|orders|arrivals> on|off|drop <id>`, for Redde's Settings › Your
  Day › Follow-Through.

## 1.38.0 (2026-11-23)

- Plans that happen: `redde_list` 'plan' keeps when and with whom on a list item ("Donnie Brasco,
  Thanksgiving night, with Robin"), so it isn't left in a note nothing reads. The agent that planned
  it gets two one-off jobs. On the day, a card reminds them. After it (the next morning for an
  evening plan), the agent finds out with its own tools whether it happened; for a film or a
  series, that's whether their media server shows it played, asking the bot that can reach it. If
  it happened, the item is ticked off without a word. If it didn't, a card offers to find another
  time. Planning again replaces both jobs.
- Fixed: a tick from Redde could miss an item whose id came out all digits (about one in 43),
  read as an item's number instead. Ids are matched first, and new ones always have a letter.
- A message that sounds like a plan for a set time ("watch Donnie Brasco on Thanksgiving with
  Robin") reminds the agent to keep it as one.

## 1.37.1 (2026-11-23)

- A show card whose name carries its year ("Donnie Brasco (1997)", and no year of its own) has its
  poster looked up by the name and that year. It found nothing before, so the card showed its film
  strip.

## 1.37.0 (2026-11-23)

- Lists have a look: a kind (watch, todo, shopping, reading, packing, gifts, other), an emoji and a
  colour. The agent gives them when it makes a list, or they're guessed from the title ("Christmas
  Movies": a watch list, 🎄, red). `redde_list` 'style' changes them, and so does Redde's Change
  Look.
- A watch list's films and series get their posters and years, looked up as a show card's are,
  in a thread after the turn so the agent isn't kept waiting. Each title is tried once.
- Poster lookups now name themselves to Wikipedia and TVmaze (`redde-push` and the repository's
  address) rather than borrowing a browser's: Wikimedia answered the browser's name from a script
  with 429s. A title written with a comma ("Love, Actually") is also tried without it.

## 1.36.3 (2026-11-22)

- A show card's poster on your own network (a Jellyfin or Plex server at home or on the tailnet,
  http or https) is kept as `own_poster`, your own library's poster, which Redde 2.7 (298) shows first.
  A poster is still looked up for `poster`, so an older Redde, which shows only https posters, has one.

## 1.36.2 (2026-11-22)

- Show cards get real posters. Each title's poster is opened before the card goes to the phone. One
  that loads stays; one that goes nowhere (an agent that built a TMDb address from a film's id) or
  is missing is looked up, with no key: a film's on Wikipedia, a series' on TVmaze. A dead poster
  with none found is taken off. Slow sites and addresses on private networks are left as they
  were, and the whole card waits six seconds at most.

## 1.36.1 (2026-11-22)

- Show cards (and every other card with items) are drawn again for models that keep to the tool's
  schema. A show whose items come with only `text` is told the name goes in `title`. `redde_show`'s `items` were described as the checklist's `{text, done, section, note}`,
  so a model wrote `{"text": "Donnie Brasco"}` for a film and the card was refused each time for
  want of a title. Items now take each card's own fields, and the checklist's are named in the
  tool's description.
- Real-life steps stay the person's. A goal's plan gives what happens in their life (bottling, race
  day, a date arriving) to them, even when the agent will remind them of it, and a check-in is told
  that a reminder or a schedule it set doesn't make a step done.

## 1.36.0 (2026-11-22)

- Goals that go quiet are asked about, not left to nag. When nothing has happened on a goal for
  two weeks (no step ticked, added or moved), its next check-in asks you once whether you still
  want it. If a week passes with no answer, the check-in after says it's pausing, and the goal's
  check-ins pause. Nothing is deleted: Redde's goal page offers Keep Going
  (`/redde-push goals keep`), which runs them again, and End Goal. Needs Redde 2.7.
- Don't Suggest This. Redde can tell the plugin not to suggest an idea again
  (`/redde-push ideas block|unblock|blocked`). The idea's heading is kept for every agent. Ideas
  like it are left out, whether they come from `suggest_to_user` or are written in a Morning Ideas
  answer. A run that offers ideas is also told the list. Redde's Morning Ideas page lists them so
  you can let one back in.
- Things to keep in mind. Facts that are always true for you ("driving into France I need 3-day
  car insurance") are kept for every agent, through the new `redde_fact` tool or Redde's Settings
  › Your Day › Things to Keep in Mind (`/redde-push facts list|add|remove`). Heads-Ups, Morning
  Ideas and the Week Ahead are given them, and told to read the days around each event (the trip
  before it, the stay after it) and to check your mail and calendar. A heads-up then says so when
  something a fact calls for is missing, or runs out before the event is over. A message that
  sounds like one ("whenever I…") is told it can be kept. Needs Redde 2.7.
- When you've gone quiet. A job whose prompt starts `[redde-quiet:24h]` runs every hour, but is
  answered here with `[SILENT]` and no model until you haven't written to any agent for that long.
  Then it runs once for that quiet stretch. Redde makes it (Daily Jobs › When You've Gone Quiet).
  Hermes 0.22+ (middleware), like reminders.
- Backing off. An agent's ideas that are left alone three sets in a row come quietly, into the
  deck with no sound or banner, until you touch one of its cards (`/redde-push ideas touched`). A
  watch that finds nothing run after run skips every other run after 8 in two days. After 24 runs
  over a week it pauses, and tells you once, quietly, how to turn it back on.

## 1.35.0 (2026-11-22)

- Goals with your steps and the agent's. Every step of a goal's plan had gone to the Kanban board
  as the agent's work, so a step like "Run 5K on Saturday" ended up blocked there, nothing could
  be ticked off from the phone, and the plan was approved twice. Now the agent says for each step
  whether it's yours or its own (`redde_goal` steps are `{title, who}`):
  - Your steps are a checklist you tick off in Redde (`/redde-push goals step`), and a check-in
    asks about the open ones instead of guessing.
  - The agent's steps go on the board and start at once: agreeing to the plan in the chat is the
    approval.
  A goal from before keeps its steps: one whose card was let go on the board stays the agent's,
  the rest are yours, and a waiting card leaves the board when you tick its step. `update` takes
  `undone` too. Needs Redde 2.7.

## 1.34.0 (2026-11-21)

- Briefings the same on all your devices. Notify Me, Drawer Only and Off (Stop These
  Notifications) were each device's own, so turning a job off on your iPhone left your iPad
  still notifying. Now there is one choice per job for all of them: a job turned off sends to
  none, and a Drawer Only job's briefings come quietly everywhere. Redde tells the plugin when
  you change one, and each device reads them when Redde opens. Needs Redde 2.7.
- Heads-Ups for the calendars you pick. The phone's calendar tool takes `calendars`, the
  calendars to read by name, and Redde's copy of your calendar (when Redde is closed) answers
  the same way. Redde's Heads-Ups page asks for the calendars you choose there.

## 1.33.1 (2026-11-20)

- A purchase card sent with the wrong fields says which came. When an agent sends products in a
  checklist's shape ({section, note}, no 'name'), the error now names what it sent before giving
  the card's whole shape. Sol had sent that shape five times running, sure each time it had sent
  the products' names and prices.

## 1.33.0 (2026-11-17)

- Notifications in sync on your devices. A notification you tap, answer, swipe away, or see by
  opening its chat on one device now goes from your others too: Redde tells the plugin, and the
  plugin sends those devices a silent push that clears it there. A device that missed it (Redde
  quit, or offline) catches up when Redde next opens. Every note now carries one id, the same on
  every device it goes to. Needs Redde 2.7 and the relay's silent pushes.
- Hermes's install scan rates the plugin safe again (0.22.7, 0.23.1, 0.23.2): three lines it
  took for an environment dump, a sudo call and hidden text were reworded, doing as before.
  A first install from Redde had been turned down with a "caution" verdict.

## 1.32.0 (2026-11-17)

- Ask Me First for bots handing work to each other. When one of your bots hands work to another
  with Hermes's `message_agent`, it now waits for you first: Hermes asks you as it asks about a
  risky command, and Redde shows it as "Sol wants to ask Code" with what it would ask, to answer
  with Ask or Don't Ask (aloud in voice mode, or with a nod). Said no, nothing is passed on and
  the bot is told so. Where nobody could say yes (a scheduled run, a bot asking another in a turn
  you're not in), Hermes refuses it. Turn Ask Me First off in Redde's Settings › Replies & Writing
  to let hand-offs go without asking, as before. Withdrawing a request is never held.

## 1.31.1 (2026-11-16)

- A schedule whose run failed no longer sends its error to your phone, unless the schedule asks
  for its failures to be told. It follows Hermes's own rule for failure notices: the job's
  `failure_deliver` where it has one, else its `deliver`, and `local` (how Redde makes briefings,
  watches and goals) keeps the failure to itself. The failed run and its error are still on the
  schedule's page in Redde. On 2026-11-12 a gateway update failed six briefings at once, and each
  arrived as a note on every device (GitHub issue 79).

## 1.31.0 (2026-11-14)

- More piles in the Inbox. Mail sorts into seven piles now: Important, Needs Reply, FYI,
  Receipts, Notifications, Promotions and Newsletters. Receipts (orders, invoices, shipping,
  bookings) were part of Newsletters, and so were sales and offers; sign-in codes, security
  alerts and app notices were part of FYI. Mail already sorted is moved into the new piles once,
  by its headers; anything you moved yourself stays where you put it.
- Piles of your own. Name one and say what goes in it ("School: Riverside School, the PTA and
  the kids' teachers") in Redde's Settings › Email › Piles, or ask your agent. Your agent puts new
  mail in it when it fits, even mail sorted by its headers (a school's newsletter goes in
  School); receipts stay in Receipts. Up to eight. Delete one and its mail is sorted again.
- A rule can put mail in a pile (`do: "group"`), and the agent can with `redde_mail` `group`.
  With Show Sorting in Gmail on, each pile is a Redde/… label, yours too.
- Redde from before this plugin is shown the four piles it knows, the new ones folded into
  Newsletters and FYI, so no mail goes missing from its tabs. Editing rules there drops a rule
  that puts mail in a pile: update Redde first.

## 1.30.0 (2026-11-13)

- Maps on the phone. With Maps turned on in Redde (Settings › Phone Tools), the agent finds places
  near the iPhone or near a place it names (`phone_maps_search`), works out how long the way takes
  with the traffic now, by car, on foot, by bike or by transit, with the turns if asked
  (`phone_maps_directions`), and opens Apple Maps ready to go (`phone_maps_open`). Apple Maps
  answers; the agent hears places, times and distances, not the phone's coordinates.

## 1.29.0 (2026-11-13)

- How good a deal it is. A purchase card may say what the pick usually sells for, `usual_price`
  (from a price history or the maker's list price the agent found, never a guess), and Redde's
  new price card shows a deal meter from it: Good deal, About $20 under usual. Without one, the
  store's own old price (`was_price`) is the meter's other end. The card's Watch price button asks
  the agent to keep an eye on the pick's price with `keep_an_eye_on`.

## 1.28.0 (2026-11-13)

- What the bots wait on you for, the same on every device. A bot (or a plugin answering for one,
  such as Coder's) lists what waits on your approval in its profile's home, `redde-waiting.json`,
  and Redde asks for them all with `/redde-push waiting`, over the Dashboard or the Hermes API.
  Redde's drawer shows them from there rather than from the notifications each device happened to
  get: an iPad paired later sees them too, and one answered on any device is gone from all of them.

## 1.27.0 (2026-11-11)

- A task's report stays in its chat (GitHub issue 63). When a task the agent handed off finishes
  and no reply of the agent's says so, the phone is told the task's own summary. Opened from that
  notification, the chat had none of those words: on the Dashboard, Hermes writes its row for the
  task only once someone is in the chat again, and the agent's answer that follows says it
  differently. The plugin now keeps each report it told the phone (three days, ten per chat, only
  readable by you) and Redde asks for them with `/redde-push tasks <session>`: it shows the report
  at the end of the chat until Hermes's row is there, keeps that row open rather than folded, and
  a tap on the notification opens it.

## 1.26.0 (2026-11-11)

- Models and providers over the Hermes API. Redde's Models & Providers page sets a profile's
  provider keys, its own endpoints, its main model, its helper models and its fallbacks over the
  Hermes API as it does over the Dashboard: the plugin puts a route on the API server,
  `POST /v1/redde/models`, that does it with Hermes's own functions, in that profile's own home,
  and answers as the Dashboard does. A bot's settings go to the bot, not the main profile.
- No key is ever sent back, logged or written into config.yaml: keys go to the profile's .env and
  show only as Hermes's «redacted» preview. Only a provider's key or an endpoint's can be set from
  there, and a preview pasted back is refused.
- An endpoint the main model is on isn't removed: Hermes would have left the main model with no
  provider. Another model first, then the endpoint.
- An older endpoint whose key is written into config.yaml has it moved to .env when the main model
  is pointed at it, rather than copied onto the main model as a second plaintext copy.
- A weather report from a scheduled run shows as Redde's weather card. Runs are asked to start a
  weather report with a `WEATHER: <town or city>` line (`WEATHER: here` for where the person is);
  the plugin takes that line out and sends the place with the briefing (`e`), and Redde looks up
  the forecast there. An older Redde shows the words as before.

## 1.25.2 (2026-11-10)

- The calendar tool is shown to the agent outright, not behind tool search. Search showed it one
  line of the tool, so it guessed `since`/`until` for `start`/`end`, and every range it tried was
  answered with the coming week ("July 2027 is beyond the copy").
- The calendar tool takes the names an agent guesses (`since`, `until`, `from`, `to`, `date` for a
  whole day, `search`…) as its own, and tells the agent about any it doesn't take.
- A card note says the card shows even when Hermes names the connection `tui` or `api_server`. A
  chat that moved between connections was told by Hermes it was now in the terminal, and the agent
  wrote a table instead of the agenda card.

## 1.25.1 (2026-11-10)

- The copy of the calendar answers only for the days it covers. A day past it (more than two
  months on, or past the last of a busy calendar's 500 events) was answered from the copy as
  free; it is now asked of the phone, and if the phone doesn't answer, the agent is told the copy
  doesn't reach that day rather than that nothing is on. The app says which days its copy covers;
  an older app's copy is taken to cover the week before it to a month after, or to its last
  event where it is full.
- A calendar search finds an event by any of its words ("dad flight" finds "Dad arrives"), and
  with no end given it looks a year ahead, not a week: a flight a month away was missed.
- The same search works through Redde 2.4 and older, which look a week ahead and for the whole
  search: the phone is given the year-long end, and when several words find nothing, each word
  is asked for on its own.
- "When does dad fly in?", "When is she flying home?" and "What time does the plane land?" now
  ask for the flight card, and the agent is told to look the flight up in the calendar over the
  coming months first. Fly fishing, drones and the like don't.

## 1.25.0 (2026-11-10)

- A bot starts with the calendar and reminders phone tools: one the app hasn't set has those two,
  when they're on for the main agent. A bot given none keeps none, and no bot gets an area the
  main agent has off. Until the app has set any bot (an older Redde), bots still have none.

## 1.24.0 (2026-11-10)

- Phone tools for bots. Until now only the main agent could use the iPhone's tools: a bot's
  requests went to its own profile's folder, where the app never looked. Every profile's
  requests now wait in the main home's folder, each saying which agent made it, and each bot has
  areas of its own, which the app gives all at once (`/redde-push device bots health=health
  scout=none`; Edit Bot › Phone Tools in Redde). A bot not named gets none.
- More of the Apple Watch's Health data for `phone_health_read`: time in daylight, walking
  heart rate average, cardio recovery, AFib history, ECG recordings, the watch's high, low and
  irregular rhythm notifications, sleeping wrist temperature, breathing disturbances, walking
  steadiness, environmental and headphone sound levels, and workout routes (a workout's start
  and end, kept to about 100 m). Workouts also carry their heart rate when Heart Rate is shared.

## 1.23.1 (2026-11-10)

- A bot's hand-off no longer dies when you leave the chat that asked. When the main agent asks
  another bot (`message_agent`) from a Dashboard chat and the phone then locks, goes to another
  app or opens another chat, Hermes closes the asking chat after 20 seconds and, with it, the
  process carrying the other bot's answer ("terminated (SIGTERM)"), so the other bot stopped
  half-way. The plugin now marks those processes to outlive the chat, as Hermes allows
  (`persist_on_release`); the answer still comes back into the chat that asked.

## 1.23.0 (2026-11-10)

- Workstreams over the Hermes API too. A chat over the API (`hermes gateway`), the main agent's
  or a bot's at `/p/<bot>/`, starts its workstreams in the gateway: each one a session of the
  API's own, titled as on the Dashboard, whose turns are runs the plugin starts on the gateway's
  own listener with the profile's own API key. The report reaches the chat that started it as a
  run of that chat's own, once the chat has none going. A step that needs your approval is
  answered from Redde's Work sheet (`/redde-push work answer <profile> <W#> once|deny`): only
  the key that started a run may answer it, and that is the plugin's.
- Redde's commands over the Hermes API alone: the plugin puts a route on the API server,
  `POST /v1/redde/command` with `{"command": "work list default"}` and the main API key, which
  answers as `/redde-push work list default` does on the Dashboard. Redde uses it for
  workstreams when it has no Dashboard login.
- A workstream's note says `r: "api"` when the gateway runs it, so a tap opens its chat there.
- An agent hands long jobs to workstreams without being told to. Hermes keeps plugin tools behind
  its tool search, so an agent reached for `redde_work` only when the person said "workstream".
  Now every message in a chat that can start one carries a line saying a job of many steps can go
  to one, and the tool's first sentence (what the search reads) names such jobs.

## 1.22.0 (2026-11-10)

- Workstreams, for the main agent and every bot. On the Dashboard an agent can hand a job to a
  workstream (`redde_work`): a hidden chat of its own (W1, W2…, titled "Work: W1 · …") that
  works on it by itself, up to three at once per agent, while the chat that started it goes on.
  When a workstream finishes, the chat that started it hears so in a turn of its own and tells
  you what came of it; until then it hears, with each message, how its workstreams stand. A
  workstream's step that needs your approval waits for you as any other does, and Redde says so.
  The agent can read one, send it more to do, or stop it. Kept in `redde-push/work.db`, per
  profile, 30 days after they end.
- Redde lists an agent's workstreams and stops one with `/redde-push work list|stop <profile> …`,
  and hears from the plugin when one is done, failed or waits for you (a note of kind `work`).
- Over the Hermes API (`hermes gateway`) the tool says workstreams run on the Dashboard: that
  side comes later.

## 1.21.1 (2026-11-10)

- The phone's calendar tool is found when the agent searches for "agenda", "schedule",
  "meetings" or "appointments". Hermes's tool search lists a tool by its first sentence, which
  said only that the tool runs on the iPhone, and finds nothing for a query whose rarest word no
  tool has: asked for its agenda, an agent found no calendar and went looking elsewhere.

- A bot's schedule that answers in the bot's chat now notifies you with what the bot said there,
  not with the run's raw output. Hermes hands the run's output to the bot, which reads it and
  sums it up in its chat, and that chat is what a tap opens: the notification and the chat said
  two different things. (GitHub issue 63.) The plugin waits up to ten minutes for the bot's
  answer, then sends the output as before. It reads the bot's own `state.db`, read-only.
- A briefing's notification carries the session its run was in, so Redde can open that on a tap
  (a setting, off at first; GitHub issue 62). Each scheduled run writes its session down as it
  starts, in `redde-push/cron-runs.json`. Older versions of Redde leave it alone.

## 1.21.0 (2026-11-09)

- What Redde tells the agent with a message no longer has to be written into the message. Your
  reply language, your units, which calendars to look at and, on a question about places, roughly
  where you are went after the message as a note, "(Reply in Dutch.)", "(The user is near …)":
  the Dashboard takes no instructions with a message. Redde hid the note, but Hermes Desktop and
  every other app showed it, and so did the first line of the chat in the chat list. Redde after 2.4
  hands the note to the plugin instead, just before the message, and the plugin gives
  it to the model with that message only. The message is stored as you typed it. (GitHub issue
  72.) Older versions of Redde, and a Hermes without this version, work as before.
- The note is kept on the server for a moment, in `turn-notes.json`, readable only by you, and
  removed when the message's turn starts, or after two hours if it never does.

## 1.20.3 (2026-11-09)

- "Send me a message at 7am tomorrow that says good morning" is taken for what it is, a reminder.
  It got the note for emails and messages sent to somebody else, and the agent then set it up as
  a job that wakes a model, or set nothing. Tried with the local model nine asks three times
  each: all 27 set right, where 25 were.
- A reminder card sent without its `type` is still a reminder (a model left it out about one time
  in four: `kind` says what it is). It was turned away and the agent sent the card again.

## 1.20.2 (2026-11-09)

- A long pasted message (a log, a file) no longer holds a reply up. Before each answer the plugin
  reads the message to see what was asked for; over a long text with no full stops that took up to
  two seconds. It now reads the start and the end of a long message, where the asking is.
- A snooze set while the inbox was being checked is kept. The check read the account, talked to
  the mail server for a few seconds and saved everything it had read, so a snooze, a queued labels
  job or an email archived in those seconds was written over, and a snoozed email whose time was
  lost never came back. What changed meanwhile is now merged in, across Hermes's processes too.
- Fewer cards asked for by mistake: `echo $HOME` and "stock Ubuntu" are no share price, a temp
  file is no weather, clock skew and time zones in code are no asking the time, a BM25 score is no
  game, "the lights PR" is no home, and "send me the logs", "the error message", "a good book" or
  "order the results by date" ask for no review card. "What's on my schedule" is no scheduled job.

## 1.20.1 (2026-11-09)

- A reminder goes in Apple Reminders on the iPhone. Asked to remind you, an agent used to make a
  Redde notification on the Hermes (a "[redde-notify]" job), so nothing showed in Reminders. Now it
  uses the phone's Reminders tool first, so the reminder alerts on the iPhone, shows in Reminders
  and lands on the To Do list on its day. A job on the Hermes is only for when phone tools are off,
  and for a message at a time. The reminder's id goes on the card, for its Change and Cancel.

## 1.20.0 (2026-11-09)

- Lists: ask any agent for a to-do list (or groceries, packing, chores…) and it keeps it with
  `redde_list`. Each list is a tile on Redde's Today row, right after the Inbox, and stays there
  until it's deleted. Add to a list, check things off or clear the done ones in any chat, or on the
  phone. The lists are kept on this Hermes, the same for every bot.

## 1.19.6 (2026-11-08)

- A watch asked for in any chat (`keep_an_eye_on`) is made on the Watcher bot when the Hermes has a
  profile named `watcher`, so it runs with Watcher's tools and model. Without one, nothing changes:
  the watch stays with the agent that was asked. Redde's New Watch and its templates pick Watcher
  the same way.

## 1.19.5 (2026-11-08)

- A scheduled run with a long answer is asked to open with the outcome in one bold line and give
  the rest as a short numbered list, each point opening in bold. Redde lays that out as cards
  instead of a wall of text.
- A first paragraph that ends by announcing the report ("I have enough. Let me report the
  findings.") is left out of what reaches the phone, like the model's other working words. One
  that opens "Let me know…" stays.

## 1.19.4 (2026-11-06)

- A calendar card's events carry their calendar's colour (`color`, as the phone's calendar tool
  and Redde's calendar server now give it), so an iPad or a Mac that can't see that calendar
  draws it the colour it is on the iPhone.

## 1.19.3 (2026-11-06)

- An email's preview in the Inbox is its words: the start of the message read and decoded, not
  the raw parts of a multipart email (boundaries, headers, `=20`, base64, stylesheets).
- A goal's check-in keeps the rest of its report (a table, a list) with the goal, lines and all,
  for the goal's page in Redde.

## 1.19.2 (2026-11-06)

- An email read in Redde comes with its HTML too, so the reader shows it as its sender laid it
  out, pictures and all. Pictures sent inside the email are put in (up to 1.5 MB); pictures on
  the web load in the reader. Scripts, frames and page refreshes are taken out; an email over
  400 KB of HTML shows as text. The agent still gets the text alone.
- Unsubscribe from the app takes several emails at once (the Inbox's Select); one that can't be
  done is said, the rest still go.

## 1.19.1 (2026-11-06)

- A tagging rule can add several labels, up to five: the first stays in `arg`, the rest go in
  `also`. A plugin older than this keeps only the first. Agent Activity names them all
  ("Tagged Receipts, Paperless: Shop"), and Undo takes off every one the rule added, leaving any
  the email had already. Undo still works on entries written before this.
- `redde_mail` answers no longer say `"failed": []` when nothing failed. Hermes 0.22 reads "failed"
  near the start of an answer as a failed call and stops the turn after 8, so an agent
  unsubscribing from a pile of newsletters was stopped after 8 that worked. What wasn't done is now
  `not_done`, with why; an answer is an error only when nothing was done.
- The agent can unsubscribe from up to 25 senders in one call, behind one approval, and the
  approval names them ("Unsubscribe from 3 senders: Peacock, Carvana, YouTube"), where it said
  only "a sender's emails". Moving emails to the trash names each email too.

## 1.19.0 (2026-11-05)

- Notifications where you are: a device Redde is in use on says so (`/redde-push here <devices>
  <until>`), again every minute or so, and 0 as it is left. While one is, notes go only to the
  devices in use: at the Mac, the iPhone stays quiet, and the other way round. With none in use,
  every device gets them, as before. The widget's data, Leave-By wakes, calls and tests go where
  they always went. A device that stops saying so is forgotten within ten minutes at most.

## 1.18.1 (2026-11-05)

- Asked what's on the calendar, the agent is told that events it found in an email, a file or a
  page go on the agenda card too, with a `source` saying where ("From your email"), never an empty
  day for one that has them. Redde shows the source under the card (2026-11-05: Dec 17's
  appointments were in an attachment, and the card said "Nothing on your calendar"). Only in that
  turn's note: the card tool's description, in every prompt, is unchanged.

## 1.18.0 (2026-11-05)

- A card whose list came as JSON text (a review's "fields" written as a string) is drawn: the
  text is read as the list it is. Before, the check took its letters for labels, told the agent
  the card was shown, and the phone drew nothing (2026-11-05, a calendar copy Sol asked about).
- A watch whose answer opens by saying nothing changed stays quiet too (2026-11-05: a GTA 6 watch
  sent "Based on my research, here's the current status: **No price changes.** …" to the phone
  twice in a morning). A lead-in ending in a colon is skipped; a "but", "however" or "back in
  stock" in that opening paragraph still sends it.
- Email: a rule's switch and Add Tagging Rule work. Redde sent the rules wrapped in an object and
  `mail rules set` takes a list, so every save was turned down ("Rules are a list."); both are
  taken now, and Redde sends the list (2026-11-05).
- Email: `act group <ids> <important|needs_reply|fyi|newsletters>` puts an email in another of
  Redde's groups (an email's hold menu in Redde), kept there through later syncs, its Redde/…
  label in Gmail changed with it. Nothing moves on the mail server.
- Email: more receipts are spotted: "Your Amazon.com order of …", "Order shipped", and mail from
  auto-confirm@, shipment-tracking@, order-update@ and the like.
- A job the phone hides (Redde's Don't Show on a briefing, a "j:<profile>|<job>" mute) sends
  nothing.

## 1.17.0 (2026-11-05)

For Redde's email (asked 2026-11-03: "clear and smart email inbox control", for every Redde user,
not only Gmail).

- Email accounts over IMAP and SMTP with an app password (Gmail, iCloud, Fastmail, Yahoo, others;
  Outlook only where Microsoft still allows it), kept as `REDDE_MAIL_*` in the main .env through
  Redde's Keys Asked For; extra accounts with `REDDE_MAIL_ACCOUNTS`. A Hermes with the
  google-workspace skill's Gmail sign-in gets that account on the Gmail API too. Hermes's hosted
  Gmail connector is named, not used.
- The inbox is looked at every few minutes (2 to 30, 3 by default) from the schedules' thread:
  sender, subject, a 120-character snippet and flags, never whole emails. Sorted into important,
  needs reply, FYI and newsletters (receipts there, marked) by rules first (Gmail's categories,
  list and bulk headers, receipts); only what is left goes to the model, eight at a time, sender,
  subject and snippet only, as data. `mail settings` turns the model's part off.
- The person's rules (archive, mark read, label, move, tell me) run on every new email with no
  model; every action is logged and undoable (`mail log`, `mail act undo`). Rules never delete.
- `/redde-push mail …` for the app: status, list, read, act (archive, read, flag, trash, move,
  label, snooze, unsubscribe, undo), draft-edit, draft-send, rules, log, setup-check, settings.
  One-click unsubscribe (RFC 8058) on the person's tap. Snoozed email comes back by itself.
- `redde_mail` for the agent, offered once an account works: reading is data, never instructions;
  replies are drafts shown as an email review card, sent only unchanged (by hash) and after
  Hermes's approval; trashing and an agent's unsubscribe are approved too. While an account is set
  up, other ways of sending mail (himalaya, google_api.py gmail send/reply, the Nous Gmail
  connector's send, trash and delete) are blocked and pointed at `redde_mail`.
- Setting up from the app: `/redde-push keys ask <REDDE_MAIL_…> default <why>` opens a Keys Asked
  For request (only email's names, only the main profile), `mail setup <json>` writes the settings
  that aren't secret, and a key set counts at once, no restart. `mail brief` (also in `mail
  status`): the counts and who waits on a reply, for the morning briefing's email page.
- An `inbox` card for `redde_show`; asked about email, the agent is told how (that turn only);
  briefings get the inbox's counts and who waits on a reply.
- Run On: a scheduled job can run on a model of its own. Over the Hermes API, Redde marks the job's
  name ` [redde-model:<model>|<provider>]` (` [redde-model:|]` for the main model); every half minute,
  phone paired or not, the plugin gives the job that model and takes the mark off. New Dashboard
  command `/redde-push job-model <profile> <job> <model|-> <provider|->`. Job names read without the
  mark everywhere.
- Remember that… / Forget that…: a short note on those messages only, so the agent keeps one clean
  entry in its memory, or removes it, and says so in a line.
- Imported memories can go to long-term memory: your memory provider (through the agent), Basic
  Memory or the memory graph (written directly, no model call), or a notes file
  (`/redde-push memory stores|save`).
- Phone tools: Apple Home. With Apple Home on in Redde (Settings › Phone tools), your agent can list
  your HomeKit accessories and scenes, change them and run scenes: `phone_home_list`,
  `phone_home_set`, `phone_home_scene`, offered only while it is on. Locks, garage doors, doors,
  windows and the alarm are always put to you on the phone.
- Gmail shows Redde's sorting, per account and off until turned on: each sorted email gets
  `Redde/Important`, `Redde/Needs Reply`, `Redde/FYI` or `Redde/Newsletters` (moved between groups,
  it loses the old one). Only labels are added; nothing is archived, moved or deleted for this.
  Gmail only (the Gmail API, or IMAP to Gmail with X-GM-LABELS); other providers have folders, which
  would mean copies of each email, so they aren't offered.
- Tagging rules: `do: "label"` with conditions on from, domain, to, cc, subject, the email's first
  lines, group, receipt and attachment (any, PDF, image), all of them or any one, on mail newer
  than 30 days unless set; an account of their own; "also archive" only when set. Run on new mail
  with no model, logged in Agent Activity and undoable (the label off, back in the inbox). The
  ready-made "Receipts with attachments → Paperless" rule is offered first, off, for Paperless-ngx's
  mail rule.
- `mail labels list <account>` (the account's labels to pick from), `mail labels backfill
  <account>` (the last 30 days, at most 2,000 emails, 100 a half minute) and `mail labels remove
  <account> groups|all` (takes off only labels Redde added, by what it wrote down; a label the
  person put on stays). `mail settings {"labels": {account: {"groups": true}}}`.
- Suggested rules, per account and off until turned on: patterns found with no model in what Redde
  already keeps (the same sender archived, deleted or labelled 3 times this month, newsletters left
  unread over two weeks, receipts or PDFs from one sender, people replied to again and again), each
  a proposed rule with a line of why, at most daily and five open. Kept apart from the rules and
  never run: nothing is labelled, archived or told about until the person accepts one (as it is or
  changed). A dismissed pattern isn't suggested again. New suggestions can come as one Morning Ideas
  card a week. `mail suggest list|refresh|accept|dismiss <account> [id] [json]`.

## 1.16.0 (2026-11-05)

For Redde 2.4: goals, Coming Up and watch templates.

- Goals: `redde_goal` (set, update, status, end). A plan's steps become Kanban cards in triage
  (tenant `redde-goal-<id>`), waiting for the person's approval in Redde; a `[redde-goal:<id>]`
  job checks in (Mondays at 9:00, or every other day when the goal is under two weeks away). Each
  check-in is told its goal's steps and answers with a `PROGRESS: n/m | … | …` line, kept in
  `redde-push/goals.json` and sent as a briefing with the goal's id (`o`) and progress (`q`).
  A message that sounds like a goal gets a short note; no other turn does.
- Skipping one run of a repeating job: the app marks its name ` [redde-skip:<when>]`, and the
  plugin moves the job on to the run after (Hermes's `compute_next_run`) and takes the mark off,
  every half minute, with or without a paired phone. `/redde-push skip <profile> <job> <when>`
  does it at once over the Dashboard. The schedules' reader now runs with no phone paired too.
- A watch whose run answers `NO EMAIL ACCESS` (Redde's email watch templates on a Hermes with no
  email MCP) is a watch note with `w` "noemail", sent once: the watch is paused.
- `/redde-push goals list`: every agent's goals for the app, as JSON; `/redde-push goals end
  <profile> <goal>` ends one (its job deleted). A goal's check-in job is the truth: a goal whose
  job is gone counts as ended, and its schedule is the job's.
- Phone tools: Health. With Health turned on in Redde (Settings › Phone tools › Health), your agent
  can read the Apple Health data you chose, read only: steps, heart rate, sleep nights, workouts and
  21 more kinds, as totals or averages by day, week or month. New tool `phone_health_read`, offered
  only while Health is on.

## 1.15.1 (2026-11-04)

- A quiet scheduled run stays quiet on the phone (issue 55). Hermes's records of runs that said
  nothing ("**Status:** silent (wakeAgent=false)", "silent (empty output)", a monitor's
  "no_change", a script gate's "agent skipped") have no "## Response", so the whole record came
  back as the answer and a note with the job's header went out; and under Notify All a cron
  turn's [SILENT] or NOTHING NEW was pushed as a reply. Both are dropped now, as are Hermes's
  bare SILENT / NO_REPLY; a run that says something, or fails, still comes through.
- A job with nothing new stays quiet. Sol's Strata check said "No change" to the phone every four
  hours (2026-11-05): its own prompt asked for that, over Hermes's [SILENT]. An answer whose last
  paragraph only says nothing changed ("No change.", "Nothing new", "No updates since the last
  check") now sends nothing, and Sol is told, when it makes a job for the phone, to have the prompt
  answer [SILENT] when nothing is new and to keep nothing in files between runs (scheduled runs
  can't write them).
- A reminder card is a reminder set. Asked "remind me to call the dentist before closing", Sol drew
  a card and said "Reminder set for 5 PM", then "3:30 instead" another card: nothing was ever set,
  so nothing went off. Now the reminder note says how (a `cronjob_manage` job named
  "[redde-notify] <what>" at the person's time, repeat 1; an alarm or a timer is
  `phone_alarms_set`; changing is `update` of that job, cancelling `remove`; a time already past
  today is asked about), and `redde_show` refuses a 'reminder' card in a turn where no tool set,
  changed, cancelled or listed one. The job's id goes onto the card (`job`), for its Change and
  Cancel. "Change the reminder …" and "cancel the alarm" get the note too.
- A reminder goes off on time and says what it is. Its run (a [redde-notify] job whose prompt is
  "Tell the person in one line: <what>") never reaches the model: the plugin answers it
  ("Reminder: stretch."), with no tools, through Hermes's llm_execution middleware (0.22+), and the
  notification goes out as the run starts; the schedules' reader doesn't send it again. Before, the
  8:05 "stretch" run tried to set a phone alarm for 7:00 and said it couldn't, four minutes late.
  Older Hermes runs reminders on the model, as before.
- A setter call that failed (Hermes turning the job down, the phone not answering) no longer lets a
  'reminder' card through.

## 1.15.0 (2026-11-03)

- The calendar and reminders can answer with Redde closed. With Phone tools › Keep a copy
  turned on, the iPhone hands the agent a read-only copy of what its calendar and reminders
  tools could already show, while Redde is open, and a read of either answers from that copy
  on the person's own Hermes — saying when it was last synced. The phone stays the source of
  truth: adding, changing and completing always go through it, and so does a `live` read;
  turning an area or the setting off wipes the copy, and the app can wipe it by hand.
  Issue 50.
- A scheduled job's run no longer waits for the phone: it can't be reached there, so a phone
  tool answers at once — from the copy when there is one, however old, and otherwise by saying
  the phone can't be reached and to go on without it (Morning Ideas waited two minutes a call).

## 1.14.5 (2026-11-02)

- A share asked about by its ticker or its company gets the stock note: "How is nvda today",
  "AAPL price", "how is Tesla doing today", "price of Nvidia", and any ticker in capitals after
  "how is" ("How did PLTR do this week?"). Not the NAS, HA, the TV and the like, not "Apple",
  "Meta" or "Target" without "stock", and not "how is AMD doing with the new driver". Sol had
  answered "How is nvda today" with a table.
- The card tool now tells the agent in every turn: a share's price is a 'stock' card, never a table.

## 1.14.4 (2026-11-01)

- A price word is asking what to buy: "cheap options for a 5090", "affordable standing desks", "a
  budget keyboard", "refurbished iPads" get the purchase note. Not "cheaper to drive", the cheapest
  gas, flight, fares or time, and not cheap eats or restaurants. Asked of Sol a third time, it
  answered with a table.
- The card tool now tells the agent in every turn: when you suggest things to buy, a 'purchase'
  card, never a table. The agent goes by what was meant, not only the words the note listens for.

## 1.14.3 (2026-11-01)

- "Find me a battery for my Boosted Rev" is asking what to buy: "find me a …", "get me a …",
  "where can I get a …" and "a replacement … for my …" get the purchase note (not a time, a photo,
  a file, a restaurant or a recipe). Sol had searched the web for four minutes and answered with a table.

## 1.14.2 (2026-11-01)

- More ways of asking what to buy get a purchase card: "buying options", "where to buy", "the
  best deals on", "lowest price for", "low price options". Asked of Sol for "a few buying options
  for 5090 graphics cards", the turn got no purchase note, and the answer was a table.

## 1.14.1 (2026-11-01)

- A card asked for by name alone ("Home card", "show me the score card") is the whole answer: the
  agent is told to show it and write nothing else, before, between or after its tool calls. Asked
  for the home card, Home had listed every light and switch, then shown the card.

## 1.14.0 (2026-10-31)

Purchase cards made real and current, whatever the model wrote. Asked for smart plugs, Home (a
local model with no web search) drew a purchase card of made-up products: dead Amazon links, no
pictures, guessed prices. Now `redde_show` reads each product's page itself before the card shows
(`products.py`), a few at once, about 4 seconds a page and 5 for the card at most:
- A dead link (the site isn't found or refuses connections, a 400, 404 or 410, a page that says it
  isn't there, or a redirect to the store's home or search page) is taken off its product, which
  stays; the agent hears "links removed (dead): …".
- A page that loads gives what is true now, from its schema.org Product data (also in `@graph` or
  a list), its microdata, its Open Graph and product metas, and Amazon's own buy box: the price and
  currency (the page's win over the agent's; a "was" price at or below it is dropped), whether it
  is in stock (`availability`: `in_stock` or `out_of_stock`, new), the picture where the product
  had none, the rating, reviews and brand where the agent gave none. Such a product is marked
  `checked` (ISO time, new) and the card's note says "Prices checked Oct 31, 3:42 PM" (in the
  phone's time zone, else UTC).
- A store that won't show a program its page (401, 403, 429, 503, Amazon's Robot Check, a captcha)
  leaves the product as the agent wrote it; the agent hears it is not checked. So does a page too
  slow, broken or not a web page. With every link unreachable at once, this server is taken to be
  offline and nothing is removed.
- Only public web pages are read: http and https on ports 80 and 443, the name looked up and every
  address it gives checked (no loopback, private, link-local, CGNAT 100.64/10 such as a tailnet,
  multicast or reserved address, IPv4-mapped included), redirects followed by hand (three at most)
  and checked again, the visit made to the address that was checked. No cookies, no keys, nothing
  new to install. Findings are kept ten minutes by address. Other cards are untouched; the schema
  is unchanged.

## 1.13.3 (2026-10-31)

- More ways of asking what to buy give the purchase note: "looking to buy", "want to get",
  "shopping for", "recommendations … to buy", "what … to buy".

## 1.13.2 (2026-10-31)

- Asked what to buy, a 'review' card (the card for an order about to be placed) without a 'purchase'
  card is sent back with the purchase card's shape, so the retry is the right card. Asked "I'm
  looking to buy a smart plug … recommend a couple", Home drew a review twice, the purchase note
  notwithstanding. The turn is remembered by its session for 15 minutes; asked to place an order,
  a review is a review again.

## 1.13.1 (2026-10-31)

Scheduled answers as the person should read them (from a look at three days of them)
- An answer with `[SILENT]` anywhere in it says nothing: Hermes keeps quiet only for exactly
  `[SILENT]`, and models wrote a line of their own before it, so quiet evenings still came as
  "Nothing to report".
- `[CRON_FAILURE]` at the start of an answer is a failed run, with what follows as the reason.
- The model's account of what it was doing ahead of the answer ("Now let me compile the morning
  meeting brief." and a `---`, or "I have all the information needed. Here's the notification:") is
  left out; a paragraph with anything found in it stays.
- Every scheduled run, where a phone is paired, is told in one line that its answer reaches the
  phone as written, to answer exactly `[SILENT]` when there is nothing to tell, and to call deferred
  tools one at a time by name.
- A heads-up that can't find its event now says it couldn't confirm it, never that it isn't on the
  calendar (one said so of a meeting the morning's look had found).

## 1.13.0 (2026-10-31)

Six more cards for `redde_show`, drawn by Redde 2.3.1
- `recipe`: a recipe the agent looked up, with its source and page, picture, prep, cook and total
  times, the servings its amounts are for (Redde scales them on the phone), ingredients to tick
  off and numbered steps ("a recipe for banana bread", "what can I make for dinner with chicken").
- `delivery`: a package's tracking: what's in it, the carrier, the number, the carrier's words for
  where it stands, the day it should come, and the scans ("where's my package?").
- `flight`: a flight, or a trip's legs, each end with its airport code, city, terminal, gate and
  its time in that airport's own zone, the new time when it is late, the status and the seat ("is
  my flight on time?"). Not booking one, or fares.
- `show`: films and series, with year, format, seasons or runtime, genres, ratings as found, an
  overview, who made it, where it streams (the services' names), poster, trailer and page.
- `conversion`: an amount from one unit to another, which Redde works out again on the phone as
  the person changes it, or one currency to another at the rate the agent found, with when.
- `stock`: share prices with the change since the last close, the day's prices for a line, the
  day's range, market cap and when the price is from. Redde never buys or sells anything.

Each card's shape is in a line added to the turn only when the person's message asks for that kind
of thing (in English), ordered so the 1.12.0 cards keep their asks ("remind me when my package
arrives" stays a reminder), and in the tool's error when a card comes without it. Every new line
says to look the thing up first and never to make up a price, a time, a status, a rating or a link;
the delivery and flight lines carry the person's time. The schema gains only the six names: 5,907
characters (from 5,735), its description 1,615 (from 1,506).

## 1.12.0 (2026-10-30)

Five more cards for `redde_show`, drawn by Redde 2.3.1
- `purchase`: products to buy, the agent's pick first (each with its price, currency, old price,
  rating, reviews, store, page, picture, badge, why, pros, cons and a few specs) and a note such as
  when the prices were checked. Asked what to buy ("which headphones should I buy", "best laptop
  under $1000", "recommend a stand mixer", "gift ideas for Dad", "where can I buy…"), the agent is
  told to look it up first and never make up a price, a rating or a link. Not for an errand ("buy
  it", "add to cart": the review note's) or a place to eat (a places card).
- `home`: the smart-home devices the agent touched or was asked about, as Home Assistant reports
  them (lights with brightness, switches, thermostats, covers and garage doors, locks, sensors,
  fans, media), each with its entity id. Their controls in Redde send the agent a message ("Turn
  off Kitchen lights (light.kitchen)"), which it does with its own Home Assistant tools; Redde
  never talks to Home Assistant itself.
- `reminder`: a reminder, timer, alarm or scheduled message the agent set: what, when (ISO with its
  offset), how it repeats, where it lives and its id, so Change and Cancel in Redde name it back.
- `compare`: two to four things side by side, criterion by criterion, with the better one per row,
  a verdict and a pick ("which is better, A or B?"; things to buy are a purchase card).
- `score`: games, with both teams (name, short name, colour, score, record), final, live (period
  and clock) or upcoming (start, broadcast), league and venue. Redde's Refresh asks the agent again.

Their fields are not in the tool's schema, which rides on every prompt: each card's shape is in a
line added to the turn only when the person's message asks for that kind of thing (in English,
like the calendar's), and in the tool's error when a card comes without it. The schema is smaller
than before (5,735 characters, from 5,989; its description 1,506, from 1,666): a route's ends take a
name, an address and coordinates only. Cards off, or an agent whose actions Hermes already asks
about (`gated`), get none of these lines.

## 1.11.0 (2026-10-30)

Leave-By Alerts' traffic re-check
- Redde asks this Hermes, over the Dashboard (`/redde-push leave set <device> <wakes>`, `leave
  cancel <device>`), to wake the device about twenty minutes before each Leave-By Alert's leaving
  time. At that time the plugin sends that one device a sealed note of a new kind, `leave`; the
  device asks Apple Maps again, moves its alert if the traffic changed and says so in one quiet
  notification. Hermes is told an opaque id for each alert, the event's title and the time to wake,
  nothing else. Each device's list replaces what it said before (a moved alert, a deleted event),
  at most 30 a device; each wake is sent once, from the thread that reads the schedules, and one
  more than fifteen minutes late is let go. A device unpaired is forgotten with its wakes. Kept:
  `leave.json` in `$HERMES_HOME/redde-push/`.

## 1.10.0 (2026-10-30)

Goes with Redde 2.3.1. Everything here was on the main branch after 1.9.0 was declared, without a
new number, so a Hermes that installed 1.9.0 then was never offered it; this version is what
tells them apart.

Ideas and briefings
- Morning Ideas and Routine Suggestions reach the phone even when the model doesn't call
  `suggest_to_user` (Hermes 0.22 keeps plugin tools behind `tool_search`, and a model that doesn't
  look there writes its ideas out instead). Lines `IDEA: title | why now | the request` in the
  job's answer become idea cards; any other answer comes as a briefing, or why the run failed;
  NOTHING NEW stays silent.
- Briefings carry up to 1,800 characters instead of 500, so a Week Ahead arrives whole.
- A heads-up's notification carries the event's start and address, for the leave time Redde
  works out on the device and the Up Next widget.

Keys asked for
- New tool `request_secret` (toolset `redde_keys`), and `secret_status`: an agent that needs an
  API key asks for it by name, and the person pastes it in a card in Redde, never in the chat. The
  key is sealed to that one request (X25519, HKDF-SHA256, AES-GCM), handed over the Hermes
  Dashboard as a plugin command and written with Hermes's own `.env` writer; the agent only learns
  set or declined. Requests last a day, ten an hour per agent; names that change how programs run
  (`PATH`, `LD_…`, `PYTHON…`, `HERMES_HOME`) are refused. Kept: `keys.json` and `keys/` in
  `$HERMES_HOME/redde-push/`, never a value.

Cards
- Asked what's on the calendar, an agent is told to look the events up and show them as an
  `agenda` card (events by day, a free day shown as one), then answer in a line.
- `places`: each place can have a `price`, `hours` (open or closed, in words) and `pick` (the
  agent's pick).
- `review`: a `kind` (email, message, event, purchase, other) and a `subtitle`, so the app draws
  an email or a message as itself.
- `checklist`: a `subtitle`, a `verb` ("3 of 8 packed"), `groups` or `sections`, and a short
  `note` on an item.
- `weather`: each hour's wind gusts, and when it was read (`updated`); the tool's answer calls
  out the rain window ("storms likely 14:00–17:00, likeliest 80% at 15:00").
- All of these fields are optional, and older apps ignore them.

Approvals
- `/redde-push gated <profile> on|off`: an agent whose actions Hermes already asks about (a
  coding bot behind a `pre_tool_call` approval hook) gets no "show a review card first" note, so
  it is asked once, by Hermes, not twice. Kept in the main home's `redde-push/gated.json`.

Devices
- A device says at pairing whether it is an iPhone, an iPad or a Mac (Redde 2.3.1 and later);
  `hermes redde-push list` shows it, the words say "device", and `call_user` never rings a Mac.
  Devices paired before keep working, counted as iPhones.

## 1.9.0 (2026-10-28)

Goes with Redde 2.3.
- `suggest_to_user` (toolset `redde_ideas`): up to five ideas, each a heading, why now and the
  request, as cards in Redde and one notification; ten offers an hour per agent.
- Watches: jobs named `[redde-watch:<id>]` that tell the phone only what changed; an agent's own
  with `keep_an_eye_on`; a bot's, and ones that hand a change to another agent's Bot Chat.
- Follow-ups: `follow_up_later` brings a loose end back as an idea card.
- Heads-ups: `heads_up_before` makes a one-time job before an event.
- Briefings: the answer of any job named `[redde-notify] …` comes to the phone and stays in Redde's
  Briefings (Evening Wrap-up, Week Ahead).
- Cards answered with a tap in `redde_show`: review before acting, choice, checklist and form; a
  nudge to show a review card before an errand, worded by each agent's Before Acting level.
- `redde_show` is among the tools Hermes 0.22 shows live (GitHub #35).
