# bug-145-release-day-sorts-under-2025

Short form. Goal: under "Recently updated on PS5" a game that came out today does not sit below games last updated a year ago (Jun, beta 4, item 86: Silver Palace "Released 14 Dec" under Balatro, Feb 2025).
Cause (read from `AppModel.updatedFirst`): three groups, so every game with an update outranked every game without one, whatever the dates. The tile caption says "Released 14 Dec" while the row sits under 2025 dates.
Smaller alternative: rename the sort (rejected by Iris: the name is right, the rule is wrong for launches). Do nothing: not allowed (Jun's report is top priority).
Decision (Iris, options.md section 3, option A): a game's date is its newest On PS5 update or, if none, its release date when that is not in the future; those games sort together, newest first. Games not out yet follow (soonest first, undated last), then name. The label "Recently updated on PS5" still reads true: a launch is the game's first PS5 event. Tested in RecentlyUpdatedSortTests.
Risk named: Terry's 8 Nov complaint ("all the titles at the top still say no updates", r053) was about the added-date fallback; here the date shown on a no-update row is its own release date, which the caption says, and it only leads when it is newer than every update.
Weighed in: Iris (decision, design sign); Quinn signs.
Learning: a sort that groups by "has the key" before comparing dates can contradict the dates the rows show; compare one date per row.
