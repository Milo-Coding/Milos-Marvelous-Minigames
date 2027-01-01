# Milo's Marvelous Minigames

An iOS app, with a web version, that gathers small, original single- and two-player games in one Library. `docs/GAME_RULES.md` holds the rules every game follows and the structure each one uses.

## Language

### The app

**Minigame**:
One self-contained game in the Library, with its own title, card picture, look and structure.
_Avoid_: App, level, mode

**Library**:
The home screen that lists every Minigame as a card.
_Avoid_: Menu, home, launcher

**Save**:
The single in-progress game a Minigame keeps so the player can resume it; the player can delete it from the Library, or clear every Save at once. Bests, Levels passed and Stars are not Saves and are kept.
_Avoid_: Slot, profile

**Pause**:
The same menu in every Minigame: Resume, Restart, Sound, How to Play and Quit to Library, plus Levels in a level game and Colorblind Mode in a game with Marks. It covers the board and stops every clock. Leaving the app pauses a real-time game.

**Sound**:
The one on/off setting for every sound effect, changed in the Library or any Pause menu.
_Avoid_: Mute, volume

**Colorblind Mode**:
The one on/off setting that puts Marks on colors in every game that has them, changed in the Library or those games' Pause menus. It starts off, or on if the iPhone is set to Differentiate Without Color.
_Avoid_: Accessibility mode, symbols

### Level games

**Level**:
One numbered board of a level game. The same number is always the same board, and the numbers never end.
_Avoid_: Stage, round

**Challenge**:
Every fifth Level: clearly harder than the ones around it, with a twist that suits the game.
_Avoid_: Boss level, bonus level

**Star**:
What a finished Level earns, 1 to 3. A Level keeps its most; a skipped one has none. Stars never lock anything.

**Level Path**:
A level game's first screen: its Levels along a winding trail, newest at the top.
_Avoid_: Map, world

**Skip**:
Passing the newest Level with no Stars, offered after 3 failed tries. Where a Level can't be lost (Paint Sort, Cat Hatch), starting over is the failed try.

**Permanent Upgrade**:
Power bought between runs and kept, in Rolling Fort, Bow Rider and Ice Survive only. It can always be refunded for free.
_Avoid_: Perk, unlock

### Two-player board games

**AI Level**:
How strong the computer opponent plays: Easy, Medium or Hard. Hard Tic Tac Toe never loses.
_Avoid_: Bot difficulty, skill

