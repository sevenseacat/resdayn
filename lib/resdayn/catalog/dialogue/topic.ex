defmodule Resdayn.Catalog.Dialogue.Topic do
  use Ash.Resource,
    domain: Resdayn.Catalog.Dialogue,
    data_layer: AshPostgres.DataLayer,
    extensions: [Resdayn.Catalog.Importable]

  postgres do
    table "dialogue_topics"
    repo Resdayn.Repo
  end

  actions do
    defaults [:read]

    read :get_with_responses do
      get? true

      argument :id, :ci_string, allow_nil?: false
      argument :npc_id, :ci_string

      filter expr(id == ^arg(:id))

      prepare fn query, _context ->
        response_loads = [
          :speaker_npc,
          :speaker_creature,
          :speaker_class,
          :speaker_race,
          :speaker_faction,
          :player_faction
        ]

        case Ash.Query.get_argument(query, :npc_id) do
          nil ->
            Ash.Query.load(query, [:related_quests, ordered_responses: response_loads])

          npc_id ->
            # The tenant comes off the query: responses are preset-scoped, so a
            # bare load would have no schema to look in.
            Ash.Query.after_action(query, fn query, results ->
              filtered_results =
                Enum.map(results, fn topic ->
                  topic
                  |> Ash.load!(
                    [
                      :related_quests,
                      ordered_responses: response_loads ++ [valid_for_npc?: [npc_id: npc_id]]
                    ],
                    tenant: query.tenant
                  )
                  |> Map.update!(:ordered_responses, fn responses ->
                    Enum.filter(responses, & &1.valid_for_npc?)
                  end)
                end)

              {:ok, filtered_results}
            end)
        end
      end
    end
  end

  attributes do
    attribute :id, :ci_string, primary_key?: true, allow_nil?: false
    attribute :type, __MODULE__.Type, allow_nil?: false
  end

  relationships do
    has_many :responses, Resdayn.Catalog.Dialogue.Response

    has_many :ordered_responses, Resdayn.Catalog.Dialogue.Response do
      manual Resdayn.Catalog.Dialogue.OrderedResponseRelationship
    end

    has_many :quest_transitions, Resdayn.Catalog.QuestAnalysis.Transition,
      destination_attribute: :dialogue_response_topic_id
  end

  calculations do
    calculate :filtered_response_count,
              :integer,
              Resdayn.Catalog.Dialogue.Calculations.NPCResponseCount do
      argument :npc_id, :string, allow_nil?: true

      # Only needed when filtering on this calculation rather than loading it —
      # see `NPCFilterHelpers.tenant/1`.
      argument :tenant, :string, allow_nil?: true
    end

    calculate :related_quests, :term, __MODULE__.RelatedQuests
  end

  aggregates do
    count :response_count, :responses
    count :related_quest_count, :quest_transitions, field: :quest_id, uniq?: true
  end
end
