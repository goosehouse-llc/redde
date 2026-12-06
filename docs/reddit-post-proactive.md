# Reddit post: the proactive update

Drafted 2026-11-23 from Sam's draft ("finish this reddit post. clean up the beginning, add more
examples of what Redde can do now"), reworked the same day to lead with Plan For It and cut the
triggers to one line. Not posted. Most of it is plugin 1.38–1.41 (on GitHub now) and the app's next
release (2.7, on hold): post once that's out, or say "coming in the next update".

## Title

I want to tell Hermes "I'm doing something" and have it work out how to help

## Body

For me, the endgame is a fully proactive Hermes assistant: one that speaks up before I've thought to ask, and when I tell it what I'm up to, works out how to help.

A few weeks ago someone here asked about Muse/Grokbot. They cross European borders regularly and need a special 3-day insurance each time, and the assistant knew that and reminded them to renew before it ran out. Their question was simple: why can't Hermes do the same?

So I built it into Redde. A small background loop watches your email, calendar and dates without using the model, which only runs when there's something worth thinking about.

That's where your choice of model matters. Muse and Grok get away with a lot because they run on frontier models. Qwen 3.6 MoE is good, but it won't get you all the way there. I've been using DeepSeek 4.1 (1017) through Venice.ai's end-to-end encrypted tier, and it's been great. If you're looking at hosted inference, Venice's privacy policy is worth a read.

### Plan For It

Tell it what you're about to do: *"We're driving to Montreal Friday."*

Instead of guessing, it comes back with a short list of things it could do, and you tick the ones you want:

- Check the border rules and your car insurance (now)
- Weather on the route (now)
- A packing list (now)
- A leave-by alert for traffic (Friday, 7 AM)
- A text to Robin when you leave (Friday, 7 AM)

Tap **Do These**. It does the "now" ones right away, and the later ones come back when it's time.

It works for anything that takes planning. A few more, with the kind of list you'd get back:

- *"We're hosting Thanksgiving for 12 on Thursday."* → A shopping list for 12, a cooking timeline worked back from dinner, a reminder Monday to start thawing the turkey, and a message to your guests about what to bring.
- *"I'm starting a new job Monday."* → Your commute at that hour, a first-day checklist, the day on your calendar, and a leave-by alert that morning.
- *"We're moving next month."* → A week-by-week checklist, a list of who needs your new address, a reminder to book movers, and one to switch the utilities over.
- *"We're going camping this weekend."* → The forecast where you're headed, any fire restrictions, a packing list, and a reminder Friday to charge everything.
- *"I'm running a half marathon in April."* → A weekly training plan on your calendar, race-day logistics, and a reminder to taper the week before.
- *"I'm presenting to the board Thursday."* → A rough outline, your recent emails on the topic, time blocked to rehearse, and a reminder the night before.
- *"We're selling our car next week."* → What it's worth right now, a draft listing, a paperwork checklist, and a reminder to clear it out.

Your model writes the list, so yours will vary. Anything it would send, book or buy shows you a draft first. And if you ask for one thing (*"We're driving to Montreal Friday, find me a hotel"*), it just does that, with no list.

### What else it does now

**The border example**
- Tell your agent once: *"Whenever I drive into France I need the 3-day car insurance."* Heads-Ups, Morning Ideas and the Week Ahead check every trip against it, including the days around it, and tell you when the policy runs out before you're back.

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

**People**
- An hour before a meeting someone invited you to, you get what's open with them: something you promised, a question you're waiting on, your last email. If there's nothing, there's no card.

**Watching**
- *"Make me a Christmas movie list"* gives you a clean list, posters and all, that you tick off as you watch.
- Plan one: *"We're watching Die Hard Friday night."* You get a reminder that day. The next morning it checks whether Jellyfin shows it as played. If so, it's ticked off the list; if not, it offers to find another night.
- A film on your list that shows up in your Jellyfin library gets a heads-up. So does a new season of a show you finished.

**Habits**
- Buy milk every 6 days or so, and on day 6 it asks whether to add milk to your grocery list.

**It knows when to be quiet**
- Suggestions come in the day, at most one batch an hour, and never repeat.
- **Don't Suggest This** keeps an idea away for good.
- Ideas you keep ignoring go quietly into the drawer.
- Each area has its own switch in Settings → Your Day → Follow-Through.
- The watching runs on your own Hermes server. Nothing goes to me, and the model only sees what you've set it up to see.

The plugin side is on GitHub now (Redde plugin 1.41), and the app side comes in the next update.

App Store: https://apps.apple.com/app/id6810900557
Source: https://github.com/goosehouse-llc/redde

What would you want to be able to tell your assistant you're doing, and what should it offer?
