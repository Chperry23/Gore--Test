# 01 — Design questionnaire

207 numbered questions in twelve sections. This is the document the rest of the
project is built on: every one of these was going to be answered by accident
during development, usually at 1 a.m. with a magic number. Answering them on
paper is cheaper.

## How to answer

- **Reply in bulk.** `A-03 b, A-04 a, A-07 = "one more print"` is perfect. Anything
  you skip keeps the **Default**.
- **`Default` is a real answer,** not a placeholder. It is what I would build if
  you never replied, so you can safely skip sections you do not care about.
- **`If wrong` tells you the price.** If a default is wrong and cheap to change,
  it says so. If it is expensive, that is the question worth your attention.
- **Change your mind later.** All of it lands in `docs/05-decisions-log.md`;
  the log records the date and the reason, so a reversal is a line, not an
  archaeology project.

Answer order if you only have ten minutes: **A, then C, then L.** Pitch, gun
grid, and scope. Everything else has a defensible default.

---

## Section A — Pitch and promise (14)

### A-01 · What is the one-sentence pitch?
**Why:** Every later decision has to serve this sentence or get cut. It is also
the Steam short description you will write whether you plan to or not.
**Options:** (a) "Print a gun from scavenged filament, then fight a dungeon with
it." (b) "Build the gun you want; die; build a stranger one." (c) "A dungeon
crawler where the loot is the gun you make." (d) Your own line.
**Default:** (a), because it names the two verbs in the order the player meets
them, and "print" is the word nobody else in the genre uses.
**If wrong:** Cheap now, expensive later — the pitch decides which features are
"core" when you are tired and cutting things.

### A-02 · What does the player do in the first sixty seconds?
**Why:** This is your onboarding budget. If the first minute is a menu, you have
spent the only attention you get.
**Options:** (a) Wake in a cell, find a half-printed pistol, shoot the door open.
(b) Start at a printer bench with a blueprint and a pile of filament. (c) Start
already holding a working gun, in a fight.
**Default:** (a) — it teaches pickup, print-completion and shooting without a
single tutorial popup.
**If wrong:** A menu-first opening costs you maybe 15% of first-session players;
recoverable but never free.

### A-03 · What is the emotional core?
**Why:** Determines whether the numbers reward *cleverness* (a build that
solves a problem), *mastery* (a shot you landed) or *greed* (a risk you took).
**Options:** (a) Improvisation — "I made this out of junk and it works."
(b) Competence — "I know exactly what this gun does." (c) Greed — "one more
room before I extract."
**Default:** (a), with (c) as the pacing pressure.
**If wrong:** Picking (b) means the part list needs far more depth than a $5
game justifies.

### A-04 · What is this game explicitly *not*?
**Why:** A short, honest "won't" list is the cheapest scope protection you will
ever write. It is also the thing that stops you adding a crafting tree in month
three.
**Options:** (a) Not a looter-shooter (no rarity tiers, no 400 guns).
(b) Not a survival game (no hunger, no base building). (c) Not a danmaku
bullet-hell. (d) Not a story game.
**Default:** All four, written into `07-production-plan.md`.
**If wrong:** Each one you quietly break adds roughly two weeks.

### A-05 · How does the player describe the game to a friend?
**Why:** The word they use becomes your marketing. "It's like Isaac but you
build the gun" is a sentence that sells; "it's a roguelike FPS" is not.
**Options:** (a) "Isaac but you build the gun." (b) "3D-printing murder dungeon."
(c) "Mothergunship but good."
**Default:** (a).
**If wrong:** Free to change, but do it before the store page exists.

### A-06 · Where on the comedy-to-horror line does the gore sit?
**Why:** You said "dumb fun / gore". That still leaves a wide band between
*goofy* and *nasty*, and it changes the sound design, the lighting and the
enemy art.
**Options:** (a) Slapstick: bodies pop like balloons, comic squelch.
(b) Grindhouse: heavy, wet, but still fun. (c) Straight horror.
**Default:** (b) leaning (a) — wet sounds, silly proportions.
**If wrong:** Cheap to slide either way per-enemy; the sound library is the only
sunk cost.

### A-07 · What is the "one more run" hook?
**Why:** Runs end; something has to make the next one start. It is either a
blueprint you nearly found or a build you want to try.
**Options:** (a) Blueprint greed — "I almost unlocked the triple barrel."
(b) Build curiosity — "what if I put four receivers in a row?" (c) Score chase.
**Default:** (a) plus (b); no score system in v1.
**If wrong:** Adding a score system later is easy; removing one is not.

### A-08 · What is the primary verb?
**Why:** Puts a budget on the thing the player does most.
**Options:** (a) Shoot. (b) Build/print. (c) Loot/move.
**Default:** (a) — building is the *interesting* verb, shooting is the
*frequent* one, and frequency wins the animation and audio budget.
**If wrong:** If you answer (b), the workbench UI deserves three times the
polish and combat can stay crude; that is a different, riskier game.

### A-09 · Target run length?
**Why:** Sets floor count, part count and how much a single mistake costs.
**Options:** (a) 8–15 min. (b) 25–40 min. (c) 45–70 min.
**Default:** (b) for a first successful run of 1–2 hours across several
attempts — a full clear in one sitting, deaths in the first ten minutes.
**If wrong:** Run length is the single hardest thing to change late; it touches
pacing, economy and content volume at once.

### A-10 · Price and positioning?
**Why:** $5 sets an expectation of "short, weird, honest". $15 sets an
expectation of content volume you cannot meet solo.
**Options:** (a) $4.99. (b) $9.99. (c) Free + cosmetic DLC.
**Default:** (a).
**If wrong:** Raising price after reviews exist is a PR problem, not a code
problem; lowering it is trivial.

### A-11 · Which three games are the reference triangle?
**Why:** When two designs conflict, the triangle decides.
**Options:** The Binding of Isaac (structure), Mothergunship (gun assembly),
Doom Eternal (combat pressure). Alternates: Gunfire Reborn, Roboquest,
GunCrafter.
**Default:** Isaac / Mothergunship / Doom Eternal.
**If wrong:** Cheap until the combat prototype; after that, changing reference
means rebuilding the encounter design.

### A-12 · What is the original twist, in one clause?
**Why:** The thing you can say in a trailer that no competitor can.
**Options:** (a) The print bed is the build grid — footprint is cost.
(b) Filaments are trade-offs, not tiers. (c) Parts you find *are* the
blueprints.
**Default:** All three; (a) is the headline.
**If wrong:** This is the idea to protect above all others. If it stops being
true, the game has become Mothergunship with worse art.

### A-13 · What should losing feel like?
**Why:** Death is the most repeated moment in a roguelike; its tone sets the
game's.
**Options:** (a) Your gun jams, explodes, comedic. (b) You are dragged down,
bleak. (c) Instant, quiet, back to the bench.
**Default:** (a) — it re-uses the failure fiction you already have (printed
parts fail) and it is fast.
**If wrong:** Cheap to change; it is one animation and one sound.

### A-14 · Is there a narrative frame at all?
**Why:** Even three lines of framing tell the player why they are printing guns
in a dungeon, and it costs almost nothing.
**Options:** (a) None, pure arcade. (b) One paragraph of flavour text on the
title screen. (c) Environmental storytelling only (notes, corpses).
**Default:** (b) plus (c) — no cutscenes, no dialogue system.
**If wrong:** Adding a story later is additive and safe; removing one is not.

---

## Section B — Combat feel (20)

### B-01 · Base movement speed?
**Why:** Speed decides whether enemies can be dodged by strafing, which decides
whether the game is a shooter or an aim trainer.
**Options:** (a) 5.0 m/s walk, no sprint. (b) 4.0 walk + 7.0 sprint.
(c) 6.0 constant, Quake-ish.
**Default:** (a) — fast enough to dodge a 12 m/s projectile at range, no sprint
key to teach.
**If wrong:** Tunable in one `.tres`; this is a slider, not a decision.

### B-02 · Is there a dash?
**Why:** A dash is the cheapest way to make projectiles feel fair, and the
cheapest way to make rooms feel samey if every enemy needs it.
**Options:** (a) No dash; strafe speed only. (b) One dash on a 1.2 s cooldown.
(c) Dash + double jump.
**Default:** (b) — one dash with a clear cooldown ring in the HUD.
**If wrong:** Adding a dash late trivialises encounters tuned without it; do it
in the first week or not at all.

### B-03 · How much verticality?
**Why:** Jumping changes enemy AI, room layout and the value of every part.
**Options:** (a) Flat arenas, no jump. (b) Jump + step-up, no platforms.
(c) Full platforming with ledges.
**Default:** (b).
**If wrong:** (c) roughly doubles level-authoring cost per room.

### B-04 · Aim down sights, or always hip-fire?
**Why:** ADS is a state machine you have to build, animate and balance; hip-fire
only is a strong statement and it fits a gun you built yourself.
**Options:** (a) Hip-fire only, tighter spread when standing still.
(b) Optional ADS with a zoom per optic part. (c) Always ADS.
**Default:** (a) for v1; optics instead reduce spread and add a rangefinder
reticle.
**If wrong:** Adding ADS later means re-authoring every viewmodel; adding the
*stats* now and the animation later is cheap.

### B-05 · Player shots: hitscan or projectile?
**Why:** Hitscan feels crisp but makes range meaningless; projectiles make
distance a real stat and let you see your own bullets.
**Options:** (a) Hitscan. (b) Fast projectile (60–90 m/s) with tracers.
(c) Per-caliber: pistol hitscan, shotgun pellets projectile.
**Default:** (b).
**If wrong:** Mixing per caliber (c) is fine later; the underlying weapon
resource just needs a `projectile_scene` field, which it has.

