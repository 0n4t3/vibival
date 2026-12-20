# Difficulty

[Guide home](README.md)

Every world has a difficulty level, picked on the **New world** screen under
its name: **Casual**, **Normal** or **Scarce**. Normal is the game as it is
meant to be played, and it is the default. **The level can't be changed once
the world is made.** Load world shows it after the world's name, as
`[casual]` or `[scarce]`. A Normal world shows no tag.

The same seed makes the same world on every level. Combat is the same on
every level too: the damage animals do and you do, reach, staggering and
blocking with a spear, and a big amphibian's grab, escape roll and drag. So
are the recipes, except for Casual's bow drill.

## Casual

For players who want the swamp without the setbacks that end a run with no
warning.

- **You never trip**, whether you back into something or a hard hit knocks
  you back.
- **No broken bones or sprains**, from hits or from falls.
- **No major bleeds.** Every wound, from any animal and from falls, is at most
  a moderate bleed (a "Deep wound"). Pressure is enough to stop it.
- **Fewer infections.** A scratch or a cut never gets infected. Only a deep
  wound can, and less often.
- **Hunger, thirst and bleeding are 40% slower.** This includes what
  sprinting, swinging and heavy work cost you, and the blood you lose in a big
  amphibian's jaws.
- **Farming is 40% faster.** A crop is grown in 8.4 days (4.2 with compost),
  a planted fern or seed fern grows back in 3 days (1.5 if you feed it
  compost), and a compost basket takes 3, 6 or 9 days. Wild plants, clay
  banks, rotting logs and trees grow back the same as on Normal.
- **Plants, rotting logs and clay banks give twice as much**, including the
  roots of a seed fern you dig up and the fronds from a tree fern.
- **Eogyrinus stays on the bank.** It only turns up along the shore where
  Uranocentrodon live, never inland by puddles and ponds, and guts piles and
  carcasses never draw one. Once it has seen you, it can still chase you
  inland.
- **Light lasts three times as long**: a lit torch, a lit lantern in your bag
  or hung up, and a campfire's fuel.
- **A bow drill from cordage**: two sticks and one cordage, made by hand
  without a workbench and known from the start. The recipe with string is
  still there too.

## Scarce

For a long run where food is hard to come by.

- **Wild ferns and seed ferns don't grow back.** Once you strip a wild fern or
  gather a wild seed fern's seeds, it stays bare. Dig it up and plant its
  spores or roots to grow one that does. Tree ferns still grow back, and they
  are where your early fiber comes from.
- **Farming takes twice as long.** A crop takes 28 days (14 with compost), and
  a planted fern or seed fern grows back in 10 days (5 with compost). A
  compost basket takes as long as on Normal.
- **Half the meat.** Medium and large animals and the big fish you cut up
  give half as many pieces of meat, rounded down: Pulmonoscorpius 1,
  Haptodus 2, Hibbertopterus 2, Arthropleura 4, Edaphosaurus 4, Diadectes 5,
  Eogyrinus 6, Uranocentrodon 10, Ctenodus 2, Orthacanthus 7. Small animals
  you roast whole are the same as on Normal.

## Permadeath

**Permadeath** is a checkbox on the New world screen, separate from the
level, and it can't be changed later either. You can have it on any level,
but not in a debug world: the box is greyed out while **Debug world** is
ticked, because a debug world can save at any time.

Normally, dying sends you back to your last camp save. With permadeath on,
**dying ends the world**:

- The death screen offers only the title screen, not waking at your camp.
- The world stays in Load world as a record, "Died on day N", with a copy of
  the world as it was when you died. It can't be loaded, but you can export
  it (like any world) or delete it. An imported dead world is still a
  record.
- Save and quit still works while you are alive, so you can stop and come
  back later. As always, that save is used up when you load it.

Load world marks a living permadeath world `[permadeath]`.
