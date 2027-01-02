-- QuestTogetherApart: names and stages of well-known quest chains, read by tools/build-quests.py (hand-written).
-- Each chain is given by its last quest; each stage by its own last quest, in order. Any class's or faction's
-- version of a quest will do: QuestTogetherApart maps it to the version of whoever is looking (the "same step"
-- groups), so one entry serves every class's chain. Chains that unlock an instance are named automatically
-- ("<Instance> attunement"); an entry here replaces that name and adds stages.
-- In game a stage is shown as "Part <n>: <name>" and a chain's quests as steps. `part` replaces the number, where
-- players know the chain by other parts than ours (Tier 0.5: one per hand-in for pieces of the set, the first two in one).
return {
  {
    name = "Onyxia's Lair attunement (Alliance)",
    last = 6502, -- Drakefire Amulet
    stages = {
      { name = "Before the Dungeons", last = 4241 }, -- Marshal Windsor
      { name = "The Dungeons", last = 6502 }, -- Drakefire Amulet
    },
  },
  {
    name = "Tier 0.5 set",
    last = 84195, -- Saving the Best for Last (Druid, Alliance; every class's version is mapped)
    stages = {
      { part = "1 & 2", name = "Bracers, Gloves & Belt", last = 84163 }, -- Just Compensation
      { part = "3", name = "Boots, Legs & Shoulders", last = 84179 }, -- Anthion's Parting Words
      { part = "4", name = "Helm & Chest", last = 84195 }, -- Saving the Best for Last
    },
  },
}