### B-06 · How fast are enemy projectiles?
**Why:** This is the number that decides whether the game is dodgeable. You said
"at most arrows you might have to dodge".
**Options:** (a) 8–12 m/s, visible and slow. (b) 15–20 m/s, needs a dash.
(c) 25+ m/s, effectively hitscan with a warning.
**Default:** (a), with a 0.3 s telegraph before release.
**If wrong:** Speeding up projectiles later invalidates every encounter you
tuned; slowing them down is safe.

### B-07 · How do enemies telegraph?
**Why:** A player must be able to read a threat in under a third of a second or
the damage feels unfair.
**Options:** (a) Wind-up animation + emissive glow. (b) Audio cue only.
(c) Ground decal showing the arc.
**Default:** (a) + (b); (c) only for area attacks.
**If wrong:** Cheap per enemy; missing it entirely is the most common cause of
"this game is unfair" reviews.

### B-08 · Time to kill a basic enemy?
**Why:** Sets the whole damage scale and how many enemies a room can hold.
**Options:** (a) 0.4–0.8 s. (b) 1.5–2.5 s. (c) 3–5 s (looter-shooter style).
**Default:** (a) at the start of a run, (b) by the third floor.
**If wrong:** Retuning TTK means retuning every weapon stat and every spawn
count; decide early.

### B-09 · Player health model?
**Why:** Determines pacing of a run and whether mistakes are recoverable.
**Options:** (a) Hearts/HP with pickups only. (b) HP + regenerating shield.
(c) Full regen after each room.
**Default:** (a) — HP that does not come back on its own makes rooms feel like
commitments.
**If wrong:** (c) makes the game much easier and much flatter; going from (a) to
(c) later removes tension you tuned around.

### B-10 · What damage feedback do you show?
**Why:** Feedback is the difference between "I hit it" and "I think I hit it".
**Options:** (a) Hitmarker + enemy flash. (b) Floating damage numbers.
(c) Both, plus a hit sound per material.
**Default:** (b) off, (a) + material hit sounds on. Damage numbers become a
toggle in options.
**If wrong:** Free — it is a settings flag.

### B-11 · How much viewmodel sway and bob?
**Why:** Sway sells weight but it fights precision, and a gun you assembled
yourself has unpredictable mass.
**Options:** (a) Subtle bob, no sway. (b) Bob scaled by gun mass, light sway.
(c) Heavy sway, "realistic".
**Default:** (b), with a settings slider to zero.
**If wrong:** Free; it is a multiplier in one script.

### B-12 · Recoil: pattern or cone?
**Why:** Patterns reward mastery and need per-gun authoring; cones are random
and cheap.
**Options:** (a) Deterministic climb pattern per weapon class, recoverable by
pulling down. (b) Random cone growth. (c) Visual kick only, no aim penalty.
**Default:** (a) per part class, combined by mass.
**If wrong:** (c) is a safe fallback for a $5 game and costs nothing to switch
to later.

### B-13 · Crosshair behaviour?
**Why:** The crosshair is your only HUD element that must never lie.
**Options:** (a) Fixed crosshair, spread shown as an expanding ring.
(b) Four-line dynamic crosshair. (c) No crosshair, laser only.
**Default:** (b) with a ring for spread.
**If wrong:** Trivial to change.

### B-14 · How many enemies per room?
**Why:** Directly tied to frame budget and to whether the room reads as a fight
or a queue.
**Options:** (a) 3–6. (b) 8–14. (c) 20+ with waves.
**Default:** (a), scaling to (b) by the last floor; more than 14 in a 2 m-grid
room becomes a crowd, not a fight.
**If wrong:** Tunable per room template; the cost is in your frame budget, which
you should measure in week one.

### B-15 · Do rooms lock you in?
**Why:** Locking makes a fight a commitment; not locking lets players kite
everything into a corridor and trivialise the design.
**Options:** (a) Locked until cleared, doors visibly barred. (b) Always open,
enemies leash. (c) Locked only for boss and elite rooms.
**Default:** (a) for combat rooms, open for shop/treasure.
**If wrong:** (c) is a cheap middle ground if players complain.

### B-16 · Melee-to-ranged enemy ratio?
**Why:** You guessed "mostly melee". Melee enemies are cheaper to build (no
projectile, no telegraph arc) but need good pathing.
**Options:** (a) 70/30. (b) 50/50. (c) 30/70.
**Default:** (a) — melee creates the pressure that makes ranged enemies matter.
**If wrong:** Per-floor mix is a table entry, not code.

### B-17 · Is ammo a resource or a rhythm?
**Why:** You liked ammo-from-kills. The alternative is ammo as scarcity, which
turns the game into an inventory game.
**Options:** (a) Ammo from kills only, magazine-limited. (b) Ammo pickups in
rooms. (c) Infinite ammo, magazine + reload only.
**Default:** (a) — it forces aggression, which is the Doom Eternal lesson.
**If wrong:** (c) is a one-line change but removes the reason to keep shooting
instead of retreating.

### B-18 · How long is a reload, and does it matter?
**Why:** Reload is the beat where a fight breathes; too short and it is noise.
**Options:** (a) Class-based 1.3–2.2 s, interruptible by dash. (b) Flat 1.5 s.
(c) No reload.
**Default:** (a), with the feed part's cell count modifying it.
**If wrong:** Free.

### B-19 · What makes two guns feel different?
**Why:** With snap-together parts, the risk is that every build feels like the
same gun with different numbers.
**Options:** (a) Rate of fire + sound + camera kick. (b) Projectile behaviour.
(c) All of it, including a per-class fire animation.
**Default:** (c), with sound and kick as the priority — they are the cheapest
and the most felt.
**If wrong:** This is the load-bearing question of the whole game. Get it wrong
and the parts feel cosmetic.

### B-20 · Any slow-motion or bullet-time?
**Why:** It is a big feel change and a common crutch.
**Options:** (a) None. (b) Brief 0.3 s hit-stop on kills. (c) Player-activated
slow-mo with a meter.
**Default:** (a) for v1; (b) is acceptable polish if it never changes timing
logic.
**If wrong:** (c) invalidates every telegraph timing you built.

---

## Section C — Gun building and the grid (24)

### C-01 · Confirm the cell size?
**Why:** Cell size is the physical unit behind print cost, part art scale, gun
silhouette and how fiddly the workbench feels.
**Options:** (a) 5 cm. (b) 2.5 cm (finer, more parts, more clicking). (c) 10 cm
(chunkier, faster to build, less expressive).
**Default:** (a).
**If wrong:** Expensive: every part mesh, every footprint and the print cost
curve all assume it. Decide now.

### C-02 · Maximum build grid?
**Why:** Sets the ceiling on how silly a gun can get and how much screen the
workbench needs.
**Options:** (a) 14×6 cells (70 cm × 30 cm). (b) 20×8. (c) Unlimited with
scrolling.
**Default:** (a), with handguard parts able to extend it to 20×8.
**If wrong:** Cheap to widen; expensive to shrink once builds exist.

### C-03 · Do handguards really extend the grid?
**Why:** It is the direct answer to GunCrafter's biggest complaint ("you can't
make bigger guns") and it gives a class a reason to exist.
**Options:** (a) Yes, handguards add cells forward. (b) No, fixed grid.
(c) Extend in any direction, including up.
**Default:** (a) only — forward extension, so a gun always reads as a gun.
**If wrong:** Removing the ability later is fine; adding it after players learn
the fixed grid is a pleasant surprise.

### C-04 · Confirm: one barrel maximum?
**Why:** Multiple barrels is the single scope bomb in this design — it doubles
the firing logic, the art and the balancing.
**Options:** (a) One barrel, hard rule. (b) Two barrels allowed as a late
unlock. (c) Unlimited, Mothergunship-style.
**Default:** (a).
**If wrong:** (b) is a possible post-launch feature; (c) is a different game.

### C-05 · Is every part mirrored across the centreline?
**Why:** Symmetry makes a 2.5D profile read as a 3D gun for free, and halves
authoring. Asymmetry is where personality lives, though.
**Options:** (a) Everything mirrored. (b) Mirrored by default, with an
"asymmetric" flag per part. (c) Freeform placement.
**Default:** (b) — mirroring is the default, and a few odd parts (optics,
canted grips) opt out.
**If wrong:** The flag costs an afternoon; retrofitting freeform costs the whole
placement system.

### C-06 · Which part classes ship in v1?
**Why:** Each class is a rules branch and a set of art.
**Options:** (a) Receiver, barrel, fire control, feed, muzzle, stock, grip,
optic, handguard. (b) Add action/bolt. (c) Cut to receiver/barrel/feed/fire
control.
**Default:** (a) minus action for v1 — action is folded into fire control.
**If wrong:** Cutting a class is safe; adding one late needs rules and art.

### C-07 · What is the minimum legal gun?
**Why:** Defines the failure state of the workbench and the "you cannot fire
this" message.
**Options:** (a) Receiver + barrel + feed. (b) Receiver + barrel. (c) Receiver
only (it is a club).
**Default:** (a), with a clearly worded reason on the bench.
**If wrong:** Free.

### C-08 · Can the player build mid-run?
**Why:** Building between rooms is the pacing question: it either breaks the
flow or it *is* the flow.
**Options:** (a) Only at a bench found on some rooms. (b) Anytime, paused.
(c) Only between floors.
**Default:** (a) — benches in ~1 in 4 rooms, so seeing one is a small relief.
**If wrong:** (b) makes the game a menu game; (c) makes builds feel fixed.

### C-09 · Where does assembly happen visually?
**Why:** A full-screen workbench is cheaper and clearer; an in-world printer is
more atmospheric and much more work.
**Options:** (a) Full-screen 2.5D grid UI over a blurred scene. (b) In-world
printer you walk up to, gun floats above it. (c) Both.
**Default:** (a) for v1, with the in-world printer model as the trigger.
**If wrong:** (b) can come later; the underlying BuildDef does not care.

