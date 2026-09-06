defmodule Resdayn.Importer.RecordUpserterIntegrationTest do
  @moduledoc """
  Integration tests for RecordUpserter.

  These tests run the actual Resdayn.Importer.Runner to import Morrowind.esm
  and Tribunal.esm, then verify data integrity for resources that have been
  converted to RecordUpserter.
  """
  use Resdayn.IntegrationCase

  alias Resdayn.Importer.RecordUpserter

  # Resources under test
  alias Resdayn.Catalog.Mechanics.{
    GameSetting,
    GlobalVariable,
    Attribute,
    MagicEffect,
    MagicEffectTemplate,
    Script,
    Spell,
    Enchantment
  }

  alias Resdayn.Catalog.Characters.{Skill, Class, Birthsign, Race, BodyPart, Faction}
  alias Resdayn.Catalog.LevelledListEntry
  alias Resdayn.Catalog.Assets.{Sound, Light, SoundGenerator}

  alias Resdayn.Catalog.Items.{
    Book,
    Weapon,
    MiscellaneousItem,
    Armor,
    Clothing,
    Ingredient,
    Potion,
    Tool,
    ItemLevelledList
  }

  alias Resdayn.Catalog.World.{
    Activator,
    Door,
    Container,
    Region,
    Creature,
    CreatureLevelledList,
    NPC,
    ReferencableObject
  }

  setup_all do
    # Ensure parsed records are cached for re-import tests
    _ = get_morrowind_records()
    :ok
  end

  # =============================================================================
  # Phase 1a: Simple Resources (no Referencable extension)
  # =============================================================================

  describe "GameSetting" do
    test "imports correct count" do
      count = Ash.count!(GameSetting, tenant: tenant())
      assert count == 1521
    end

    test "imports string values correctly" do
      setting = Ash.get!(GameSetting, "sMonthMorningstar", tenant: tenant())
      assert setting.value == %Ash.Union{type: :string, value: "Morning Star"}
      assert setting.source_file_ids == ["Morrowind.esm"]
    end

    test "imports integer values correctly" do
      setting = Ash.get!(GameSetting, "iMaxActivateDist", tenant: tenant())
      assert setting.value == %Ash.Union{type: :integer, value: 192}
    end

    test "imports float values correctly" do
      setting = Ash.get!(GameSetting, "fMagicItemRechargePerSecond", tenant: tenant())
      assert setting.value == %Ash.Union{type: :float, value: 0.05}
    end
  end

  describe "Attribute" do
    test "imports all 8 attributes" do
      count = Ash.count!(Attribute, tenant: tenant())
      assert count == 8
    end

    test "imports attribute names correctly" do
      expected = [
        {0, "Strength"},
        {1, "Intelligence"},
        {2, "Willpower"},
        {3, "Agility"},
        {4, "Speed"},
        {5, "Endurance"},
        {6, "Personality"},
        {7, "Luck"}
      ]

      actual = Ash.read!(Attribute, tenant: tenant())

      for {id, name} <- expected do
        attr = Enum.find(actual, &(&1.id == id))
        assert attr != nil
        assert attr.name == name
        assert attr.source_file_ids == ["Morrowind.esm"]
      end
    end
  end

  describe "GlobalVariable" do
    test "imports correct count" do
      count = Ash.count!(GlobalVariable, tenant: tenant())
      assert count == 106
    end

    test "imports integer values correctly" do
      setting = Ash.get!(GlobalVariable, "NPCVoiceDistance", tenant: tenant())
      assert setting.value == %Ash.Union{type: :integer, value: 750}
      assert setting.source_file_ids == ["Morrowind.esm"]
    end

    test "imports float values correctly" do
      setting = Ash.get!(GlobalVariable, "GameHour", tenant: tenant())
      assert setting.value == %Ash.Union{type: :float, value: 9.0}
    end
  end

  describe "Skill" do
    test "imports all 27 skills" do
      count = Ash.count!(Skill, tenant: tenant())
      assert count == 27
    end

    test "imports skill data correctly" do
      # Block skill
      skill = Ash.get!(Skill, 0, tenant: tenant())
      assert skill.name == "Block"
      assert skill.specialization == :combat
      # Agility
      assert skill.attribute_id == 3
      assert length(skill.uses) == 4
      assert skill.source_file_ids == ["Morrowind.esm"]
    end
  end

  describe "Script" do
    test "imports correct count" do
      count = Ash.count!(Script, tenant: tenant())
      assert count == 883
    end

    test "imports script data correctly" do
      script = Ash.get!(Script, "ajiraScript", tenant: tenant())
      assert String.starts_with?(script.text, "Begin ajiraScript\n\nshort doOnce")
      assert script.local_variables == ["doOnce", "gemInDesk", "NoLore"]
      assert script.start_script == false
      assert script.source_file_ids == ["Morrowind.esm"]
    end
  end

  describe "MagicEffectTemplate" do
    test "imports all magic effect templates" do
      count = Ash.count!(MagicEffectTemplate, tenant: tenant())
      assert count == 138
    end

    test "imports magic effect template data correctly" do
      template = Ash.get!(MagicEffectTemplate, 14, tenant: tenant())

      assert template.game_setting_id == Ash.CiString.new("sEffectFireDamage")
      assert template.base_cost == 5
      assert template.icon_filename == "s\\Tx_S_fire_damage.tga"
      assert template.color == "#FD8842"
      assert template.source_file_ids == ["Morrowind.esm"]

      assert String.starts_with?(
               template.description,
               "This spell effect produces a manifestation of elemental fire."
             )
    end
  end

  describe "MagicEffect" do
    test "imports unique magic effect combinations" do
      # MagicEffect represents unique (template_id, skill_id, attribute_id) combinations
      # from all sources (ingredients, potions, spells, enchantments)
      count = Ash.count!(MagicEffect, tenant: tenant())
      assert count > 138, "Should have more unique combinations than base templates"
    end

    test "imports magic effect data correctly" do
      # Fire Damage has template_id 14, no skill or attribute
      effect = Ash.get!(MagicEffect, "14::", tenant: tenant())

      assert effect.template_id == 14
      assert effect.skill_id == nil
      assert effect.attribute_id == nil
    end

    test "imports skill-based magic effect correctly" do
      # Fortify Skill (21) with Alchemy skill (15)
      effect = Ash.get!(MagicEffect, "21:15:", tenant: tenant())

      assert effect.template_id == 21
      assert effect.skill_id == 15
      assert effect.attribute_id == nil
    end

    test "imports attribute-based magic effect correctly" do
      # Fortify Attribute (79) with Strength attribute (0)
      effect = Ash.get!(MagicEffect, "79::0", tenant: tenant())

      assert effect.template_id == 79
      assert effect.skill_id == nil
      assert effect.attribute_id == 0
    end
  end

  describe "Class" do
    test "imports correct count" do
      count = Ash.count!(Class, tenant: tenant())
      assert count == 82
    end

    test "imports class data correctly" do
      class = Ash.get!(Class, "Warrior", tenant: tenant())
      assert class.name == "Warrior"
      assert class.specialization == :combat
      assert class.playable == true
      assert class.attribute1_id == 0
      assert class.attribute2_id == 5
      assert class.source_file_ids == ["Morrowind.esm"]

      assert String.starts_with?(
               class.description,
               "Warriors are the professional men-at-arms"
             )
    end

    test "imports services_offered correctly" do
      # Find a class with services
      classes = Ash.read!(Class, tenant: tenant())
      service_class = Enum.find(classes, fn c -> length(c.services_offered) > 0 end)

      if service_class do
        assert is_list(service_class.services_offered)
      end
    end
  end

  describe "ClassSkill" do
    test "imports correct count" do
      count = Ash.count!(Resdayn.Catalog.Characters.Class.Skill, tenant: tenant())
      # 82 classes * 10 skills each (5 major + 5 minor) = 820
      assert count == 820
    end

    test "imports class skill data correctly" do
      require Ash.Query

      skills =
        Resdayn.Catalog.Characters.Class.Skill
        |> Ash.Query.filter(class_id == "Warrior")
        |> Ash.read!(tenant: tenant())

      assert length(skills) == 10

      major_skills = Enum.filter(skills, fn s -> s.category == :major end)
      minor_skills = Enum.filter(skills, fn s -> s.category == :minor end)

      assert length(major_skills) == 5
      assert length(minor_skills) == 5
      assert Enum.all?(skills, fn s -> s.source_file_ids == ["Morrowind.esm"] end)
    end
  end

  describe "Birthsign" do
    test "imports correct count" do
      count = Ash.count!(Birthsign, tenant: tenant())
      assert count == 13
    end

    test "imports birthsign data correctly" do
      birthsign = Ash.get!(Birthsign, "Fay", tenant: tenant())
      assert birthsign.name == "The Mage"
      assert birthsign.description == "Constellation of The Mage with a Prime Aspect of Masser."
      assert birthsign.artwork_filename == "Birthsigns\\Tx_birth_mage.tga"
      assert birthsign.source_file_ids == ["Morrowind.esm"]
    end

    test "imports spells embedded array correctly" do
      birthsign = Ash.get!(Birthsign, "Fay", tenant: tenant())
      assert is_list(birthsign.spells)
      assert length(birthsign.spells) == 1
      assert hd(birthsign.spells).spell_id == Ash.CiString.new("fay ability")
    end
  end

  # =============================================================================
  # Phase 1a continued: Resources with embedded types
  # =============================================================================

  describe "Spell" do
    test "imports correct count" do
      count = Ash.count!(Spell, tenant: tenant())
      # 1033 in file, minus 1 duplicate that gets filtered
      assert count == 1032
    end

    test "imports spell data correctly" do
      spell = Ash.get!(Spell, "fireball", tenant: tenant())
      assert spell.name == "Fireball"
      assert spell.type == :spell
      assert spell.cost > 0
      assert spell.source_file_ids == ["Morrowind.esm"]
    end

    test "imports spell effects correctly" do
      spell = Ash.get!(Spell, "fireball", load: [:effects], tenant: tenant())
      assert is_list(spell.effects)
      assert length(spell.effects) > 0

      effect = hd(spell.effects)
      assert effect.magic_effect_id != nil
      assert effect.range != nil
      assert effect.duration != nil
      assert effect.magnitude != nil
    end

    test "imports spell_flags correctly" do
      spells = Ash.read!(Spell, tenant: tenant())
      autocalc_spell = Enum.find(spells, fn s -> :autocalc in s.spell_flags end)
      assert autocalc_spell != nil
    end
  end

  describe "Enchantment" do
    test "imports correct count" do
      count = Ash.count!(Enchantment, tenant: tenant())
      assert count == 753
    end

    test "imports enchantment data correctly" do
      enchantment = Ash.get!(Enchantment, "bonebiter", tenant: tenant())
      assert enchantment.type == :cast_on_strike
      assert enchantment.cost >= 0
      assert enchantment.charge >= 0
      assert enchantment.source_file_ids == ["Morrowind.esm"]
    end

    test "imports enchantment effects correctly" do
      enchantment = Ash.get!(Enchantment, "bonebiter", load: [:effects], tenant: tenant())
      assert is_list(enchantment.effects)
      assert length(enchantment.effects) > 0

      effect = hd(enchantment.effects)
      assert effect.magic_effect_id != nil
      assert effect.range != nil
    end
  end

  # =============================================================================
  # Phase 1b: Referencable Resources
  # =============================================================================

  describe "Activator (Referencable)" do
    test "imports correct count" do
      count = Ash.count!(Activator, tenant: tenant())
      assert count == 872
    end

    test "imports activator data correctly" do
      activator = Ash.get!(Activator, "tavern sign", tenant: tenant())
      assert activator.name == "Imperial Tavern"
      assert activator.nif_model_filename == "x\\Furn_sign_inn_01.NIF"
      assert activator.script_id == Ash.CiString.new("SignRotate")
      assert activator.source_file_ids == ["Morrowind.esm"]
    end

    test "creates corresponding ReferencableObject" do
      ref_obj = Ash.get!(ReferencableObject, "tavern sign", tenant: tenant())
      assert ref_obj.type == :activator
    end

    test "imports all activators with ReferencableObject entries" do
      activator_count = Ash.count!(Activator, tenant: tenant())

      ref_count =
        Ash.count!(ReferencableObject, query: [filter: [type: :activator]], tenant: tenant())

      assert activator_count == ref_count,
             "Activator count (#{activator_count}) should match ReferencableObject count (#{ref_count})"
    end
  end

  describe "Light (Referencable)" do
    test "imports correct count" do
      count = Ash.count!(Light, tenant: tenant())
      assert count == 614
    end

    test "imports light data correctly" do
      light = Ash.get!(Light, "light_torch_01", tenant: tenant())
      assert light.nif_model_filename == "l\\Light_torch_01.NIF"
      assert light.radius == 256
      assert light.color == "#F58C28"
      assert light.time == -1
      assert light.value == 0
      assert light.weight == 0.0
      assert light.sound_id == Ash.CiString.new("Fire 40")
      assert light.source_file_ids == ["Morrowind.esm"]
    end

    test "imports light_flags correctly" do
      light = Ash.get!(Light, "light_torch_01", tenant: tenant())
      assert is_list(light.light_flags)
      assert :dynamic in light.light_flags
      assert :fire in light.light_flags
      assert :flicker_slow in light.light_flags
    end

    test "creates corresponding ReferencableObject" do
      ref_obj = Ash.get!(ReferencableObject, "light_torch_01", tenant: tenant())
      assert ref_obj.type == :light
    end

    test "imports all lights with ReferencableObject entries" do
      light_count = Ash.count!(Light, tenant: tenant())

      ref_count =
        Ash.count!(ReferencableObject, query: [filter: [type: :light]], tenant: tenant())

      assert light_count == ref_count,
             "Light count (#{light_count}) should match ReferencableObject count (#{ref_count})"
    end
  end

  describe "Door (Referencable)" do
    test "imports correct count" do
      count = Ash.count!(Door, tenant: tenant())
      assert count == 189
    end

    test "imports door data correctly" do
      door = Ash.get!(Door, "PrisonMarker", tenant: tenant())
      assert door.nif_model_filename == "Marker_Prison.nif"
      assert door.source_file_ids == ["Morrowind.esm"]
    end

    test "creates corresponding ReferencableObject" do
      ref_obj = Ash.get!(ReferencableObject, "PrisonMarker", tenant: tenant())
      assert ref_obj.type == :door
    end

    test "imports all doors with ReferencableObject entries" do
      door_count = Ash.count!(Door, tenant: tenant())
      ref_count = Ash.count!(ReferencableObject, query: [filter: [type: :door]], tenant: tenant())

      assert door_count == ref_count,
             "Door count (#{door_count}) should match ReferencableObject count (#{ref_count})"
    end
  end

  describe "Sound" do
    test "imports correct count" do
      count = Ash.count!(Sound, tenant: tenant())
      assert count == 502
    end

    test "imports sound data correctly" do
      sound = Ash.get!(Sound, "Fire", tenant: tenant())
      assert sound.filename == "Fx\\envrn\\fire.wav"
      assert sound.volume == 204
      assert sound.range == %{min: 2, max: 15}
      assert sound.source_file_ids == ["Morrowind.esm"]
    end

    # Nothing in the game data names a SOUN or SNDG at a reference site — not a cell
    # reference, inventory item, or levelled list entry. They are referenced only
    # through typed foreign keys, so they register no referencable objects.
    test "sounds and sound generators are not referencable" do
      %{rows: [[count]]} =
        Resdayn.Repo.query!(
          "SELECT count(*) FROM #{tenant()}.referencable_objects WHERE type IN ('sound', 'sound_generator')"
        )

      assert count == 0
    end
  end

  describe "Book (Referencable)" do
    test "imports correct count" do
      count = Ash.count!(Book, tenant: tenant())
      assert count == 599
    end

    test "imports book data correctly" do
      book = Ash.get!(Book, "BookSkill_Enchant1", tenant: tenant())
      assert book.name == "Feyfolken I"
      assert book.value == 300
      assert book.weight == Decimal.new("4.0")
      assert book.skill_id == 9
      assert book.scroll == false
      assert book.source_file_ids == ["Morrowind.esm"]
    end

    test "creates corresponding ReferencableObject" do
      ref_obj = Ash.get!(ReferencableObject, "BookSkill_Enchant1", tenant: tenant())
      assert ref_obj.type == :book
    end

    test "imports all books with ReferencableObject entries" do
      book_count = Ash.count!(Book, tenant: tenant())
      ref_count = Ash.count!(ReferencableObject, query: [filter: [type: :book]], tenant: tenant())

      assert book_count == ref_count,
             "Book count (#{book_count}) should match ReferencableObject count (#{ref_count})"
    end
  end

  describe "Weapon (Referencable)" do
    test "imports correct count" do
      count = Ash.count!(Weapon, tenant: tenant())
      assert count == 548
    end

    test "imports weapon data correctly" do
      weapon = Ash.get!(Weapon, "iron dagger", tenant: tenant())
      assert weapon.name == "Iron Dagger"
      assert weapon.type == :short_blade
      assert weapon.value > 0
      assert weapon.source_file_ids == ["Morrowind.esm"]
    end

    test "imports weapon magnitude ranges correctly" do
      weapon = Ash.get!(Weapon, "iron dagger", tenant: tenant())
      assert Map.has_key?(weapon.chop_magnitude, :min)
      assert Map.has_key?(weapon.chop_magnitude, :max)
      assert Map.has_key?(weapon.slash_magnitude, :min)
      assert Map.has_key?(weapon.thrust_magnitude, :min)
    end

    test "creates corresponding ReferencableObject" do
      ref_obj = Ash.get!(ReferencableObject, "iron dagger", tenant: tenant())
      assert ref_obj.type == :weapon
    end

    test "imports all weapons with ReferencableObject entries" do
      weapon_count = Ash.count!(Weapon, tenant: tenant())

      ref_count =
        Ash.count!(ReferencableObject, query: [filter: [type: :weapon]], tenant: tenant())

      assert weapon_count == ref_count,
             "Weapon count (#{weapon_count}) should match ReferencableObject count (#{ref_count})"
    end
  end

  describe "MiscellaneousItem (Referencable)" do
    test "imports correct count" do
      count = Ash.count!(MiscellaneousItem, tenant: tenant())
      assert count == 565
    end

    test "imports miscellaneous item data correctly" do
      item = Ash.get!(MiscellaneousItem, "Gold_001", tenant: tenant())
      assert item.name == "Gold"
      assert item.value == 1
      assert item.weight == Decimal.new("0.0")
      assert item.source_file_ids == ["Morrowind.esm"]
    end

    test "creates corresponding ReferencableObject" do
      ref_obj = Ash.get!(ReferencableObject, "Gold_001", tenant: tenant())
      assert ref_obj.type == :miscellaneous_item
    end

    test "imports all miscellaneous items with ReferencableObject entries" do
      misc_count = Ash.count!(MiscellaneousItem, tenant: tenant())

      ref_count =
        Ash.count!(ReferencableObject,
          query: [filter: [type: :miscellaneous_item]],
          tenant: tenant()
        )

      assert misc_count == ref_count,
             "MiscellaneousItem count (#{misc_count}) should match ReferencableObject count (#{ref_count})"
    end
  end

  describe "Armor (Referencable)" do
    test "imports correct count" do
      count = Ash.count!(Armor, tenant: tenant())
      assert count == 340
    end

    test "imports armor data correctly" do
      armor = Ash.get!(Armor, "chitin cuirass", tenant: tenant())
      assert armor.name == "Chitin Cuirass"
      assert armor.type == :cuirass
      assert armor.value == 45
      assert armor.armor_rating == 10
      assert armor.health == 300
      assert armor.source_file_ids == ["Morrowind.esm", "Tribunal.esm"]
    end

    test "imports armor class correctly" do
      armor = Ash.get!(Armor, "chitin cuirass", tenant: tenant())
      assert armor.class in [:light, :medium, :heavy]
    end

    test "creates corresponding ReferencableObject" do
      ref_obj = Ash.get!(ReferencableObject, "chitin cuirass", tenant: tenant())
      assert ref_obj.type == :armor
    end

    test "imports all armor with ReferencableObject entries" do
      armor_count = Ash.count!(Armor, tenant: tenant())

      ref_count =
        Ash.count!(ReferencableObject, query: [filter: [type: :armor]], tenant: tenant())

      assert armor_count == ref_count,
             "Armor count (#{armor_count}) should match ReferencableObject count (#{ref_count})"
    end
  end

  describe "Clothing (Referencable)" do
    test "imports correct count" do
      count = Ash.count!(Clothing, tenant: tenant())
      assert count == 540
    end

    test "imports clothing data correctly" do
      clothing = Ash.get!(Clothing, "templar belt", tenant: tenant())
      assert clothing.name == "Imperial Templar Belt"
      assert clothing.type == :belt
      assert clothing.value == 4
      assert clothing.source_file_ids == ["Morrowind.esm"]
    end

    test "creates corresponding ReferencableObject" do
      ref_obj = Ash.get!(ReferencableObject, "templar belt", tenant: tenant())
      assert ref_obj.type == :clothing
    end

    test "imports all clothing with ReferencableObject entries" do
      clothing_count = Ash.count!(Clothing, tenant: tenant())

      ref_count =
        Ash.count!(ReferencableObject, query: [filter: [type: :clothing]], tenant: tenant())

      assert clothing_count == ref_count,
             "Clothing count (#{clothing_count}) should match ReferencableObject count (#{ref_count})"
    end
  end

  describe "Ingredient (Referencable)" do
    test "imports correct count" do
      count = Ash.count!(Ingredient, tenant: tenant())
      assert count == 106
    end

    test "imports ingredient data correctly" do
      ingredient = Ash.get!(Ingredient, "ingred_dreugh_wax_01", tenant: tenant())
      assert ingredient.name == "Dreugh Wax"
      assert ingredient.value == 100
      assert ingredient.source_file_ids == ["Morrowind.esm"]
    end

    test "imports ingredient effects via many-to-many relationship correctly" do
      ingredient =
        Ingredient
        |> Ash.get!("ingred_dreugh_wax_01",
          load: [:ingredient_effects, :magic_effects],
          tenant: tenant()
        )

      assert is_list(ingredient.ingredient_effects)
      assert length(ingredient.ingredient_effects) == 4

      # Check the join table records
      effect = hd(ingredient.ingredient_effects)
      assert effect.ingredient_id == Ash.CiString.new("ingred_dreugh_wax_01")
      assert is_binary(to_string(effect.magic_effect_id))

      # Check the many-to-many relationship also works
      assert length(ingredient.magic_effects) == 4
    end

    test "creates corresponding ReferencableObject" do
      ref_obj = Ash.get!(ReferencableObject, "ingred_dreugh_wax_01", tenant: tenant())
      assert ref_obj.type == :ingredient
    end

    test "imports all ingredients with ReferencableObject entries" do
      ingredient_count = Ash.count!(Ingredient, tenant: tenant())

      ref_count =
        Ash.count!(ReferencableObject, query: [filter: [type: :ingredient]], tenant: tenant())

      assert ingredient_count == ref_count,
             "Ingredient count (#{ingredient_count}) should match ReferencableObject count (#{ref_count})"
    end
  end

  describe "Potion (Referencable)" do
    test "imports correct count" do
      count = Ash.count!(Potion, tenant: tenant())
      assert count == 263
    end

    test "imports potion data correctly" do
      potion = Ash.get!(Potion, "potion_skooma_01", tenant: tenant())
      assert potion.name == "Skooma"
      assert potion.value == 500
      assert potion.source_file_ids == ["Morrowind.esm"]
    end

    test "imports potion effects correctly" do
      potion = Ash.get!(Potion, "potion_skooma_01", load: [:effects], tenant: tenant())
      assert is_list(potion.effects)
      assert length(potion.effects) == 4

      effect = hd(potion.effects)
      assert effect.magic_effect_id != nil
      assert effect.magnitude != nil
    end

    test "creates corresponding ReferencableObject" do
      ref_obj = Ash.get!(ReferencableObject, "potion_skooma_01", tenant: tenant())
      assert ref_obj.type == :potion
    end

    test "imports all potions with ReferencableObject entries" do
      potion_count = Ash.count!(Potion, tenant: tenant())

      ref_count =
        Ash.count!(ReferencableObject, query: [filter: [type: :potion]], tenant: tenant())

      assert potion_count == ref_count,
             "Potion count (#{potion_count}) should match ReferencableObject count (#{ref_count})"
    end
  end

  describe "Tool (Referencable)" do
    test "imports correct count" do
      count = Ash.count!(Tool, tenant: tenant())
      # 6 repair items + 6 lockpicks + 6 probes = 18 total
      assert count == 18
    end

    test "imports tool data correctly" do
      tools = Ash.read!(Tool, tenant: tenant())
      probe = Enum.find(tools, fn t -> t.type == :probe end)

      assert probe != nil
      assert probe.name != nil
      assert probe.source_file_ids == ["Morrowind.esm"]
    end

    test "creates corresponding ReferencableObject entries" do
      tool_count = Ash.count!(Tool, tenant: tenant())
      ref_count = Ash.count!(ReferencableObject, query: [filter: [type: :tool]], tenant: tenant())

      assert tool_count == ref_count,
             "Tool count (#{tool_count}) should match ReferencableObject count (#{ref_count})"
    end
  end

  describe "AlchemyApparatus (Referencable)" do
    test "imports correct count" do
      count = Ash.count!(Resdayn.Catalog.Items.AlchemyApparatus, tenant: tenant())
      assert count == 22
    end

    test "imports alchemy apparatus data correctly" do
      apparatus =
        Ash.get!(Resdayn.Catalog.Items.AlchemyApparatus, "apparatus_a_mortar_01",
          tenant: tenant()
        )

      assert apparatus.name == "Apprentice's Mortar and Pestle"
      assert apparatus.type == :mortar_and_pestle
      assert apparatus.quality == 0.5
      assert apparatus.source_file_ids == ["Morrowind.esm"]
    end

    test "creates corresponding ReferencableObject" do
      apparatus_count = Ash.count!(Resdayn.Catalog.Items.AlchemyApparatus, tenant: tenant())

      ref_count =
        Ash.count!(ReferencableObject,
          query: [filter: [type: :alchemy_apparatus]],
          tenant: tenant()
        )

      assert apparatus_count == ref_count,
             "AlchemyApparatus count (#{apparatus_count}) should match ReferencableObject count (#{ref_count})"
    end
  end

  describe "Race" do
    test "imports correct count" do
      count = Ash.count!(Race, tenant: tenant())
      assert count == 10
    end

    test "imports race data correctly" do
      race = Ash.get!(Race, "Redguard", tenant: tenant())
      assert race.name == "Redguard"
      assert race.playable == true
      assert race.beast == false
      assert race.source_file_ids == ["Morrowind.esm"]
    end

    test "imports male_stats embedded type correctly" do
      race = Ash.get!(Race, "Redguard", tenant: tenant())
      assert race.male_stats != nil
      assert race.male_stats.height == 1.02
      assert race.male_stats.weight == 1.1
      assert is_list(race.male_stats.starting_attributes)
    end

    test "imports female_stats embedded type correctly" do
      race = Ash.get!(Race, "Redguard", tenant: tenant())
      assert race.female_stats != nil
      assert race.female_stats.height == 1.0
      assert race.female_stats.weight == 1.0
    end

    test "imports special_spells embedded array correctly" do
      race = Ash.get!(Race, "Redguard", tenant: tenant())
      assert is_list(race.special_spells)
      assert length(race.special_spells) == 3
    end
  end

  describe "BodyPart" do
    test "imports correct count" do
      count = Ash.count!(BodyPart, tenant: tenant())
      assert count == 1219
    end

    test "imports body part data correctly" do
      parts = Ash.read!(BodyPart, tenant: tenant())

      part =
        Enum.find(parts, fn p -> p.race_id == Ash.CiString.new("Breton") and p.type == :hair end)

      assert part != nil
      assert part.equipment_type == :skin
      assert part.source_file_ids == ["Morrowind.esm"]
    end
  end

  describe "Faction" do
    test "imports correct count" do
      count = Ash.count!(Faction, tenant: tenant())
      assert count == 25
    end

    test "imports faction data correctly" do
      faction = Ash.get!(Faction, "Redoran", tenant: tenant())
      assert faction.name == "Great House Redoran"
      assert faction.hidden == false
      assert faction.attribute1_id == 5
      assert faction.attribute2_id == 0
      assert faction.source_file_ids == ["Morrowind.esm"]
    end

    test "imports faction ranks embedded array correctly" do
      faction = Ash.get!(Faction, "Redoran", tenant: tenant())
      assert is_list(faction.ranks)
      assert length(faction.ranks) == 10

      first_rank = hd(faction.ranks)
      assert first_rank.name == "Hireling"
    end
  end

  describe "SoundGenerator" do
    test "imports correct count" do
      count = Ash.count!(SoundGenerator, tenant: tenant())
      assert count == 231
    end

    test "imports sound generator data correctly" do
      sound_gen = Ash.get!(SoundGenerator, "DEFAULT0001", tenant: tenant())
      assert sound_gen.sound_id == Ash.CiString.new("FootBareRight")
      assert sound_gen.sound_type == :right_foot
      assert sound_gen.source_file_ids == ["Morrowind.esm"]
    end
  end

  describe "Container (Referencable)" do
    test "imports correct count" do
      count = Ash.count!(Container, tenant: tenant())
      assert count == 945
    end

    test "imports container data correctly" do
      container = Ash.get!(Container, "LootBag", tenant: tenant())
      assert container.name == "Overflow Loot Bag"
      assert container.nif_model_filename == "o\\LootBag.NIF"
      assert container.capacity == 0.0
      assert container.source_file_ids == ["Morrowind.esm"]
    end

    test "creates corresponding ReferencableObject" do
      ref_obj = Ash.get!(ReferencableObject, "LootBag", tenant: tenant())
      assert ref_obj.type == :container
    end

    test "imports all containers with ReferencableObject entries" do
      container_count = Ash.count!(Container, tenant: tenant())

      ref_count =
        Ash.count!(ReferencableObject, query: [filter: [type: :container]], tenant: tenant())

      assert container_count == ref_count,
             "Container count (#{container_count}) should match ReferencableObject count (#{ref_count})"
    end
  end

  describe "Region" do
    test "imports correct count" do
      count = Ash.count!(Region, tenant: tenant())
      assert count == 10
    end

    test "imports region data correctly" do
      region = Ash.get!(Region, "Bitter Coast Region", tenant: tenant())
      assert region.name == "Bitter Coast Region"
      assert region.map_color == "#2227FF"
      assert region.disturb_sleep_creature_id == Ash.CiString.new("ex_bittercoast_sleep")
      assert region.source_file_ids == ["Morrowind.esm"]
    end

    test "imports weather embedded type correctly" do
      region = Ash.get!(Region, "Bitter Coast Region", tenant: tenant())
      assert region.weather != nil
      assert region.weather.clear == 10
      assert region.weather.cloudy == 60
    end

    test "imports sounds embedded array correctly" do
      region = Ash.get!(Region, "Bitter Coast Region", tenant: tenant())
      assert is_list(region.sounds)
      assert length(region.sounds) > 0

      sound = hd(region.sounds)
      assert Map.has_key?(sound, :sound_id)
      assert Map.has_key?(sound, :chance)
    end
  end

  describe "ItemLevelledList (Referencable)" do
    test "imports correct count" do
      count = Ash.count!(ItemLevelledList, tenant: tenant())
      assert count == 239
    end

    test "imports item levelled list data correctly" do
      list = Ash.get!(ItemLevelledList, "random_pos", tenant: tenant())
      assert list.chance_none == 5
      assert list.for_each_item == true
      assert list.source_file_ids == ["Morrowind.esm"]
    end

    test "imports entries correctly" do
      list = Ash.get!(ItemLevelledList, "random_pos", tenant: tenant())

      assert Enum.all?(list.entries, &(&1.player_level == 1))

      assert list.entries |> Enum.map(&to_string(&1.object_ref_id)) |> Enum.sort() == [
               "Gold_001",
               "Misc_Com_Pitcher_Metal_01",
               "Misc_Com_Redware_Cup",
               "Misc_SoulGem_Petty",
               "misc_com_basket_02",
               "misc_com_bottle_10",
               "misc_com_bottle_15",
               "misc_com_bottle_15",
               "misc_com_metal_goblet_01",
               "misc_com_metal_goblet_01",
               "misc_com_plate_01",
               "misc_com_redware_vase",
               "misc_com_wood_bowl_04",
               "misc_com_wood_cup_01",
               "misc_com_wood_spoon_02",
               "sc_paper plain"
             ]
    end

    test "creates corresponding ReferencableObject" do
      ref_obj = Ash.get!(ReferencableObject, "random_pos", tenant: tenant())
      assert ref_obj.type == :item_levelled_list
    end

    test "imports all item levelled lists with ReferencableObject entries" do
      list_count = Ash.count!(ItemLevelledList, tenant: tenant())

      ref_count =
        Ash.count!(ReferencableObject,
          query: [filter: [type: :item_levelled_list]],
          tenant: tenant()
        )

      assert list_count == ref_count,
             "ItemLevelledList count (#{list_count}) should match ReferencableObject count (#{ref_count})"
    end
  end

  describe "CreatureLevelledList (Referencable)" do
    test "imports correct count" do
      count = Ash.count!(CreatureLevelledList, tenant: tenant())
      assert count == 121
    end

    test "imports creature levelled list data correctly" do
      list = Ash.get!(CreatureLevelledList, "l_vamp_cattle", tenant: tenant())
      assert list.chance_none == 0
      assert list.from_all_lower_levels == true
      assert list.source_file_ids == ["Morrowind.esm"]
    end

    # Every entry here is an NPC, not a creature — LEVC is a hostile actor spawn
    # list, which is why the entry type is shared rather than creature-specific.
    test "imports entries correctly" do
      list = Ash.get!(CreatureLevelledList, "l_vamp_cattle", tenant: tenant())

      assert Enum.all?(list.entries, &(&1.player_level == 1))

      assert list.entries |> Enum.map(&to_string(&1.object_ref_id)) |> Enum.sort() == [
               "cattle_arg_f01",
               "cattle_arg_f02",
               "cattle_kha_f01",
               "cattle_kha_f02"
             ]
    end

    test "both levelled list types share one entry resource" do
      item = Ash.get!(ItemLevelledList, "random_pos", tenant: tenant())
      creature = Ash.get!(CreatureLevelledList, "l_vamp_cattle", tenant: tenant())

      assert %LevelledListEntry{} = hd(item.entries)
      assert %LevelledListEntry{} = hd(creature.entries)
    end

    test "creates corresponding ReferencableObject" do
      ref_obj = Ash.get!(ReferencableObject, "l_vamp_cattle", tenant: tenant())
      assert ref_obj.type == :creature_levelled_list
    end

    test "imports all creature levelled lists with ReferencableObject entries" do
      list_count = Ash.count!(CreatureLevelledList, tenant: tenant())

      ref_count =
        Ash.count!(ReferencableObject,
          query: [filter: [type: :creature_levelled_list]],
          tenant: tenant()
        )

      assert list_count == ref_count,
             "CreatureLevelledList count (#{list_count}) should match ReferencableObject count (#{ref_count})"
    end
  end

  describe "Creature (Referencable)" do
    test "imports correct count" do
      count = Ash.count!(Creature, tenant: tenant())
      assert count == 323
    end

    test "imports creature data correctly" do
      creatures = Ash.read!(Creature, tenant: tenant())
      creature = Enum.find(creatures, fn c -> c.name == "Rat" end)

      assert creature != nil
      assert creature.type in [:creature, :daedra, :undead, :humanoid]
      assert creature.source_file_ids == ["Morrowind.esm"]
    end

    test "imports creature attributes embedded array correctly" do
      creatures = Ash.read!(Creature, tenant: tenant())
      creature = Enum.find(creatures, fn c -> length(c.attributes) > 0 end)

      assert creature != nil
      assert is_list(creature.attributes)

      attr = hd(creature.attributes)
      assert Map.has_key?(attr, :attribute_id)
      assert Map.has_key?(attr, :value)
    end

    test "creates corresponding ReferencableObject" do
      creatures = Ash.read!(Creature, tenant: tenant())
      creature = hd(creatures)

      ref_obj = Ash.get!(ReferencableObject, creature.id, tenant: tenant())
      assert ref_obj.type == :creature
    end

    test "imports all creatures with ReferencableObject entries" do
      creature_count = Ash.count!(Creature, tenant: tenant())

      ref_count =
        Ash.count!(ReferencableObject, query: [filter: [type: :creature]], tenant: tenant())

      assert creature_count == ref_count,
             "Creature count (#{creature_count}) should match ReferencableObject count (#{ref_count})"
    end
  end

  describe "NPC (Referencable)" do
    test "imports correct count" do
      count = Ash.count!(NPC, tenant: tenant())
      # 2826 total minus 1 for "player" which is filtered out
      assert count == 2825
    end

    test "imports npc data correctly" do
      npc = Ash.get!(NPC, "todd", tenant: tenant())
      assert npc.name == "Todd's Super Tester Guy"
      assert npc.level == 35
      assert npc.race_id == Ash.CiString.new("Dark Elf")
      assert npc.class_id == Ash.CiString.new("Guard")
      assert npc.faction_id == Ash.CiString.new("Blades")
      assert npc.gold == 10000
      assert npc.source_file_ids == ["Morrowind.esm"]
    end

    test "imports npc attributes embedded array correctly" do
      npc = Ash.get!(NPC, "todd", tenant: tenant())
      assert is_list(npc.attributes)
      assert length(npc.attributes) == 8

      attr = Enum.find(npc.attributes, fn a -> a.attribute_id == 0 end)
      assert attr != nil
      assert attr.value == 100
    end

    test "imports npc skill_values relationship correctly" do
      npc = Ash.get!(NPC, "todd", load: [:skill_values], tenant: tenant())
      assert is_list(npc.skill_values)
      assert length(npc.skill_values) == 27

      skill_value = Enum.find(npc.skill_values, fn s -> s.skill_id == 0 end)
      assert skill_value != nil
      assert skill_value.value == 86
    end

    test "imports npc_flags correctly" do
      npc = Ash.get!(NPC, "todd", tenant: tenant())
      assert is_list(npc.npc_flags)
      # todd has no flags set (autocalc: false, respawn: false, essential: false, female: false)
      assert npc.npc_flags == []
    end

    test "imports alert embedded type correctly" do
      npc = Ash.get!(NPC, "todd", tenant: tenant())
      assert npc.alert != nil
      assert npc.alert.fight == 30
      assert npc.alert.alarm == 100
    end

    test "creates corresponding ReferencableObject" do
      ref_obj = Ash.get!(ReferencableObject, "todd", tenant: tenant())
      assert ref_obj.type == :npc
    end

    test "imports transport destinations correctly" do
      # The Seyda Neen silt strider caravaner
      npc = Ash.get!(NPC, "darvame hleran", load: [transport_options: [:cell]], tenant: tenant())
      assert length(npc.transport_options) == 4

      # Find destination by cell_id instead of relying on ordering
      destination = Enum.find(npc.transport_options, &(&1.cell_id == Ash.CiString.new("-3,-3")))
      assert destination != nil

      assert destination.coordinates.position.x == Decimal.new("-21318.73")
      assert destination.coordinates.position.y == Decimal.new("-18232.41")
      assert destination.coordinates.position.z == Decimal.new("1177.66")
      assert destination.cell.name == "Balmora"
    end

    test "imports all npcs with ReferencableObject entries" do
      npc_count = Ash.count!(NPC, tenant: tenant())
      ref_count = Ash.count!(ReferencableObject, query: [filter: [type: :npc]], tenant: tenant())

      assert npc_count == ref_count,
             "NPC count (#{npc_count}) should match ReferencableObject count (#{ref_count})"
    end
  end

  describe "NpcSkillValue" do
    test "imports correct count" do
      # 974 NPCs have 27 skills, rest have auto-calculated skills
      # 974 * 27 = 26298
      count = Ash.count!(NPC.SkillValue, tenant: tenant())
      assert count == 26298
    end

    test "imports qorwynn (master enchanter) skill values correctly" do
      require Ash.Query

      skill_values =
        NPC.SkillValue
        |> Ash.Query.filter(npc_id == "qorwynn")
        |> Ash.Query.load(:skill)
        |> Ash.read!(tenant: tenant())

      assert length(skill_values) == 27

      # skill_id 9 is Enchant - qorwynn is a master trainer with value 100
      enchant = Enum.find(skill_values, &(&1.skill_id == 9))
      assert enchant != nil
      assert enchant.value == 100
      assert enchant.skill.name == "Enchant"

      # Verify other notable skill values
      assert Enum.find(skill_values, &(&1.skill_id == 10)).value == 78
      assert Enum.find(skill_values, &(&1.skill_id == 11)).value == 72
      assert Enum.find(skill_values, &(&1.skill_id == 13)).value == 72
    end

    test "can query master trainers (NPCs with skill value of 100)" do
      require Ash.Query

      master_trainers =
        NPC.SkillValue
        |> Ash.Query.filter(value == 100)
        |> Ash.Query.load([:skill, :npc])
        |> Ash.read!(tenant: tenant())

      assert length(master_trainers) > 0

      # qorwynn should be in the list as master enchanter (skill_id 9)
      qorwynn_enchant =
        Enum.find(
          master_trainers,
          &(&1.npc_id == Ash.CiString.new("qorwynn") and &1.skill_id == 9)
        )

      assert qorwynn_enchant != nil
      assert qorwynn_enchant.skill.name == "Enchant"
    end
  end

  # =============================================================================
  # Cell and CellReference Tests
  # =============================================================================

  describe "Cell" do
    test "imports correct count" do
      count = Ash.count!(Resdayn.Catalog.World.Cell, tenant: tenant())
      assert count == 2634
    end

    test "imports interior cell data correctly" do
      cell =
        Ash.get!(Resdayn.Catalog.World.Cell, "Balmora, South Wall Cornerclub", tenant: tenant())

      assert cell.name == "Balmora, South Wall Cornerclub"
      assert cell.grid_position == nil
      assert :interior in cell.cell_flags
      assert cell.source_file_ids == ["Morrowind.esm"]
    end

    test "imports exterior cell data correctly" do
      cell = Ash.get!(Resdayn.Catalog.World.Cell, "0,0", tenant: tenant())

      assert cell.grid_position == [0, 0]
      assert cell.region_id == Ash.CiString.new("Ashlands Region")
      assert cell.source_file_ids == ["Morrowind.esm"]
    end

    test "imports cell light embedded type correctly" do
      # Find an interior cell with light data
      cell =
        Ash.get!(Resdayn.Catalog.World.Cell, "Balmora, South Wall Cornerclub", tenant: tenant())

      if cell.light do
        assert is_map(cell.light)
      end
    end
  end

  describe "CellReference" do
    test "imports references for a cell" do
      require Ash.Query

      references =
        Resdayn.Catalog.World.Cell.CellReference
        |> Ash.Query.filter(cell_id == "Balmora, South Wall Cornerclub")
        |> Ash.read!(tenant: tenant())

      assert length(references) > 0
    end

    test "imports reference data correctly" do
      require Ash.Query

      references =
        Resdayn.Catalog.World.Cell.CellReference
        |> Ash.Query.filter(cell_id == "Balmora, South Wall Cornerclub")
        |> Ash.read!(tenant: tenant())

      reference = Enum.find(references, fn r -> r.reference_id != nil end)
      assert reference != nil
      assert reference.coordinates != nil
      assert reference.source_file_ids == ["Morrowind.esm"]
    end

    test "imports transport details correctly (eg. for doors)" do
      require Ash.Query

      reference =
        Resdayn.Catalog.World.Cell.CellReference
        |> Ash.Query.filter(
          cell_id == "Maar Gan, Tashpi Ashibael's Hut" and
            reference_id == "in_redoran_hut_door_01"
        )
        |> Ash.Query.load(transport_to: [:cell])
        |> Ash.read_one!(tenant: tenant())

      assert reference.transport_to.cell_id == Ash.CiString.new("-3,12")
      assert reference.transport_to.cell.name == "Maar Gan"
    end

    test "imports total reference count" do
      count = Ash.count!(Resdayn.Catalog.World.Cell.CellReference, tenant: tenant())
      # Morrowind.esm has 331,219 references
      # assert count == 331_219
      # But only 123,981 references excluding statics
      assert count == 123_981
    end
  end

  # =============================================================================
  # Relationship Import Tests
  # =============================================================================

  describe "RaceSkillBonus" do
    test "imports correct count" do
      count = Ash.count!(Resdayn.Catalog.Characters.Race.SkillBonus, tenant: tenant())
      # 10 races with varying skill bonuses
      assert count == 62
    end

    test "imports race skill bonus data correctly" do
      require Ash.Query

      bonuses =
        Resdayn.Catalog.Characters.Race.SkillBonus
        |> Ash.Query.filter(race_id == "Dark Elf")
        |> Ash.read!(tenant: tenant())

      assert length(bonuses) == 7
      assert Enum.all?(bonuses, fn b -> b.bonus > 0 end)
      assert Enum.all?(bonuses, fn b -> b.source_file_ids == ["Morrowind.esm"] end)
    end
  end

  describe "FactionReaction" do
    test "imports faction reactions" do
      count = Ash.count!(Resdayn.Catalog.Characters.Faction.Reaction, tenant: tenant())
      assert count > 0
    end

    test "imports faction reaction data correctly" do
      require Ash.Query

      reactions =
        Resdayn.Catalog.Characters.Faction.Reaction
        |> Ash.Query.filter(source_id == "Fighters Guild")
        |> Ash.read!(tenant: tenant())

      assert length(reactions) > 0
      assert Enum.all?(reactions, fn r -> r.source_file_ids == ["Morrowind.esm"] end)
    end
  end

  describe "InventoryItem (NPC)" do
    test "imports npc inventory items" do
      require Ash.Query

      # Find NPCs with inventory
      items =
        Resdayn.Catalog.World.InventoryItem
        |> Ash.Query.limit(100)
        |> Ash.read!(tenant: tenant())

      assert length(items) > 0
    end

    test "imports inventory item data correctly" do
      require Ash.Query

      items =
        Resdayn.Catalog.World.InventoryItem
        |> Ash.Query.filter(holder_ref_id == "arrille")
        |> Ash.read!(tenant: tenant())

      if length(items) > 0 do
        item = hd(items)
        assert item.count >= 1
        assert item.source_file_ids == ["Morrowind.esm"]
      end
    end
  end

  # =============================================================================
  # Dialogue Tests
  # =============================================================================

  describe "DialogueTopic" do
    test "imports correct count" do
      count = Ash.count!(Resdayn.Catalog.Dialogue.Topic, tenant: tenant())
      assert count == 1943
    end

    test "imports dialogue topic data correctly" do
      topic = Ash.get!(Resdayn.Catalog.Dialogue.Topic, "Background", tenant: tenant())
      assert topic != nil
      assert topic.source_file_ids == ["Morrowind.esm", "Tribunal.esm"]
    end
  end

  describe "DialogueResponse" do
    test "imports dialogue responses" do
      count = Ash.count!(Resdayn.Catalog.Dialogue.Response, tenant: tenant())
      assert count == 24466
    end

    test "imports dialogue response data correctly" do
      require Ash.Query

      responses =
        Resdayn.Catalog.Dialogue.Response
        |> Ash.Query.limit(10)
        |> Ash.read!(tenant: tenant())

      assert length(responses) > 0
      response = hd(responses)
      assert response.source_file_ids == ["Morrowind.esm"]
    end

    test "imports speaker race ID condition" do
      response =
        Ash.get!(
          Resdayn.Catalog.Dialogue.Response,
          %{
            topic_id: "Abolitionists",
            id: "184722846711832269"
          },
          tenant: tenant()
        )

      assert response.speaker_race_id == Ash.CiString.new("Dark Elf")
    end
  end

  describe "Quest" do
    test "imports quests" do
      count = Ash.count!(Resdayn.Catalog.Dialogue.QuestVersion, tenant: tenant())
      assert count == 691
    end

    test "imports quest data correctly" do
      quest =
        Ash.get!(Resdayn.Catalog.Dialogue.QuestVersion, "A1_1_FindSpymaster", tenant: tenant())

      assert quest.name == "Report to Caius Cosades"
      assert quest.source_file_ids == ["Morrowind.esm", "Tribunal.esm"]
    end

    # A journal DIAL can carry more than one QSTN-flagged INFO: Bethesda left the
    # "name" quest status on a real entry in HR_Shurinbaal (index 10), and gave
    # MS_Warlords two names at index 0. The engine takes the first in record order.
    test "names a quest from the first QSTN entry when there are several" do
      assert Ash.get!(Resdayn.Catalog.Dialogue.QuestVersion, "HR_Shurinbaal", tenant: tenant()).name ==
               "House Redoran: Shurinbaal"

      assert Ash.get!(Resdayn.Catalog.Dialogue.QuestVersion, "MS_Warlords", tenant: tenant()).name ==
               "The Warlords"
    end
  end

  describe "JournalEntry" do
    test "imports journal entries" do
      count = Ash.count!(Resdayn.Catalog.Dialogue.JournalEntry, tenant: tenant())
      assert count == 2860
    end

    test "imports journal entry data correctly" do
      require Ash.Query

      entries =
        Resdayn.Catalog.Dialogue.JournalEntry
        |> Ash.Query.filter(quest_version_id == "A1_1_FindSpymaster")
        |> Ash.read!(tenant: tenant())

      assert length(entries) > 0
      entry = hd(entries)
      assert entry.index >= 0
      assert entry.source_file_ids == ["Morrowind.esm"]
    end

    # Only the naming index is excluded, so HR_Shurinbaal's stray-QSTN entry 10
    # survives, while both of MS_Warlords' index 0 names are dropped.
    test "keeps stray QSTN entries but discards every name at the naming index" do
      require Ash.Query

      indices = fn quest_version_id ->
        Resdayn.Catalog.Dialogue.JournalEntry
        |> Ash.Query.filter(quest_version_id == ^quest_version_id)
        |> Ash.read!(tenant: tenant())
        |> Enum.map(& &1.index)
        |> Enum.sort()
      end

      assert indices.("HR_Shurinbaal") == [10, 100]

      assert indices.("MS_Warlords") ==
               [10, 30, 40, 50, 60, 70, 80, 90, 100, 110, 120, 200, 210]
    end
  end

  # =============================================================================
  # Re-import Behavior Tests
  # =============================================================================

  describe "re-import behavior" do
    test "re-importing doesn't duplicate source files" do
      records = get_morrowind_records()

      config =
        Resdayn.Importer.Record.GameSetting.process(records, filename: "Morrowind.esm")

      original = Ash.get!(GameSetting, "sMonthMorningstar", tenant: tenant())
      original_source_files = original.source_file_ids

      # Re-import with same file
      {:ok, _} =
        RecordUpserter.import(config.records, config.resource,
          source_file_id: "Morrowind.esm",
          prefix: tenant()
        )

      reimported = Ash.get!(GameSetting, "sMonthMorningstar", tenant: tenant())
      assert reimported.source_file_ids == original_source_files
    end

    test "importing with new source file merges source_file_ids" do
      records = get_morrowind_records()

      config =
        Resdayn.Importer.Record.GameSetting.process(records, filename: "Morrowind.esm")

      original = Ash.get!(GameSetting, "fAlarmRadius", tenant: tenant())
      refute "TestMod.esm" in original.source_file_ids

      fAlarmRadius = Enum.find(config.records, &(&1.id == "fAlarmRadius"))

      # Import with new source file
      {:ok, _} =
        RecordUpserter.import([fAlarmRadius], config.resource,
          source_file_id: "TestMod.esm",
          prefix: tenant()
        )

      updated = Ash.get!(GameSetting, "fAlarmRadius", tenant: tenant())
      assert "Morrowind.esm" in updated.source_file_ids
      assert "TestMod.esm" in updated.source_file_ids

      # Clean up
      {:ok, _} =
        RecordUpserter.import(config.records, config.resource,
          source_file_id: "Morrowind.esm",
          prefix: tenant()
        )
    end

    test "upsert updates values correctly" do
      records = get_morrowind_records()

      config =
        Resdayn.Importer.Record.GameSetting.process(records, filename: "Morrowind.esm")

      original = Ash.get!(GameSetting, "sMonthSunsdawn", tenant: tenant())
      original_value = original.value

      # Modify and re-import
      sMonthSunsdawn =
        config.records
        |> Enum.find(&(&1.id == "sMonthSunsdawn"))
        |> Map.put(:value, "Test Modified Month")

      {:ok, _} =
        RecordUpserter.import([sMonthSunsdawn], config.resource,
          source_file_id: "TestUpdate.esm",
          prefix: tenant()
        )

      updated = Ash.get!(GameSetting, "sMonthSunsdawn", tenant: tenant())
      assert updated.value == %Ash.Union{type: :string, value: "Test Modified Month"}

      # Restore
      {:ok, _} =
        RecordUpserter.import(config.records, config.resource,
          source_file_id: "Morrowind.esm",
          prefix: tenant()
        )

      restored = Ash.get!(GameSetting, "sMonthSunsdawn", tenant: tenant())
      assert restored.value == original_value
    end

    test "ChildrenUpserter updates optional fields even when first record omits them" do
      # Regression test: replace_columns was computed from only the first record.
      # If the first record omitted an optional field but later records had values,
      # those fields wouldn't be in the ON CONFLICT UPDATE clause, so re-imports
      # wouldn't update those fields.

      require Ash.Query
      alias Resdayn.Importer.ChildrenUpserter
      alias Resdayn.Catalog.World.Cell.CellReference

      # Find two cells with references - one without transport_to, one with
      ref_without_transport =
        CellReference
        |> Ash.Query.filter(is_nil(transport_to))
        |> Ash.Query.limit(1)
        |> Ash.read_one!(tenant: tenant())

      ref_with_transport =
        CellReference
        |> Ash.Query.filter(not is_nil(transport_to))
        |> Ash.Query.limit(1)
        |> Ash.read_one!(tenant: tenant())

      # Build import records with the first record OMITTING transport_to entirely
      # (not setting it to nil, but not including the key at all)
      # This triggers the bug because prepare_for_insert won't add the key to the
      # prepared map if the value is nil/missing
      first_ref_data = %{
        id: to_string(ref_without_transport.id),
        reference_id: to_string(ref_without_transport.reference_id),
        coordinates: ref_without_transport.coordinates
        # transport_to key is intentionally OMITTED, not set to nil
      }

      records = [
        %{
          id: to_string(ref_without_transport.cell_id),
          new_references: [first_ref_data]
        },
        %{
          id: to_string(ref_with_transport.cell_id),
          new_references: [
            %{
              id: to_string(ref_with_transport.id),
              reference_id: to_string(ref_with_transport.reference_id),
              coordinates: ref_with_transport.coordinates,
              # Change the transport coordinates to verify update works
              transport_to: %{
                ref_with_transport.transport_to
                | coordinates: %{
                    position: %{x: 999.0, y: 999.0, z: 999.0},
                    rotation: %{x: 0.0, y: 0.0, z: 0.0}
                  }
              }
            }
          ]
        }
      ]

      {:ok, _} =
        ChildrenUpserter.import(
          records,
          parent_resource: Resdayn.Catalog.World.Cell,
          related_resource: CellReference,
          parent_key: :cell_id,
          id_field: :id,
          relationship_key: :new_references,
          on_missing: :ignore,
          source_file_id: "Morrowind.esm",
          prefix: tenant()
        )

      # Verify the transport_to field was updated despite first record omitting it
      updated_ref =
        Ash.get!(CellReference, %{id: ref_with_transport.id, cell_id: ref_with_transport.cell_id},
          tenant: tenant()
        )

      assert updated_ref.transport_to.coordinates.position.x == Decimal.new("999.0"),
             "transport_to should be updated even when first record in batch omits transport_to key"
    end
  end
end