**Record**:
Games won, lost and drawn against the computer, kept separately for each AI Level of each two-player Minigame. Games between 2 Players aren't counted.
_Avoid_: Stats, Best (that's a score)

**2 Players**:
Two people taking turns on one device instead of playing the AI.
_Avoid_: Local multiplayer, PvP, hotseat

**First Move**:
Who starts a two-player game: the player (or Player 1), the computer (or Player 2), or a Coin Flip. Shown as "Goes First".
_Avoid_: Turn order, starter

**Tic Tac Toe**:
Three in a row on a 3×3 grid.
_Avoid_: Noughts and crosses

**Four in a Row**:
Drop stones into a 7-column, 6-row grid; four in a line wins.
_Avoid_: Connect Four (trademark)

**Flip Board**:
A 2 Players option that turns the board to face whoever's turn it is, for playing across a table. In Four in a Row only the names and turn label turn, so stones never fall upward.
_Avoid_: Rotate, table mode

**Mills**:
Nine Men's Morris: each side places 9 pieces, then moves them; a side reduced to 2 pieces or with no legal move loses. 50 moves each without a removal is a draw, and so is accepting the Draw Offer.
_Avoid_: Morris, Nine Men's Morris (as the title)

**Mill**:
Three of one side's pieces in a line on the Mills board; forming one lets that side remove an enemy piece. A piece in a Mill can't be removed unless every enemy piece is in one.

**Flying**:
The Mills rule that a side down to 3 pieces may move a piece to any empty point.

**Draw Offer**:
In Mills, made once per game on the move that leaves both sides with 3 pieces (all pieces placed). Play pauses until it's answered: accepting ends the game as a draw, declining plays on to the finish. The computer always accepts, so vs the computer the person decides.

### Match Three

**Match Three**:
A level game: swap neighboring gems to line up three or more. Each Level sets Goals and a limit on moves, and the moves left earn its Stars. Levels take turns at scoring points, collecting gems of some colors and breaking Ice; a Challenge asks for two at once. Five kinds of gem up to Level 8, then six.
_Avoid_: Candy, jewel

**Goal** (Match Three):
One thing a Level asks for: points, a number of gems of one color, or all the Ice. Not Coin Bounce's Goal, which is money.

**Ice**:
A frozen cell in Match Three. A match on it breaks one layer; thick Ice has two. Its gem still moves.
_Avoid_: Jelly, blocker

**Unlimited**:
Match Three's other mode, opened from the Level Path: no Goals, no move limit and no Stars.
_Avoid_: Zen, endless

**Powerup**:
A special gem earned by a big match: Row Clearer, Column Clearer, Bomb or Color Clearer.
_Avoid_: Special, booster

**Cascade**:
A match that forms on its own after gems fall, following the player's swap. Each Cascade multiplies its points.
_Avoid_: Combo, chain

### Puzzle games

Every board is always solvable. Jam Buster, Rush Rescue, Paint Sort, Cat Hatch, Grill Sort and Ant Art have Levels.

**Mark**:
The symbol that goes with a color (a heart, a drop, a leaf…) in games that sort by color, shown in Colorblind Mode only, so nothing there relies on hue alone. In Ant Art it is a texture over every pixel, and in Sand Fall a texture in the sand.

**Grill Sort**:
A level game at a night market: move food between Grills, and three of a kind on one Grill clears. It's the only game with a countdown, and the time left earns its Stars. Levels grow from 4 Grills and 4 foods to 12 and 16, with deeper Plate Stacks; Locked Grills arrive at Level 7. A Challenge covers the plates, so the next one can't be seen. Undo is unlimited, but doesn't give time back; there is one Shuffle per try.

**Grill**:
A Grill Sort station with 3 Spots and a Plate Stack below it that refills it once it's emptied.
_Avoid_: Shelf, slot, tray

**Locked Grill**:
A Grill that opens once a specific food item has been cleared.

**Shuffle**:
Grill Sort's one helper: mixes all the food in the open. Each try has one.
_Avoid_: Booster, Powerup (that's Match Three)

**Ant Art**:
A level game at a picnic: the Picture starts complete, and Ants carry it off pixel by pixel, from the outside in, until it's gone. Pictures grow from 16 to 42 pixels a side and from 4 colors to 10. Leaving two spots of the Waiting Area unused all along earns 3 Stars. A Challenge has 4 spots instead of 5.

**Picture**:
The pixel-art goal in Ant Art: an emoji turned into a pixel grid. A carried-off pixel leaves a crumb. Every cleared Picture hangs in the Gallery.

**Gallery**:
Ant Art's cleared Pictures, framed, opened from the Level Path. It only remembers; nothing in it unlocks anything.
_Avoid_: Collection, album

**Stack**:
One color in Ant Art with a counter: how many pixels of that color its Ants will carry off.
_Avoid_: Pile, tower, cube

**Lane**:
One of the 4 lines of Stacks waiting to be tapped. Only the front Stack can be tapped; the next ones show smaller behind it.
_Avoid_: Queue, column

**Waiting Area**:
The ant hills: five spots for Stacks at work, four in a Challenge. Each Stack there sends Ants one after another, each taking the nearest exposed pixel of its color, until its counter reaches zero and the spot frees up. If every spot is full and none can reach its color, the game is lost.
_Avoid_: Buffer, queue, holding area

**Exposed**:
A pixel that touches the outside of what's left of the Picture: the edge, the background, or a pixel already carried off. Only exposed pixels can be taken.
_Avoid_: Outermost, edge pixel

**Jam Buster**:
A level game where each car or truck points one way; tapping one drives it straight out unless something blocks its path. Clear them all before the Hearts run out. Boards grow from 5×5 to 10×10, and trucks arrive at Level 4. A Challenge gives a single Heart.
_Avoid_: Traffic Escape

**Bump**:
Tapping a blocked Vehicle in Jam Buster or Rush Rescue: it hits whatever is in its way and stays put. In Jam Buster it costs a Heart; in Rush Rescue it's free.

**Heart**:
One of the 3 lives in a Jam Buster Level (1 in a Challenge); each Bump costs one, and the Hearts left at the end are its Stars. Clearing a Challenge earns all 3.
_Avoid_: Life, strike

**Rush Rescue**:
A level game about planning ahead: drive Vehicles off a grid into Bays, where a line of Passengers boards them by color. A full Vehicle leaves and frees its Bay. Rescue every Passenger and clear every Vehicle. Boards grow from 5×5 with 3 colors to 9×9 with 6; vans arrive at Level 4, then buses. There are 5 Bays up to Level 20 and 4 after that; a Challenge has one fewer. Never filling every Bay earns 3 Stars, filling them once or twice 2; clearing a Challenge earns all 3.
_Avoid_: Rush Hour (trademark)

**Vehicle**:
A car (2 cells, 4 seats), van (3 cells, 6 seats) or bus (4 cells, 8 seats) on the Rush Rescue board, in one color and pointing one way. Tapping one with a clear path drives it off the edge it faces and into the next free Bay. If every Bay is full it wiggles and stays put, at no cost.
_Avoid_: Car (unless it's a car), bus (unless it's a bus)

**Bay**:
One of the parking spots above the Rush Rescue board where escaped Vehicles wait for their Passengers. If every Bay is full and none can take the front Passenger, the Level is lost.
_Avoid_: Slot, spot, Waiting Area (that's Ant Art)

**Passenger**:
One person in Rush Rescue's single line, in one color; the next 12 show beside the Bays. The front Passenger boards the earliest-parked Vehicle of their color, and the line stalls until there is one. Each color has exactly as many Passengers as its Vehicles have seats.
_Avoid_: Rider, person

**Paint Sort**:
A level game: pour paint between vials until each vial holds one color. A pour moves the whole run of the top color onto the same color or into an empty vial, as much as fits. Levels grow from 3 colors to 12, always with 2 empty vials. Few pours earn Stars, measured against a near-perfect solution. Undo is unlimited, but undone pours still count.
_Avoid_: Water sort, color sort

**Vial**:
A Paint Sort container holding up to 4 layers of paint.
_Avoid_: Tube, bottle, glass

**Hidden Layer**:
A layer of paint shown only as a "?" until it reaches the top of its Vial; then it stays shown. Some Vials have them from Level 16, and every Vial does in a Challenge.

**Cat Hatch**:
A level game: drag Blocks around a room, one cell at a time, until every Cat has dropped into a Block of its color. Levels grow from a 6×6 room with 3 Blocks to 10×10 with 8, with more Walls, Cats and colors (up to 6), and more Blocks that start shut in, so others have to be moved out of the way. A Challenge tries to shut in two more. Few moves earn Stars; dragging the same Block again straight away is still one move. Undo is unlimited and takes back a whole drag, but the move still counts.
_Avoid_: Drop the Cat (another app's name)

**Block**:
A colored, many-celled hatch on the Cat Hatch board, with a number: how many more Cats it takes. Sliding onto Cats of its color drops them in; once the number reaches 0 the Block is gone. It can't slide onto a Cat of another color, a Wall, another Block or off the board.
_Avoid_: Piece, hole, tile

**Cat**:
One cat sitting in a Cat Hatch cell, in one color, with its Mark in Colorblind Mode. It stays put; to Blocks of other colors it is in the way.
_Avoid_: Kitty, pet

**Wall**:
A cell of the Cat Hatch room that nothing can enter, drawn as furniture. Not to be confused with Ice Survive's Walls, which enemies break.
_Avoid_: Rock, obstacle

### Word Guess

**Word Guess**:
Find the hidden word in 6 tries. Every guess must be a real word, and each letter is marked green (right spot), yellow (in the word, another spot) or gray (not in the word). Shapes say the same as the colors: a square, a circle, and a letter crossed out. A letter is only marked as many times as the hidden word holds it. The player picks words of 4, 5 or 6 letters. Every game is a new word; nothing is tied to the date.
_Avoid_: Wordle (trademark)

**Answer List**:
The common words Word Guess picks the hidden word from. A guess is checked against the much larger Allowed List.

**Allowed List**:
Every word a guess may be: Webster's Second International (public domain) plus its -s/-ed/-ing forms, built by `tools/make_word_lists.swift`.

**Win Run**:
Word Guess games won in a row with words of one length; a loss resets it. Shown with Played, Win % and the longest Win Run when a game ends.
_Avoid_: Streak (that's Grid Blast)

### Sudoku

**Sudoku**:
Fill a 9×9 grid so every row, column and box holds 1 to 9 once. Every puzzle has exactly one solution. Comes in Easy, Medium, Hard and Expert; an Expert puzzle can't be solved just by finding cells or digits with a single possibility. The clock counts up, and each difficulty keeps its Fastest Time.

**Fastest Time**:
The shortest time a game played against the clock was finished in.
_Avoid_: Best (that's a score), record

**Undo**:
Takes back the last move. In Sudoku a mistake taken back still counts.

### Run games

Grid Blast, Stack Fall and Sand Fall have no end to reach: each is played for score, one Run at a time. None has Easy, Medium and Hard. Stack Fall and Sand Fall speed up as a Run goes on; Grid Blast stays the same throughout.

**Run**:
One game played for score, from the start until it ends.
_Avoid_: Round, attempt

**Starting Speed**:
The speed level, 1 to 10, a Stack Fall or Sand Fall Run begins at. A higher one pays more for every clear from the first piece, and counts toward the same Best.
_Avoid_: Difficulty

**Best**:
The highest score reached in a Minigame played for score. Most keep one Best; Sand Fall keeps one per number of colors, Arena Draft counts Rivals beaten, and Coin Bounce keeps a fastest time instead. A finished game that beats it shows "New Best!".
_Avoid_: High score, record

**Grid Blast**:
Drag pieces from the Tray onto an 8×8 grid; a full row or column clears. Pieces never turn. The game ends when nothing left in the Tray fits.
_Avoid_: Block Blast (another app's name)

**Tray**:
The 3 Grid Blast pieces waiting to be placed, picked at random. A new Tray is dealt once all 3 are placed, and nothing promises that one of them fits.
_Avoid_: Hand, queue

**Streak**:
Grid Blast placements in a row that each clear something. Every clear is multiplied by the Streak (×2, ×3…); a placement that clears nothing resets it.
_Avoid_: Combo (Match Three says Cascade)

**Stack Fall**:
Four-block pieces fall into the Well; full rows clear, and every 10 rows the pieces fall a level faster and clears pay more. The game ends when a new piece has no room to appear.
_Avoid_: Tetris (trademark)

**Well**:
The board pieces fall into: 10 wide and 20 tall in Stack Fall, 15 wide and 30 tall in Sand Fall.
_Avoid_: Board, matrix, playfield

**Bag**:
Stack Fall deals all seven pieces in a shuffled order before any repeats, so no piece is missing for long.

**Hold**:
Keeps one Stack Fall piece for later, swapping it with the falling one; once per piece.

**Ghost**:
The outline in the Well showing where the falling piece would land.
_Avoid_: Shadow, preview

**Sand Fall**:
Four-block pieces of one color fall into the Well and crumble into sand when they land. When one color's sand reaches from the left wall to the right wall, all of that connected sand clears. Every 5 bands the pieces fall a level faster and clears pay more. The player picks 3, 4 or 5 colors before the Run, and they never change during it. The game ends when a new piece has no room to appear. Sand Fall has no Hold and no Ghost.
_Avoid_: Sandtrix (another game's name)

**Grain**:
One speck of Sand Fall sand. Each block of a piece is 4×4 grains. A grain falls straight down, or slides diagonally only where it could keep falling, so piles stay steep and one piece's sand can't spread from wall to wall by itself. In Colorblind Mode each sand color also has its own texture.
_Avoid_: Pixel, particle

**Band**:
A patch of one color's sand that touches both walls of the Sand Fall Well, connected through sides or corners. It clears at once and scores one point per grain, times its place in the Chain and the speed level.
_Avoid_: Line, row

**Chain**:
In Sand Fall, the bands cleared since the last piece landed. Each band's points are multiplied by its place in the Chain (×1, ×2, ×3…).
_Avoid_: Combo, Cascade (Match Three), Streak (Grid Blast)

### Gate Rush

**Gate Rush**:
Lead a Squad up an endless road, steering left and right while it fires on its own. Played for score: meters run plus points for what's shot down. There is one way to play: the road speeds up and the enemies toughen the farther the Squad gets, and the land around it changes after each Boss, from meadow to desert, snow and a city at night.

**Squad**:
The crowd of shooters the player steers in Gate Rush. More shooters means more firepower; the run ends when the Squad is down to nobody.
_Avoid_: Army, crowd, team

**Gate**:
A sliding sign in Gate Rush that adds to, takes from, multiplies or divides the Squad passing through it. Green Gates help, red ones hurt. Multiplying ones are rare. Each slides along its own half of the road.
_Avoid_: Multiplier, door

**Charge**:
Shooting a Gate in Gate Rush to better its number before the Squad drives through: a red one shrinks and can turn green.
_Avoid_: Energy (Rolling Fort), power-up

**Power Gate**:
One of the two Gates after a Boss in Gate Rush, each offering an upgrade. The Squad can only drive through one.
_Avoid_: Gate (that one changes the Squad's size)

**Charger**:
An enemy in Gate Rush that stops, lights its lane red, then rushes straight down it.
_Avoid_: Rider (Arena Draft), Brute (Rolling Fort)

**Crate**:
A box in Gate Rush with a number of hits on it. Shooting it open gives its upgrade for the rest of the run: Faster Fire, More Damage, Wider Spread, a Shield or 5 more shooters. Driving into one costs shooters. Upgrades are capped, and full ones stop showing up.
_Avoid_: Barrel, chest, Powerup (Match Three)

**Shield**:
Blocks the next hit on the Squad in Gate Rush, except a Boss's.

**Boss**:
The big enemy that comes every 8 waves in Gate Rush, with its health shown across the top of the road. If it reaches the Squad it takes half the shooters, and at least 20, then leaves without paying points.

### Hero defense

Bow Rider and Ice Survive share their rules: a Hero defends the Base in the middle of an open field from Waves of enemies, and a small camp grows into a stronghold on the way. Each is one endless run played for score, the number of Waves (or Nights) survived, with one Best. Each Wave's enemies have more health and hit harder than the last: health grows steadily up to Wave 10 and then compounds. They also drop a little more. Every run also pays a currency for Permanent Upgrades.

**Bow Rider**:
The hero defense Minigame with a mounted archer who shoots the nearest enemy in range on its own. Enemies drop gold, picked up by riding over it. The map grows too: see Land.

**Hero**:
The one character the player moves in a hero defense Minigame, by dragging anywhere (a floating joystick). It fights on its own. A Hero that falls comes back at the Base after 5 seconds.
_Avoid_: Player, character, unit

**Base**:
The stronghold in the middle of the field. Enemies walk in from the edges to attack it; when it falls the run ends. Upgrading it changes what it is and opens new Plots: Camp, Outpost, Fort, Castle and Citadel in Bow Rider; Campfire, Stove, Furnace, Great Furnace, Blast Furnace and Heart of Fire in Ice Survive, where the Base is also called the Furnace. Every other upgrade can only go up to twice the Base's level plus one.
_Avoid_: Town, core

**Pad**:
A circle to stand on that pours gold, wood or meat in until the next level is paid for; what's already poured in stays there. After each level the Pad rests for a moment before taking more. Levels go up to 10 (the Base, 5 in Bow Rider and 6 in Ice Survive; a Shelter, 5).
_Avoid_: Shop, slot, button

**Plot**:
A Pad that becomes a building once its first level is paid: a Catapult, Frost crystal, Ballista, Gold Mine or Archer Camp in Bow Rider; a Watchtower, Sawmill, Hunter's Hut, Shelter or Wall in Ice Survive. Standing at the building upgrades it. A locked Plot names the Base it needs.
_Avoid_: Build spot, slot

**Wave**:
One group of enemies. In Bow Rider the next comes 10 seconds after the last is beaten, and beating one pays a little gold. Every fifth Wave brings a Warlord.
_Avoid_: Round, level

**Warlord**:
The big, slow enemy that comes with every fifth Wave in Bow Rider.
_Avoid_: Boss (Gate Rush)

**Bowman**:
A Bow Rider enemy, from Wave 6, that stops and shoots from a distance. Its arrows fly to where the Hero was, so a moving Hero dodges them.
_Avoid_: Archer (the Base's own)

**Land**:
One of the four places around home in Bow Rider, hidden in fog until the Hero pays to clear it: Pine Hills, Old Quarry, River Meadow and Lost Ruins. Each step of the Base lets one more be cleared. A Land has Plots for a Gold Mine, which pays by itself, and an Archer Camp. It also adds its own road for enemies and makes every Wave a little bigger.
_Avoid_: Zone, region, expansion

**Ice Survive**:
The hero defense Minigame with a woodcutter who swings an ax on its own at animals next to it, and chops a tree when it stands beside one. Its Waves come at night; its score is Nights survived.

**Stack** (Ice Survive):
What the Ice Survive Hero carries: wood and meat together, up to a limit the Base sets (10, growing to 50). Walking into the Base's yard banks it all; a Hero that falls loses it.
_Avoid_: Inventory, backpack

**Day** / **Night**:
Ice Survive's rhythm. By Day, which lasts 36 seconds (the first, 50), a few wolves wander in; then Night falls, the Wave attacks, and the Night lasts until every attacker of that Wave is beaten.

**Warmth**:
The circle the Furnace keeps warm, wider with each step. At Night the Furnace burns wood from the store; with none left the circle shrinks. Buildings outside it stop working, and the cold hurts a Hero outside it at Night, though it never kills one.
_Avoid_: Heat, temperature

**Survivor**:
Someone lost in the snow in Ice Survive. Walking up to one makes them follow, and leading them home adds them to the camp if there's room; each Shelter level makes more. Each staffs a Watchtower (throws spears), Sawmill (makes wood) or Hunter's Hut (makes meat), which does nothing without them.
_Avoid_: Villager, worker, citizen

**Wall** (Ice Survive):
A fence on an outer Plot, paid in wood. Enemies stop to break one near them before going on to the Base. Bow Rider's Walls are instead a Pad that gives the Base more health.
_Avoid_: Barricade

**Repair**:
Ice Survive's Pad that mends the Base by about a third of its health and every Wall by half, for meat. Each Repair costs 3 more meat than the last (6, 9, 12…) for the rest of the run.
_Avoid_: Heal, fix

**Great Bear**:
The big animal that comes every fifth Night in Ice Survive.
_Avoid_: Boss, Warlord (Bow Rider)

**Renown** / **Embers**:
What a run pays for the Waves or Nights it survived: Renown in Bow Rider, Embers in Ice Survive. Each buys that game's Permanent Upgrades, and the two don't mix.
_Avoid_: Gems, points

**Armory** / **Lodge**:
Where Bow Rider's and Ice Survive's Permanent Upgrades are bought, on their start screens. The Armory has Bow Practice, Fine Horse, Fletchers, Masons, War Chest and Good Trade; the Lodge has Sharp Ax, Warm Furs, Long Spears, Firebricks, Supplies and Strong Backs.
_Avoid_: Shop, store

### Rolling Fort

**Rolling Fort**:
A fort on wheels rolls right through endless zombies, seen from the side. Everything on it fires on its own; the player spends coins from kills on Floors, Weapons and upgrades, and Energy on Specials. One endless run played for score: meters rolled, with one Best. Zombies get tougher the farther the fort rolls: steadily for 500 m, then compounding. The road runs through a ruined city, a forest, a graveyard at night and the snow, changing every 300 m. It can run at 1×, 2× or 4× speed. Every run also pays Scrap for the Workshop.

**Cart**:
The bottom of the fort, on wheels. It has no health and can't be upgraded or sold; with no Floors left, the Hero stands on it.

**Floor**:
One storey stacked on the Cart, up to 5, each costing more than the last. It's bought empty, and has its own health. Tapping one opens its card: buy its Weapon, Upgrade (up to level 10, more health and Weapon damage) or Sell for half of what went into it. Walkers stop the fort and bite the bottom Floor; when a Floor's health runs out it's gone, its Weapon with it, and everything above drops down.
_Avoid_: Level, storey, tier

**Weapon**:
What a Floor fires, bought separately from the Floor and chosen from 3 on offer (play waits for the choice): Rifle (fast single shots), Flamer (burns everything close in front), Cannon (slow, big splash, ground only), Rocket (goes for flyers first) or Coil (zaps three zombies at once, flyers too). A Weapon turns to gold when its Floor reaches level 5 and fires a quarter faster; at level 10 it fires 60% faster.
_Avoid_: Turret, gun

**Energy**:
Builds up over time to 60, at a rate coins can raise from 0.5 to 2 a second. Pays for a Special.

**Special**:
Blast (30 Energy) hits every zombie on screen; Repair (20 Energy) mends every Floor and the Hero by a third of their health. Not Ice Survive's Repair, which is a Pad paid in meat.
_Avoid_: Powerup (Match Three)

**Brute**:
The big, slow zombie that comes every 250 m in Rolling Fort. It's tall: each swing hits the bottom two storeys, counting the Hero as the storey above the top Floor.
_Avoid_: Boss (Gate Rush), Warlord (Bow Rider), Great Bear (Ice Survive)

**Spitter**:
The zombie in a green hood that joins in from 350 m in Rolling Fort. It stops well short of the fort and spits at any Floor, or at the Hero.
_Avoid_: Archer, shooter

Rolling Fort's Hero stands on the top Floor and fires on its own; unlike a hero defense Hero it isn't moved, only upgraded (more damage and health). Flyers skip the Floors and bite the Hero. The run ends when the Hero's health runs out.

**Scrap**:
What every Rolling Fort run pays, for its meters and for each Brute beaten. It's kept between runs and buys Permanent Upgrades. Not the coins zombies drop, which are gone when the run ends.
_Avoid_: Gems, cash

**Permanent Upgrade**:
Something bought once and kept for every later run, in Rolling Fort, Bow Rider and Ice Survive only. Each has 5 levels with rising costs, and all of them can be refunded in full at any time. A run uses the ones owned when it started.
_Avoid_: Perk, talent, skill

**Workshop**:
Where Rolling Fort's Permanent Upgrades are bought, on its start screen: Hero Training, Sharper Tools, Thick Planks, Full Purse, Big Battery and Salvage.

### Coin Bounce

**Coin Bounce**:
Coins bounce in an open-topped Drum and pay each time they hit a Pad; the player spends the cash on more Coins, Merges, Pads, Polish and a Better Press. The game ends when the Goal is earned. Nothing runs out: the clock counts up, and the fastest time is kept.

**Goal**:
$1,000,000, earned in all, in Coin Bounce. It counts everything paid, so spending cash never lowers it.
_Avoid_: Score, target

**Drum**:
The steel tub the Coins bounce in, open at the top. A Coin that hops out falls past it and rides the belt in again.
_Avoid_: Well, bucket, vessel

**Coin**:
One bouncing piece in Coin Bounce: Copper, Gold, Emerald, Sapphire, Ruby, Diamond, Opal or Sunstone, each with its own mark and paying three times the one before. New ones are the kind the Press makes, and the Drum holds up to 12. Not Rolling Fort's coins, which are its money.
_Avoid_: Token, ball

**Lucky Coin**:
Every sixth Coin bought in Coin Bounce, marked with a clover. It pays as much as the best other Coin in the Drum, and never merges. The Drum holds 2.
_Avoid_: Wild, joker

**Press**:
The machine that makes new Coins in Coin Bounce. A Better Press makes them one kind better, up to Diamond, and restamps the older ones to match.
_Avoid_: Mint, factory

**Polish**:
An upgrade in Coin Bounce that makes every Coin pay half its first value more, up to 8 times.

**Merge**:
Turning two Coins of the lowest matching kind into one of the next.
_Avoid_: Combine, fuse

**Pad** (Coin Bounce):
A bar on a wall of the Drum that throws Coins back and pays their value. A game starts with one at the bottom and holds up to 5. The player picks each new one's kind: Plain; Double, which pays twice; Spark, which lights a Coin so the next other Pad pays it three times; or Jackpot, whose every tenth hit pays 15 times. Not a hero defense Pad, which is a circle to stand on.
_Avoid_: Bumper, paddle

### Arena Draft

**Arena Draft**:
The Minigame where the player drafts an Army one Card at a time, then watches it fight a computer Rival's Army on its own. It is one climb up the Ladder; losing a Match ends it. The score is Rivals beaten.

**Ladder**:
The order Rivals are met in Arena Draft: ten named ones, each on a rung, then the Champion. Beating the Champion wins the climb; the Ladder then starts over with everyone tougher.
_Avoid_: Tournament, gauntlet, Level

**Champion**:
Queen Aurel, on the last rung of Arena Draft's Ladder. Both sides have three hearts against her, where other Matches have two.
_Avoid_: Boss (Gate Rush)

**Training**:
The upgrade picked after beating a Rival in Arena Draft, one of three. It makes one unit kind Tougher or Stronger for the rest of the climb.
_Avoid_: Permanent upgrade (those outlast a Run)

**Army**:
The units a side has drafted in Arena Draft, with its upgrades. It carries over and grows from Round to Round. Each Match starts with no units, only Training.
_Avoid_: Squad (Gate Rush), deck

**Card**:
One draft choice in Arena Draft, offered in pairs. It brings a band of one unit kind ("+4 Footmen") or upgrades a kind the Army already has (Tougher: more health; Stronger: more damage or healing).
_Avoid_: Pick (the act of choosing one)

**Rival**:
The computer side in Arena Draft. Each has a name, a face and favorite unit kinds that turn up more often in their Cards. The first three pick at random, the next five pick sensibly, and the last three pick against the player's Army. Early Rivals' units have far less health than the player's, and each new Rival's are hardier than the last's.
_Avoid_: Opponent, AI, enemy

**Round** / **Match**:
A Round is one draft followed by one battle; the side whose Army is wiped out loses a heart, and after 45 seconds the side with more health left wins. A Match lasts until one side has lost all its hearts: two each, or three against the Champion. Three picks start a Match, two come before each later Round, and the side that lost the last Round gets one more.