### C-10 · How many parts can the player carry?
**Why:** Carrying everything makes the bench a sandbox; carrying little makes
looting matter.
**Options:** (a) Unlimited blueprints, limited physical spares (~8). (b) 4 slots.
(c) Unlimited everything.
**Default:** (a).
**If wrong:** A cap is one integer; start unlimited and tighten if the bench
feels consequence-free.

### C-11 · How fast is a swap?
**Why:** Friction here decides whether players experiment or find one gun and
stop.
**Options:** (a) Instant on the bench. (b) 2 s print per part. (c) Real-time
printing while the game runs.
**Default:** (a) — experimentation is the fun; punish it and players stop.
**If wrong:** (b) is a good "hard mode" modifier later.

### C-12 · How do part stats combine?
**Why:** Flat addition is readable; multiplication creates breakpoints that are
either the fun or the exploit.
**Options:** (a) Flat add, then clamp. (b) Additive within a class,
multiplicative across. (c) Fully multiplicative.
**Default:** (a) with per-stat clamps (e.g. spread never below 0).
**If wrong:** (c) is where every "I made a gun that does 10,000 damage" bug
comes from; avoid it.

### C-13 · What is the damage scale?
**Why:** Small integers make parts feel meaningful; big numbers look like a
looter-shooter.
**Options:** (a) 1–100. (b) 1–1000. (c) 1–10.
**Default:** (a).
**If wrong:** Free before content exists.

### C-14 · Do parts need real art in v1?
**Why:** You cannot model 40 guns' worth of parts quickly, and blockout boxes
prove the grid just as well.
**Options:** (a) Box placeholders with class colours. (b) Simple extruded
profiles. (c) Finished low-poly parts from day one.
**Default:** (a) for the prototype, (b) for the vertical slice.
**If wrong:** (c) delays the only question that matters: is the grid fun.

### C-15 · Does gun mass affect handling?
**Why:** It is the natural consequence of "footprint = cost" and it stops the
biggest gun from always being best.
**Options:** (a) Mass slows turn speed and increases sway. (b) Mass only affects
recoil. (c) No effect.
**Default:** (a), lightly — 20% at most, or it feels like input lag.
**If wrong:** Free to tune; the field exists.

### C-16 · Connection rule: adjacency or explicit sockets?
**Why:** Sockets are precise and readable but explode in combinations; adjacency
is generous and can produce nonsense.
**Options:** (a) Orthogonal adjacency with connect-face flags (current
implementation). (b) Named sockets (`barrel_mount`). (c) Free placement with no
connection rule.
**Default:** (a).
**If wrong:** Sockets would be a rewrite of the validator and every part; do not
switch later without a strong reason.

### C-17 · Are connect faces directional or universal?
**Why:** Directional faces are what make a gun *look* assembled rather than
piled; universal faces make everything fit everything.
**Options:** (a) Directional: a barrel bonds only to the receiver's front.
(b) Universal: any edge touches any edge.
**Default:** (a) — it is what makes the silhouette make sense.
**If wrong:** Loosening directions later is easy and additive.

### C-18 · Can parts overlap visually?
**Why:** Overlap is the fastest way to make a build look broken, but strict
non-overlap blocks interesting shapes.
**Options:** (a) No overlap, ever. (b) Overlap allowed for "decorative" parts
(optics, lasers).
**Default:** (a) for solid parts, (b) for optics only.
**If wrong:** Free.

### C-19 · Do guns get names?
**Why:** A generated name is a story generator and costs a table of adjectives.
**Options:** (a) Auto-named from parts ("Short 9mm Auto, PLA"). (b) Player names
it. (c) Unnamed.
**Default:** (a), editable by the player.
**If wrong:** Free.

### C-20 · Can builds be saved as presets?
**Why:** Presets are the difference between "I made a gun" and "I have a
loadout". They also make your `BuildDef` do double duty.
**Options:** (a) 3 preset slots. (b) Unlimited saved builds, listed. (c) One
current build only.
**Default:** (a) for v1; unlimited is a database, not a feature.
**If wrong:** Cheap either way; the format is already a serialisable list.

### C-21 · What is the starting loadout?
**Why:** The first bench decision is the player's first real choice.
**Options:** (a) One basic receiver + short barrel + mag, no fire control.
(b) A complete weak pistol. (c) Nothing; scavenge.
**Default:** (a) — the missing fire control teaches the system in one step.
**If wrong:** Cheap.

### C-22 · Are there better versions of the same part?
**Why:** Tiers give progression; they also make earlier finds junk, which is
GunCrafter's flaw.
**Options:** (a) No tiers — every part is a sidegrade. (b) Two tiers per class.
(c) Full rarity ladder.
**Default:** (a), with filaments as the progression axis.
**If wrong:** Adding a tier later is additive, but removing one invalidates
saved builds.

### C-23 · What stops a one-cell gun being optimal?
**Why:** Players will find the exploit; you may as well decide the answer.
**Options:** (a) Damage scales with barrel cells and caliber. (b) Heat and
recoil punish tiny receivers. (c) Nothing — tiny guns are a valid strategy with
a real cost (range, capacity).
**Default:** (c) plus (a) — tiny guns are a legitimate style, but they are bad
at range.
**If wrong:** If tiny guns dominate, every big gun in the game is dead content.

### C-24 · When does the player get their first new part?
**Why:** The first unlock is the moment the game either clicks or does not.
**Options:** (a) First room, guaranteed drop. (b) After the first boss.
(c) Random, 50% in the first three rooms.
**Default:** (a) — a guaranteed, *visible* drop on the first corpse.
**If wrong:** Cheap.

---

## Section D — Printing, filament and the economy of making (20)

### D-01 · What is print cost measured in?
**Why:** It is either one number the player manages or two, and two is a
bookkeeping game.
**Options:** (a) Filament units, one per cell. (b) Grams, tied to cell count and
density. (c) Money only.
**Default:** (a) — "this part costs 6 filament" is a decision; "this part costs
14.2 g" is a spreadsheet.
**If wrong:** Free before content exists; the cost fields are per filament.

### D-02 · Where can the player print?
**Why:** A portable printer makes the run a rolling workshop; a fixed bench makes
it a route-planning game.
**Options:** (a) Fixed benches in some rooms. (b) One bench per floor, at the
start. (c) Portable printer with a battery.
**Default:** (a).
**If wrong:** (c) is a strong later modifier.

### D-03 · Is print time real seconds or abstract?
**Why:** Real time creates a risk/reward choice (print while enemies approach);
abstract time just costs a click.
**Options:** (a) Abstract, instant on the bench. (b) Real seconds with the game
running. (c) Real seconds with the game paused.
**Default:** (a) for v1, (b) as a later mode.
**If wrong:** (b) changes the encounter design around benches; decide before you
author rooms.

### D-04 · Can prints fail?
**Why:** Failure is where the "it is a printer, not magic" fiction pays off, and
where a real risk mechanic lives.
**Options:** (a) Never. (b) Chance based on filament and part complexity, refunds
half. (c) Failure spawns a hostile blob.
**Default:** (b) — cheap, legible, and it makes cheap filament feel cheap.
**If wrong:** Turning failure off later is one float; turning it on later annoys
players who learned the economy without it.

### D-05 · How is filament found?
**Why:** Filament is your ammo-equivalent for the crafting layer; its scarcity
sets the pace of the whole loop.
**Options:** (a) Spools in rooms, plus drops from enemies. (b) Only in rooms.
(c) Purchased only.
**Default:** (a), with spools being the main source.
**If wrong:** Tunable via loot tables.

### D-06 · Confirm: filaments are trade-offs, not tiers?
**Why:** This is one of your three original ideas. A tier ladder would make two
thirds of the filaments dead content.
**Options:** (a) Three axes, no filament best at all three. (b) Tiers with
strictly better materials later. (c) Single-stat filaments (strong / fast /
cheap).
**Default:** (a).
**If wrong:** Changing to (b) invalidates the "express yourself" pitch and makes
the economy a shopping list.

### D-07 · Can a destroyed part be reprinted?
**Why:** If parts are destroyed permanently, the bench becomes a punishment; if
not, destruction is only a cost.
**Options:** (a) Parts are never destroyed, only removed. (b) Destroyed with a
reprint cost. (c) Destroyed permanently.
**Default:** (a) — losing a gun you built is the fastest way to make a player
quit.
**If wrong:** (b) is a difficulty modifier, not a core rule.

### D-08 · How are blueprints discovered?
**Why:** You said finding a part grants its blueprint. That is clear, cheap and
it makes physical loot meaningful.
**Options:** (a) Picking up a part unlocks printing it. (b) Separate blueprint
pickups. (c) Bench research using scrap.
**Default:** (a).
**If wrong:** (b) doubles the loot types for little gain.

### D-09 · Do blueprints persist across runs?
**Why:** This is your meta-progression decision in disguise.
**Options:** (a) Yes, permanently. (b) No, per-run only. (c) Blueprints persist
but cost filament each run.
**Default:** (a) — for a 1–2 hour game, a persistent library gives the second
run a reason to exist.
**If wrong:** (b) makes the game harsher and more arcade; it is a design stance,
not a bug.

### D-10 · Can parts be recycled?
**Why:** A recycle verb turns junk into a resource and fixes the "my inventory is
full of things I do not want" problem.
**Options:** (a) Yes, at the bench, half value. (b) No. (c) Yes, full value.
**Default:** (a).
**If wrong:** Free.

### D-11 · How many currencies?
**Why:** One currency is a decision; two is a spreadsheet; three is a mobile game.
**Options:** (a) One (filament). (b) Filament + coins for the shop. (c) Three.
**Default:** (a) plus coins only for the shop, kept deliberately separate.
**If wrong:** Merging currencies later is a save-migration problem, not a design
problem.

