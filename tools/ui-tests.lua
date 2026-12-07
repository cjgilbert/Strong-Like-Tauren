-- UI-level regression tests under the fake WoW API: luajit tools/ui-tests.lua
-- Loads the whole addon (like tools/smoke.lua), then drives the real Totem / Toast / Prompts frames by firing their
-- OnClick scripts and asserts that what is on screen always matches the live queue.
local script = arg and arg[0] or "tools/ui-tests.lua"
local dir = script:gsub("\\", "/"):match("^(.*)/[^/]*$") or "."
local root = dir .. "/.."
local ADDON = "StrongLikeTauren"

local stub = dofile(dir .. "/wowstub.lua")
local passed, failed = 0, 0
local function check(cond, label)
  if cond then passed = passed + 1 else failed = failed + 1 print("FAIL  " .. label) end
end

local ns
local function boot(keep, pew)
  stub.frames, stub.timers = {}, {}
  if not keep then _G.StrongLikeTaurenDB, _G.StrongLikeTaurenCharDB = nil, nil end -- fresh saved variables per scenario
  ns = {}
  for line in io.lines(root .. "/" .. ADDON .. ".toc") do
    line = line:gsub("\r", ""):gsub("^%s+", ""):gsub("%s+$", "")
    if line ~= "" and line:sub(1, 1) ~= "#" then
      local path = root .. "/" .. line:gsub("\\", "/")
      local fh = io.open(path, "rb")
      if fh then
        fh:close()
        assert(loadfile(path))(ADDON, ns)
      end
    end
  end
  local function fire(event, ...)
    for _, f in ipairs({ unpack(stub.frames) }) do
      local h = f._scripts.OnEvent
      if h and f._events[event] then h(f, event, ...) end
    end
  end
  fire("ADDON_LOADED", ADDON)
  fire("PLAYER_LOGIN")
  if pew then fire("PLAYER_ENTERING_WORLD", table.unpack and table.unpack(pew) or unpack(pew)) end
  assert(ns.ready, "addon did not become ready")
  ns.db.settings.firstRun = false
  ns.db.settings.nudge.center = false
  stub.chat = {}
end

-- Queue fixtures -----------------------------------------------------------------------------------------------
local function slot(x, a, extra)
  local s = { x = x, a = a, l = 1, u = a, p = 100 }
  for k, v in pairs(extra or {}) do s[k] = v end
  return s
