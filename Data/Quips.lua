local ADDON, ns = ...
local L = ns.L

-- Flavor lines, picked at random per situation. %s placeholders are noted per table.
ns.D = ns.D or {}
ns.D.QUIPS = {
  due = {
    L["Zug zug. Time to move."],
    L["Your Tauren senses are tingling: Walkabout time."],
    L["The Earthmother calls. Stretch those hooves."],
    L["Stand up, champion. The plains await."],
    L["Even Cairne got up from his chair now and then."],
  },
  rooted = { -- %d = stacks
    L["Rooted (x%d). Break free!"],
    L["You are Rooted (x%d). Not even Entangling Roots lasts this long."],
  },
  feat = {
    L["Rage full! A Feat of Strength awaits."],
    L["Feat of Strength unlocked. Lok'tar!"],
    L["Your Rage overflows. Channel it."],
  },
  enraged = {
    L["ENRAGED! Your Rage boiled over: 200 banked. This Feat hits twice as hard: double the exercises."],
    L["The Earthmother can't contain you. Rage 200: a Double Feat of Strength awaits."],
    L["Bloodlust! Banked Rage maxed out: twice the exercises, twice the glory."],
    L["You are Enraged (200 Rage). Strong like TWO Tauren: Double Feat incoming."],
  },
  flavor = {
    death  = L["The Spirit Healer demands penance."],
    boss   = L["Loot squats: the boss dropped your legs day."],
    level  = L["DING! Celebrate with a bigger set."],
    zone   = L["New lands, new steps. Explorer's March."],
    hearth = L["Hearth to the kitchen: grab some water."],
    quest  = L["Quest reward: one Feat of Strength."],
  },
  done = {
    L["Strong like Tauren!"],
    L["Lok'tar ogar!"],
    L["Zug zug."],
    L["You feel stronger. (Strength +1. Not really. But really.)"],
    L["Earthmother's Vigor washes over you."],
    L["Work complete!"],
  },
  skip = {
    L["At least I have chicken."],
    L["No shame. The plains will wait."],
    L["Skipped. Leeroy would be proud. Maybe."],
  },
  defer = {
    L["Saved for your next Feat. The Rage remembers."],
    L["Stored in the bank of gains."],
    L["Not today. It will be waiting for you."],
  },
  snooze = { -- %d = minutes
    L["Time is money, friend! Snoozed %d min."],
    L["Five more minutes, mon. (Okay, %d.)"],
  },
  rageCapped = { -- %s = time left (banking on: the bar is full at 200)
    L["Rage banked full. Double Feat in %s."],
  },
  rageCappedOff = { -- %s = time left (banking off: the bar is full at 100)
    L["Rage capped. Feat in %s."],
  },
  featExpired = { -- a Feat ran out its clock unfinished
    L["Your Feat of Strength expired. No penalty, Rage keeps building."],
    L["Your Feat expired unclaimed. No harm done: your Rage keeps building."],
    L["That Feat of Strength expired. The plains forgive you; a new one will come."],
  },
  taxi = {
    L["Flight time! Perfect for a quick Walkabout."],
    L["Wind rider's got the reins. Your legs are free."],
  },
  flight = {
    L["Flight time! A bonus Feat of Strength while the wind rider flies?"],
    L["Long flight ahead. Squeeze in a bonus Feat?"],
    L["The wind rider does the work. Want a bonus Feat meanwhile?"],
    L["Nothing to do but wait. A bonus Feat, perhaps?"],
  },
  rest = {
    L["You feel rested. So do your legs. Use them."],
    L["A cozy inn. A perfect moment to move."],
  },
  leave = {
    L["Dungeon cleared? Body next."],
    L["You made it out. Now stretch it out."],
  },
  awayAsk = {
    L["Welcome back! Did you get up while you were away?"],
  },
  awayCredit = {
    L["Welcome back! Counted that as a break."],
  },
  early = {
    L["Good moment for an early Walkabout?"],
  },
  paused = {
    L["Reminders paused. The Totem keeps watch quietly."],
  },
  hello = {
    L["Strong Like Tauren loaded. Type /tauren. Lok'tar!"],
  },
}
