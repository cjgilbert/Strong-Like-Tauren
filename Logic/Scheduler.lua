local ADDON, ns = ...
local U, C = ns.U, ns.C
local Seated, Rage, Queue, History = ns.Seated, ns.Rage, ns.Queue, ns.History
local Picker, Progress, Library = ns.Picker, ns.Progress, ns.Library

-- The pacing engine. Pure: `now`, the game context and env = { defs, byId, rng, char } are passed in.
-- Every function returns a list of action tables; the UI (or the simulator) carries them out:
--   toast {w, f, moment}   ask {dur}   credit {row, prevAcc, dur}   offer {moment}   due {item}
--   feat {item, flavor, merged}   rooted {n}   done {row, item, finished, undo}   skip {item}
--   daily   rep {n, bonus, capped}   standing {name, idx}   achieve {a}   expired {item}   fresh   rageCapped {left, bank}
--   enraged {item, flavor} (with the feat action, only when a new Double Feat is created)
--   defer {item, slot} (an untouched Feat exercise saved for the next Feat: db.queue.carry)
--
-- ctx (game context): combat, encounter, loading, dead, cinematic, inst ("none"|"party"|"raid"|"pvp"|"arena"|
--   "scenario"), taxi, resting, away, awaySince, settleUntil, pausedSession
local S = {}
ns.Scheduler = S
S.TICK_CAP = 20 -- seatedNow never extrapolates more than about one tick (15 s) past the last tick