### D-12 · What does the shop sell?
**Why:** The shop is a pacing valve; what it sells tells the player what the game
thinks is scarce.
**Options:** (a) Filament, one random part, one heal. (b) Only filament.
(c) Anything, at a markup.
**Default:** (a) — three items, always the same shape, randomised contents.
**If wrong:** Free.

### D-13 · What share of a run is spent at the bench?
**Why:** It is the honest measure of whether this is a building game with
shooting or a shooter with building.
**Options:** (a) 15%. (b) 30%. (c) 50%.
**Default:** (a) at first, drifting to (b) as the library grows.
**If wrong:** If it drifts past 40%, the shooting has to get simpler to
compensate.

### D-14 · Starting filament?
**Why:** It sets whether the first bench is a choice or a formality.
**Options:** (a) Enough for one small part. (b) Enough for a full gun. (c) Zero.
**Default:** (a).
**If wrong:** One integer.

### D-15 · Is there an inventory cap?
**Why:** Caps create the "what do I leave behind" moment that makes loot feel
like loot.
**Options:** (a) Cap on spools, unlimited parts. (b) Cap on both. (c) No caps.
**Default:** (a).
**If wrong:** Free.

### D-16 · Is there a meta-currency?
**Why:** Meta-currency is how roguelikes buy a difficulty curve without content.
It is also how they become grind.
**Options:** (a) None; blueprints are the meta. (b) Scrap that unlocks
conveniences. (c) Full meta-upgrade tree.
**Default:** (a) for v1.
**If wrong:** Adding (b) later is additive and safe.

### D-17 · Are part drops random or curated?
**Why:** Random drops create stories; curated drops create pacing. Pure random
can starve a run of the one class it needs.
**Options:** (a) Weighted random with a guarantee of at least one new part per
floor. (b) Pure random. (c) Fully curated per floor.
**Default:** (a).
**If wrong:** The guarantee is one line in the loot table; keep it.

### D-18 · Do parts have durability?
**Why:** Durability adds a maintenance loop, which is either tension or chores.
**Options:** (a) None. (b) Durability per part, repaired with filament. (c) Heat
damage only on overheated parts.
**Default:** (a) for v1; (c) as a possible modifier.
**If wrong:** (b) turns the bench into a chore screen; avoid unless the fiction
really needs it.

### D-19 · Is heat a mechanic?
**Why:** Heat is the natural counterweight to rate of fire and it gives the
filament heat axis something to do.
**Options:** (a) Yes: sustained fire builds heat, high heat risks a jam or a
warped part. (b) Cosmetic only (barrel glows). (c) No heat at all.
**Default:** (a), gentle — a jam, not an explosion.
**If wrong:** If heat is off, the heat axis on filaments becomes dead stat; you
would need to replace it.

### D-20 · What is the greedy decision each floor?
**Why:** Every good roguelike floor asks one question with a cost.
**Options:** (a) "Spend filament on a better gun, or save it for the shop?"
(b) "Take the risky secret room or the safe route?" (c) "Print now or print with
better filament later?"
**Default:** (a) and (b), with (c) emerging naturally from D-03 if you pick real
print time.
**If wrong:** A floor without a decision is a corridor; this is the cheapest
place to add depth.

---

## Section E — Progression, runs and meta (18)

### E-01 · How long is one run, from spawn to boss?
**Why:** The number every other pacing decision is measured against.
**Options:** (a) 15–20 min. (b) 30–40 min. (c) 60+ min.
**Default:** (b) for a win, with deaths usually inside 8 minutes.
**If wrong:** Very expensive late; content volume scales with it linearly.

### E-02 · Confirm floors and zones?
**Why:** You said 5–6 levels, boss, next zone. That is Isaac's shape and it fits
3 zones × 2 floors.
**Options:** (a) 6 floors / 3 zones (2 each). (b) 5 floors / 1 zone.
(c) 6 floors / 6 zones.
**Default:** (a) — a zone change every two floors is enough visual novelty for a
$5 game.
**If wrong:** (c) triples the art budget; (b) makes the run feel long.

### E-03 · What persists between runs?
**Why:** The line between roguelite and roguelike, and the main reason players
come back.
**Options:** (a) Blueprints only. (b) Blueprints + a small stat bonus per run.
(c) Nothing.
**Default:** (a).
**If wrong:** (c) is the purist choice and is legitimate; it needs tighter
balance, not more content.

### E-04 · What do unlocks give?
**Why:** Unlocks are either *variety* (new toys) or *power* (bigger numbers).
Variety keeps the game interesting; power makes it easier.
**Options:** (a) Variety only. (b) Variety + convenience (more starting
filament). (c) Power.
**Default:** (a) with a little (b).
**If wrong:** (c) is the classic mobile trap; the game balances itself into
triviality.

### E-05 · How does difficulty ramp?
**Why:** Enemy HP, count, and telegraph speed are three different difficulty
curves and they feel different.
**Options:** (a) More enemies + new types; HP mostly flat. (b) HP scaling.
(c) Faster, more aggressive enemies.
**Default:** (a) plus (c) — HP bloat is the least interesting ramp.
**If wrong:** Cheap, it is a table.

### E-06 · What does death cost?
**Why:** The cost of dying is the cost of each mistake; too high and players
stop experimenting.
**Options:** (a) The run, nothing else. (b) Run + some filament. (c) Run +
progress toward unlock.
**Default:** (a) — blueprints already found are kept.
**If wrong:** (b) makes the early game punishing for new players; be careful.

### E-07 · Any continues?
**Why:** A continue is a difficulty setting wearing a trench coat.
**Options:** (a) None. (b) One per run, costs all filament. (c) Unlimited on
easy mode only.
**Default:** (a) for v1; (b) as an unlock.
**If wrong:** Free to add.

### E-08 · What is each boss *about*?
**Why:** A boss teaches the zone's lesson one last time. If it does not, it is a
health bar.
**Options:** (a) Stone: slow, telegraphed, teaches dodging. Crypt: crowds,
teaches target priority. Forge: heat, teaches the gun's limits. (b) Three
phases of the same fight. (c) One boss, three variants.
**Default:** (a).
**If wrong:** Boss design is where the last 20% of the schedule goes; a simple,
readable boss beats a clever one that ships late.

### E-09 · Are there mid-run upgrades beyond parts?
**Why:** Relics give the run a second progression axis; they also add a system.
**Options:** (a) None; parts are the only axis. (b) A few passive relics
(3–5 per run). (c) Full relic pool.
**Default:** (a) for v1, (b) as the first post-launch addition.
**If wrong:** (b) is the single highest-value addition to a game like this; if
the prototype feels flat, this is where to look.

### E-10 · If relics exist, what kind?
**Why:** Stat sticks are forgettable; rule-breakers are memorable.
**Options:** (a) "+10% damage". (b) "Your bullets pierce one enemy". (c) "Guns
fire twice but jam 5% of the time".
**Default:** (b) and (c) only; no plain stat sticks.
**If wrong:** Not applicable if E-09 is (a).

### E-11 · Any cursed or trade-off items?
**Why:** Trade-offs are your design language already (filaments); a cursed item
is the same idea at a larger scale.
**Options:** (a) None. (b) A handful, clearly labelled. (c) Every item has a
downside.
**Default:** (b).
**If wrong:** Free.

### E-12 · How many real decisions per floor?
**Why:** This is the actual measure of depth; a floor that only asks "which door"
is filler.
**Options:** (a) 2–3. (b) 5–6. (c) One per room.
**Default:** (a): a part choice, a filament spend, and a route risk.
**If wrong:** Cheap to add; the danger is adding decisions that are not
interesting ("open chest?" is not a decision).

### E-13 · Are secrets worth the detour?
**Why:** Secrets teach players to explore, which is the cheapest content
extension you have.
**Options:** (a) A secret room with a part and filament. (b) Cosmetic only.
(c) A shortcut.
**Default:** (a).
**If wrong:** Free.

### E-14 · What is the win condition?
**Why:** A run needs an end that the player can recognise.
**Options:** (a) Kill the third boss. (b) Reach the bottom and extract. (c) No
win; endless.
**Default:** (a), with a short ending card.
**If wrong:** (b) is a different, also good game; pick one.

### E-15 · What happens after the first win?
**Why:** Determines whether the game has a second act or 90 minutes of content.
**Options:** (a) Nothing; the game is done. (b) An ascension modifier per win.
(c) A harder "true" final floor.
**Default:** (b) — one integer of difficulty per win, cheap and endless.
**If wrong:** Free.

### E-16 · Can a run be saved and resumed?
**Why:** Players have lives; a 30-minute run with no save loses customers.
**Options:** (a) Save on quit, resume mid-run. (b) Save between floors only.
(c) No saving.
**Default:** (b) — cheap, and it avoids mid-room state bugs.
**If wrong:** (c) is the risky one; it will show up in reviews.

### E-17 · Are seeds shareable?
**Why:** A visible seed costs one line and creates community content.
**Options:** (a) Seed shown, enterable. (b) Hidden seed only. (c) No seeds.
**Default:** (a) — the generator is already deterministic.
**If wrong:** Free.

### E-18 · How is the player taught?
**Why:** Tutorials cost time and insult players; no tutorial costs comprehension.
**Options:** (a) Taught by the first room's layout. (b) Popup prompts.
(c) A tutorial floor.
**Default:** (a), with a single prompt the first time the bench opens.
**If wrong:** (c) costs a day and is skippable; keep it in reserve.

---

## Section F — Level and dungeon generation (18)

### F-01 · Confirm the floor graph shape?
**Why:** The 9×8 grid with a centre start is what produces Isaac's silhouette and
its "I can see the whole map" clarity.
**Options:** (a) 9×8 grid, centre start. (b) Larger grid, 13×13. (c) Free-form
corridors.
**Default:** (a) — already implemented and verified over 200 seeds.
**If wrong:** Cheap now, structural later; the generator's output feeds room
selection, doors and the minimap.

