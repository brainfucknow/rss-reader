# FQ-53 · Gate 1 · Product

Source: [#53 Fix dependency vulnerabilities so the deep audit gate passes](https://github.com/brainfucknow/rss-reader/issues/53)

## The problem

There are two groups of people.

**Readers** trust the app with their account, their password and what they read. The app
is built on third-party components that have publicly known security flaws. Fixes exist for
all of them, and nobody has applied them. Every day they stay unpatched, anyone who reads
the public advisories knows where to look.

**The maintainer** can't ship the changes that matter most. Every change to sensitive parts
of the app (the database, sign-in, the build pipeline) has to pass a strict safety check,
and that check refuses any release with known flaws in it. So the data model every feature
needs (#48), the password-hashing fix (#55) and the Python upgrade (#56) are all stuck. None
of them can be fixed on its own: the old flaws have to go first.

## What success looks like

| Measure | Target |
|---|---|
| Known high or critical flaws in the server's components | 0 at release time |
| Known high or critical flaws in the browser app's components | 0 at release time |
| The strict safety check on sensitive changes | Passes, so #48, #55 and #56 can proceed |
| What a reader notices | Nothing: same screens, same behaviour, still signed in |
| Every existing automated check | Still passes |

The last two rows are the contract. If a reader can tell anything changed, it failed.

## Announcement

> **Under the hood: security patches.**
> We've applied the published security fixes to every component the reader is built on.
> Nothing looks or works differently, and you stay signed in. It also unblocks the
> work on feeds and folders.

## Screens

None change. No mockups.

## What we are deliberately not doing

- **No new features and no visible changes.** A component upgrade that would change what
  a reader sees gets held back and tracked separately.
- **No change to how passwords are stored.** That's #55.
- **No new Python version.** That's #56.
- **No new components** added to replace old ones. Fixes come from newer versions of what's
  already there.
- **Not chasing low or moderate findings**, beyond what the safety check requires. On the
  browser side the check counts only high and critical. On the server side it counts every
  known flaw, so those all go.
- **No permanent policy here.** This item clears today's backlog. How to stop it building
  up again is question 1 below.

## Kill check

Should this exist? **Yes.** It's the gate in front of every sensitive change in the
backlog. Not doing it means turning off the safety check, which is the alternative in
question 1.

## Decisions (human, 2026-12-01)

1. **Policy: dated exceptions.** When a published flaw has no fix, or the fix would change
   what readers see, a named and written-down exception with an expiry date and a review
   is allowed. Everything else still blocks the strict check. Changing the factory's rules
   to allow this is the human's change to make. This item proposes the mechanism and
   doesn't edit protected policy itself.
2. **Developer-only tools may take major-version jumps in this item**, as long as every
   existing check still passes.

## Questions for you (product and policy, not technical)

1. **When a published flaw has no fix yet, or the fix would change what readers see, what
   happens to the strict check?**
   - (a) Everything stops until it's resolved, which is today's behaviour.
   - (b) A named, dated exception is allowed: it's written down with an expiry, and it's
     reviewed.
   - (c) The strict check stops treating known flaws as blocking, and they're reported
     instead.

   This item clears today's list either way. The answer decides what happens next time.
   Options (b) and (c) mean changing the factory's own rules, which only you can do.
2. **May developer-only tools take larger jumps** (for example, a new major version of the
   test runner) if readers can't be affected? Or should those be split into their own
   items as well?
