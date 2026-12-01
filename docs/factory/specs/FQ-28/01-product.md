# FQ-28 · Gate 1 · Product

Source: [#28 RSS-01: Store feeds, subscriptions, articles, and reader state](https://github.com/brainfucknow/rss-reader/issues/28)

## The problem

A reader follows a set of sites and expects their reader to remember two things: what they
follow, and where they are in it. They need to trust that:

- following a site twice doesn't give them two copies of it,
- an article they've seen doesn't come back as new because the site re-published it or the
  reader checked again,
- what they've read and saved is still there the next day, on any device they sign in from,
- nobody else who uses the same reader can see what they follow, read or save.

Today the app has accounts but nothing to follow. Every reading feature in the backlog
(adding feeds, the newsfeed, unread counts, Read Later, folders, search) rests on getting
these four promises right first. If they're wrong, each later feature inherits the bug.

## What success looks like

| Promise | Measure |
|---|---|
| One subscription per site per reader | Following the same feed again, any number of times, leaves exactly one subscription |
| No phantom "new" articles | Checking a feed again, or retrying a failed check, never creates a second copy of an article already stored |
| State is durable | Read and saved marks survive sign-out, sign-in and a different device, with no loss |
| State is private | Under every access path, one reader sees nothing of another reader's subscriptions, read marks or saved articles |
| Safe to retry | Any action a reader takes (subscribe, mark read, save) can be repeated after a network failure without a duplicate or a different result |

These are pass/fail and stay that way. Partial success on the privacy row is failure.

## Announcement

> **Your reading is yours, and it stays put.**
> The reader now keeps track of every site you follow and every article you've read or
> saved, privately to your account. Follow a site twice and you still have it once. Lose
> your connection mid-click and try again: nothing duplicates. Sign in tomorrow from
> another device and you're exactly where you left off.

That announcement is honest only once #30 (adding feeds) and #35 (read state) ship on top
of this. On its own, this item changes nothing a reader can see.

## Screens

None. This item has no user interface. Feeds appear on screen from #30, and articles from
#33. No mockups are needed.

## What we are deliberately not doing

- **No screens and no user-facing actions.** This item is the foundation that #30, #33 and
  #35 build on.
- **No fetching or reading feeds from the internet.** That's #29.
- **No folders, tags, rules, filters or search.** Those are #32, #42, #44, #45 and #41. This
  item only has to leave room for them.
- **No shared or social reading:** no sharing subscriptions, no public profiles, no seeing
  what others follow. Two readers following the same site are invisible to each other.
- **No private or password-protected feeds.** The backlog assumes public feeds only.
- **No deleting old articles.** Everything is kept for now. A retention policy is a later
  decision (see question 2).
- **No per-reader renaming or customising of a site's title.**
- **No offline mode.** "Durable" means it survives on the server, not on the device.

## Kill check

Should this exist? **Yes.** It isn't optional: 18 of the 19 backlog items depend on it
directly or through another item.

## Product decisions (human, 2026-12-01)

1. **First follow: everything stored for the site starts unread.** A reader who follows a
   site with 30 stored articles sees 30 unread. A large day-one count is accepted.
   *Clarified at gate 2 (human decision C, 2026-12-01):* articles are stored per reader,
   so "stored" means what the site publishes when the reader follows it. A reader never
   sees history that someone else's subscription collected. This keeps the privacy promise
   whole.
2. **Retention: keep everything for now.** No articles are deleted. Revisit when storage or
   the speed of the article list becomes a problem.
3. **Unfollow, then follow again: old read marks come back.** Read marks stay with the
   reader through an unfollow, the same way saved articles do (#30). After following again,
   articles read before are still read. Articles that arrived while the reader wasn't
   following start unread, as decision 1 implies.