### F-02 · Room count curve?
**Why:** Room count is the run's length in the most literal sense.
**Options:** (a) `5 + rand(0,1) + round(depth × 2.6)`, cap 20. (b) Flat 12 per
floor. (c) 8 at floor 1, 30 at floor 6.
**Default:** (a) — matches the current implementation.
**If wrong:** A constant, in one function.

### F-03 · Special-room ordering?
**Why:** Isaac puts boss farthest, then super secret, then shop. The order decides
how a floor reads.
**Options:** (a) Boss / super secret / shop / treasure by distance from start.
(b) Random among dead ends. (c) Boss always farthest, rest random.
**Default:** (a).
**If wrong:** Free, it is a sort.

### F-04 · How many authored room templates per zone?
**Why:** This is the real content cost of a roguelike and it is usually
underestimated by 3×.
**Options:** (a) 8 per zone (24 total). (b) 4 per zone (12 total). (c) 16 per
zone.
**Default:** (a) for launch, 3 per zone for the prototype.
**If wrong:** (c) is where the schedule dies; (b) is honest for a $5 game.

### F-05 · Room sizes?
**Why:** Your kit is measured at 2 m cells; room size decides how much walking is
in a fight.
**Options:** (a) 8×6 cells (16 × 12 m) standard, 12×8 for bosses. (b) All rooms
the same size. (c) Highly variable.
**Default:** (a).
**If wrong:** Cheap per room, but every template is authored to a size.

### F-06 · How do rooms connect physically?
**Why:** This is the biggest engineering question in level building.
**Options:** (a) GridMap walls with doorway openings, all rooms in one streamed
scene. (b) Each room is its own scene, loaded on entry (Isaac-style). (c) One
big hand-built level per zone.
**Default:** (b) for v1 — it matches the room-graph generator, keeps memory low
and makes lock-in trivial. (a) if you want seamless walking between rooms.
**If wrong:** Switching is a rewrite of how doors and the player's position work.
Decide before authoring rooms.

### F-07 · Do doors lock behind you?
**Why:** Lock-in defines the fight as a commitment. See B-15.
**Options:** (a) Yes for combat rooms. (b) Never. (c) Only boss rooms.
**Default:** (a).
**If wrong:** Free.

### F-08 · Verticality inside rooms?
**Why:** Stairs and pits change how melee enemies reach you.
**Options:** (a) Flat with prop cover. (b) Occasional pits and one step up.
(c) Multi-level arenas.
**Default:** (b) for one or two templates per zone; (a) otherwise.
**If wrong:** (c) needs navmesh work per template.

### F-09 · How different do zones look?
**Why:** Zone identity is what makes six floors feel like three places instead of
one corridor.
**Options:** (a) Palette + one new prop family + one lighting change per zone.
(b) Fully new kits per zone. (c) Same kit, different tints.
**Default:** (a) — reusing your dungeon kit with a palette shift is the honest
$5 answer.
**If wrong:** (b) triples art cost; (c) reads as lazy.

### F-10 · How dark is it?
**Why:** Lighting sets tension and the frame cost.
**Options:** (a) Dark skybox, torch-lit rooms, no ambient. (b) Even ambient
light. (c) Pitch black with a flashlight.
**Default:** (a) for the prototype, per your note.
**If wrong:** Free; it is one environment resource.

### F-11 · Prop density?
**Why:** Props sell scale and give cover; too many hide enemies.
**Options:** (a) 5–10 per room, clustered. (b) Almost none. (c) Dense clutter.
**Default:** (a).
**If wrong:** Free.

### F-12 · Environmental hazards?
**Why:** Hazards are cheap variety and they use the traps already in your kit.
**Options:** (a) Spike traps and fire, telegraphed. (b) None. (c) Pits and
crushing ceilings.
**Default:** (a) — the kit already has spikes and a fire prop.
**If wrong:** Free.

### F-13 · Is the environment destructible?
**Why:** Destruction is fun and it fights the room-graph design (holes in walls
break connectivity).
**Options:** (a) Props only. (b) Nothing. (c) Walls too.
**Default:** (a).
**If wrong:** (c) breaks the room model and pathing; do not.

### F-14 · Is backtracking allowed?
**Why:** Backtracking to a bench is either convenience or tedium depending on
map size.
**Options:** (a) Yes, freely. (b) One-way doors after clearing. (c) No
backtracking.
**Default:** (a) — the map is small and readable.
**If wrong:** Free.

### F-15 · What does the map show?
**Why:** In an Isaac-shaped game the map is a primary UI element, and hiding room
types is a design choice.
**Options:** (a) Full floor plan, undiscovered rooms greyed but placed. (b) Only
visited rooms. (c) No map.
**Default:** (a) — seeing the whole shape is most of the strategy.
**If wrong:** Free.

### F-16 · Does each zone have a gimmick?
**Why:** A gimmick per zone gives each its own verb without new systems.
**Options:** (a) Stone: none (baseline). Crypt: water slows movement. Forge:
heat vents damage. (b) No gimmicks. (c) A gimmick per floor.
**Default:** (a).
**If wrong:** Free to drop; each gimmick is a small physics/trigger job.

### F-17 · How is the secret room entered?
**Why:** The rule decides whether secrets are a skill or a lottery.
**Options:** (a) A wall that looks slightly different, shoot or interact to
open. (b) Random chance on any wall. (c) Revealed by a pickup.
**Default:** (a).
**If wrong:** Free.

### F-18 · What does the generator guarantee?
**Why:** Guarantees are what stop a seed from being unwinnable or boring.
**Options:** (a) Connectivity, a boss, at least one bench per floor, at least one
new-part drop. (b) Only connectivity. (c) Nothing beyond a boss.
**Default:** (a) — all four are cheap checks in the generator.
**If wrong:** Missing guarantees show up as "bad seed" reviews rather than bugs.

---

## Section G — Enemies and encounters (16)

### G-01 · How many enemy types per zone?
**Why:** Enemy variety is the most expensive content per minute of play; it is also
what stops rooms feeling identical.
**Options:** (a) 3 per zone (9 total), one shared across zones. (b) 2 per zone
(6 total). (c) 5 per zone (15 total).
**Default:** (b) for the prototype, (a) for launch.
**If wrong:** (c) is where the character art budget goes; each enemy needs model,
animations, telegraphs, sounds and AI tuning.

### G-02 · Confirm the melee/ranged split?
**Why:** Melee needs pathing and telegraphs; ranged needs projectile tuning and
line-of-sight. Both need cover.
**Options:** (a) 70/30 melee. (b) 50/50. (c) 30/70.
**Default:** (a), per your instinct.
**If wrong:** A table entry per floor.

### G-03 · Do enemies have explicit roles?
**Why:** Roles are how a designer builds a room instead of placing whatever is
available. The Doom Eternal vocabulary (Emphasizer / Enforcer / Smasher /
Challenger) is the clearest model.
**Options:** (a) Four roles, every enemy tagged with one. (b) No roles, just
stats. (c) Roles emerge from behaviour without a data field.
**Default:** (a) — the tag costs nothing and pays for itself in room design.
**If wrong:** Free.

### G-04 · How does aggro work?
**Why:** Leashing prevents the player kiting the whole floor into a doorway;
it also can feel artificial.
**Options:** (a) Room-scoped: enemies activate on door lock and stay in the room.
(b) Floor-wide chasing. (c) Leash back to spawn after N metres.
**Default:** (a) — it matches locked rooms and keeps fights legible.
**If wrong:** Free, it is a flag per enemy.

### G-05 · How do enemies navigate?
**Why:** Navigation quality is invisible when good and catastrophic when bad.
**Options:** (a) `NavigationAgent3D` + baked per-room navmesh. (b) Grid A* on 2 m
cells. (c) Direct steering, no pathing.
**Default:** (a).
**If wrong:** (c) works only for flying or arena enemies; melee will pile on
walls.

### G-06 · Flying enemies?
**Why:** Flying enemies break cover and force the player to look up, which is
cheap drama.
**Options:** (a) One flying type per zone. (b) None. (c) Several.
**Default:** (a) in the crypt zone only.
**If wrong:** Free.

### G-07 · Enemy health scaling?
**Why:** HP bloat is the laziest difficulty curve and the most obvious to players.
**Options:** (a) Flat HP, more enemies and faster telegraphs. (b) +15% HP per
floor. (c) Scaling with player damage.
**Default:** (a).
**If wrong:** Cheap, but it changes how the last floors feel.

### G-08 · Elite variants?
**Why:** Elites are the cheapest way to double the roster without new art.
**Options:** (a) One elite modifier per zone (bigger, one extra attack, more
loot). (b) None. (c) A full modifier pool.
**Default:** (a).
**If wrong:** Free.

### G-09 · How long is a telegraph?
**Why:** This single number decides whether the game is fair.
**Options:** (a) 0.3–0.5 s. (b) 0.15 s. (c) 1 s.
**Default:** (a).
**If wrong:** Below 0.25 s players will call it unfair; above 0.7 s it becomes
trivial.

### G-10 · Pre-placed enemies or waves?
**Why:** Waves let you control pacing and drama; pre-placed rewards scouting.
**Options:** (a) Pre-placed, one wave per room. (b) Two waves in big rooms.
(c) Endless spawning until a core is destroyed.
**Default:** (a), (b) only for boss arenas.
**If wrong:** Free.

### G-11 · Do enemies react to gore?
**Why:** Reaction is where the comedy lives: an enemy slipping on a corpse
sells the whole tone.
**Options:** (a) Minimal — flinch and blood. (b) Some react to nearby deaths
(stagger, flee). (c) Full systemic gore reactions.
**Default:** (a) for v1, (b) if time allows.
**If wrong:** Free to skip; it is polish, not structure.

