local ADDON, ns = ...
local L = ns.L

-- Reputation rewards: titles and Totem skins unlock at a standing (index into C.STANDINGS), plus club quips.
ns.D = ns.D or {}

ns.D.TITLES = {
  { id = "couch",   standing = 1, name = L["the Couch-Bound"] },
  { id = "stirring", standing = 2, name = L["the Stirring"] },
  { id = "hoof",    standing = 3, name = L["Hoof-Raiser"] },
  { id = "limber",  standing = 4, name = L["the Limber"] },
  { id = "plains",  standing = 5, name = L["Plainsrunner"] },
  { id = "kodo",    standing = 6, name = L["Kodo-Thighed"] },
  { id = "thunder", standing = 7, name = L["Thunder Hoof"] },
  { id = "tauren",  standing = 8, name = L["Strong Like Tauren"] },
}

-- bg = {r, g, b, a}, border = {r, g, b}. "mulgore" is the original Totem look (the Theme's bg and border colors).
ns.D.SKINS = {
  { id = "mulgore",   standing = 1, name = L["Mulgore"],
    bg = { 0.16, 0.10, 0.06, 0.96 }, border = { 0.30, 0.20, 0.10 }, glow = false },
  { id = "bluff",     standing = 5, name = L["Thunder Bluff"],
    bg = { 0.10, 0.12, 0.16, 0.96 }, border = { 0.25, 0.62, 0.90 }, glow = false },
  { id = "bloodhoof", standing = 7, name = L["Bloodhoof Gold"],
    bg = { 0.20, 0.08, 0.06, 0.96 }, border = { 0.85, 0.68, 0.25 }, glow = false },
  { id = "exalted",   standing = 8, name = L["Exalted"],
    bg = { 0.08, 0.06, 0.05, 0.97 }, border = { 1.00, 0.84, 0.30 }, glow = true },
}

-- Extra "done" lines from the club, unlocked at these standings.
ns.D.STANDING_QUIPS = {
  [4] = {
    L["The Club has stopped asking who you are."],
    L["Neutral at last. The Club saves you a spot by the water."],
    L["Someone at the Club learned your name."],
  },
  [6] = {
    L["Club members now nod at you in the Thunder Bluff elevator."],
    L["Honored: the Club lets you pick the warm-up song."],
    L["A junior member asked for your form tips."],
  },
  [8] = {
    L["The Club named a kodo after you."],
    L["Exalted. The Club mats are warmed on arrival."],
    L["They hung your name above the Club door."],
  },
}
