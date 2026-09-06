defmodule Resdayn.QuestAnalyzer.LoadedData do
  @moduledoc """
  All of the data needed to run the full quest analyzer, pre-loaded and pre-
  prepared. Built once at the start of a run, then threaded through extractors
  that will pick out the relevant information.

  Every field is a map keyed by the downcased entity id, so extractors can
  cross-reference in O(1) (e.g. resolving a parsed command's `quest_id` back
  to its `QuestVersion`). When the whole collection is needed for iteration,
  use `Map.values/1`.

  Exception: `dialogue_responses` is keyed by `{topic_id, id}` since `Response`
  has a composite PK — the same INFO id can appear under multiple DIALs and
  keying by id alone silently drops the colliding rows.
  """

  # %QuestVersion{} with journal_entries preloaded
  defstruct quest_versions: %{},
            # [parsed_journal_command] — standalone scripts pre-parsed
            scripts: %{},
            # %Response{} with script_content pre-parsed into journal commands
            dialogue_responses: %{},
            # %NPC{} with cell info preloaded
            npcs: %{},
            # %Creature{} (id + script_id)
            creatures: %{},
            # %Container{} — used to recognise an `additem` subject as a
            # placement target (chest/sack/urn/etc.)
            containers: %{},
            # downcased id => type atom (:weapon, :book, :ingredient, …) for
            # every addressable in-game entity. Used to validate item ids
            # referenced from conditions/effects and to filter non-item
            # subjects out of ItemInvolvement extraction.
            referencable_objects: %{}

  require Ash.Query
  require Logger

  import Resdayn.QuestAnalyzer.Helpers
  alias Resdayn.QuestAnalyzer.ScriptParser

  def load(quest_ids \\ [], tenant \\ nil) do
    quest_versions = time(fn -> load_quest_versions(quest_ids, tenant) end, "quest versions")
    script_text_map = time(fn -> load_script_text_map(tenant) end, "script text")

    %__MODULE__{
      quest_versions: quest_versions,
      scripts: time(fn -> parse_scripts(script_text_map) end, "scripts"),
      dialogue_responses:
        time(fn -> load_dialogue_responses(script_text_map, tenant) end, "dialogue responses"),
      npcs: time(fn -> load_npcs(tenant) end, "npcs"),
      creatures: time(fn -> load_creatures(tenant) end, "creatures"),
      containers: time(fn -> load_containers(tenant) end, "containers"),
      referencable_objects:
        time(fn -> load_referencable_objects(tenant) end, "referencable objects")
    }
  end

  @doc """
  Look up a quest version by raw id, normalising via `str/1`. Returns
  `{:ok, %QuestVersion{}}` or `:error`. Non-string ids (atoms, nil, etc.)
  resolve to `:error` rather than crashing — extractors can pass anything
  they got from parser output without pre-checking the shape.
  """
  def fetch_quest_version(%__MODULE__{} = data, id), do: lookup(data.quest_versions, id)

  @doc "Look up an NPC by raw id. See `fetch_quest_version/2` for semantics."
  def fetch_npc(%__MODULE__{} = data, id), do: lookup(data.npcs, id)

  @doc "Look up a creature by raw id."
  def fetch_creature(%__MODULE__{} = data, id), do: lookup(data.creatures, id)

  @doc "Look up a container by raw id."
  def fetch_container(%__MODULE__{} = data, id), do: lookup(data.containers, id)

  @doc """
  Look up an actor (NPC or creature) by raw id, returning a tagged tuple so
  downstream code can branch on which kind matched. Tries NPC first, then
  creature. Returns `{:ok, {:npc | :creature, struct}}` or `:error`.
  """
  def fetch_actor(%__MODULE__{} = data, id) do
    with :error <- tag_lookup(data.npcs, id, :npc),
         :error <- tag_lookup(data.creatures, id, :creature) do
      :error
    end
  end

  @doc """
  Look up the `ReferencableObject` type atom (`:weapon`, `:npc`, …) for an id.
  Returns `{:ok, type}` or `:error` if the id isn't in the corpus.
  """
  def fetch_object_type(%__MODULE__{} = data, id), do: lookup(data.referencable_objects, id)

  @doc """
  Look up a parsed script by raw id, raising if missing. Every script in the
  corpus is loaded eagerly, so a miss is a data integrity bug worth crashing on.
  """
  def fetch_script!(%__MODULE__{} = data, id), do: Map.fetch!(data.scripts, str(id))

  @doc "True if the id resolves to a loaded NPC."
  def has_npc?(%__MODULE__{} = data, id), do: has?(data.npcs, id)

  @doc "True if the id resolves to a loaded creature."
  def has_creature?(%__MODULE__{} = data, id), do: has?(data.creatures, id)

  @doc "True if the id resolves to a loaded container."
  def has_container?(%__MODULE__{} = data, id), do: has?(data.containers, id)

  defp lookup(map, id) when is_binary(id), do: Map.fetch(map, str(id))
  defp lookup(map, %Ash.CiString{} = id), do: Map.fetch(map, str(id))
  defp lookup(_map, _other), do: :error

  defp has?(map, id) when is_binary(id), do: Map.has_key?(map, str(id))
  defp has?(map, %Ash.CiString{} = id), do: Map.has_key?(map, str(id))
  defp has?(_map, _other), do: false

  defp tag_lookup(map, id, kind) do
    case lookup(map, id) do
      {:ok, val} -> {:ok, {kind, val}}
      :error -> :error
    end
  end

  defp load_quest_versions(quest_ids, tenant) do
    query = Ash.Query.for_read(Resdayn.Catalog.Dialogue.QuestVersion, :read)

    if quest_ids != [] do
      Ash.Query.filter(query, id in ^quest_ids)
    else
      query
    end
    |> Ash.read!(tenant: tenant, load: [:journal_entries])
    |> Map.new(fn qv -> {str(qv.id), qv} end)
  end

  # Build a transient map of raw script text keyed by downcased id. Used as
  # the script_map argument to ScriptParser.extract_journal_commands/3 so that
  # StartScript references can be followed during parsing. Not exposed on
  # LoadedData — once parsing finishes nothing else needs the raw text.
  defp load_script_text_map(tenant) do
    Resdayn.Catalog.Mechanics.Script
    |> Ash.read!(tenant: tenant)
    |> Map.new(fn script -> {str(script.id), script.text} end)
  end

  defp parse_scripts(script_text_map) do
    script_text_map
    |> perform_async(fn {id, text} ->
      {id, ScriptParser.extract_journal_commands(text, script_text_map, follow_scripts: true)}
    end)
    |> Map.new()
  end

  # Load all relevant dialogue from the database, with parsed script content.
  #
  # Uses the provided script map so that StartScript commands from the dialogue
  # script content can be followed during parsing.
  #
  # eg. dialogue response 2013624711243725845 for TG_LootAldruhnMG uses a nested
  # StartScript to disable all of the NPCs and spawn the required item
  def load_dialogue_responses(script_map, tenant) do
    Resdayn.Catalog.Dialogue.Response
    |> Ash.Query.for_read(:read)
    |> Ash.Query.filter(
      ilike(script_content, "%journal%") or ilike(script_content, "%startscript%")
    )
    |> Ash.read!(tenant: tenant)
    |> perform_async(fn response ->
      Map.update!(response, :script_content, &parse_content(&1, script_map))
    end)
    # Response has a composite PK (topic_id, id) — the same INFO id can appear
    # under multiple DIALs in the source data. Keying by id alone silently drops
    # the colliding rows (~30 ids, 57 dropped rows across the MW/TB/BM/TR
    # corpus), losing whole topic→quest associations like "1000-drake pledge".
    # Key by the full composite to preserve every row.
    |> Map.new(fn response -> {{str(response.topic_id), str(response.id)}, response} end)
  end

  defp parse_content(content, script_map) do
    ScriptParser.extract_journal_commands(content, script_map, follow_scripts: true)
  end

  defp load_npcs(tenant) do
    Resdayn.Catalog.World.NPC
    |> Ash.Query.for_read(:read)
    |> Ash.read!(tenant: tenant, load: [:cell_id])
    |> Map.new(fn npc -> {str(npc.id), npc} end)
  end

  defp load_creatures(tenant) do
    Resdayn.Catalog.World.Creature
    |> Ash.Query.for_read(:read)
    |> Ash.read!(tenant: tenant)
    |> Map.new(fn creature -> {str(creature.id), creature} end)
  end

  defp load_containers(tenant) do
    Resdayn.Catalog.World.Container
    |> Ash.Query.for_read(:read)
    |> Ash.read!(tenant: tenant)
    |> Map.new(fn container -> {str(container.id), container} end)
  end

  defp load_referencable_objects(tenant) do
    Resdayn.Catalog.World.ReferencableObject
    |> Ash.Query.for_read(:read)
    |> Ash.read!(tenant: tenant)
    |> Map.new(fn ro -> {str(ro.id), ro.type} end)
  end

  defp perform_async(data, operation) do
    data
    |> Enum.chunk_every(100)
    |> Task.async_stream(
      fn group -> Enum.map(group, &operation.(&1)) end,
      ordered: false,
      timeout: :infinity
    )
    |> Enum.flat_map(&elem(&1, 1))
  end

  defp time(func, label) do
    {time, result} = :timer.tc(func, :millisecond)
    Logger.info("Loading #{label}: #{time}ms")
    result
  end
end