### G-12 · How many bosses?
**Why:** Bosses are the most expensive single encounters in the game.
**Options:** (a) One per zone (3). (b) One final boss. (c) One per floor (6).
**Default:** (a).
**If wrong:** (c) will not fit in a $5 schedule with 3 zones of rooms.

### G-13 · Boss structure?
**Why:** Phases let one boss feel like three fights; they also triple the tuning.
**Options:** (a) Two phases, new attack in phase two. (b) One phase.
(c) Three phases.
**Default:** (a).
**If wrong:** Free.

### G-14 · Can enemies hurt each other?
**Why:** Friendly fire is a free emergent strategy and a comedy engine.
**Options:** (a) Yes, projectiles damage enemies. (b) No. (c) Only explosions.
**Default:** (a) — it rewards positioning and it is one collision layer.
**If wrong:** Free.

### G-15 · Is there knockback and crowd control?
**Why:** Knockback is the physical feedback that makes a shotgun feel like a
shotgun.
**Options:** (a) Knockback scales with damage and gun mass. (b) Visual only.
(c) No knockback.
**Default:** (a), with a heavy-enemy resistance flag.
**If wrong:** Free.

### G-16 · Do enemies have audio tells?
**Why:** Sound is the only channel that works when an enemy is behind you, which
is most of the time in a 360° game.
**Options:** (a) A distinct spawn, attack and death sound per type. (b) Shared
sounds. (c) None.
**Default:** (a).
**If wrong:** Cheap to add and the single most felt omission if skipped.

---

## Section H — Gore, tone and audio (16)

### H-01 · Confirm the gib model?
**Why:** You said "gib like GMod, break into a few bits, squirt blood, pools".
That is a specific, cheap, funny target.
**Options:** (a) 4–6 rigid body chunks per enemy, blood particles, decal pool.
(b) Full dismemberment per limb. (c) Single ragdoll, no chunks.
**Default:** (a) — it matches your description and it is a weekend, not a month.
**If wrong:** (b) needs per-limb meshes and rig work for every enemy.

### H-02 · Do blood decals persist?
**Why:** Pools that stay are comedy and memory; they also cost draw calls if
unbounded.
**Options:** (a) Capped pool of ~64 decals per room, oldest fades. (b) Unlimited.
(c) Fade in 20 s.
**Default:** (a).
**If wrong:** (b) will surface as a frame-time cliff in a long fight.

### H-03 · Blood on the camera?
**Why:** It is an effective hit signal and it can make the screen unreadable.
**Options:** (a) Brief droplets on hits, cleared on dash. (b) Persistent until
damaged again. (c) None.
**Default:** (a) with a toggle.
**If wrong:** Free.

### H-04 · Ragdoll or scripted deaths?
**Why:** Ragdolls are funny and unstable; scripted deaths are readable and dead.
**Options:** (a) Ragdoll on death, gibs on overkill. (b) Always gibs. (c) Scripted
falls.
**Default:** (a) — overkill causing gibs is a great reward for a big gun.
**If wrong:** Free per enemy.

### H-05 · Is there dismemberment while alive?
**Why:** Shooting an arm off is a memorable moment; it also needs per-limb hit
zones.
**Options:** (a) Only on death. (b) Limbs can be shot off, enemy keeps fighting.
(c) No limb damage.
**Default:** (a) for v1.
**If wrong:** (b) is a strong feature but per-limb hitboxes are a real cost per
enemy.

### H-06 · Where is the joke?
**Why:** "Dumb fun" needs a specific comedy target or it reads as generic violence.
**Options:** (a) The printer: your gun is a plastic toy and everyone treats it
seriously. (b) The enemies: they are absurd. (c) The player: everything explodes.
**Default:** (a) — it is native to your premise and needs no new assets.
**If wrong:** Free to shift; comedy is mostly timing and sound.

### H-07 · Confirm the three-layer weapon audio model?
**Why:** Mechanism (30–120 ms transient), body (50–200 ms), tail (0.3–2 s
reverb). It is what separates a good gun sound from a click.
**Options:** (a) Three layers, mixed by caliber and part class. (b) One sample per
weapon class. (c) Procedural synthesis.
**Default:** (a).
**If wrong:** (b) is faster but every gun sounds the same, which kills B-19.

### H-08 · Music?
**Why:** Music is a mood decision and a licensing decision.
**Options:** (a) One ambient loop per zone, intensity layer on combat.
(b) No music. (c) Full dynamic score.
**Default:** (a) — CC0 sources exist and two layers is cheap.
**If wrong:** (c) is a composer, which is a budget line you may not have.

### H-09 · Any voice?
**Why:** Voice is expensive, hard to localise and easy to make cringe.
**Options:** (a) Grunts and printer noises only. (b) A narrator. (c) Full VO.
**Default:** (a).
**If wrong:** (c) is out of scope for $5; (b) is a writing commitment.

### H-10 · What does the UI sound like?
**Why:** The bench is where players spend quiet time; its sounds are the game's
voice.
**Options:** (a) Mechanical: servos, clicks, a satisfying chime on a valid build.
(b) Clean digital. (c) Silent.
**Default:** (a).
**If wrong:** Free.

### H-11 · How is the gore described on the store page?
**Why:** Age ratings and content warnings are a shipping requirement, not a
detail.
**Options:** (a) Explicit tags: frequent violence, blood and gore. (b) Vague
"cartoon violence". (c) No mention.
**Default:** (a) — mislabelling costs you the store page.
**If wrong:** Changing tags after review is a delay.

### H-12 · Is there a gore toggle?
**Why:** Some players want the game without the mess; a toggle is cheap and it
widens the audience.
**Options:** (a) Yes: disables decals and gibs, keeps hit flashes. (b) No.
**Default:** (a).
**If wrong:** Free.

### H-13 · How many hit sounds per material?
**Why:** Material-specific impacts are the cheapest way to make the world feel
solid.
**Options:** (a) Four families (flesh, bone, metal, stone), 3 variants each.
(b) One hit sound. (c) Per-enemy sounds.
**Default:** (a).
**If wrong:** Free.

### H-14 · Is silence used deliberately?
**Why:** A beat of silence before a boss is worth more than any sting.
**Options:** (a) Yes: music drops on boss reveal, ambient stops in secret rooms.
(b) No, always something playing.
**Default:** (a).
**If wrong:** Free.

### H-15 · Does the printer have presence in the world?
**Why:** A humming bench is the audio identity of the whole premise.
**Options:** (a) Yes: idle hum, print whir, completion chime, audible from the
next room. (b) Silent object. (c) Only on use.
**Default:** (a) — it also doubles as a navigational cue.
**If wrong:** Free.

### H-16 · How do you tell two guns apart by ear alone?
**Why:** In a fast game players identify threats and their own power by sound.
**Options:** (a) Caliber sets pitch, part class sets rhythm, filament adds
character. (b) Fire rate only. (c) Nothing; sounds are shared.
**Default:** (a).
**If wrong:** Cosmetic, but it is the difference between "my gun" and "a gun".

---

## Section I — Art, camera, UI and accessibility (18)

### I-01 · Confirm first person?
**Why:** Viewmodel work, gun readability and comfort all follow from it.
**Options:** (a) First person. (b) Third person over-shoulder. (c) Toggleable.
**Default:** (a).
**If wrong:** (b) requires a full character rig and animation set; far more
expensive, and it weakens the "look at my gun" premise.

### I-02 · Field of view?
**Why:** FOV controls comfort and how much of a gun can be on screen.
**Options:** (a) 90° default, slider 70–110. (b) 75°. (c) 110°.
**Default:** (a).
**If wrong:** Free; it is a slider.

### I-03 · How is the viewmodel rendered?
**Why:** Guns clipping into walls is the classic first-person bug; the fix costs a
second camera or a material trick.
**Options:** (a) Separate camera via `SubViewport`. (b) `z_clip_scale` +
`fov_override` on the viewmodel materials (Forward+). (c) Nothing, accept
clipping.
**Default:** (b) — no extra viewport, no render target cost.
**If wrong:** (a) costs a full extra scene render; (c) is visible in every
screenshot.

### I-04 · Art style?
**Why:** Style is a budget decision disguised as taste.
**Options:** (a) Low-poly, flat-shaded, bright palette (your CC0 kits).
(b) Realistic PBR. (c) Pixel/voxel.
**Default:** (a) — the dungeon kit, Quaternius guns and the bestiary all match.
**If wrong:** (b) is not achievable solo in this scope.

### I-05 · How is a part's class communicated visually?
**Why:** Players need to read a gun's function at a glance, especially at a bench
with 20 parts.
**Options:** (a) Silhouette + a small class-colour trim. (b) Full colour coding.
(c) Text labels only.
**Default:** (a).
**If wrong:** Free.

### I-06 · Palette per zone?
**Why:** A palette shift is the cheapest way to make a reused kit feel like a new
place.
**Options:** (a) Stone: grey/amber. Crypt: teal/green. Forge: orange/black.
(b) One palette throughout. (c) Per-room palettes.
**Default:** (a).
**If wrong:** Free.

### I-07 · Lighting approach?
**Why:** Lighting is where the frame budget goes in indoor 3D.
**Options:** (a) Baked-ish: few real-time lights, emissive props, dark ambient.
(b) Full real-time GI. (c) Unlit.
**Default:** (a).
**If wrong:** (b) will not hold 60 fps on modest hardware with gibs and decals.

### I-08 · Post-processing?
**Why:** Grain and vignette sell mood; chromatic aberration sells headaches.
**Options:** (a) Slight vignette + grain, toggleable. (b) None. (c) Heavy
chromatic aberration and bloom.
**Default:** (a).
**If wrong:** Free.

