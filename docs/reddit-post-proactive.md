# Reddit post: the proactive update

Drafted 2026-11-23 from Sam's draft ("finish this reddit post. clean up the beginning, add more
examples of what Redde can do now"), reworked the same day to lead with Plan For It and cut the
triggers to one line. 2026-12-08: the body below is Sam's final text, word
for word (formatting only); the Coming in 2.8 section is added at the end. Not posted. Most of it is plugin 1.38–1.41 (on GitHub now) and the app's next
release (2.7, on hold): post once that's out, or say "coming in the next update".

## Title

I want to tell Hermes "I'm doing something" and have it work out how to help

## Body

First, thank you! 3500 downloads and counting...

I want to tell Hermes "I'm doing something" and have it work out how to help.

For me, the endgame is a fully proactive Hermes assistant: one that speaks up before I've thought to ask, and when I tell it what I'm up to, works out how to help.

A few weeks ago someone mentioned a specific use case for Muse/Grokbot. In their use case, they cross European borders regularly and need a special 3-day insurance each time. The assistant knew that and reminded them to renew before it ran out. Their question was simple, why can't Hermes do the same?

This got me into a conversation with Opus about how those products implement catalysts and triggers for actions.

While there’s no one size fits all, there are a set of rules you can put in place based on plugin background loops, emails with pertinent info, and time based crons, to allow for this type of behavior.

So I built it into Redde. A small background loop watches your email, calendar and dates without using the model, which only runs when there's something worth thinking about.

(Keep in mind, a lot of this is dependent on the quality of model running behind the actions. The reason Muse and Grok get away with a lot of this is that they are frontier. Qwen 3.6 MoE while good, may not get you there. If you haven't tried Venice.ai, their ete encrypted privacy models seem a great fit for Hermes. I've been experimenting with Deepseek 4.1 1017, and it works great for these proactive actions)

### Just tell it what you're about to do

*"We're driving to Montreal Friday."*

Instead of guessing, it comes back with a short list of things it could do, and you tick the ones you want:

- Check the border rules and your car insurance (now)
- Weather on the route (now)
- A packing list (now)
- A leave-by alert for traffic (Friday, 7 AM)
- A text to Sam when you leave (Friday, 7 AM)

Tap **Do These**. It does the "now" ones right away, and the later ones come back when it's time.

It works for anything that takes planning. A few more, with the kind of list you'd get back:

- *"We're hosting for 12 on Thursday."* → A shopping list for 12, a cooking timeline worked back from dinner, a reminder Monday to start thawing the turkey, and a message to your guests about what to bring.
- *"I'm starting a new job Monday."* → Your commute at that hour, a first-day checklist, the day on your calendar, and a leave-by alert that morning.
- *"We're moving next month."* → A week-by-week checklist, a list of who needs your new address, a reminder to book movers, and one to switch the utilities over.
- *"We're going camping this weekend."* → The forecast where you're headed, any fire restrictions, a packing list, and a reminder Friday to charge everything.
- *"I'm running a half marathon in April."* → A weekly training plan on your calendar, race-day logistics, and a reminder to taper the week before.
- *"I'm presenting to the board Thursday."* → A rough outline, your recent emails on the topic, time blocked to rehearse, and a reminder the night before.
- *"We're selling our car next week."* → What it's worth right now, a draft listing, a paperwork checklist, and a reminder to clear it out.

Your model writes the list, so yours will vary. Anything it would send, book or buy shows you a draft first. And if you ask for one thing (*"We're driving to Montreal Friday, find me a hotel"*), it just does that, with no list.

### What else you ask?

**Bills and paperwork**
- A bill in your email (or a new document in Paperless) gets a reminder 3 days before it's due. Two days after, if no payment confirmation has come in, you're asked whether it was paid. Autopay bills only get the check.
- Your passport comes up 3 months before it expires. Insurance policies, registrations and warranties come up a month ahead.

**Things you said you'd do**
- Write *"I'll send you the signed copy by Friday"* in an email. If nothing has gone to that person by Friday afternoon, Redde offers to do it and drafts the email.
- Ask someone a question and hear nothing for 4 days, and it offers a polite nudge. Their reply makes it go away on its own.
- An email you've owed a reply for 3 days comes up once.

**Orders**
- "Arriving today" on the morning a package is due. If it's two days late, it offers a note to the shop. When it arrives, it's ticked off your gift list.
- A return window comes up 5 days before it closes, and a free trial 3 days before it charges you.

**Trips**
- A flight or hotel confirmation in your email sets things up:
  - 3 days before: a packing list built from the weather, and the trip put on your calendar so the leave-by alert can time it.
  - The day before: a check-in reminder with your booking code.
  - The day after you're back: an offer to gather your trip receipts.

**The border example**
- Tell your agent once: *"Whenever I drive into France I need the 3-day car insurance."* Heads-Ups, Morning Ideas and the Week Ahead check every trip against it, including the days around it, and tell you when the policy runs out before you're back.

**People**
- An hour before a meeting someone invited you to, you get what's open with them: something you promised, a question you're waiting on, your last email. If there's nothing, there's no card.

**Watching**
- *"Make me a Christmas movie list"* gives you a wall of posters you tick off as you watch.
- Plan one: *"We're watching Die Hard Friday night."* You get a reminder that day. The next morning it checks whether Jellyfin shows it as played. If so, it's auto ticked off the list; if not, it offers to find another night.
- A film on your list that shows up in your Jellyfin library gets a heads-up. So does a new season of a show you finished.

**Habits**
- Buy milk every 6 days or so, and on day 6 it asks whether to add milk to your grocery list.

**It knows when to be quiet**
- Suggestions come in the day, at most one batch an hour, and never repeat.
- **Don't Suggest This** keeps an idea away for good.
- Ideas you keep ignoring go quietly into the drawer.
- *Each area has its own switch in Settings* → Your Day → Follow-Through.
- The watching runs on your own Hermes server. Nothing goes to me, and the model only sees what you've set it up to see.

This is the functionality I've been looking for in a self-hosted agent. What would you want to automate for you?

Try it for yourself and let me know what you think!

App Store: https://apps.apple.com/app/id6810900557

Source: https://github.com/goosehouse-llc/redde

Website: https://redde.goosehouse.org

### Coming in 2.8

The next update makes your day easier to see at a glance, and puts more of this within a tap:

- **Four places in the drawer:** Today, Lists, Goals and Work.
- **Due Today:** bills, returns, renewals and anything about to expire sit on the Today page, and you tick them off right there.
- **Everything waiting on you, in one list:** approvals and questions from every chat and bot, with buttons, for as long as Hermes waits.
- **Edit a briefing:** long-press your morning briefing to change when it runs or what it asks, or to pause or delete it.
- **Make it a routine:** long-press something you asked, and it runs on a schedule from then on.
- **Designs in the chat:** when your agent writes HTML or SVG, Redde draws it right there. Flip it over, save it to Photos or as a PDF, or print it. Zips open on the phone, too.
- **Lists and goals your way:** a poster shelf and ticket stubs for film lists, to-dos in four layouts with dated items under their day, and goals laid out as a trail. Long-press a film for TMDb, Wikipedia or where to watch it.
- **Home Screen widgets:** your day, what's next and when to leave, your goals and your agents.
- **Notifications by how much they matter:** each kind can make a sound, just show a banner, or wait for the summary.
- **A default bot** to open to, **search in Settings**, and a new **Code Blue** icon.
- Fixes, including the crackle on the car's stop sound and Local Call getting stuck on Speaking.