local function push(acts, a)
  acts[#acts + 1] = a
  return a
end

local function dayOf(db, now)
  return U.dayKey(now, db.settings.dayStart)
end

local function pickerFor(db, env, now)
  return Picker.context(db, env.defs, env.byId, now, env.rng)
end

local function kindOf(env, x)
  local d = env.byId[x]
  return d and d.kind or "r"
end

-- "Save for next Feat": slots parked in db.queue.carry join the next Feat that is CREATED (never a +25% merge, never a
-- flight Feat turning into the earned one). Saves older than 24 h are dropped and logged as expired.
S.CARRY_MAX = 3
S.CARRY_STALE = 24 * 3600
local function attachCarry(db, it, now, env)
  local carry = db.queue.carry
  if not it or #carry == 0 then return end
  local dayKey = dayOf(db, now)
  for _, c in ipairs(carry) do
    if now - (c.t or 0) > S.CARRY_STALE then
      History.append(db, { t = now, d = dayKey, x = c.x, k = kindOf(env, c.x), a = c.a, l = 0, o = "exp", s = "feat",
                           p = c.p, c = env.char, q = it.id })
    else
      it.slots[#it.slots + 1] = { x = c.x, a = c.a, u = c.u, p = c.p, l = c.l, sets = c.sets, carried = true }
    end
  end
  db.queue.carry = {}
end

-- Seated clock ---------------------------------------------------------------------------------------

-- Fresh seated stretch. A pending, untouched Walkabout is no longer needed: it is removed and returned.
function S.resetClock(db, now)
  Seated.fresh(db.body, now)
  db.nudge.ignored = 0
  local W = Queue.get(db.queue, "W")
  if W and not W.slots[1].o then
    Queue.remove(db.queue, W.id)
    return W
  end
end

-- Seated seconds right now (for display between ticks).
function S.seatedNow(db, now, ctx)
  local B = db.body
  if B.paused then return B.acc end
  if ctx and ctx.away then return B.acc end
  return B.acc + math.min(S.TICK_CAP, math.max(0, now - (B.lastTick or now)))
end

-- "Pause seated clock": the player is up for a bit. acc, passive Rage, nudges and away prompts all stand still until
-- resumeClock. body.paused = the time it was paused (persisted, so /reload keeps it). Returns true if it paused now.
function S.pauseClock(db, now)
  local B = db.body
  if B.paused then return false end
  -- bank what the clock showed (at most one tick of extrapolation) so the frozen value is the displayed one
  B.acc = B.acc + math.min(S.TICK_CAP, math.max(0, now - (B.lastTick or now)))
  B.lastTick = now
  B.awayStart, B.awayFrom = nil, nil
  B.paused = now
  return true
end

-- Continues the clock exactly where it stopped (not a break). Time spent paused is never counted, nor judged as away.
-- Returns the seconds it was paused for, or nil when it was not paused.
function S.resumeClock(db, now)
  local B = db.body
  if not B.paused then return nil end
  local dur = math.max(0, now - B.paused)
  B.paused = nil
  B.lastTick = now
  B.resumedAt = now
  B.awayStart, B.awayFrom = nil, nil
  return dur
end

-- Login (not a tick). Time with the game closed is never seated time. A gap of 10+ minutes since the saved logout
-- starts a fresh stretch and drops the pending Walkabout; a shorter one keeps acc but is not added. A /reload
-- (isReload) keeps counting. Call before any UI shows the clock; calling with isReload=true first is safe (only the
-- 10-minute rule applies), then again at PLAYER_ENTERING_WORLD with the real flag.
function S.login(db, now, env, isReload)
  local acts = {}
  local B = db.body
  local gap = now - (B.lastTick or now)
  if gap < 0 then gap = 0 end
  if gap >= 600 then
    Seated.fresh(B, now)
    Queue.dropWalk(db.queue)
    db.nudge.ignored = 0
    B.awayStart, B.awayFrom = nil, nil
    B.lastTick = now
    push(acts, { t = "fresh" })
  elseif not isReload then
    B.awayStart, B.awayFrom = nil, nil
    B.lastTick = now
  end
  return acts
end

-- Credits a break without exercise ("I got up", time away). Returns the credit row.
function S.credit(db, now, env, src)
  local W = S.resetClock(db, now)
  return History.append(db, { t = now, d = dayOf(db, now), x = "walk", k = "s", a = 0, l = 0, o = "cred",
                              s = src or "up", c = env.char, q = W and W.id or nil })
end

-- "I was sitting": undoes an automatic away credit.
function S.undoCredit(db, rowId, prevAcc)
  History.undo(db, rowId)
  if prevAcc then db.body.acc = prevAcc end
end

function S.awayReturn(db, now, dur, missed, env, acts)
  local s, B = db.settings, db.body
  if dur >= s.away.credit * 60 then
    local prevAcc = B.acc + missed
    local row = S.credit(db, now, env, "away")
    push(acts, { t = "credit", row = row.id, prevAcc = prevAcc, dur = dur })
    return true
  else
    B.acc = B.acc + missed
    if dur >= s.away.ask * 60 then
      push(acts, { t = "ask", dur = dur })
      return "ask"
    end
  end
end

-- Delivery -------------------------------------------------------------------------------------------

-- Snooze active? (timed, or "until I leave" while still inside an instance). While true the UI hides the pending work
-- entirely (Totem rows, reminder); nothing is skipped or logged and the seated clock keeps running.
function S.snoozed(db, now, ctx)
  local N = db.nudge
  local inst = (ctx and ctx.inst) or "none"
  return (now < (N.snoozeUntil or 0) or (N.snoozeInst and inst ~= "none")) and true or false
end

-- Quiet = the game is busy; may = a nudge is allowed right now.
function S.gate(db, now, ctx)
  local s, N = db.settings, db.nudge
  local inst = ctx.inst or "none"
  local quiet = ctx.loading or ctx.combat or ctx.encounter or ctx.dead or ctx.cinematic
    or (ctx.settleUntil and now < ctx.settleUntil)
    or inst == "raid" or inst == "pvp" or inst == "arena" or inst == "scenario"
    or (inst == "party" and s.dungeon == "hold")
  local snoozed = S.snoozed(db, now, ctx)
  local paused = now < (N.pauseUntil or 0) or ctx.pausedSession or db.body.paused ~= nil
  quiet = quiet and true or false
  local away = ctx.away and true or false
  local why
  if not s.enabled then why = "off"
  elseif ctx.combat then why = "combat"
  elseif ctx.encounter then why = "encounter"
  elseif ctx.loading then why = "loading"
  elseif ctx.dead then why = "dead"
  elseif ctx.cinematic then why = "cinematic"
  elseif ctx.settleUntil and now < ctx.settleUntil then why = "settling"
  elseif inst == "raid" or inst == "pvp" or inst == "arena" or inst == "scenario"
    or (inst == "party" and s.dungeon == "hold") then why = "instance"
  elseif away then why = "away"
  elseif snoozed then why = "snoozed"
  elseif paused then why = "paused" end
  return { quiet = quiet, away = away, snoozed = snoozed and true or false, paused = paused and true or false,
           may = s.enabled and not quiet and not away and not snoozed and not paused, why = why }
end

-- What would be shown now: the Walkabout (with a Feat riding along), or a Feat alone right away ("asap", the default) or,
-- under "walk", once it has waited 30 min.
function S.deliverable(db, now)
  local W, F = Queue.get(db.queue, "W"), Queue.get(db.queue, "F")
  if W then return W, F end
  if F and (db.settings.feat.delivery == "asap" or now - F.t >= 1800) then return nil, F end
  return nil, nil
end

-- Nudge limiter: 10 -> 20 -> 40 -> 60 min while nudges are ignored; any click resets it.
function S.nudgeWait(db)
  local N = db.nudge
  return math.min(db.settings.nudge.gap * 60 * 2 ^ (N.ignored or 0), 3600)
end

S.LOG_MAX = 20

-- Rolling record of delivery attempts that had something to show: {t, r} with r = "shown", "limiter" or the gate's why.
-- A blocked attempt is only logged when its reason differs from the previous entry.
local function logAttempt(N, now, r)
  local log = N.log
  if type(log) ~= "table" then log = {} N.log = log end
  local last = log[#log]
  if r ~= "shown" and last and last.r == r then return end
  log[#log + 1] = { t = now, r = r }
  while #log > S.LOG_MAX do table.remove(log, 1) end
end

function S.deliver(db, now, ctx, env, acts, moment, bypassLimiter)
  local N = db.nudge
  local W, F = S.deliverable(db, now)
  if not W and not F then N.snoozeEnd = nil N.fresh = nil return false end
  local g = S.gate(db, now, ctx)
  if not g.may then logAttempt(N, now, g.why or "closed") return false end
  -- new work (just created / earned / back from a snooze) gets one prompt delivery with the limiter bypassed, but never
  -- past the quiet/away/pause gates. The limiter only paces re-nudges of work the player already ignored.
  if N.snoozeEnd or N.fresh then bypassLimiter = true end
  if not bypassLimiter and now < (N.lastAt or 0) + S.nudgeWait(db) then logAttempt(N, now, "limiter") return false end
  N.lastAt = now
  N.snoozeEnd = nil
  N.fresh = nil
  logAttempt(N, now, "shown")
  N.ignored = (N.ignored or 0) + 1
  push(acts, { t = "toast", w = W, f = F, moment = moment })
  return true
end

-- Tick (every 15 s in game) -----------------------------------------------------------------------------
function S.tick(db, now, ctx, env)
  local acts = {}
  local B, s = db.body, db.settings
  local asked = false -- "were you away?" is on screen: hold the Walkabout until it is answered
  local last = B.lastTick or now
  if now < last then last = now end -- clock went backwards: count nothing
  local dt = now - last
  B.lastTick = now
  local dayKey = dayOf(db, now)
  if B.restDay and B.restDay ~= dayKey then B.restDay = nil end

  -- Logged off, crashed or slept for 10+ minutes: fresh stretch, the pending Walkabout is dropped (not a skip).
  if dt >= 600 then
    Seated.fresh(B, now)
    Queue.dropWalk(db.queue)
    db.nudge.ignored = 0
    B.awayStart, B.awayFrom = nil, nil
    dt = 0
    push(acts, { t = "fresh" })
  end

  -- A timed snooze just ran out: flag it so the next delivery (this tick or the next safe moment) bypasses the limiter.
  local N = db.nudge
  if (N.snoozeUntil or 0) > 0 and now >= N.snoozeUntil then
    N.snoozeUntil = 0
    N.snoozeEnd = true
  end

  if not s.enabled then return acts end

  -- Seated clock paused: nothing accrues (no seated time, no passive Rage), nothing is judged (no away prompt) and
  -- nothing is delivered. Resuming simply continues.
  if B.paused then
    B.awayStart, B.awayFrom = nil, nil
    return acts
  end

  -- Away: no seated time and no passive Rage. Coming back decides what the time away was.
  if ctx.away then
    if not B.awayStart then
      B.awayFrom = now
      B.awayStart = math.max(math.min(now, ctx.awaySince or now), B.resumedAt or 0) -- never before a resume
    end
  else
    if B.awayStart then
      local dur, missed = now - B.awayStart, now - (B.awayFrom or now)
      B.awayStart, B.awayFrom = nil, nil
      local res = S.awayReturn(db, now, dur, missed, env, acts)
      if res == true then dt = 0 end -- credited: the stretch starts fresh
      asked = (res == "ask")
    end
    B.acc = B.acc + dt
    local day = History.day(db, dayKey)
    day.play = day.play + dt
    if B.acc > day.seatMax then day.seatMax = B.acc end
    if not B.restDay then Rage.passive(B.rage, dt, s.rage.full, s.rage.bank) end
  end

  -- Walkabout due (or growing while ignored).
  local level = Seated.dueLevel(B.acc, s.walk.every)
  if level > 0 and not asked and B.acc >= (B.skipUntil or 0) then
    local minutes = Seated.walkMinutes(level, s.walk.dose, s.walk.max)
    local P
    local it, created = Queue.upsertWalk(db.queue, now, minutes, level - 1, function(m)
      P = P or pickerFor(db, env, now)
      return Picker.walkSlot(P, m, nil)
    end)
    if created then
      local day = History.day(db, dayKey)
      day.w.due = day.w.due + 1
      push(acts, { t = "due", item = it })
      db.nudge.fresh = true -- new work: its reminder bypasses the limiter once
    end
    if level - 1 > (B.rooted or 0) then
      B.rooted = level - 1
      push(acts, { t = "rooted", n = B.rooted })
    end
  end

  -- Feat of Strength earned.
  local bank = s.rage.bank and true or false
  if not B.restDay then Rage.passive(B.rage, 0, s.rage.full, bank) end -- clamp a banked value if banking was switched off
  if not B.restDay and Rage.ready(B.rage, now, s.rage.cd) then
    -- A Double Feat needs 200 banked and no Feat already waiting; otherwise one Feat (or the +25% merge) for 100.
    local double = bank and B.rage.v >= 200 and Queue.get(db.queue, "F") == nil
    local pending = Queue.get(db.queue, "F")
    local wasFlight = pending and pending.flight
    local flavor = Rage.spend(B.rage, now, double and 2 or 1)
    B.cappedNoted = nil
    local bonus = (flavor == "level") and 0.25 or 0
    local P = pickerFor(db, env, now)
    local n = double and math.min(6, 2 * s.feat.slots) or s.feat.slots
    local it, created, merged = Queue.addFeat(db.queue, now, flavor, bonus, s.feat.expireH,
      function(b, fl) return Picker.featSlots(P, n, b, fl) end,
      function(slot, factor) Picker.rescale(env.byId, slot, factor) end, double)
    local day = History.day(db, dayKey)
    day.f.earn = day.f.earn + 1
    if created then attachCarry(db, it, now, env) end
    if created or merged or wasFlight then db.nudge.fresh = true end
    push(acts, { t = "feat", item = it, flavor = flavor, merged = merged, created = created })
    if double and created then
      db.prog.enraged = (db.prog.enraged or 0) + 1
      push(acts, { t = "enraged", item = it, flavor = flavor })
    end
  elseif not B.restDay and B.rage.v >= Rage.cap(bank) and not B.cappedNoted then
    B.cappedNoted = true
    push(acts, { t = "rageCapped", left = Rage.cooldownLeft(B.rage, now, s.rage.cd), bank = bank })
  end

  -- Expired Feats (logged, no penalty).
  for _, it in ipairs(Queue.expire(db.queue, now)) do
    for _, sl in ipairs(it.slots) do
      if not sl.o then
        History.append(db, { t = now, d = dayKey, x = sl.x, k = kindOf(env, sl.x), a = sl.a, l = 0, o = "exp",
                             s = (it.k == "W") and "walk" or "feat", p = sl.p, c = env.char, q = it.id })
      end
    end
    push(acts, { t = "expired", item = it })
  end

  if not asked then S.deliver(db, now, ctx, env, acts) end
  return acts
end

-- Moments: taxi, rest, leave (instance), combat (ended, open world), return, login --------------------------
function S.moment(db, kind, now, ctx, env)
  local acts = {}
  if not db.settings.enabled then return acts end
  local offered = false
  if kind == "leave" then
    db.nudge.snoozeInst = nil
    db.nudge.snoozeEnd = nil
  end
  local shown = S.deliver(db, now, ctx, env, acts, kind, kind == "leave")
  if not shown and (kind == "taxi" or kind == "rest" or kind == "leave") then
    local B, s = db.body, db.settings
    if not Queue.get(db.queue, "W") and not B.earlyOffered and B.acc >= s.walk.every * 60 / 2
        and S.gate(db, now, ctx).may then
      B.earlyOffered = true
      offered = true
      push(acts, { t = "offer", moment = kind })
    end
  end
  -- Optional bonus Feat at the start of a flight (the Walkabout offer takes priority).
  if not shown and not offered and kind == "taxi" then
    local B, s = db.body, db.settings
    if s.feat.flight and not B.restDay and not Queue.get(db.queue, "F") and not Queue.get(db.queue, "W")
        and now >= (B.flightOfferAt or 0) + 30 * 60 and S.gate(db, now, ctx).may then
      B.flightOfferAt = now
      push(acts, { t = "flightOffer" })
    end
  end
  return acts
end

-- Player actions ---------------------------------------------------------------------------------------

-- One "rep" action per player action: total gained (daily and Well Rested bonus included), the bonus part, and whether
-- the daily cap clipped it (reported once per day). acc = { n, bonus, capped }.
local function pushRep(db, acts, acc)
  local capped = acc.capped and not db.prog.repDay.capSaid
  if capped then db.prog.repDay.capSaid = true end
  if acc.n > 0 or capped then
    push(acts, { t = "rep", n = acc.n, bonus = acc.bonus, capped = capped and true or false })
  end
end

-- Bookkeeping when an item is fully resolved: daily quest progress if anything was done.
-- acc (optional): collects the rep instead of announcing it here.
local function finishItem(db, it, dayKey, acts, row, acc)
  local own = not acc
  acc = acc or { n = 0, bonus = 0, capped = false }
  Queue.remove(db.queue, it.id)
  if Queue.anyDone(it) then
    if row then row.cn = true end
    if it.double then
      db.prog.doubles = (db.prog.doubles or 0) + 1
      if row then row.dbl = true end
    end
    if Progress.onCompletion(db, dayKey) then
      local got, _, clipped = Progress.addRep(db, C.REP.daily, dayKey)
      if row then row.r = (row.r or 0) + got end
      acc.n = acc.n + got
      acc.capped = acc.capped or clipped
      push(acts, { t = "daily" })
    end
  end
  if own then pushRep(db, acts, acc) end
end

-- Completes a slot. amount nil = the full planned amount; less = partial (never owed).
function S.complete(db, itemId, idx, amount, now, env)
  local acts = {}
  local it = Queue.byId(db.queue, itemId)
  local sl = it and it.slots[idx]
  if not sl or sl.o then return acts end
  local a = amount and math.max(0, math.floor(amount + 0.5)) or sl.a
  if a <= 0 then return S.skip(db, itemId, idx, now, env) end
  local d = env.byId[sl.x]
  local isW = (it.k == "W")
  local dayKey = dayOf(db, now)
  local before = { acc = db.body.acc, rooted = db.body.rooted, item = U.copy(it), standing = Progress.standing(db.prog.rep) }
  sl.o = (a >= sl.a) and "done" or "part"
  sl.done = a
  local row = { t = now, d = dayKey, x = sl.x, k = d and d.kind or (isW and "s" or "r"), a = a,
                l = (sl.u and sl.u > 0) and (a / sl.u) or 0, g = d and U.copy(d.g) or nil, o = sl.o,
                s = isW and "walk" or "feat", p = sl.p, c = env.char, q = it.id }
  local frac = math.min(1, a / math.max(1, sl.a))
  local base = isW and C.REP.walk or U.round(C.REP.featSlot * frac)
  -- Well Rested: a full Walkabout done on time (never Rooted) earns a bonus on top.
  local bonus = 0
  if isW and sl.o == "done" and (it.rooted or 0) == 0 and (before.rooted or 0) == 0 then
    bonus = U.round(C.REP.walk * C.REP.wellRested)
  end
  local got, _, clipped = Progress.addRep(db, base + bonus, dayKey)
  row.r = got
  if bonus > 0 then row.wr = true end
  local acc = { n = got, bonus = got - math.min(got, base), capped = clipped }
  History.append(db, row)
  local finished = Queue.finished(it)
  if finished then finishItem(db, it, dayKey, acts, row, acc) end

  -- Standing activity resets the seated clock (a Walkabout needs at least a minute).
  if (Library.isStanding(d) or db.settings.filters.seatedOk) and (not isW or a >= 60) then
    local W = S.resetClock(db, now)
    if W then
      before.droppedW = U.copy(W)
      before.credRow = History.append(db, { t = now, d = dayKey, x = W.slots[1].x, k = "s", a = 0, l = 0, o = "cred",
                                            s = "move", c = env.char, q = W.id }).id
    end
  end

  pushRep(db, acts, acc)
  local after = Progress.standing(db.prog.rep)
  if after > before.standing then push(acts, { t = "standing", name = C.STANDINGS[after].name, idx = after }) end
  for _, ach in ipairs(Progress.checkAchievements(db, now)) do push(acts, { t = "achieve", a = ach }) end
  db.nudge.ignored = 0
  push(acts, { t = "done", row = row.id, item = it, slot = idx, finished = finished, undo = before })
  return acts
end

-- Reverses a completion within the undo window: history, rep, daily count, clock and the queue item.
function S.undo(db, rowId, before)
  local row = History.undo(db, rowId)
  if not row then return false end
  Progress.removeRep(db, row.r)
  if row.dbl then db.prog.doubles = math.max(0, (db.prog.doubles or 1) - 1) end
  if row.cn then
    local day = History.day(db, row.d)
    day.dn = math.max(0, (day.dn or 1) - 1)
  end
  if before then
    if before.credRow then History.undo(db, before.credRow) end
    db.body.acc = before.acc or db.body.acc
    db.body.rooted = before.rooted or db.body.rooted
    local function restore(item)
      if item and not Queue.byId(db.queue, item.id) and not Queue.get(db.queue, item.k) then
        if item.k == "W" then table.insert(db.queue.items, 1, item) else db.queue.items[#db.queue.items + 1] = item end
      elseif item then
        local cur = Queue.byId(db.queue, item.id)
        if cur then cur.slots = item.slots end
      end
    end
    restore(before.item)
    restore(before.droppedW)
  end
  return true
end

-- Skips a slot (idx) or the whole item (idx nil). After skipping a Walkabout the next one waits a full interval.
function S.skip(db, itemId, idx, now, env)
  local acts = {}
  local it = Queue.byId(db.queue, itemId)
  if not it then return acts end
  local dayKey = dayOf(db, now)
  for i, sl in ipairs(it.slots) do
    if not sl.o and (idx == nil or idx == i) then
      sl.o = "skip"
      History.append(db, { t = now, d = dayKey, x = sl.x, k = kindOf(env, sl.x), a = sl.a, l = 0, o = "skip",
                           s = (it.k == "W") and "walk" or "feat", p = sl.p, c = env.char, q = it.id })
    end
  end
  if it.k == "W" then db.body.skipUntil = db.body.acc + db.settings.walk.every * 60 end
  if Queue.finished(it) then finishItem(db, it, dayKey, acts, nil) end
  db.nudge.ignored = 0
  push(acts, { t = "skip", item = it })
  return acts
end

-- Saves an untouched Feat exercise for the next Feat. Not for Walkabouts, not for an already saved (carried) slot, and
-- at most S.CARRY_MAX waiting. Logged as "defer": neither done nor skipped.
function S.defer(db, itemId, idx, now, env)
  local acts = {}
  local it = Queue.byId(db.queue, itemId)
  local sl = it and it.slots[idx]
  if not sl or it.k ~= "F" or sl.o ~= nil or sl.carried then return acts end
  local carry = db.queue.carry
  if #carry >= S.CARRY_MAX then return acts end
  local dayKey = dayOf(db, now)
  sl.o = "defer"
  History.append(db, { t = now, d = dayKey, x = sl.x, k = kindOf(env, sl.x), a = sl.a, l = 0, o = "defer",
                       s = "feat", p = sl.p, c = env.char, q = it.id })
  carry[#carry + 1] = { x = sl.x, a = sl.a, u = sl.u, p = sl.p, l = sl.l, sets = sl.sets, t = now }
  if Queue.finished(it) then finishItem(db, it, dayKey, acts, nil) end
  db.nudge.ignored = 0
  push(acts, { t = "defer", item = it, slot = idx })
  return acts
end

function S.swap(db, itemId, idx, now, env)
  local it = Queue.byId(db.queue, itemId)
  if not it then return nil, "gone" end
  db.nudge.ignored = 0
  return Picker.swap(pickerFor(db, env, now), it, idx)
end

function S.snooze(db, minutes, now)
  db.nudge.snoozeUntil = now + minutes * 60
  db.nudge.snoozeEnd = nil
  db.nudge.ignored = 0
end

function S.snoozeInstance(db)
  db.nudge.snoozeInst = true
  db.nudge.ignored = 0
end

-- "Do now": ends a snooze early (timed and/or "until I leave"). Flags the end like a natural expiry so the next delivery
-- brings the rows back with the centered reminder (limiter bypassed once, gates still apply). Returns false when nothing
-- is snoozed.
function S.unsnooze(db, now, ctx)
  if not S.snoozed(db, now, ctx) then return false end
  local N = db.nudge
  N.snoozeUntil = 0
  N.snoozeInst = nil
  N.snoozeEnd = true
  N.ignored = 0
  return true
end

function S.pause(db, seconds, now)
  db.nudge.pauseUntil = now + seconds
end

function S.resume(db)
  db.nudge.pauseUntil = 0
  db.nudge.snoozeUntil = 0
  db.nudge.snoozeInst = nil
  db.nudge.snoozeEnd = nil
end

-- Click on "acknowledge" (any interaction): resets the nudge backoff.
function S.ack(db)
  db.nudge.ignored = 0
end

-- Creates a Walkabout right now ("/tauren now" or an accepted early offer).
function S.forceWalk(db, now, env)
  local P = pickerFor(db, env, now)
  local W = Queue.upsertWalk(db.queue, now, db.settings.walk.dose, 0, function(m) return Picker.walkSlot(P, m, nil) end)
  db.nudge.lastAt = now
  db.nudge.ignored = 0
  return { { t = "toast", w = W, f = Queue.get(db.queue, "F"), moment = "manual" } }
end

-- A bonus Feat from an accepted flight offer. Costs no Rage and leaves the Feat clock alone.
function S.flightFeat(db, now, env)
  if Queue.get(db.queue, "F") then return {} end
  local s = db.settings
  local P = pickerFor(db, env, now)
  local it = Queue.addFeat(db.queue, now, "zone", 0, s.feat.expireH,
    function(b, fl) return Picker.featSlots(P, s.feat.slots, b, fl) end,
    function(slot, factor) Picker.rescale(env.byId, slot, factor) end, false)
  it.flight = true
  attachCarry(db, it, now, env)
  db.nudge.lastAt = now
  db.nudge.ignored = 0
  return { { t = "toast", w = Queue.get(db.queue, "W"), f = it, moment = "manual" } }
end

-- Manual log: "/tauren log 20 pushups" or the History tab. Counts like a Feat exercise.
function S.manualLog(db, x, amount, now, env)
  local acts = {}
  local d = env.byId[x]
  amount = tonumber(amount)
  if not d or not amount or amount <= 0 then return nil, "invalid" end
  local dayKey = dayOf(db, now)
  local pct = d.walk and 100 or Library.effectivePct(d, db.settings)
  local unit = d.std * pct / 100
  local standingBefore = Progress.standing(db.prog.rep)
  local row = { t = now, d = dayKey, x = x, k = d.kind, a = math.floor(amount + 0.5), l = amount / unit,
                g = U.copy(d.g), o = "done", s = "man", p = pct, c = env.char }
  local got, _, clipped = Progress.addRep(db, C.REP.manual, dayKey)
  row.r = got
  local acc = { n = got, bonus = 0, capped = clipped }
  History.append(db, row)
  row.cn = true
  if Progress.onCompletion(db, dayKey) then
    local dgot, _, dclipped = Progress.addRep(db, C.REP.daily, dayKey)
    row.r = row.r + dgot
    acc.n = acc.n + dgot
    acc.capped = acc.capped or dclipped
    push(acts, { t = "daily" })
  end
  if Library.isStanding(d) or db.settings.filters.seatedOk then
    local W = S.resetClock(db, now)
    if W then
      History.append(db, { t = now, d = dayKey, x = W.slots[1].x, k = "s", a = 0, l = 0, o = "cred", s = "move",
                           c = env.char, q = W.id })
    end
  end
  pushRep(db, acts, acc)
  local after = Progress.standing(db.prog.rep)
  if after > standingBefore then push(acts, { t = "standing", name = C.STANDINGS[after].name, idx = after }) end
  for _, ach in ipairs(Progress.checkAchievements(db, now)) do push(acts, { t = "achieve", a = ach }) end
  push(acts, { t = "done", row = row.id, manual = true })
  return acts
end

function S.rageEvent(db, kind, now)
  if db.body.restDay or not db.settings.enabled then return 0 end
  return Rage.event(db.body.rage, kind, now, db.settings.rage.w, C.RAGE_DEDUPE, db.settings.rage.bank)
end

function S.setRestDay(db, on, now)
  if on then
    db.body.restDay = dayOf(db, now)
    local F = Queue.get(db.queue, "F")
    if F then Queue.remove(db.queue, F.id) end
  else
    db.body.restDay = nil
  end
end

-- Summary for the UI.
function S.status(db, now, ctx)
  local B, s = db.body, db.settings
  local seated = S.seatedNow(db, now, ctx)
  local every = s.walk.every * 60
  local cd = Rage.cooldownLeft(B.rage, now, s.rage.cd)
  return {
    seated = seated,
    every = every,
    dueIn = math.max(0, math.max(every, B.skipUntil or 0) - seated),
    rooted = B.rooted or 0,
    rage = B.rage.v,
    featCooldown = cd,
    restDay = B.restDay and true or false,
    paused = B.paused,
    W = Queue.get(db.queue, "W"),
    F = Queue.get(db.queue, "F"),
  }
end