### I-09 · What is the bench UI's fiction?
**Why:** The bench is the screen players stare at longest; its style is the game's
identity.
**Options:** (a) A printer console: grid, ghost previews, red invalid cells.
(b) A clean inventory grid. (c) Diegetic 3D hologram.
**Default:** (a).
**If wrong:** Free to restyle; the data model is unchanged.

### I-10 · What is on the HUD?
**Why:** Every HUD element is attention spent; the rule is one glance, no reading.
**Options:** (a) Health, ammo, heat, filament count. (b) Those plus minimap.
(c) Minimal: health and ammo only.
**Default:** (a) plus a small map corner.
**If wrong:** Free.

### I-11 · Does the crosshair show hit information?
**Why:** Hitmarkers are the difference between confidence and doubt.
**Options:** (a) Hitmarker + kill marker. (b) Nothing. (c) Hitmarker + damage
numbers.
**Default:** (a).
**If wrong:** Free.

### I-12 · Damage numbers?
**Why:** They help tuning and they date the game.
**Options:** (a) Off by default, available in options. (b) On. (c) Never.
**Default:** (a).
**If wrong:** Free.

### I-13 · Colourblind support?
**Why:** A palette-coded game without it excludes players, and the fix is a
palette swap.
**Options:** (a) Three palette presets + shape icons on part classes. (b) None.
(c) Full CVD simulation testing.
**Default:** (a).
**If wrong:** Cheap now, awkward after the UI is built around colour.

### I-14 · Captions and subtitles?
**Why:** Sound is load-bearing here (G-16), so captions matter more than usual.
**Options:** (a) Captions for key sounds (enemy wind-up, boss reveal). (b) None.
(c) Full subtitling.
**Default:** (a).
**If wrong:** Free.

### I-15 · Input remapping?
**Why:** Standard expectation, and cheap with Godot's input map.
**Options:** (a) Full rebinding + sensitivity sliders. (b) Fixed bindings.
**Default:** (a).
**If wrong:** Cheap now, annoying later.

### I-16 · Screen shake?
**Why:** Shake sells impact and ruins some players' sessions.
**Options:** (a) On by default, intensity slider, can be zero. (b) None.
(c) Heavy.
**Default:** (a).
**If wrong:** Free.

### I-17 · Motion blur and depth of field?
**Why:** Both cost frames and help few players.
**Options:** (a) Off. (b) On, toggleable. (c) On by default.
**Default:** (a).
**If wrong:** Free.

### I-18 · Font choice?
**Why:** A printer-console UI wants a technical font; the wrong one makes the game
look like a prototype.
**Options:** (a) One CC0 mono/technical family, two weights. (b) A display font
plus body font. (c) Engine default.
**Default:** (a).
**If wrong:** Free.

---

## Section J — Systems, numbers and RNG (16)

### J-01 · What is the internal damage scale?
**Why:** Everything else (enemy HP, part stats) is expressed against it.
**Options:** (a) 1–100 integers. (b) 1.0–10.0 floats. (c) 1–1000.
**Default:** (a).
**If wrong:** Free before content, painful after.

### J-02 · Finalise the stat vocabulary?
**Why:** Every part points at these keys; renaming later means touching every
`.tres`.
**Options:** (a) damage, fire_rate, spread, velocity, capacity, reload, handling,
heat, recoil. (b) A smaller set of five. (c) A bigger set with armour
penetration and crit.
**Default:** (a) — the current scaffold uses exactly these.
**If wrong:** Renaming is a find-and-replace across `.tres` files plus a
migration; decide now.

### J-03 · How are stats shown to the player?
**Why:** Raw numbers invite optimisation; bars invite vibes. Both are legitimate.
**Options:** (a) Bars plus a short adjective ("snappy", "wild"). (b) Exact
numbers. (c) Bars only.
**Default:** (a).
**If wrong:** Free.

### J-04 · How does RNG work?
**Why:** Reproducibility is what makes bug reports and seed sharing possible.
**Options:** (a) One seed per run, derived sub-seeds per system. (b) Global RNG.
(c) No seeds.
**Default:** (a) — the floorplan generator is already seeded this way.
**If wrong:** (b) makes "bad seed" reports untraceable.

### J-05 · Any pity or guarantee systems?
**Why:** Pure random starves some runs and players remember exactly those.
**Options:** (a) Guaranteed new part per floor, guaranteed bench per floor.
(b) Pure random. (c) Escalating odds.
**Default:** (a).
**If wrong:** Free.

### J-06 · Difficulty options?
**Why:** A single difficulty keeps tuning honest; options widen the audience but
multiply testing.
**Options:** (a) One difficulty, plus an ascension modifier after a win.
(b) Easy/normal/hard from the start. (c) Sliders.
**Default:** (a).
**If wrong:** (b) is a table of multipliers; the risk is testing time.

### J-07 · Aim assist?
**Why:** Controller support needs it; mouse players will notice it.
**Options:** (a) None for mouse, light magnetism for gamepad. (b) Off entirely.
(c) Strong for everyone.
**Default:** (a).
**If wrong:** Free.

### J-08 · How accurate are enemies?
**Why:** Perfect accuracy plus slow projectiles is fine; perfect accuracy plus
fast projectiles is unfair.
**Options:** (a) Aimed with a visible wind-up and a small spread. (b) Perfect
prediction. (c) Random spray.
**Default:** (a).
**If wrong:** Free, it is a spread value.

### J-09 · Is there damage falloff?
**Why:** Falloff is what makes range a real stat and shotguns shotguns.
**Options:** (a) Per-caliber falloff curves. (b) No falloff. (c) Falloff only for
shotguns.
**Default:** (a) — with the curve on the barrel, not the ammo.
**If wrong:** Free.

### J-10 · Headshots?
**Why:** Crits reward aim but make body shots feel wrong, which fights a game
about big spray.
**Options:** (a) No crits; location damage only for limbs. (b) 2× headshots.
(c) Crit chance stat.
**Default:** (a) for v1.
**If wrong:** Free to add; removing it later annoys players who learned it.

### J-11 · Status effects?
**Why:** Burn and shock add texture but each needs VFX, sound and a rule.
**Options:** (a) Two: burn (damage over time) and stagger. (b) None. (c) Five.
**Default:** (a).
**If wrong:** Free to cut.

### J-12 · Ammo types or elements?
**Why:** Elements multiply the part matrix and the UI.
**Options:** (a) Calibers only, no elements. (b) Three elements. (c) Calibers plus
elemental ammo as a shop item.
**Default:** (a) for v1.
**If wrong:** (b) triples the balancing surface for a small gain.

### J-13 · Armour and penetration?
**Why:** Armour is how you make a heavy enemy feel heavy without more HP.
**Options:** (a) Flat armour value, penetration stat on barrels. (b) No armour.
(c) Percentage resistances per damage type.
**Default:** (a) — one subtraction, readable.
**If wrong:** (c) is a spreadsheet and it fights J-02's small vocabulary.

### J-14 · What telemetry will you actually read?
**Why:** Unread telemetry is a waste; a few counters answer most balance questions.
**Options:** (a) Run length, floor reached, deaths per enemy, builds used.
(b) None. (c) Full event logging.
**Default:** (a), local-only, opt-in.
**If wrong:** Free.

### J-15 · What debug tools does the game ship with?
**Why:** You will need them every day and they cost an afternoon.
**Options:** (a) Console with spawn/give/god/noclip, plus a seed setter.
(b) None. (c) Full in-game editor.
**Default:** (a).
**If wrong:** You will build them anyway, later, under pressure.

### J-16 · What does "balanced" mean at this scale?
**Why:** Perfect balance is not the goal and pretending otherwise eats weeks.
**Options:** (a) No build trivialises a floor and no build is unusable; ±30%
power spread accepted. (b) Every option equal. (c) Whatever feels fun.
**Default:** (a).
**If wrong:** (b) is unachievable; (c) is how you ship an exploit.

---

## Section K — Technical constraints (15)

### K-01 · Lock the engine version?
**Why:** You cannot migrate a project you are still building, and addon support
lags releases by weeks.
**Options:** (a) Pin 4.7.2 for the whole project. (b) Follow stable updates.
(c) Track beta for the new features.
**Default:** (a) — it is downloaded, imported and verified in `tools/godot/`.
**If wrong:** Migrating mid-project costs days and every `.import` file; the
upside is almost never worth it.

### K-02 · Renderer?
**Why:** Forward+ gives you instancing, decals and the viewmodel material flags;
Compatibility gives you old hardware.
**Options:** (a) Forward+. (b) Mobile. (c) Compatibility.
**Default:** (a) — already set in `project.godot`.
**If wrong:** Switching later means re-checking every material and light.

### K-03 · Physics engine?
**Why:** Jolt is much faster with many rigid bodies, which is exactly what a gib
heavy game produces.
**Options:** (a) Jolt. (b) Godot Physics. (c) Custom.
**Default:** (a) — already set.
**If wrong:** Free to switch; both are built in.

### K-04 · Target frame rate and resolution?
**Why:** The frame budget decides enemy count, decals and gib count.
**Options:** (a) 60 fps at 1080p on a mid-range GPU. (b) 60 fps at 1440p.
(c) 30 fps.
**Default:** (a).
**If wrong:** Free to aim higher; missing your target is discovered far too late
if you never measure.

### K-05 · What is the minimum hardware you test on?
**Why:** You need one weak machine (or one very pessimistic graphics preset) or
you will discover the cost of gore on launch day.
**Options:** (a) Integrated graphics laptop from ~2020. (b) Your own machine only.
(c) Steam Deck baseline.
**Default:** (a) — and measure in week one, not week ten.
**If wrong:** Untested minimum specs are how small games get "unoptimised"
reviews.

### K-06 · Steam Deck?
**Why:** It is a large, friendly audience for a game like this, and it constrains
UI and input.
**Options:** (a) Aim for playable, verify with Proton. (b) Ignore.
**Default:** (a) — the constraint is mostly "readable at 1280×800 with a
controller".
**If wrong:** If you ignore it, mention it on the store page so nobody expects it.

