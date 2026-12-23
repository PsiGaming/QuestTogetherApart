-- QuestTogetherApart: names and stages of well-known quest chains, read by tools/build-quests.py (hand-written).
-- Each chain is given by its last quest; each stage by its own last quest, in order. Any class's or faction's
-- version of a quest will do: QuestTogetherApart maps it to the version of whoever is looking (the "same step"
-- groups), so one entry serves every class's chain. Chains that unlock an instance are named automatically
-- ("<Instance> attunement"); an entry here replaces that name and adds stages.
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
      -- Each stage ends with one of the class's own hand-ins.
      { name = "An Earnest Proposition to Just Compensation", last = 84163 }, -- Just Compensation
      { name = "Anthion", last = 84179 }, -- Anthion's Parting Words
      { name = "Lord Valthalak's Amulet", last = 84195 }, -- Saving the Best for Last
    },
  },
}
