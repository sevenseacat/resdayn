defmodule Resdayn.Importer.Runner do
  @moduledoc """
  Run a full import for a given file.

  `filename` should be the base filename for an ESM/ESP file in `priv/data`, eg. "Morrowind.esm"

  ## Options

  - `:tenant` — the preset schema to import into, eg. `"preset_main"`. For
    `strategy :context` the Ash tenant *is* the schema name, so this doubles as
    the SQL prefix. Omit to write to `public`.
  - `:log_level` — defaults to `:notice`
  """

  require Logger
  alias Resdayn.Importer.Record
  alias Resdayn.Importer.RecordUpserter
  alias Resdayn.Importer.ChildrenUpserter

  def run(filename, opts \\ []) do
    log_level = Logger.level()
    Logger.configure(level: Keyword.get(opts, :log_level, :notice))

    Logger.notice("Starting import for #{filename}...")

    {time, _result} =
      :timer.tc(
        fn ->
          records =
            Path.join([:code.priv_dir(:resdayn), "data", filename])
            |> parse_records()

          # Resources are listed in dependency order.
          # Order matters: resources must be imported after their dependencies.
          [
            Record.DataFile,
            # === Phase 1: No dependencies ===
            Record.GameSetting,
            Record.Attribute,
            Record.GlobalVariable,
            Record.Skill,
            Record.Script,
            # === Phase 2: Depends on Phase 1 ===
            Record.Sound,
            # === Phase 3: Depends on Phase 1-2 ===
            Record.MagicEffectTemplate,
            Record.MagicEffect,
            Record.Class,
            Record.ClassSkill,
            Record.Birthsign,
            Record.Spell,
            Record.Enchantment,
            Record.AppliedMagicEffect,
            Record.Race,
            Record.Faction,
            Record.FactionSkill,
            # === Phase 4: Depends on Race ===
            Record.BodyPart,
            # === Phase 5: Referencable resources (depends on Phase 1-4) ===
            # Record.StaticObject,
            Record.Activator,
            Record.Light,
            Record.Door,
            Record.Book,
            Record.Weapon,
            Record.MiscellaneousItem,
            Record.Armor,
            Record.Clothing,
            Record.Ingredient,
            Record.Potion,
            Record.Tool,
            Record.AlchemyApparatus,
            Record.SoundGenerator,
            Record.Container,
            Record.ItemLevelledList,
            Record.CreatureLevelledList,
            Record.Creature,
            Record.NPC,
            # === Phase 6: Depends on CreatureLevelledList ===
            Record.Region,
            # === Phase 7: Cells and references ===
            Record.Cell,
            Record.CellReference,
            # === Phase 8: Relationship importers ===
            Record.IngredientEffect,
            Record.RaceSkillBonus,
            Record.FactionReaction,
            Record.InventoryItem,
            Record.ContainerItem,
            Record.CreatureInventoryItem,
            Record.NpcSkillValue,
            # === Phase 9: Dialogue ===
            Record.DialogueTopic,
            Record.DialogueResponse,
            Record.QuestVersion,
            Record.JournalEntry
          ]
          |> Enum.each(fn record_type ->
            import_record_type(record_type, records,
              filename: filename,
              prefix: Keyword.get(opts, :tenant)
            )
          end)
        end,
        :millisecond
      )

    Logger.notice("Completed import in #{Float.round(time / 1000, 2)} seconds.")
    Logger.configure(level: log_level)
  end

  defp parse_records(filename) do
    {time, result} =
      :timer.tc(fn -> Resdayn.Parser.read(filename) |> Enum.to_list() end, :millisecond)

    Logger.info("Parsed #{length(result)} records in #{Float.round(time / 1000, 2)} seconds.")

    result
  end

  defp import_record_type(record_type, records, opts) do
    name = String.split(Atom.to_string(record_type), ".") |> List.last()

    {time, result} =
      :timer.tc(
        fn ->
          case apply(record_type, :process, [records, opts]) do
            %{type: :children} = config ->
              import_children(config, opts)

            %{type: :record} = config ->
              import_record(config, opts)
          end
        end,
        :millisecond
      )

    log_import_result(name, result, time)
  end

  defp import_children(config, opts) do
    source_file_id = Keyword.get(opts, :filename)

    {:ok, stats} =
      ChildrenUpserter.import(
        config.records,
        parent_resource: config.parent_resource,
        related_resource: config.related_resource,
        parent_key: config.parent_key,
        id_field: config.id_field,
        relationship_key: config.relationship_key,
        deleted_key: config[:deleted_key],
        on_missing: config.on_missing,
        source_file_id: source_file_id,
        prefix: Keyword.get(opts, :prefix)
      )

    {:children, stats}
  end

  defp import_record(config, opts) do
    source_file_id = Keyword.get(opts, :filename)

    {:ok, stats} =
      RecordUpserter.import(
        config.records,
        config.resource,
        source_file_id: source_file_id,
        conflict_keys: config[:conflict_keys] || [:id],
        prefix: Keyword.get(opts, :prefix)
      )

    {:record, stats}
  end

  defp log_import_result(name, result, time) do
    time_str = Float.round(time / 1000, 2)

    case result do
      {:children, stats} ->
        messages =
          [
            if(stats.created > 0, do: "#{stats.created} relationships created"),
            if(stats.updated > 0, do: "#{stats.updated} relationships updated"),
            if(stats.deleted > 0, do: "#{stats.deleted} relationships deleted")
          ]
          |> Enum.reject(&is_nil/1)

        if not Enum.empty?(messages) do
          Logger.info("#{name}: #{Enum.join(messages, ", ")} in #{time_str} seconds.")
        end

      {:record, stats} ->
        if stats.total > 0 do
          Logger.info("#{name}: #{stats.total} records upserted in #{time_str} seconds.")
        end
    end
  end
end
