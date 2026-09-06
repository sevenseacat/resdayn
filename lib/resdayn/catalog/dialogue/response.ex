defmodule Resdayn.Catalog.Dialogue.Response do
  use Ash.Resource,
    domain: Resdayn.Catalog.Dialogue,
    data_layer: AshPostgres.DataLayer,
    extensions: [Resdayn.Catalog.Importable]

  postgres do
    table "dialogue_responses"
    repo Resdayn.Repo

    references do
      reference :topic, on_delete: :delete
    end

    custom_indexes do
      index [:previous_response_id]
      index [:next_response_id]

      # Counting a topic's responses is the dialogue index page's whole cost, and
      # the primary key is `(id, topic_id)` -- with topic_id trailing, Postgres
      # can only scan the entire index per topic rather than seek into it.
      index [:topic_id]
    end
  end

  actions do
    defaults [:read]
  end

  attributes do
    attribute :id, Resdayn.Catalog.Types.RecordId, primary_key?: true, allow_nil?: false
    attribute :previous_response_id, :ci_string
    attribute :next_response_id, :ci_string

    attribute :cell_name, :string
    attribute :content, :string
    attribute :script_content, :string
    attribute :disposition, :integer, constraints: [min: 0]

    attribute :speaker_faction_rank, :integer, constraints: [min: 0]
    attribute :player_faction_rank, :integer, constraints: [min: 0]
    attribute :gender, __MODULE__.Gender
    attribute :sound_filename, :string

    attribute :conditions, {:array, __MODULE__.Condition}
  end

  relationships do
    belongs_to :topic, Resdayn.Catalog.Dialogue.Topic,
      primary_key?: true,
      allow_nil?: false

    belongs_to :speaker_npc, Resdayn.Catalog.World.NPC
    belongs_to :speaker_creature, Resdayn.Catalog.World.Creature
    belongs_to :speaker_class, Resdayn.Catalog.Characters.Class
    belongs_to :speaker_race, Resdayn.Catalog.Characters.Race
    belongs_to :speaker_faction, Resdayn.Catalog.Characters.Faction

    belongs_to :player_faction, Resdayn.Catalog.Characters.Faction

    has_many :cell_references, Resdayn.Catalog.World.Cell.CellReference do
      no_attributes? true
      filter expr(cell.name == parent(cell_name))
    end
  end

  calculations do
    calculate :valid_for_npc?,
              :boolean,
              Resdayn.Catalog.Dialogue.Calculations.NPCResponseFilter do
      argument :npc_id, :string

      # Only needed when filtering on this calculation rather than loading it —
      # see `NPCFilterHelpers.tenant/1`.
      argument :tenant, :string, allow_nil?: true
    end
  end
end
