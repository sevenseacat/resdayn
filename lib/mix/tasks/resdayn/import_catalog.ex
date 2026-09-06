defmodule Mix.Tasks.Resdayn.ImportCatalog do
  @shortdoc "Build the catalog for one or all load order presets"

  @moduledoc """
  Import the game data for each preset into its own Postgres schema.

      mix resdayn.import_catalog          # every preset
      mix resdayn.import_catalog main_tr  # just this one

  Creating a preset creates its schema and runs the tenant migrations against
  it; the import, quest collation, analyzer and search index then all run
  scoped to that schema. Presets are independent, so a preset can be rebuilt
  without touching the others.
  """
  use Mix.Task

  require Logger

  alias Resdayn.Catalog.Presets
  alias Resdayn.Catalog.Presets.Preset

  @base ["Morrowind.esm", "Tribunal.esm", "Bloodmoon.esm", "master_index.esp"]

  # Ordered file lists. Order is load order: the last file to touch a record
  # wins, which is what the game does.
  # `subdomain` is the host label the library app serves this preset on; nil
  # means the bare domain.
  @presets [
    %{id: "main", name: "Main", subdomain: nil, position: 0, filenames: @base},
    %{
      id: "tamriel_rebuilt",
      name: "Tamriel Rebuilt",
      subdomain: "tr",
      position: 1,
      filenames: @base ++ ["Tamriel_Data.esm", "TR_Mainland.esm", "TR_Factions.esp"]
    }
  ]

  @requirements ["app.start --preload-modules"]

  def run([id]) do
    case Enum.find(@presets, &(&1.id == id)) do
      nil -> Mix.raise("Unknown preset #{inspect(id)}. Known: #{known_ids()}")
      preset -> build([preset])
    end
  end

  def run(_argv), do: build(@presets)

  defp known_ids, do: @presets |> Enum.map(& &1.id) |> Enum.join(", ")

  defp build(presets) do
    Logger.configure(level: :info)
    Task.async_stream(presets, &build_preset/1, timeout: :infinity) |> Stream.run()
  end

  defp build_preset(attrs) do
    Logger.notice("=== #{attrs.name} (#{attrs.id}) ===")

    tenant = ensure_preset(attrs)

    Enum.each(attrs.filenames, &Resdayn.Importer.Runner.run(&1, tenant: tenant))

    collate_named_quests(tenant)
    run_quest_analyzer(tenant)
    rebuild_search_index(tenant)
  end

  # Creating the record creates the schema and runs the tenant migrations.
  defp ensure_preset(attrs) do
    case Ash.get(Preset, attrs.id) do
      {:ok, preset} ->
        Presets.tenant(preset)

      {:error, _} ->
        preset =
          Preset
          |> Ash.Changeset.for_create(:create, attrs)
          |> Ash.create!()

        Logger.notice("Created preset schema #{Presets.tenant(preset)}")
        Presets.tenant(preset)
    end
  end

  defp rebuild_search_index(tenant) do
    Logger.notice("Rebuilding search index...")

    {time, count} =
      :timer.tc(fn -> Resdayn.Importer.SearchIndex.rebuild(tenant) end, :millisecond)

    Logger.notice(
      "Search index rebuilt with #{count} entries in #{Float.round(time / 1000, 2)} seconds."
    )
  end

  defp collate_named_quests(tenant) do
    Logger.notice("Collating named quests...")

    {time, count} =
      :timer.tc(fn -> Resdayn.Importer.Record.Quest.collate(tenant) end, :millisecond)

    Logger.notice(
      "Named quests collated with #{count} entries in #{Float.round(time / 1000, 2)} seconds."
    )
  end

  defp run_quest_analyzer(tenant) do
    Logger.notice("Running quest analyzer...")

    {time, counts} = :timer.tc(fn -> Resdayn.QuestAnalyzer.run([], tenant) end, :millisecond)

    Logger.notice(
      "Quest analyzer completed in #{Float.round(time / 1000, 2)} seconds: #{inspect(counts)}"
    )
  end
end