### K-07 · Save format?
**Why:** Saves break on release and players lose runs; the format decides how
much you can migrate.
**Options:** (a) JSON in `user://`, versioned with a migration function.
(b) Godot binary `ResourceSaver`. (c) SQLite.
**Default:** (a) — `BuildDef` already produces a plain dictionary.
**If wrong:** (b) is easier now and will bite you the first time you rename a
class.

### K-08 · Modding surface?
**Why:** You dropped Workshop for now; the question is only whether the data
model stays open.
**Options:** (a) Everything is data, no loader; mods are a later decision.
(b) Build a loader now. (c) Hide the data.
**Default:** (a) — the resource model already gives you this for free.
**If wrong:** Nothing is lost; shipping `.tres` content is inherently
mod-friendly.

### K-09 · Localisation?
**Why:** Retrofitting string externalisation is a full pass over the UI.
**Options:** (a) All player-facing strings in `tr()` from day one, English only
shipped. (b) Hardcoded strings. (c) Ship several languages.
**Default:** (a) — costs nothing now, saves days later.
**If wrong:** (b) is the single most common self-inflicted refactor in small
games.

### K-10 · Build automation?
**Why:** Manual exports with forgotten settings are how demos go out broken.
**Options:** (a) One shell script that runs headless import, the verification
script and an export. (b) Manual exports. (c) Full CI service.
**Default:** (a) — the verification script already exists.
**If wrong:** (b) works until it does not.

### K-11 · How much automated testing?
**Why:** Tests cost time; the wrong ones cost time twice.
**Options:** (a) Data validation + generator invariants headless (what exists
now); no UI tests. (b) Full unit test suite. (c) None.
**Default:** (a).
**If wrong:** (b) is a week you do not have; (c) means every content change is
unverified.

### K-12 · Version control?
**Why:** This folder is not a git repo yet; that is one mistake away from a bad
afternoon.
**Options:** (a) Git, one branch, commit per working session, `.gitignore`
already written. (b) Git with feature branches. (c) Zip backups.
**Default:** (a).
**If wrong:** (c) has already failed for everyone who tried it.

### K-13 · Crash reporting and analytics?
**Why:** Silent crashes in a small game go unreported or become hostile reviews.
**Options:** (a) A crash log written to `user://` and a "send log" button.
(b) Third-party SDK. (c) Nothing.
**Default:** (a).
**If wrong:** Free.

### K-14 · Which platforms at launch?
**Why:** Each platform is a build, a test pass and a support surface.
**Options:** (a) Windows only. (b) Windows + Linux. (c) Windows + Linux + macOS.
**Default:** (a) at launch, Linux if anyone asks.
**If wrong:** Adding a platform later is mostly testing, not code — as long as
you keep K-09 and K-15 honest.

### K-15 · Controller support?
**Why:** The bench UI (a grid with drag and placement) is the hard part on a
controller, not the shooting.
**Options:** (a) Gamepad supported including the bench. (b) Keyboard and mouse
only. (c) Gamepad for shooting only.
**Default:** (a) if the Steam Deck answer is yes, else (b).
**If wrong:** (c) is a support nightmare; avoid.

---

## Section L — Production, scope and shipping (12)

### L-01 · How many hours a week can you actually spend?
**Why:** Every schedule in `07-production-plan.md` is derived from this number.
Guessing high is how the plan becomes fiction.
**Options:** (a) 5–10. (b) 10–20. (c) 20+.
**Default:** (b).
**If wrong:** Nothing else in this document matters as much; the content budget
is a direct multiple.

### L-02 · Is there a date you care about?
**Why:** A date turns the MoSCoW list from a preference into a rule.
**Options:** (a) None, ship when it is good. (b) A specific festival or Next Fest.
(c) A self-imposed deadline in N months.
**Default:** (a) with an internal "playable in two weeks" gate.
**If wrong:** Without a date, scope always expands; with one, it contracts.

### L-03 · Who else is involved?
**Why:** Art, audio and music are the parts solo developers underestimate.
**Options:** (a) Solo, buy or use CC0 for everything. (b) Solo + one collaborator
for audio. (c) Small team.
**Default:** (a), with CC0 audio.
**If wrong:** A collaborator changes the schedule more than the budget.

### L-04 · What is the art-to-code time split?
**Why:** Content-heavy games die in the art phase; you need to know your own
ratio.
**Options:** (a) 60% code / 40% content. (b) 50/50. (c) 30/70.
**Default:** (a) for the prototype, drifting to 40/60 for the slice.
**If wrong:** If art is slower than you think, cut room templates (§F-04) before
cutting systems.

### L-05 · What gets cut first when you are behind?
**Why:** Deciding this calmly now is much cheaper than deciding it at 3 a.m.
**Options:** (a) Room templates, then enemy types, then zones. (b) Systems
(relics, secrets). (c) Polish.
**Default:** (a) — cutting *content* preserves the feel; cutting systems changes
the game.
**If wrong:** Cutting the wrong axis is how games ship as "a demo of an idea".

### L-06 · What is never cut?
**Why:** The non-negotiables are the promise in A-01; everything else is
negotiable.
**Options:** (a) The print grid, one barrel, filaments as trade-offs, Isaac-shaped
floors, gore. (b) Only the grid. (c) Nothing is sacred.
**Default:** (a).
**If wrong:** If any of these go, rewrite A-01 rather than pretending it still
holds.

### L-07 · How often do you playtest?
**Why:** Untested feel is guesswork; the gun grid in particular needs hands on it
every week.
**Options:** (a) Weekly, even alone with a recording. (b) At milestones.
(c) At the end.
**Default:** (a).
**If wrong:** (c) is how you discover the core loop is not fun with two weeks
left.

### L-08 · Where does feedback come from?
**Why:** Strangers say things friends will not.
**Options:** (a) A small Discord plus itch.io builds. (b) Friends only.
(c) Nobody until launch.
**Default:** (a).
**If wrong:** (c) is the highest-variance choice available.

### L-09 · When does the store page go up?
**Why:** Wishlists accumulate over months, not days; the page can exist long
before the game is good.
**Options:** (a) As soon as there is one good GIF. (b) Three months before launch.
(c) At launch.
**Default:** (a).
**If wrong:** (c) throws away the only free marketing a small game gets.

### L-10 · Is there a demo?
**Why:** A demo is the best conversion tool and a real time cost to keep in sync.
**Options:** (a) Yes, the first zone, cut from the main build by a flag.
(b) No. (c) A separate build.
**Default:** (a) — one flag, not a fork.
**If wrong:** (b) costs you Next Fest, which is most of your reach.

### L-11 · Price and launch discount?
**Why:** Launch-week discounting is normal and expected; not doing it leaves money
on the table.
**Options:** (a) $4.99 with a 10% launch week. (b) $4.99 flat. (c) $7.99.
**Default:** (a).
**If wrong:** Free to change until the page is live.

### L-12 · What is "done" for v1.0?
**Why:** Without a definition you will either ship early or never.
**Options:** (a) Three zones, a boss each, 24 room templates, 40 parts, 6
filaments, ~90 minutes of run content, no crash in 10 runs, saves work.
(b) Whenever it feels finished. (c) A feature list from a trailer.
**Default:** (a).
**If wrong:** (b) is the honest answer for most solo projects and the reason many
do not ship; write (a) down anyway and revise it deliberately.

---

## Answer sheet

Copy this block, fill in what you care about, paste it back. Anything you omit
keeps its default.

```text
A-01  A-02  A-03  A-04  A-05  A-06  A-07  A-08
A-09  A-10  A-11  A-12  A-13  A-14
B-01  B-02  B-03  B-04  B-05  B-06  B-07  B-08  B-09  B-10
B-11  B-12  B-13  B-14  B-15  B-16  B-17  B-18  B-19  B-20
C-01  C-02  C-03  C-04  C-05  C-06  C-07  C-08  C-09  C-10  C-11  C-12
C-13  C-14  C-15  C-16  C-17  C-18  C-19  C-20  C-21  C-22  C-23  C-24
D-01  D-02  D-03  D-04  D-05  D-06  D-07  D-08  D-09  D-10
D-11  D-12  D-13  D-14  D-15  D-16  D-17  D-18  D-19  D-20
E-01  E-02  E-03  E-04  E-05  E-06  E-07  E-08  E-09
E-10  E-11  E-12  E-13  E-14  E-15  E-16  E-17  E-18
F-01  F-02  F-03  F-04  F-05  F-06  F-07  F-08  F-09
F-10  F-11  F-12  F-13  F-14  F-15  F-16  F-17  F-18
G-01  G-02  G-03  G-04  G-05  G-06  G-07  G-08
G-09  G-10  G-11  G-12  G-13  G-14  G-15  G-16
H-01  H-02  H-03  H-04  H-05  H-06  H-07  H-08
H-09  H-10  H-11  H-12  H-13  H-14  H-15  H-16
I-01  I-02  I-03  I-04  I-05  I-06  I-07  I-08  I-09
I-10  I-11  I-12  I-13  I-14  I-15  I-16  I-17  I-18
J-01  J-02  J-03  J-04  J-05  J-06  J-07  J-08
J-09  J-10  J-11  J-12  J-13  J-14  J-15  J-16
K-01  K-02  K-03  K-04  K-05  K-06  K-07  K-08
K-09  K-10  K-11  K-12  K-13  K-14  K-15
L-01  L-02  L-03  L-04  L-05  L-06  L-07  L-08
L-09  L-10  L-11  L-12
```

### The ten that matter most

If you answer nothing else, answer these: **A-01, A-09, B-19, C-01, C-04, C-16,
D-06, F-06, G-09, L-01.** They are the ones that are expensive to change after
content exists.

