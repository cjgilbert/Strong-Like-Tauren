# Changelog

## 0.1.16

- New: "Save for next Feat" in a Feat exercise's Skip... menu moves that exercise to your next Feat (marked "(saved)") instead of skipping it. Up to 3 can wait at once, a saved exercise can't be saved again, saves older than a day are dropped, and saving never counts as a skip. The Rage bar tooltip lists what's waiting.

## 0.1.15

- New: starting a flight can offer an optional Bonus Feat of Strength to fill the wait. It uses no Rage and doesn't delay your next Feat, it's offered at most every 30 minutes, and declining costs nothing (Settings: Offer a bonus Feat when a flight starts).

## 0.1.14

- New: Club rewards. Each reputation standing unlocks a title (from "the Couch-Bound" to "Strong Like Tauren"), Totem skins (Thunder Bluff at Friendly, Bloodhoof Gold at Revered, a glowing Exalted skin) and new Club chat lines. Pick your title and skin on the Today tab, which also lists every reward and when it unlocks.
- New: reaching a new standing shows a big banner, a "You are now Honored..." line and a popup listing what you unlocked.
- New: Well Rested. A Walkabout finished in full before you're Rooted earns +50% reputation (38 instead of 25).
- New: reputation gains appear in chat like the game's own ("Reputation with Bloodhoof Athletic Club increased by 38."), with a once-a-day note when you hit the daily limit (Settings: Show reputation gains in chat).
- Changed: your title shows in the minimap tooltip and the Totem's reputation bar tooltip.

## 0.1.13

- Changed: "Dumbbell press" is now "Overhead dumbbell press", with a clearer description (standing, from shoulders to overhead).

## 0.1.12

- Changed: the centered reminder shows each exercise's real name next to its pun (e.g. "Charge Lunges (Lunges) x10 each leg"), and a single untimed exercise gets a Done button right on the reminder.
- Changed: the Totem's Skip button is now "Skip..." with "Skip" and "I did some..." (log a partial amount); right-click Done still works too.
- Changed: the Totem's bottom line tells the pauses apart ("Clock paused · getting up", "Reminders paused · 30m left" or "until reload"), each with a Resume button; the minimap tooltip says what right-click does.
- Changed: the snooze menu says "Hide all for:", and the Snooze tooltips explain that snoozing hides every pending exercise.
- New: tooltips on the seated clock and Rage bars explain Walkabouts, Rooted, Rage sources, banking and the Feat cooldown; Feat tooltips show when they expire, and an expired Feat says so in chat (no penalty).
- Changed: Settings is shorter, with fine-tuning under "Advanced settings"; clearer names ("Also flash a big text banner", "Wait before reminding again (if ignored)"); one Break length control.
- New: first-run setup explains where reminders and the Totem appear and has a "Show me a sample reminder" button.

## 0.1.11

- Changed: two-sided exercises (lunges, mountain climbers, torso twists, step jacks) are counted per side and say so (e.g. "x10 each leg"), so higher tiers never give an odd number to split; past history is converted.

## 0.1.10

- Fixed: clicking Done, Skip or Swap in the Totem during combat (including your pet's) updates it right away instead of after combat ends.

## 0.1.9

- New: a Do now button in the Totem (and `/tauren unsnooze`) brings snoozed exercises back early.

## 0.1.8

- Changed: reputation bars show progress within your current standing (e.g. 250 / 3,000), like the game's own reputation bars.

## 0.1.7

- Fixed: the centered reminder now appears whenever new exercises show up in the Totem, including right when a snooze ends and when a Feat is earned; the reminder backoff only applies to reminders you have ignored. Feats are now reminded right away by default (a saved "With my next Walkabout" is switched to "Right away" once).

## 0.1.6

- New: extra Rage now banks up to 200 instead of going to waste; at 200 your next Feat is a Double Feat with twice the exercises (Settings: Bank extra Rage).
- New: a Double Feat is an ENRAGED! moment: a red-orange center banner, a war-horn sound, a red-glow reminder titled "ENRAGED! Double Feat of Strength", and the achievements Unbridled Rage and Berserker.

## 0.1.5

- Fixed: reminders could stop appearing for the rest of a session after a cutscene, boss fight or loading screen whose end the game didn't report.
- New: the Totem says when reminders are on hold and why; `/tauren debug` shows the reason.

## 0.1.4

- Changed: snoozing hides the snoozed exercises completely; when the snooze ends they return as a normal reminder (same sound, popup and quiet-time rules, waiting for a safe moment if needed).

## 0.1.3

- Changed: the due reminder appears top-center with a glow, closes on click, Escape or X, and pauses its 10-second timer while hovered.
- New: choose the reminder sound (Alert, Horn, Chime, Menu) with a Test button in Settings; Alert (ready check) is the default.

## 0.1.2

- Changed: due Walkabouts and Feats now show a compact reminder that plays a soft sound, flashes the taskbar and closes itself after 10 seconds (nothing is skipped; skip from the Totem).

## 0.1.1

- New: Totem buttons to pause the seated clock while you step away (auto-resumes on any input after 5 seconds) and to reset it when you've already been up.
- Fixed: the reminder popup now updates as you finish exercises and hides when everything is done.
- Fixed: long exercise names are no longer cut off with "..." in the popup and Totem.
- Fixed: the Undo popup has an OK button, and every popup has a close X that never changes your history.
- Fixed: the reputation bar always shows reputation (no lingering exercise name or green color).
- Fixed: the seated clock resets on login after the game was closed for 10+ minutes; time with the game closed never counts as sitting.
- Fixed: collapsing or expanding the Totem takes effect immediately, even in combat.

## 0.1.0

First release, for WoW Forever (interface 16001).

- Walkabouts: a timed 2-minute break every ~30 minutes of seated play (1 to 5 minutes, 20 to 60 minute interval), with a "Rooted" debuff that grows overdue breaks to 5 minutes and is never owed.
- Rage and Feats of Strength: passive Rage plus quest, level-up, death, boss, new-map and Hearthstone sources with diminishing returns; a Feat of 2 exercises at most once per 45 minutes.
- Totem: a movable corner tracker for pending items, with Done / Partial / Snooze / Swap / Skip.
- Safe moments: nothing pops up in combat, boss encounters, loading screens, instances or while dead; nudges at taxi starts, rest areas, instance exits and similar.
- Fatigue-aware exercise picker: recency, per-hour and per-day muscle caps, "Why this?", Swap, and a fallback move.
- About 22 built-in exercises with puns, an exercise editor, custom exercises, and timed exercises with a countdown.
- Intensity tiers Critter, Peon, Grunt, Kodo and Tauren, plus custom percentages and per-exercise and per-group overrides.
- Filters: Quiet, No floor, Easy on wrists, Equipment I have, and Rest day.
- Away detection with "Did you get up?" and automatic break credit.
- History, stats, manual logging (`/tauren log`), and undo.
- Share strings for exercise lists, with checksum and safe import preview.
- Reputation with the Bloodhoof Athletic Club, the daily quest "Earthmother's Calling", streaks, and achievements.
- Main window (`/tauren`, `/slt`), Esc, Options, AddOns page, minimap button, and Addon Compartment entry.
- First-run setup with health disclaimer and a Health tab with cited sources.
- `/tauren selftest` and `/tauren sim` for in-game verification.