end
local function addFeat()
  local Q = ns.db.queue
  local it = { id = ns.Queue.newId(Q), k = "F", t = ns.now(), exp = ns.now() + 86400, bonus = 0, flavor = "quest",
               slots = { slot("squat", 15), slot("twist", 20) } }
  Q.items[#Q.items + 1] = it
  return it
end
local function addWalk()
  local Q = ns.db.queue
  local it = { id = ns.Queue.newId(Q), k = "W", t = ns.now(), min = 2, rooted = 0,
               slots = { slot("walk", 120, { walk = true }) } }
  table.insert(Q.items, 1, it)
  return it
end

-- Screen readers -------------------------------------------------------------------------------------------------
local function totemRows()
  local out = {}
  for _, f in ipairs(stub.frames) do
    if f._parent == ns.UI.Totem.frame and f.done and f.name then out[#out + 1] = f end
  end
  return out
end
local function visibleRows()
  local out = {}
  for _, r in ipairs(totemRows()) do
    if r._shown then out[#out + 1] = r end
  end
  return out
end
local function click(btn, mouse) btn._scripts.OnClick(btn, mouse or "LeftButton") end
local function rowFor(pattern)
  for _, r in ipairs(visibleRows()) do
    if r.name._text:find(pattern) then return r end
  end
end
local function toastShown() return _G.StrongLikeTaurenToast and _G.StrongLikeTaurenToast._shown end
local function toastText() return _G.StrongLikeTaurenToast and _G.StrongLikeTaurenToast.text._text or "" end
local function toastSlotCount()
  local t = toastText()
  if t == "" then return 0 end
  local n = 1
  for _ in t:gmatch(" \194\183 ") do n = n + 1 end
  return n
end
local function lastHeight(f) return f._heights and f._heights[#f._heights] end
local function historyDone(x)
  local n = 0
  for _, r in ipairs(ns.db.log.rows) do
    if r.o == "done" and (not x or r.x == x) then n = n + 1 end
  end
  return n
end
local function pendingCount()
  local n = 0
  for _, it in ipairs(ns.Queue.list(ns.db.queue)) do
    for _, sl in ipairs(it.slots) do if not sl.o then n = n + 1 end end
  end
  return n
end

-- The invariant behind every scenario: every visible display agrees with the live queue.
local function consistent(label)
  check(#visibleRows() == pendingCount(), label .. ": visible Totem rows (" .. #visibleRows() .. ") == pending slots ("
    .. pendingCount() .. ")")
  if toastShown() then
    local n = toastSlotCount()
    check(pendingCount() > 0, label .. ": Toast still visible with nothing pending")
    check(n == pendingCount(), label .. ": Toast lists " .. n .. " line(s), pending is " .. pendingCount())
  end
end

local function scenario(name, withWalk, toastFirst)
  print("-- " .. name)
  boot()
  local W = withWalk and addWalk() or nil
  local F = addFeat()
  ns.UI.Totem:Show()
  ns.UI.refreshAll()
  if toastFirst then ns.UI.Toast:Show(W, F, "login") end
  check(#visibleRows() == (withWalk and 3 or 2), name .. ": initial rows")
  if toastFirst then
    check(toastShown() and toastText():find("Whirlwind") and toastText():find("Kodo Squats"), name .. ": toast lists both")
  end

  local r1 = rowFor("Kodo Squats")
  check(r1 ~= nil, name .. ": Kodo Squats row")
  click(r1.done)
  ns.UI.Totem:Refresh()
  consistent(name .. " after 1st Done")
  check(rowFor("Kodo Squats") == nil, name .. ": Kodo row gone after its Done")
  check(historyDone("squat") >= 1, name .. ": squat logged")

  local r2 = rowFor("Whirlwind")
  check(r2 ~= nil, name .. ": Whirlwind row")
  click(r2.done)
  ns.UI.Totem:Refresh()
  consistent(name .. " after 2nd Done")

  check(ns.Queue.get(ns.db.queue, "F") == nil, name .. ": no F item left in queue")
  check(rowFor("Kodo") == nil and rowFor("Whirlwind") == nil, name .. ": no Feat rows left on Totem")
  for _, r in ipairs(visibleRows()) do
    check(r.kind._text ~= "Feat of Strength", name .. ": no visible Feat row")
  end
  check(not (toastShown() and (toastText():find("Kodo") or toastText():find("Whirlwind"))),
    name .. ": toast does not list resolved slots")
  check(historyDone("squat") >= 1 and historyDone("twist") == 1, name .. ": history has both Feat exercises done")
  local undo = _G.StrongLikeTaurenPromptUndo
  check(undo and undo._shown and undo.text._text:find("Whirlwind"), name .. ": Undo toast is for Whirlwind")
end

scenario("feat only", false, false)
scenario("feat + walkabout", true, false)
scenario("feat, toast shown first", false, true)
scenario("feat + walkabout, toast shown first", true, true)

-- In combat the Totem's plain frames still update at once: Done hides the row without waiting for combat to end.
do
  boot()
  addFeat()
  ns.UI.Totem:Show()
  ns.UI.refreshAll()
  local before = #visibleRows()
  check(before >= 1, "combat Done: rows visible before")
  stub.inCombat = true
  local r = rowFor("Kodo Squats")
  check(r ~= nil, "combat Done: Kodo row present")
  click(r.done)
  check(rowFor("Kodo Squats") == nil, "combat Done: Kodo row hidden immediately, no Refresh call")
  check(#visibleRows() == before - 1, "combat Done: visible rows reduced (" .. #visibleRows() .. " of " .. before .. ")")
  stub.inCombat = false
end

-- Buttons on the toast after everything was resolved must not log anything extra.
print("-- toast buttons after resolve")
boot()
local F = addFeat()
ns.UI.Totem:Show()
ns.UI.Toast:Show(nil, F, "login")
click(rowFor("Kodo Squats").done)
click(rowFor("Whirlwind").done)
local rowsBefore = #ns.db.log.rows
check(not toastShown(), "toast is gone once everything it listed is done")
check(#ns.db.log.rows == rowsBefore, "toast after resolve logs nothing")

-- Toast refreshes through ns.UI.refreshAll when a slot is resolved elsewhere.
print("-- toast follows the queue")
boot()
F = addFeat()
ns.UI.Totem:Show()
ns.UI.Toast:Show(nil, F, "login")
ns.Do.skip(F.id, 1)
check(toastShown() and not toastText():find("Kodo") and toastText():find("Whirlwind"), "toast drops a skipped slot")
ns.Do.skip(F.id, 2)
check(not toastShown(), "toast hides when nothing it listed is pending")

-- Long exercise names must reach the toast whole (never cut to fit), and the toast grows with its content.
print("-- toast shows full names")
boot()
local W2 = addWalk()
W2.slots = { slot("shuffle", 120, { walk = true }) }
local F2 = addFeat()
F2.slots = { slot("climbers", 20) }
ns.UI.Totem:Show()
ns.UI.Toast:Show(W2, nil, "login")
local toast = _G.StrongLikeTaurenToast
local shuffle, climbers = ns.env.byId.shuffle, ns.env.byId.climbers
check(toast.text._text:find(shuffle.pun, 1, true), "toast has the full Hoof & Squat Shuffle name")
check(toast.text._wrap ~= false, "toast line wraps rather than truncating")
local h1 = lastHeight(toast)
ns.UI.Toast:Show(W2, F2, "login")
check(toast.text._text:find(shuffle.pun, 1, true) and toast.text._text:find(climbers.pun, 1, true),
  "toast has both full names")
check(lastHeight(toast) > h1, "toast height grows with more lines (" .. tostring(h1) .. " -> " .. tostring(lastHeight(toast)) .. ")")
-- a long custom name (40 + 40 bytes) wraps into more height than a short one
local long = { id = "longx", name = ("N"):rep(40), pun = ("P"):rep(60), kind = "r", std = 10, lo = 1, hi = 20 }
ns.env.byId.longx = long
F2.slots = { slot("longx", 10) }
ns.UI.Toast:Show(nil, F2, "login")
local h3 = lastHeight(toast)
check(toast.text._text:find(long.pun, 1, true), "toast keeps a 60 byte name whole")
F2.slots = { slot("squat", 10) }
ns.UI.Toast:Show(nil, F2, "login")
check(h3 > lastHeight(toast), "toast is taller for a long name than a short one")
ns.env.byId.longx = nil

-- The compact reminder: title, one line, sound once, 10 s auto-close, X, Snooze 10.
print("-- compact reminder")
local plays, flashes = 0, 0
local lastSound, lastChannel
_G.PlaySound = function(id, ch) plays = plays + 1 lastSound, lastChannel = id, ch end
_G.FlashClientIcon = function() flashes = flashes + 1 end
boot()
local W3 = addWalk()
ns.UI.Totem:Show()
ns.UI.refreshAll()
local qBefore = #ns.db.queue.items .. "|" .. pendingCount()
ns.dispatch({ { t = "toast", w = W3, f = nil, moment = "tick" } })
local rem = _G.StrongLikeTaurenToast
check(rem and rem._shown, "due Walkabout shows the compact notification")
check(rem.title._text == "Walkabout time!", "title is Walkabout time! (" .. tostring(rem.title._text) .. ")")
check(rem.text._text:find(ns.env.byId.walk.pun, 1, true) and rem.text._text:find("2:00", 1, true),
  "line names the exercise and time (" .. tostring(rem.text._text) .. ")")
check(rem.go._text == "Let's go" and rem.snooze._text == "Snooze 10" and rem.close, "Let's go, Snooze 10 and X exist")
check(not rem.skip, "no Skip button")
check(plays == 1 and flashes == 1, "sound plays once and taskbar flashes once (" .. plays .. "/" .. flashes .. ")")
stub.clock = stub.clock + 9
rem._scripts.OnUpdate(rem, 9)
check(rem._shown, "still shown after 9 s")
stub.clock = stub.clock + 2
rem._scripts.OnUpdate(rem, 2)
check(not rem._shown, "auto-closes after 10 s")
check(#ns.db.queue.items .. "|" .. pendingCount() == qBefore and ns.Queue.get(ns.db.queue, "W") ~= nil,
  "auto-close leaves the queue unchanged")
ns.UI.refreshAll()
check(#visibleRows() == 1, "Walkabout still in the Totem after auto-close")
-- feat title and both
ns.UI.Toast:Show(nil, addFeat(), "tick")
check(rem.title._text == "Feat of Strength!", "feat-only title")
ns.UI.Toast:Show(W3, ns.Queue.get(ns.db.queue, "F"), "tick")
check(rem.title._text:find("Walkabout") and rem.title._text:find("Feat"), "both title")
-- sound off
ns.db.settings.nudge.sound = false
plays = 0
ns.dispatch({ { t = "toast", w = W3, f = nil, moment = "tick" } })
check(plays == 0, "no sound when settings.nudge.sound is false")
ns.db.settings.nudge.sound = true
-- Snooze 10
ns.dispatch({ { t = "toast", w = W3, f = nil, moment = "tick" } })
click(rem.snooze)
check(not rem._shown and ns.db.nudge.snoozeUntil and ns.db.nudge.snoozeUntil >= ns.now() + 590, "Snooze 10 snoozes and hides")
check(ns.Queue.get(ns.db.queue, "W") ~= nil, "Snooze keeps the Walkabout queued")

-- Placement, dismissal, hover pause, sounds.
print("-- reminder placement, dismissal and sound")
boot()
local W4 = addWalk()
ns.UI.Totem:Show()
ns.UI.refreshAll()
ns.dispatch({ { t = "toast", w = W4, f = nil, moment = "tick" } })
local r4 = _G.StrongLikeTaurenToast
local pt = r4._points and r4._points[#r4._points]
check(pt and pt[1] == "TOP" and pt[2] == _G.UIParent and pt[3] == "TOP" and pt[5] < 0, "reminder is anchored to UIParent TOP")
local inSpecial = false
for _, n in ipairs(_G.UISpecialFrames) do if n == "StrongLikeTaurenToast" then inSpecial = true end end
check(inSpecial, "reminder is in UISpecialFrames (Escape closes it)")
local snap4 = #ns.db.queue.items .. "|" .. pendingCount()
r4._scripts.OnMouseUp(r4, "LeftButton")
check(not r4._shown and #ns.db.queue.items .. "|" .. pendingCount() == snap4, "body click dismisses without changing the queue")
ns.UI.refreshAll()
check(#visibleRows() == 1, "dismissed reminder leaves the item in the Totem")
-- Escape path: the game calls Hide() on registered frames
ns.dispatch({ { t = "toast", w = W4, f = nil, moment = "tick" } })
r4:Hide()
check(not r4._shown and ns.Queue.get(ns.db.queue, "W") ~= nil, "Escape (Hide) closes it and keeps the queue")
-- hover pauses the countdown
ns.dispatch({ { t = "toast", w = W4, f = nil, moment = "tick" } })
r4.IsMouseOver = function() return true end
stub.clock = stub.clock + 20
r4._scripts.OnUpdate(r4, 20)
check(r4._shown, "mouse-over pauses the auto-close")
r4.IsMouseOver = nil
stub.clock = stub.clock + 9
r4._scripts.OnUpdate(r4, 9)
check(r4._shown, "still shown 9 s after the mouse left")
stub.clock = stub.clock + 2
r4._scripts.OnUpdate(r4, 2)
check(not r4._shown, "auto-closes 10 s after the mouse left")
-- sounds: every name gets a distinct id so the expected SOUNDKIT entry can be told apart
local ids = { READY_CHECK = 11, RAID_WARNING = 12, UI_RAID_BOSS_WHISPER_WARNING = 13, IG_QUEST_LIST_COMPLETE = 14,
              IG_QUEST_LIST_OPEN = 15, IG_MAINMENU_OPEN = 16 }
local function setKit() for k, v in pairs(ids) do _G.SOUNDKIT[k] = v end end
local function soundFor(kind)
  setKit()
  ns.db.settings.nudge.sound = true
  ns.db.settings.nudge.soundKind = kind
  plays, lastSound, lastChannel = 0, nil, nil
  ns.dispatch({ { t = "toast", w = W4, f = nil, moment = "tick" } })
  return lastSound
end
check(ns.db.settings.nudge.soundKind == "alert", "default soundKind is alert")
check(soundFor("alert") == ids.READY_CHECK and plays == 1 and lastChannel == "Master", "alert plays READY_CHECK on Master")
check(soundFor("horn") == ids.RAID_WARNING, "horn plays RAID_WARNING")
check(soundFor("chime") == ids.UI_RAID_BOSS_WHISPER_WARNING, "chime plays UI_RAID_BOSS_WHISPER_WARNING")
check(soundFor("menu") == ids.IG_QUEST_LIST_OPEN, "menu plays IG_QUEST_LIST_OPEN")
_G.SOUNDKIT.UI_RAID_BOSS_WHISPER_WARNING = nil
ns.db.settings.nudge.soundKind = "chime"
lastSound = nil
ns.nudgeSound()
check(lastSound == ids.IG_QUEST_LIST_COMPLETE, "chime falls back to IG_QUEST_LIST_COMPLETE")
_G.SOUNDKIT.IG_QUEST_LIST_COMPLETE = nil
lastSound = nil
ns.nudgeSound()
check(lastSound == ids.READY_CHECK, "chime falls back to READY_CHECK when nothing else exists")
_G.SOUNDKIT.RAID_WARNING = nil
ns.db.settings.nudge.soundKind = "horn"
lastSound = nil
ns.nudgeSound()
check(lastSound == ids.READY_CHECK, "horn falls back to READY_CHECK when RAID_WARNING is missing")
setKit()
ns.db.settings.nudge.sound = false
plays = 0
ns.dispatch({ { t = "toast", w = W4, f = nil, moment = "tick" } })
check(plays == 0, "sound off plays nothing")
ns.db.settings.nudge.sound = true
-- Settings Test button path: plays even with sounds off and shows a sample reminder
plays = 0
r4:Hide()
ns.UI.Toast:Sample()
ns.nudgeSound(true)
check(r4._shown and plays == 1 and r4.text._text:find("Kodo Squats", 1, true), "Test shows a sample reminder and plays the sound")
ns.UI.refreshAll()
check(r4._shown, "sample reminder survives a refresh")
r4:Hide()

-- Close buttons: X and OK are neutral; nothing changes in history, rep or queue.
print("-- close buttons")
local function snapshot()
  local n = 0
  for _, it in ipairs(ns.Queue.list(ns.db.queue)) do for _, sl in ipairs(it.slots) do n = n + 1; if sl.o then n = n + 100 end end end
  return #ns.db.log.rows .. "|" .. tostring(ns.db.prog.rep) .. "|" .. n .. "|" .. #ns.db.queue.items
end
boot()
F = addFeat()
ns.UI.Totem:Show()
ns.UI.refreshAll()
click(rowFor("Kodo Squats").done)
local before = snapshot()
undo = _G.StrongLikeTaurenPromptUndo
check(undo and undo._shown, "undo prompt shown")
check(undo.b1._text == "Undo" and undo.b2._text == "OK" and undo.b2._shown, "undo prompt has Undo and OK")
click(undo.b2)
check(not undo._shown and snapshot() == before, "Undo prompt OK hides and changes nothing")
click(rowFor("Whirlwind").done)
before = snapshot()
undo = _G.StrongLikeTaurenPromptUndo
check(undo._shown, "undo prompt shown again")
click(undo.close)
check(not undo._shown and snapshot() == before, "Undo prompt X hides and changes nothing")

boot()
F = addFeat()
ns.UI.Totem:Show()
ns.UI.Toast:Show(nil, F, "login")
before = snapshot()
click(_G.StrongLikeTaurenToast.close)
check(not toastShown() and snapshot() == before, "toast X hides and changes nothing")

boot()
before = snapshot()
local walks = 0
ns.UI.Prompts:Offer("early")
local offer = _G.StrongLikeTaurenPromptOffer
check(offer and offer._shown, "offer prompt shown")
click(offer.close)
check(not offer._shown and snapshot() == before and not ns.Queue.get(ns.db.queue, "W"), "Offer X does not create a Walkabout")

-- The Totem rep bar shows reputation only: no exercise name, no "Vigor", one fixed color, immediately and after a refresh.
print("-- rep bar after a Walkabout")
boot()
addWalk()
ns.UI.Totem:Show()
ns.UI.refreshAll()
local repBar = ns.UI.Totem.frame.rep
local fixedColor = repBar._color
local walkName = ns.env.byId.walk and ns.env.byId.walk.name
local function checkRepBar(label)
  local txt = repBar.text._text or ""
  local st = ns.C.STANDINGS[ns.Progress.standing(ns.db.prog.rep)]
  check(txt:find(ns.C.FACTION, 1, true) and txt:find(st.name, 1, true), label .. ": rep bar shows faction and standing (" .. txt .. ")")
  do
    local i = ns.Progress.standing(ns.db.prog.rep)
    local cur, nxt = ns.C.STANDINGS[i], ns.C.STANDINGS[i + 1]
    if nxt then
      local function com(v) return (tostring(math.floor(v)):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")) end
      local want = com(ns.db.prog.rep - cur.min) .. " / " .. com(nxt.min - cur.min)
      check(txt:find(want, 1, true), label .. ": rep bar shows rep within the standing (" .. want .. " in " .. txt .. ")")
    end
  end
  check(not txt:find("Vigor", 1, true) and not (walkName and txt:find(walkName, 1, true)), label .. ": rep bar has no exercise/buff name")
  local c = repBar._color
  local g = ns.UI.Theme and ns.UI.Theme.C and ns.UI.Theme.C.gold
  check(c and fixedColor and c[1] == fixedColor[1] and c[2] == fixedColor[2] and c[3] == fixedColor[3], label .. ": rep bar color is fixed")
  check(not (g and c) or (c[1] == g[1] and c[2] == g[2] and c[3] == g[3]), label .. ": rep bar color is the rep color")
end
click(visibleRows()[1].done)
check(ns.db.prog.rep == ns.C.REP.walk + math.floor(ns.C.REP.walk * ns.C.REP.wellRested + 0.5), "walkabout Done awarded rep (with the Well Rested bonus)")
checkRepBar("right after Done")
ns.UI.Totem:Refresh()
checkRepBar("after refresh")
ns.UI.refreshAll()
checkRepBar("after refreshAll")

-- Standing boundary and Exalted: the number is progress within the standing, not total rep.
do
  local saved = ns.db.prog.rep
  ns.db.prog.rep = 500
  ns.UI.Totem:Refresh()
  local t1 = repBar.text._text or ""
  check(t1:find("Hostile", 1, true) and t1:find("0 / 1,000", 1, true) and not t1:find("500", 1, true), "rep 500 reads 0 / 1,000 in the new standing (" .. t1 .. ")")
  ns.db.prog.rep = 3250
  ns.UI.Totem:Refresh()
  local t2 = repBar.text._text or ""
  check(t2:find("250 / 3,000", 1, true), "rep 3250 reads 250 / 3,000 (" .. t2 .. ")")
  ns.db.prog.rep = 50000
  ns.UI.Totem:Refresh()
  local t3 = repBar.text._text or ""
  check(t3:find("Exalted", 1, true) and not t3:find(" / ", 1, true), "Exalted shows no number (" .. t3 .. ")")
  ns.db.prog.rep = saved
  ns.UI.Totem:Refresh()
end

-- Login after the game was closed: the seated clock must not carry the old stretch or the offline gap.
local function seatText() return ns.UI.Totem.frame.seat.text._text or "" end
local function loginScenario(label, offline, acc, pew, expectMin, expectMax)
  print("-- " .. label)
  boot()
  local saved = _G.StrongLikeTaurenDB
  saved.body.acc = acc
  saved.body.lastTick = os.time() - offline
  boot(true, pew) -- same saved variables: ADDON_LOADED, PLAYER_LOGIN, PLAYER_ENTERING_WORLD
  ns.UI.Totem:Show()
  ns.UI.Totem:Refresh()
  local shown = ns.Scheduler.seatedNow(ns.db, ns.now(), ns.ctx)
  check(shown >= expectMin and shown <= expectMax, label .. ": seatedNow " .. shown .. " not in [" .. expectMin .. "," .. expectMax .. "]")
  return seatText()
end
local txt = loginScenario("login after 2 h with acc 37 min", 7200, 37 * 60, { true, false }, 0, 20)
check(txt:find("Seated 0:0"), "login after 2 h: Totem shows 0:0x immediately (" .. txt .. ")")
txt = loginScenario("login after 5 min with acc 37 min", 300, 37 * 60, { true, false }, 37 * 60, 37 * 60 + 20)
check(txt:find("Seated 37:"), "login after 5 min: Totem shows 37:xx, not +5 min (" .. txt .. ")")
txt = loginScenario("/reload with acc 37 min", 4, 37 * 60, { false, true }, 37 * 60, 37 * 60 + 20)
check(txt:find("Seated 37:"), "/reload keeps counting (" .. txt .. ")")

-- Pause seated clock / I got up buttons.
print("-- pause and I got up buttons")
boot()
ns.UI.Totem:Show()
ns.UI.Totem:Refresh()
local realServerTime, offset = _G.GetServerTime, 0
_G.GetServerTime = function() return realServerTime() + offset end
local function fireEvent(event, ...)
  for _, f in ipairs({ unpack(stub.frames) }) do
    local h = f._scripts.OnEvent
    if h and f._events[event] then h(f, event, ...) end
  end
end
local function chatHas(p)
  for _, l in ipairs(stub.chat) do if tostring(l):find(p, 1, true) then return true end end
end
ns.db.body.acc = 125
ns.db.body.lastTick = ns.now()
local tf2 = ns.UI.Totem.frame
check(tf2.pause and tf2.gotUp, "Totem has Pause and I got up buttons")
click(tf2.pause)
check(ns.db.body.paused, "pause click stores body.paused")
check((ns.UI.Totem.frame.seat.text._text or ""):find("Paused 2:05"), "bar says Paused 2:05 (" .. tostring(tf2.seat.text._text) .. ")")
offset = 3
fireEvent("GLOBAL_MOUSE_DOWN")
check(ns.db.body.paused, "input at +3 s: still paused")
offset = 6
fireEvent("GLOBAL_MOUSE_DOWN")
check(not ns.db.body.paused, "input at +6 s: resumed")
check(chatHas("Welcome back! Seated clock resumed."), "auto-resume prints a chat line")
check((tf2.seat.text._text or ""):find("Seated 2:0"), "bar is back to Seated (" .. tostring(tf2.seat.text._text) .. ")")
-- cursor movement polled every second while paused
click(tf2.pause)
offset = offset + 7
local curX = 500
_G.GetCursorPosition = function() curX = curX + 10 return curX, 400 end
ns.Events.pausePoll() -- grace over (7 s): movement resumes
check(not ns.db.body.paused, "cursor movement after the grace period resumes")
-- I got up
ns.db.body.acc = 900
click(tf2.pause)
click(tf2.gotUp)
check(not ns.db.body.paused and ns.db.body.acc == 0, "I got up clears pause and resets the clock")
check((tf2.seat.text._text or ""):find("Seated 0:0"), "seated text 0:00 after I got up (" .. tostring(tf2.seat.text._text) .. ")")
_G.GetServerTime = realServerTime

-- Collapse / expand button on the Totem.
print("-- collapse button")
boot()
addFeat()
ns.UI.Totem:Show()
ns.UI.refreshAll()
local tf = ns.UI.Totem.frame
local expandedH = tf._h
check(#visibleRows() == 2 and not ns.db.settings.totem.collapsed, "collapse: starts expanded with 2 rows")
click(tf.collapse)
check(ns.db.settings.totem.collapsed == true, "collapse: click sets the setting")
check(#visibleRows() == 0, "collapse: rows hidden")
check(tf._h < expandedH, "collapse: frame shrinks to the header (" .. tostring(expandedH) .. " -> " .. tostring(tf._h) .. ")")
check(tf.collapse._text == "+", "collapse: button shows +")
ns.UI.Totem:Refresh(); ns.UI.refreshAll()
check(#visibleRows() == 0 and ns.db.settings.totem.collapsed == true, "collapse: survives Refresh")
click(tf.collapse)
check(ns.db.settings.totem.collapsed == false and #visibleRows() == 2 and tf._h == expandedH, "collapse: click again expands")
ns.UI.Totem:Refresh()
check(#visibleRows() == 2, "collapse: expanded survives Refresh")

-- Snooze hides everything; the end comes back like a normal reminder.
print("-- snooze hides and returns")
boot()
do
  local base = realServerTime()
  local soff = 0
  _G.GetServerTime = function() return base + soff end
  setKit()
  ns.db.settings.nudge.soundKind = "horn"
  ns.db.settings.nudge.sound = true
  local W = addWalk(); addFeat()
  ns.UI.Totem:Show(); ns.UI.refreshAll()
  check(#visibleRows() == 3, "snooze: 3 rows before")
  local row = rowFor("Walk") or visibleRows()[1]
  click(row.snooze)
  local menu = _G.StrongLikeTaurenSnoozeMenu
  click(menu.btns[2]) -- 10 min
  check(#visibleRows() == 0, "snooze: no Totem rows while snoozed")
  ns.dispatch({ { t = "toast", w = W, f = nil, moment = "tick" } })
  ns.UI.refreshAll()
  check(not toastShown(), "snooze: reminder hidden while snoozed")
  plays = 0
  for _ = 1, 41 do soff = soff + 15; ns.ctx.lastInput = ns.now(); ns.Do.tick() end
  check(#visibleRows() == 3, "snooze end: rows visible again")
  check(toastShown() and plays >= 1 and lastSound == ids.RAID_WARNING, "snooze end: reminder shown with the horn")
  -- until I leave
  ns.UI.Toast:Hide()
  ns.ctx.inst = "party"
  ns.UI.refreshAll()
  check(#visibleRows() == 3, "inst: rows visible before snoozing")
  ns.Do.snoozeInstance()
  check(#visibleRows() == 0, "inst: rows hidden after 'until I leave'")
  ns.ctx.inst = "none"
  ns.Do.moment("leave")
  check(#visibleRows() == 3, "inst: rows return on leave")
  _G.GetServerTime = realServerTime
end

-- New work always comes with its reminder --------------------------------------------------------------------------
print("-- snooze end without lag, Feat right away")
do
  local base = realServerTime() + 20000
  local soff = 0
  _G.GetServerTime = function() return base + soff end
  boot()
  setKit()
  if _G.StrongLikeTaurenToast then _G.StrongLikeTaurenToast._shown = false end
  ns.ctx.settleUntil = 0
  ns.ctx.lastInput = ns.now()
  addWalk()
  ns.UI.Totem:Show(); ns.UI.refreshAll()
  ns.Do.snooze(5)
  ns.UI.refreshAll()
  check(#visibleRows() == 0 and not toastShown(), "snooze end (1s): hidden while snoozed")
  local tf = ns.UI.Totem.frame
  soff = soff + 301 -- the 15 s ticker has not run; only the Totem's own 1-second check does
  ns.ctx.lastInput = ns.now()
  tf._scripts.OnUpdate(tf, 1.1)
  check(#visibleRows() == 1, "snooze end (1s): rows are back in the same step")
  check(toastShown(), "snooze end (1s): the centered reminder shows in the same step")

  -- a Feat earned with nothing else pending pops up at once with default settings
  if _G.StrongLikeTaurenToast then _G.StrongLikeTaurenToast._shown = false end
  boot(); setKit()
  ns.ctx.settleUntil = 0
  ns.ctx.lastInput = ns.now()
  check(ns.db.settings.feat.delivery == "asap", "feat: default delivery is 'asap'")
  ns.db.body.rage.v = 100
  ns.db.body.rage.lastFeatAt = 0
  soff = soff + 15
  ns.ctx.lastInput = ns.now()
  ns.Do.tick()
  check(ns.Queue.get(ns.db.queue, "F") ~= nil, "feat: earned")
  check(toastShown() and toastSlotCount() == pendingCount(), "feat: toast shown at once, no Walkabout needed")
  check(#visibleRows() == pendingCount(), "feat: Totem rows match")

  -- under 'with the next Walkabout' the Totem hides the Feat until it can be reminded
  if _G.StrongLikeTaurenToast then _G.StrongLikeTaurenToast._shown = false end
  boot(); setKit()
  ns.ctx.settleUntil = 0
  ns.db.settings.feat.delivery = "walk"
  addFeat()
  ns.UI.Totem:Show(); ns.UI.refreshAll()
  check(#visibleRows() == 0, "feat (walk): not in the Totem before it is deliverable")
  addWalk()
  ns.UI.refreshAll()
  check(#visibleRows() == 3, "feat (walk): shows with a Walkabout")
  _G.GetServerTime = realServerTime
end

-- Do now: bring snoozed exercises back early -------------------------------------------------------------------
print("-- Do now button")
do
  local base = realServerTime() + 40000
  local soff = 0
  _G.GetServerTime = function() return base + soff end
  boot(); setKit()
  if _G.StrongLikeTaurenToast then _G.StrongLikeTaurenToast._shown = false end
  ns.ctx.settleUntil = 0
  ns.ctx.lastInput = ns.now()
  local tf = ns.UI.Totem.frame
  ns.UI.Totem:Show(); ns.UI.refreshAll()
  check(not tf.doNow._shown and not tf.snoozed._shown, "do now: hidden when not snoozed")
  ns.Do.snooze(10)
  check(not tf.doNow._shown, "do now: hidden when snoozed with an empty queue")
  addWalk(); addFeat()
  ns.UI.refreshAll()
  check(tf.doNow._shown and tf.snoozed._shown, "do now: line and button shown while snoozed with work")
  check(tf.snoozed._text:find("Snoozed", 1, true) and tf.snoozed._text:find("10m left", 1, true),
    "do now: text shows the countdown (" .. tostring(tf.snoozed._text) .. ")")
  check(tf.doNow._text == "Do now" and #visibleRows() == 0, "do now: button labelled, rows hidden")
  local h1 = tf._h
  soff = soff + 65
  ns.ctx.lastInput = ns.now()
  tf._scripts.OnUpdate(tf, 1.1)
  check(tf.snoozed._text:find("8m left", 1, true) or tf.snoozed._text:find("9m left", 1, true),
    "do now: countdown updates each second (" .. tostring(tf.snoozed._text) .. ")")
  check(tf._h == h1, "do now: countdown does not change the height")
  if _G.StrongLikeTaurenToast then _G.StrongLikeTaurenToast._shown = false end
  click(tf.doNow)
  check(#visibleRows() == 3, "do now: click brings the rows back")
  check(toastShown(), "do now: centered reminder shows")
  check(not tf.doNow._shown and not tf.snoozed._shown and not ns.Scheduler.snoozed(ns.db, ns.now(), ns.ctx),
    "do now: line gone, snooze ended")
  check(tf._h < h1 + 3 * 58 + 1 and tf._h > h1, "do now: height follows the rows")
  -- until I leave
  ns.UI.Toast:Hide()
  ns.ctx.inst = "party"
  ns.Do.snoozeInstance()
  check(tf.doNow._shown and tf.snoozed._text == "Snoozed until you leave", "do now: instance snooze text")
  click(tf.doNow)
  check(#visibleRows() == 3 and not tf.doNow._shown, "do now: instance snooze ends too")
  ns.ctx.inst = "none"
  _G.GetServerTime = realServerTime
end

-- Sticky quiet flags heal themselves --------------------------------------------------------------------------
print("-- stuck quiet flags")
do
  local base = realServerTime() + 5000
  local soff = 0
  _G.GetServerTime = function() return base + soff end
  boot()
  if _G.StrongLikeTaurenToast then _G.StrongLikeTaurenToast._shown = false end -- stale frame from an earlier scenario
  local E = ns.Events
  local function fire(ev, ...) E.frame._scripts.OnEvent(E.frame, ev, ...) end
  local function advance(sec) soff = soff + sec end
  local function poll() ns.ctx.lastInput = ns.now(); E.poll() end
  local function open() ns.ctx.settleUntil = 0; ns.ctx.lastInput = ns.now() end
  local function gate() return ns.Scheduler.gate(ns.db, ns.now(), ns.ctx) end
  local saved = { _G.InCinematic, _G.IsInCinematicScene, _G.MovieFrame, _G.CinematicFrame, _G.IsEncounterInProgress,
                  _G.IsInInstance }

  -- movie with no stop event, probe says it is over
  open()
  fire("PLAY_MOVIE")
  check(ns.ctx.cinematic == true and gate().why == "cinematic" and not gate().may, "movie: gate blocks while it plays")
  stub.inCinematic = false
  poll()
  check(ns.ctx.cinematic == false and gate().may and gate().why == nil, "movie: poll with probe 'no' reopens the gate")

  -- a due Walkabout produces a toast once the stuck flag clears
  fire("PLAY_MOVIE")
  addWalk()
  ns.Do.tick()
  check(not toastShown(), "walkabout: no toast while the movie flag is stuck")
  poll(); open()
  ns.Do.tick()
  check(toastShown(), "walkabout: toast appears once the stuck flag has cleared")
  ns.UI.Toast:Hide()

  -- probe unavailable: the 10 minute safety net
  _G.InCinematic, _G.IsInCinematicScene, _G.MovieFrame, _G.CinematicFrame = nil, nil, nil, nil
  check(ns.Api.inCinematic() == nil, "cinematic probe: nil when nothing can tell")
  fire("PLAY_MOVIE")
  advance(599); poll()
  check(ns.ctx.cinematic == true, "movie: still held just before 10 minutes without a probe")
  advance(2); poll()
  check(ns.ctx.cinematic == false, "movie: safety net clears it after 10 minutes")
  _G.InCinematic, _G.IsInCinematicScene, _G.MovieFrame, _G.CinematicFrame = saved[1], saved[2], saved[3], saved[4]

  -- boss fight: leaving the instance clears it
  _G.IsEncounterInProgress = nil
  check(ns.Api.encounterInProgress() == nil, "encounter probe: nil when the function is missing")
  _G.IsInInstance = function() return true, "raid" end
  poll()
  fire("ENCOUNTER_START")
  poll()
  check(ns.ctx.encounter == true and ns.ctx.inst == "raid", "encounter: held inside the raid")
  _G.IsInInstance = saved[6]
  poll()
  check(ns.ctx.inst == "none" and ns.ctx.encounter == false, "encounter: leaving the instance clears it")
  _G.IsInInstance = function() return true, "raid" end
  poll()
  fire("ENCOUNTER_START")
  advance(1801); poll()
  check(ns.ctx.encounter == false, "encounter: safety net clears it after 30 minutes")
  _G.IsInInstance = saved[6]
  poll()
  _G.IsEncounterInProgress = saved[5]
  fire("ENCOUNTER_START")
  poll()
  check(ns.ctx.encounter == false, "encounter: probe 'no' overrides the flag")

  -- loading screen without a DISABLED event
  fire("LOADING_SCREEN_ENABLED")
  advance(119); poll()
  check(ns.ctx.loading == true, "loading: held for under 2 minutes")
  advance(2); poll()
  check(ns.ctx.loading == false, "loading: cleared 2 minutes after it began")
  fire("LOADING_SCREEN_ENABLED")
  fire("PLAYER_ENTERING_WORLD", false, false)
  check(ns.ctx.loading == false, "loading: PLAYER_ENTERING_WORLD clears it")

  -- gate.why, in priority order
  open()
  local function whyOf(mut, setting)
    local ctx = { inst = "none" }
    for k, v in pairs(mut or {}) do ctx[k] = v end
    local old = ns.db.settings.dungeon
    if setting then ns.db.settings.dungeon = setting end
    local g = ns.Scheduler.gate(ns.db, ns.now(), ctx)
    ns.db.settings.dungeon = old
    return g.why, g.may
  end
  local t0 = ns.now()
  check(whyOf({}) == nil and select(2, whyOf({})) == true, "why: nil when open")
  check(whyOf({ combat = true }) == "combat", "why: combat")
  check(whyOf({ encounter = true }) == "encounter", "why: encounter")
  check(whyOf({ loading = true }) == "loading", "why: loading")
  check(whyOf({ dead = true }) == "dead", "why: dead")
  check(whyOf({ cinematic = true }) == "cinematic", "why: cinematic")
  check(whyOf({ settleUntil = t0 + 5 }) == "settling", "why: settling")
  check(whyOf({ inst = "raid" }) == "instance", "why: instance")
  check(whyOf({ inst = "party" }, "hold") == "instance", "why: dungeon hold")
  check(whyOf({ away = true }) == "away", "why: away")
  check(whyOf({ combat = true, cinematic = true }) == "combat", "why: first reason wins")
  ns.db.nudge.snoozeUntil = t0 + 600
  check(whyOf({}) == "snoozed", "why: snoozed")
  ns.db.nudge.snoozeUntil = 0
  ns.db.nudge.pauseUntil = t0 + 600
  check(whyOf({}) == "paused", "why: paused (timed)")
  ns.db.nudge.pauseUntil = 0
  check(whyOf({ pausedSession = true }) == "paused", "why: paused (session)")
  ns.db.settings.enabled = false
  check(whyOf({ combat = true }) == "off", "why: off")
  ns.db.settings.enabled = true

  -- Totem says reminders are on hold
  boot()
  addWalk()
  ns.UI.Totem:Show(); ns.UI.refreshAll()
  local hold = ns.UI.Totem.frame.hold
  check(not hold._shown, "totem hold: nothing shown while reminders can come")
  local h0 = ns.UI.Totem.frame._h
  ns.ctx.pausedSession = true
  ns.UI.refreshAll()
  check(ns.UI.Totem.frame.paused._shown and ns.UI.Totem.frame.paused._text == "Reminders paused \194\183 until reload",
    "totem hold: 'Reminders paused' line for a paused session")
  check(ns.UI.Totem.frame._h > h0, "totem hold: extra line reserves its own space")
  ns.ctx.pausedSession = false
  ns.ctx.combat = true
  ns.UI.refreshAll()
  check(hold._shown and hold._text == "Reminder waits: in combat", "totem hold: combat reason")
  ns.ctx.combat = false
  ns.ctx.cinematic = true
  ns.UI.refreshAll()
  check(hold._shown and hold._text == "Reminder waits: cutscene", "totem hold: cutscene reason")
  ns.ctx.cinematic = false
  ns.ctx.settleUntil = 0
  ns.UI.refreshAll()
  check(not hold._shown and ns.UI.Totem.frame._h == h0, "totem hold: line and space go away again")

  _G.GetServerTime = realServerTime
end

-- Rage banking and the ENRAGED! Double Feat -----------------------------------------------------------------------
print("-- banked Rage, Double Feat toast and ENRAGED")
do
  boot()
  setKit()
  local function rageText() return ns.UI.Totem.frame.rage.text._text or "" end
  ns.UI.Totem:Show()
  local now = ns.now()
  ns.db.body.rage.lastFeatAt = now -- cooldown running
  ns.db.body.rage.v = 60
  ns.UI.Totem:Refresh()
  check(rageText() == "Rage 60", "totem: below 100 says 'Rage 60' (" .. rageText() .. ")")
  check(not ns.UI.Totem.frame.rage.over._shown, "totem: no overflow segment below 100")
  ns.db.body.rage.v = 175
  ns.UI.Totem:Refresh()
  check(rageText():find("^Feat in %S+ \194\183 Rage 175$") ~= nil, "totem: 'Feat in ... \194\183 Rage 175' (" .. rageText() .. ")")
  check(ns.UI.Totem.frame.rage.over._shown, "totem: overflow segment shown for 175")
  ns.db.body.rage.v = 200
  ns.UI.Totem:Refresh()
  check(rageText():find("^Double Feat in %S+$") ~= nil, "totem: 'Double Feat in ...' at 200 (" .. rageText() .. ")")
  ns.db.settings.rage.bank = false
  ns.db.body.rage.v = 100
  ns.UI.Totem:Refresh()
  check(rageText():find("^Feat in %S+$") ~= nil and not ns.UI.Totem.frame.rage.over._shown,
    "totem: banking off shows plain 'Feat in ...' (" .. rageText() .. ")")
  ns.db.settings.rage.bank = true

  -- Double Feat item labels and toast
  local Q = ns.db.queue
  local F = { id = ns.Queue.newId(Q), k = "F", t = now, exp = now + 86400, bonus = 0, flavor = "quest", double = true,
              slots = { slot("squat", 15), slot("twist", 20), slot("pushup", 10), slot("plank", 30, { }) } }
  Q.items[#Q.items + 1] = F
  local oldPun = ns.env.byId.squat.pun
  ns.env.byId.squat.pun = nil -- the row only shows the Feat label when there is no separate pun line
  ns.UI.Totem:Show(); ns.UI.refreshAll()
  local sawDouble = false
  for _, r in ipairs(visibleRows()) do
    if r.kind and (r.kind._text or ""):find("Double Feat", 1, true) then sawDouble = true end
  end
  ns.env.byId.squat.pun = oldPun
  check(sawDouble, "totem: rows of a Double Feat are labelled 'Double Feat'")

  if _G.StrongLikeTaurenToast then _G.StrongLikeTaurenToast._shown = false end
  ns.UI.Toast:Show(nil, F, "tick")
  local ts = _G.StrongLikeTaurenToast
  check(ts.title._text == "ENRAGED! Double Feat of Strength", "toast: Double Feat title (" .. tostring(ts.title._text) .. ")")
  check(ts.sub._shown and (ts.sub._text or ""):find("twice the exercises", 1, true), "toast: subtitle line for a Double Feat")
  check(ts.glowKind == "enraged", "toast: red-orange glow for a Double Feat")
  check(toastSlotCount() == 4, "toast: lists all 4 exercises (" .. toastSlotCount() .. ")")
  local W = addWalk()
  ns.UI.Toast:Show(W, F, "tick")
  check(ts.title._text == "Walkabout & ENRAGED Double Feat!", "toast: Walkabout & Double Feat title (" .. tostring(ts.title._text) .. ")")
  ns.Queue.remove(Q, W.id)
  ns.Queue.remove(Q, F.id)
  local F1 = addFeat()
  ns.UI.Toast:Show(nil, F1, "tick")
  check(ts.title._text == "Feat of Strength!" and not ts.sub._shown and ts.glowKind == "gold",
    "toast: a normal Feat keeps the gold glow, title and no subtitle")
  ns.Queue.remove(Q, F1.id)

  -- the ENRAGED! moment: chat line always; center text and sound only when the game is not busy
  local center = function() return _G.StrongLikeTaurenCenterText end
  ns.db.settings.nudge.center = false
  ns.db.settings.nudge.sound = true
  local D = { id = 99, k = "F", double = true, slots = {} }
  stub.chat = {}
  plays, lastSound = 0, nil
  ns.ctx.settleUntil = 0
  ns.dispatch({ { t = "enraged", item = D } })
  check(#stub.chat >= 1, "enraged: prints an explanatory chat line")
  check(center() and center()._shown and center().fs._text == "ENRAGED!", "enraged: center text even with center text off")
  check(center().color and center().color[1] >= 0.9 and center().color[3] <= 0.2, "enraged: red-orange center text")
  check(plays == 1 and lastSound == ids.RAID_WARNING, "enraged: war-horn sound (RAID_WARNING)")
  center()._shown = false
  center().fs._text = ""
  ns.ctx.combat = true
  stub.chat = {}
  plays = 0
  ns.dispatch({ { t = "enraged", item = D } })
  check(#stub.chat >= 1, "enraged in combat: chat line still printed")
  check(not center()._shown and center().fs._text == "" and plays == 0, "enraged in combat: no center text, no sound")
  ns.ctx.combat = false
  ns.db.settings.nudge.sound = false
  plays = 0
  ns.dispatch({ { t = "enraged", item = D } })
  check(plays == 0 and center()._shown, "enraged with sounds off: banner but no sound")
  ns.db.settings.nudge.sound = true
  _G.SOUNDKIT.RAID_WARNING = nil
  plays, lastSound = 0, nil
  ns.dispatch({ { t = "enraged", item = D } })
  check(plays == 1 and lastSound == ids.READY_CHECK, "enraged: falls back to READY_CHECK when nothing better exists")
  setKit()

  -- Scheduler -> dispatch: only a Double Feat enrages
  boot(); setKit()
  stub.chat = {}
  ns.db.body.rage.v = 100
  ns.db.body.rage.lastFeatAt = 0
  ns.ctx.settleUntil = 0
  ns.dispatch(ns.Scheduler.tick(ns.db, ns.now() + 15, ns.ctx, ns.env))
  check(ns.Queue.get(ns.db.queue, "F") and not ns.Queue.get(ns.db.queue, "F").double, "normal Feat earned at 100")
  check(not (center() and center()._shown and center().fs._text == "ENRAGED!" and ns.db.prog.enraged > 0),
    "no ENRAGED! for a normal Feat")
end

-- Two-sided exercises say "each leg" / "each side" wherever an amount is shown.
print("-- counted per side")
boot()
do
  local Q = ns.db.queue
  local it = { id = ns.Queue.newId(Q), k = "F", t = ns.now(), exp = ns.now() + 86400, bonus = 0, flavor = "quest",
               slots = { slot("lunge", 10), slot("climbers", 8), slot("squat", 15) } }
  Q.items[#Q.items + 1] = it
  ns.UI.Totem:Show()
  ns.UI.refreshAll()
  local lr, cr, sr = rowFor("Charge Lunges"), rowFor("Thunder Bluff Climbers"), rowFor("Kodo Squats")
  check(lr and lr.kind._text:find("x10 each leg", 1, true), "Totem row: lunges read x10 each leg (" .. tostring(lr and lr.kind._text) .. ")")
  check(cr and cr.kind._text:find("x8 each side", 1, true), "Totem row: climbers read x8 each side (" .. tostring(cr and cr.kind._text) .. ")")
  check(sr and sr.kind._text:find("x15", 1, true) and not sr.kind._text:find("each", 1, true), "Totem row: squats stay plain x15")
  ns.UI.Toast:Show(nil, it, "login")
  check(toastText():find("Charge Lunges (Lunges) x10 each leg", 1, true)
      and toastText():find("Thunder Bluff Climbers (Mountain climbers) x8 each side", 1, true),
    "reminder lists the per-side amounts (" .. toastText() .. ")")
  ns.UI.Prompts:Partial(it.id, 1)
  check(_G.StrongLikeTaurenPartial and _G.StrongLikeTaurenPartial.text._text:find("each leg", 1, true),
    "partial prompt asks per leg (" .. tostring(_G.StrongLikeTaurenPartial and _G.StrongLikeTaurenPartial.text._text) .. ")")
  ns.UI.Prompts:Partial(it.id, 3)
  check(not _G.StrongLikeTaurenPartial.text._text:find("each", 1, true), "partial prompt for squats is plain")
  _G.StrongLikeTaurenPartial:Hide()
  check(ns.Do.manualLog("lunge", 12), "manual log takes the per-leg number")
  check(ns.db.log.rows[#ns.db.log.rows].a == 12, "stored as given, never doubled")
  check(ns.UI.Kit.amountStr(ns.env.byId.lunge, 12) == "12 each leg" and ns.UI.Kit.amountStr(ns.env.byId.squat, 12) == "12 reps",
    "history/today amount strings")
end

-- Settings usability: renamed labels, collapsed Advanced section, one Break length control, first-run guide.
print("-- settings usability")
boot()
do
  local function find(str)
    for _, fr in ipairs(stub.frames) do
      if fr._text and fr._text:find(str, 1, true) then return fr end
    end
  end
  local function shown(txt)
    local fr = find(txt)
    return fr and (fr._shown or (fr._parent and fr._parent._shown)) and true or false
  end
  local first = #stub.frames + 1
  local root = ns.UI.Tabs.settings.build(_G.UIParent)
  check(find("Also flash a big text banner") and not find("centre of the screen"), "settings: banner label renamed")
  check(find("Wait before reminding again (if ignored)") and not find("Minimum gap between nudges"), "settings: gap label renamed")
  check(find("Remind between pulls") and not find("Nudge between pulls"), "settings: dungeon option says reminder")
  local bad
  for _, fr in ipairs(stub.frames) do
    local t = fr._text and fr._text:lower()
    if t and (t:find("nudge", 1, true) or t:find("toast", 1, true)) then bad = fr._text end
  end
  check(not bad, "settings: no 'nudge'/'toast' wording (" .. tostring(bad) .. ")")
  local n = 0
  for i = first, #stub.frames do if stub.frames[i]._text == "Break length" then n = n + 1 end end
  check(n == 1, "settings: exactly one Break length control (" .. n .. ")")
  check(find("1 min minimum"), "settings: Break length note names the presets")
  -- Advanced section
  local sec = root.advanced
  check(sec and sec.open == false and sec.button._text == "Advanced settings (show)", "settings: Advanced is collapsed by default")
  check(#sec.items > 20, "settings: Advanced section tracks its controls (" .. #sec.items .. ")")
  for _, name in ipairs({ "Per-muscle-group intensity", "Minutes of play to fill Rage", "Minimum gap between Feats",
                          "Feat expires after (hours)", "Starting Rage", "Day starts at (hour)" }) do
    check(find(name), "settings: Advanced has '" .. name .. "'")
  end
  local hCollapsed = root.content._h
  check(not shown("Day starts at (hour)") and not shown("Minutes of play to fill Rage"), "settings: Advanced controls hidden while collapsed")
  sec.button._scripts.OnClick(sec.button)
  check(sec.open and sec.button._text == "Advanced settings (hide)", "settings: toggle expands")
  check(shown("Day starts at (hour)") and shown("Minutes of play to fill Rage"), "settings: Advanced controls shown when expanded")
  check(root.content._h > hCollapsed, "settings: scroll height grows on expand (" .. tostring(hCollapsed) .. " -> " .. tostring(root.content._h) .. ")")
  sec.button._scripts.OnClick(sec.button)
  check(not sec.open and root.content._h == hCollapsed and not shown("Day starts at (hour)"), "settings: collapses again")
  -- First run
  local samples = 0
  local old = ns.UI.Toast.Sample
  ns.UI.Toast.Sample = function() samples = samples + 1 end
  ns.UI.FirstRun:Show()
  check(find("How it works") and find("Totem tracker") and find("combat"), "first run: How it works block")
  local btn = _G.StrongLikeTaurenFirstRun.sampleBtn
  check(btn and btn._text == "Show me a sample reminder", "first run: sample button present")
  btn._scripts.OnClick(btn)
  check(samples == 1, "first run: sample button calls Toast:Sample")
  ns.UI.Toast.Sample = old
end

-- Usability pass 2: snooze wording, pause lines, reminder Done, partial access, tooltips, Feat expiry -------------------
print("-- usability: snooze/pause/done/partial/tooltips/expiry")
do
  local function tipOf(f)
    local lines = {}
    local gt = _G.GameTooltip
    gt.AddLine = function(_, t) lines[#lines + 1] = t end
    gt.AddDoubleLine = function(_, a, b) lines[#lines + 1] = tostring(a) .. " " .. tostring(b) end
    f._scripts.OnEnter(f)
    gt.AddLine, gt.AddDoubleLine = nil, nil
    return table.concat(lines, "\n")
  end
  boot()
  setKit()
  ns.ctx.settleUntil = 0
  addWalk(); addFeat()
  ns.UI.Totem:Show(); ns.UI.refreshAll()
  local tf = ns.UI.Totem.frame

  -- 1. snooze wording
  local row = visibleRows()[2]
  check(tipOf(row.snooze):find("Hides all pending exercises for a while. They come back with a reminder.", 1, true),
    "row Snooze tooltip says it hides everything")
  click(row.snooze)
  local menu = _G.StrongLikeTaurenSnoozeMenu
  check(menu._shown and menu.head._text == "Hide all for:", "snooze menu header says 'Hide all for:'")
  check(menu.btns[1]._text == "5 min" and menu.btns[2]._text == "10 min" and menu.btns[3]._text == "20 min",
    "snooze menu keeps 5/10/20 min")
  menu:Hide()

  -- 4. every row button fits the fixed row width (WIDTH 300 - 12), with no extra "Some" button needed
  local w = 4
  for _, b in ipairs(row.btnList) do w = w + b._w + 3 end
  check(w - 3 <= 300 - 12 - 4, "row buttons fit the row width (" .. (w - 3) .. ")")
  check(row.skip._text == "Skip..." , "Skip opens a menu (label Skip...)")
  local qf = ns.Queue.get(ns.db.queue, "F")
  local nBefore = historyDone()
  click(row.done, "RightButton")
  check(_G.StrongLikeTaurenPartial and _G.StrongLikeTaurenPartial._shown, "right-click Done still opens the partial prompt")
  _G.StrongLikeTaurenPartial:Hide()
  local frow = rowFor("Kodo Squats") or visibleRows()[2]
  click(frow.skip)
  local sm = _G.StrongLikeTaurenSkipMenu
  check(sm and sm._shown and sm.btns[1]._text == "Skip" and sm.btns[2]._text == "I did some...", "Skip menu offers Skip and I did some...")
  click(sm.btns[2])
  check(_G.StrongLikeTaurenPartial._shown, "'I did some...' opens the partial prompt")
  _G.StrongLikeTaurenPartial:Hide()
  local pend = pendingCount()
  click(frow.skip)
  click(_G.StrongLikeTaurenSkipMenu.btns[1])
  check(pendingCount() == pend - 1, "menu Skip skips the exercise")

  -- 5. Feat row tooltip: expiry
  local frow2 = visibleRows()[2]
  check(frow2 and tipOf(frow2):find("Expires in 24h 00m", 1, true), "Feat row tooltip shows time left (" .. tostring(frow2 and tipOf(frow2)) .. ")")
  check(not tipOf(visibleRows()[1]):find("Expires", 1, true), "Walkabout row tooltip has no expiry")

  -- 5. seated and Rage tooltips
  local seatTip = tipOf(tf.seat)
  check(seatTip:find("Seated clock", 1, true) and seatTip:find("of sitting. A Walkabout comes due at 30 min.", 1, true),
    "seated tooltip (" .. seatTip .. ")")
  check(not seatTip:find("Rooted", 1, true) and not seatTip:find("Paused", 1, true), "seated tooltip: no rooted/paused lines normally")
  ns.db.body.rooted = 2
  check(tipOf(tf.seat):find("Rooted x2: your Walkabout grows by a minute every 15 min overdue (max 5 min). Never owed.", 1, true),
    "seated tooltip explains Rooted")
  ns.db.body.rooted = 0
  ns.Do.pauseClock()
  check(tipOf(tf.seat):find("Paused while you're up.", 1, true), "seated tooltip says paused")
  ns.Do.resumeClock()
  local rageTip = tipOf(tf.rage)
  check(rageTip:find("^Rage") and rageTip:find("+100 per 90 min", 1, true) and rageTip:find("one every 45 min", 1, true)
    and rageTip:find("banked up to 200", 1, true) and not rageTip:find("Next Feat", 1, true), "rage tooltip (" .. rageTip .. ")")
  ns.db.body.rage.v = 100
  ns.db.body.rage.lastFeatAt = ns.now()
  check(tipOf(tf.rage):find("Next Feat in 45m", 1, true), "rage tooltip shows the Feat cooldown")
  ns.db.settings.rage.bank = false
  check(not tipOf(tf.rage):find("banked", 1, true), "rage tooltip: no bank line with banking off")
  ns.db.settings.rage.bank = true

  -- 2. pause lines
  boot(); setKit(); ns.ctx.settleUntil = 0
  addWalk()
  ns.UI.Totem:Show(); ns.UI.refreshAll()
  tf = ns.UI.Totem.frame
  local h0 = tf._h
  ns.Do.pause(30 * 60)
  check(tf.paused._shown and tf.paused._text == "Reminders paused \194\183 30m left" and tf.resume._shown,
    "timed pause line + Resume (" .. tostring(tf.paused._text) .. ")")
  check(tf._h > h0, "pause line reserves its own height")
  click(tf.resume)
  check(not tf.paused._shown and not tf.resume._shown and (ns.db.nudge.pauseUntil or 0) == 0 and tf._h == h0,
    "Resume ends the timed pause and frees the slot")
  ns.Do.pauseSession()
  check(tf.paused._text == "Reminders paused \194\183 until reload", "session pause text")
  click(tf.resume)
  check(not ns.ctx.pausedSession and not tf.paused._shown, "Resume ends the session pause")
  ns.Do.pauseClock()
  check(tf.paused._shown and tf.paused._text == "Clock paused \194\183 getting up" and tf.resume._shown,
    "clock pause line + Resume (" .. tostring(tf.paused._text) .. ")")
  click(tf.resume)
  check(ns.db.body.paused == nil and not tf.paused._shown, "Resume restarts the seated clock")
  -- minimap tooltip wording
  local captured = {}
  _G.GameTooltip.AddLine = function(_, t) captured[#captured + 1] = t end
  _G.GameTooltip.AddDoubleLine = function() end
  ns.UI.MinimapButton:ShowTooltip(_G.UIParent)
  local joined = table.concat(captured, "\n")
  check(joined:find("Right-click: pause reminders", 1, true), "minimap tooltip: pause reminders")
  captured = {}
  ns.Do.pauseSession()
  ns.UI.MinimapButton:ShowTooltip(_G.UIParent)
  check(table.concat(captured, "\n"):find("Right-click: resume reminders", 1, true), "minimap tooltip: resume reminders")
  _G.GameTooltip.AddLine, _G.GameTooltip.AddDoubleLine = nil, nil
  ns.Do.resume()

  -- 3. reminder: real name, Done for a single untimed exercise
  boot(); setKit(); ns.ctx.settleUntil = 0
  local Q = ns.db.queue
  local one = { id = ns.Queue.newId(Q), k = "F", t = ns.now(), exp = ns.now() + 86400, bonus = 0, flavor = "quest",
                slots = { slot("squat", 15) } }
  Q.items[#Q.items + 1] = one
  ns.UI.Totem:Show(); ns.UI.refreshAll()
  ns.UI.Toast:Show(nil, one, "tick")
  local ts = _G.StrongLikeTaurenToast
  check(toastText() == "Kodo Squats (Squats) x15", "reminder shows pun and real name (" .. toastText() .. ")")
  check(ts.go._text == "Done", "single untimed exercise: button says Done")
  check(tipOf(ts.snooze):find("Hides all pending exercises for 10 minutes.", 1, true), "reminder Snooze 10 tooltip")
  local d0 = historyDone("squat")
  click(ts.go)
  check(historyDone("squat") == d0 + 1 and not ts._shown, "Done completes it and hides the reminder")
  local two = { id = ns.Queue.newId(Q), k = "F", t = ns.now(), exp = ns.now() + 86400, bonus = 0, flavor = "quest",
                slots = { slot("squat", 15), slot("twist", 20) } }
  Q.items[#Q.items + 1] = two
  ns.UI.Toast:Show(nil, two, "tick")
  check(ts.go._text == "Let's go", "several exercises: Let's go")
  ns.Queue.remove(Q, two.id)
  local timed = { id = ns.Queue.newId(Q), k = "F", t = ns.now(), exp = ns.now() + 86400, bonus = 0, flavor = "quest",
                  slots = { slot("plank", 30) } }
  Q.items[#Q.items + 1] = timed
  ns.UI.Toast:Show(nil, timed, "tick")
  check(ts.go._text == "Let's go", "single timed exercise: Let's go")
  ns.Queue.remove(Q, timed.id)
  ts:Hide()
  ns.UI.Toast:Sample()
  check(toastText():find("Kodo Squats (Squats) x15", 1, true) and ts.go._text == "Let's go", "sample matches the new format")
  ts:Hide()

  -- 9. Feat expiry says so in chat; Walkabouts never do
  boot(); setKit(); ns.ctx.settleUntil = 0
  Q = ns.db.queue
  local old = { id = ns.Queue.newId(Q), k = "F", t = ns.now() - 7200, exp = ns.now() - 1, bonus = 0, flavor = "quest",
                slots = { slot("squat", 15) } }
  Q.items[#Q.items + 1] = old
  stub.chat = {}
  local acts = ns.Scheduler.tick(ns.db, ns.now(), ns.ctx, ns.env)
  local sawExp = false
  for _, a in ipairs(acts) do if a.t == "expired" and a.item.k == "F" then sawExp = true end end
  check(sawExp, "tick emits an expired action for a Feat")
  ns.dispatch(acts)
  local said = false
  for _, m in ipairs(stub.chat) do if m:find("expired", 1, true) then said = true end end
  check(said, "expiry prints a chat line")
  stub.chat = {}
  ns.dispatch({ { t = "expired", item = { k = "W", slots = {} } } })
  check(#stub.chat == 0, "no chat line for a Walkabout")
end

-- Reputation rewards: Totem skin, glow, title in tooltips, Today pickers --------------------------------------------------
print("-- reputation rewards UI")
do
  local function near(a, b) return a and b and math.abs(a - b) < 1e-6 end
  local function colorIs(c, t) return c and near(c[1], t[1]) and near(c[2], t[2]) and near(c[3], t[3]) end
  local function tip(f)
    local lines = {}
    local gt = _G.GameTooltip
    gt.AddLine = function(_, t) lines[#lines + 1] = t end
    gt.AddDoubleLine = function(_, a, b) lines[#lines + 1] = tostring(a) .. " " .. tostring(b) end
    f._scripts.OnEnter(f)
    gt.AddLine, gt.AddDoubleLine = nil, nil
    return table.concat(lines, "\n")
  end
  local SK = {}
  for _, s in ipairs(ns and ns.D and ns.D.SKINS or {}) do SK[s.id] = s end
  boot()
  for _, s in ipairs(ns.D.SKINS) do SK[s.id] = s end
  local tf = ns.UI.Totem.frame
  ns.UI.Totem:Show()
  check(colorIs(tf.bgTex._vc, SK.mulgore.bg) and colorIs(tf._bc, SK.mulgore.border), "skin: default is the Mulgore look")
  check(not tf.glow._shown, "skin: no glow at low standing")

  ns.db.prog.rep = 6000
  ns.Do.setSetting("totem.skin", "auto")
  check(colorIs(tf._bc, SK.bluff.border) and colorIs(tf.bgTex._vc, SK.bluff.bg), "skin: Friendly + auto applies Thunder Bluff")
  ns.Do.setSetting("totem.skin", "exalted")
  check(colorIs(tf._bc, SK.bluff.border), "skin: locked skin id falls back to the best unlocked")
  ns.Do.setSetting("totem.skin", "mulgore")
  check(colorIs(tf._bc, SK.mulgore.border), "skin: an unlocked older skin can be chosen")
  ns.Do.setSetting("totem.skin", "auto")

  ns.db.prog.rep = 45000
  ns.UI.Totem:Refresh()
  check(colorIs(tf._bc, SK.exalted.border) and tf.glow._shown, "skin: Exalted shows the gold border and glow")
  ns.Do.setSetting("totem.skin", "bluff")
  check(colorIs(tf._bc, SK.bluff.border) and not tf.glow._shown, "skin: other skins hide the glow")
  ns.Do.setSetting("totem.skin", "auto")
  check(tf.glow._shown, "skin: back to auto brings the glow back")

  -- in combat the skin still applies at once
  stub.inCombat = true
  ns.db.prog.rep = 0
  ns.UI.Totem:Refresh()
  check(colorIs(tf._bc, SK.mulgore.border) and not tf.glow._shown, "skin: changes apply while in combat")
  ns.db.prog.rep = 12000
  ns.UI.Totem:Refresh()
  check(colorIs(tf._bc, SK.bluff.border), "skin: standing change applies while in combat")
  stub.inCombat = false

  -- titles in the tooltips
  ns.db.prog.rep = 12000
  ns.Do.setSetting("title", "auto")
  local ti = ns.Progress.title(ns.db)
  check(ti and ti.name == "Kodo-Thighed", "title: Honored auto picks Kodo-Thighed")
  check(tip(tf.rep):find("Title: Kodo-Thighed", 1, true), "title: rep bar tooltip shows it")
  check(tip(tf.rep):find("Well Rested", 1, true), "title: rep bar tooltip carries the Well Rested hint")
  local captured = {}
  _G.GameTooltip.AddLine = function(_, t) captured[#captured + 1] = t end
  _G.GameTooltip.AddDoubleLine = function() end
  ns.UI.MinimapButton:ShowTooltip(_G.UIParent)
  check(table.concat(captured, "\n"):find("Kodo-Thighed \194\183 Honored", 1, true), "title: minimap tooltip shows title and standing")
  ns.Do.setSetting("title", "none")
  captured = {}
  ns.UI.MinimapButton:ShowTooltip(_G.UIParent)
  local j = table.concat(captured, "\n")
  check(j:find("Honored", 1, true) and not j:find("Kodo", 1, true), "title: none shows only the standing")
  check(not tip(tf.rep):find("Title:", 1, true), "title: none hides it in the rep bar tooltip")
  _G.GameTooltip.AddLine, _G.GameTooltip.AddDoubleLine = nil, nil

  -- Today tab pickers and rewards list
  ns.Do.setSetting("title", "auto")
  local root = ns.UI.Tabs.today.build(_G.UIParent)
  ns.UI.Tabs.today.refresh(root)
  local F = root.F
  check(F.titlePick._text:find("Automatic", 1, true), "today: title picker starts on Automatic")
  click(F.titlePick)
  check(ns.db.settings.title == "couch", "today: clicking the title picker moves to the first unlocked title (" .. tostring(ns.db.settings.title) .. ")")
  ns.UI.Tabs.today.refresh(root)
  check(F.titlePick._text:find("Couch", 1, true), "today: title picker shows the chosen name")
  click(F.titlePick, "RightButton")
  check(ns.db.settings.title == "auto", "today: right-click goes back")
  click(F.skinPick)
  check(ns.db.settings.totem.skin == "mulgore", "today: skin picker changes totem.skin")
  check(colorIs(tf._bc, SK.mulgore.border), "today: the picked skin reaches the Totem")
  local text = {}
  for _, fs in ipairs(F.rewards) do text[#text + 1] = fs._text or "" end
  local all = table.concat(text, "\n")
  check(all:find("Friendly: title Plainsrunner, Totem skin Thunder Bluff", 1, true), "today: rewards list a standing's title and skin")
  check(all:find("Neutral: title the Limber, Club lines", 1, true), "today: rewards list Club lines")
  check(all:find("Revered: title Thunder Hoof, Totem skin Bloodhoof Gold  (next)", 1, true), "today: next standing is marked")
end

-- Flight offer: prompt and bonus Feat ---------------------------------------------------------------------------------
print("-- flight offer")
do
  boot()
  ns.UI.Prompts:FlightOffer()
  local fo = _G.StrongLikeTaurenPromptOffer
  check(fo and fo._shown, "flight offer prompt shown")
  check(fo.b1._text == "Bonus Feat" and fo.b2._text == "Not now", "flight offer buttons")
  check(not ns.Queue.get(ns.db.queue, "F"), "no Feat before accepting")
  click(fo.b1)
  local F = ns.Queue.get(ns.db.queue, "F")
  check(F and F.flight, "Bonus Feat creates a flight Feat")
  ns.UI.Totem:Show()
  ns.UI.refreshAll()
  check(_G.StrongLikeTaurenToast.title._text == "Bonus Feat of Strength", "bonus Feat toast title")
  check(toastShown() and toastText() ~= "", "toast shown for the bonus Feat")
end


-- Save for next Feat ---------------------------------------------------------------------------------------------------
print("-- save for next Feat")
do
  local function tipOf(f)
    local lines = {}
    local gt = _G.GameTooltip
    gt.AddLine = function(_, t) lines[#lines + 1] = t end
    gt.AddDoubleLine = function(_, a, b) lines[#lines + 1] = tostring(a) .. " " .. tostring(b) end
    f._scripts.OnEnter(f)
    gt.AddLine, gt.AddDoubleLine = nil, nil
    return table.concat(lines, "\n")
  end
  boot()
  local W = addWalk()
  local F = addFeat()
  ns.UI.Totem:Show(); ns.UI.refreshAll()
  local wrow, krow = rowFor("Walkabout") or visibleRows()[1], rowFor("Kodo Squats")
  click(wrow.skip)
  local sm = _G.StrongLikeTaurenSkipMenu
  check(sm._shown and not sm.btns[3]._shown, "Walkabout row: no 'Save for next Feat' entry")
  sm:Hide()
  click(krow.skip)
  check(sm._shown and sm.btns[3]._shown and sm.btns[3]._text == "Save for next Feat", "Feat row: menu offers 'Save for next Feat'")
  local pend = pendingCount()
  click(sm.btns[3])
  check(pendingCount() == pend - 1 and rowFor("Kodo Squats") == nil, "saving removes the row")
  check(#ns.db.queue.carry == 1, "carry holds the saved exercise")
  local tip = tipOf(ns.UI.Totem.frame.rage)
  check(tip:find("Saved for next Feat: Kodo Squats", 1, true), "Rage tooltip lists the saved exercise (" .. tip .. ")")
  -- the next created Feat shows the saved exercise as such
  ns.Queue.remove(ns.db.queue, F.id)
  ns.db.body.rage.v = 100
  ns.db.body.rage.lastFeatAt = nil
  ns.dispatch(ns.Scheduler.tick(ns.db, ns.now() + 10, ns.ctx, ns.env))
  ns.UI.refreshAll()
  local sr = rowFor("%(saved%)")
  check(sr ~= nil and sr.name._text:find("Kodo Squats", 1, true), "next Feat row is marked (saved)")
  click(sr.skip)
  check(not _G.StrongLikeTaurenSkipMenu.btns[3]._shown, "a saved row cannot be saved again")
  _G.StrongLikeTaurenSkipMenu:Hide()
  check(not tipOf(ns.UI.Totem.frame.rage):find("Saved for next Feat", 1, true), "Rage tooltip: carry empty again")
end

print(("ui-tests: %d passed, %d failed"):format(passed, failed))
print(failed == 0 and "UI TESTS OK" or ("UI TESTS: " .. failed .. " failure(s)"))
os.exit(failed == 0 and 0 or 1)
