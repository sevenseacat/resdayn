defmodule Resdayn.QuestAnalyzer.PersisterTest do
  @moduledoc """
  Tests for the persister that writes extractor row lists into the
  QuestAnalysis tables.
  """
  use Resdayn.IntegrationCase

  require Ash.Query

  alias Resdayn.Catalog.QuestAnalysis.{ActorInvolvement, Transition}
  alias Resdayn.QuestAnalyzer.{Extractor, LoadedData, Persister}

  setup do
    Resdayn.Repo.query!("TRUNCATE #{tenant()}.actor_involvements")
    Resdayn.Repo.query!("TRUNCATE #{tenant()}.transitions")
    :ok
  end

  describe "actor_involvements/1" do
    test "persists extractor rows for a known quest" do
      data = LoadedData.load(["A1_4_MuzgobInformant"], tenant())
      rows = Extractor.Actors.dialogue_speakers(data)
      refute Enum.empty?(rows)

      Persister.actor_involvements(rows, tenant())

      count =
        ActorInvolvement
        |> Ash.Query.filter(quest_version_id == "a1_4_muzgobinformant")
        |> Ash.count!(tenant: tenant())

      assert count == length(rows)
    end

    test "is idempotent — re-running with the same rows doesn't duplicate" do
      data = LoadedData.load(["A1_4_MuzgobInformant"], tenant())
      rows = Extractor.Actors.dialogue_speakers(data)

      Persister.actor_involvements(rows, tenant())
      first_count = Ash.count!(ActorInvolvement, tenant: tenant())

      Persister.actor_involvements(rows, tenant())
      second_count = Ash.count!(ActorInvolvement, tenant: tenant())

      assert first_count == second_count
    end
  end

  describe "transitions/1" do
    test "persists every extractor row, including distinct same-index edges" do
      data = LoadedData.load(["MG_Excavation"], tenant())
      rows = Extractor.Transitions.discover(data)

      Persister.transitions(rows, tenant())

      assert Ash.count!(Transition, tenant: tenant()) == length(rows)

      # hgwcscript reaches index 40 via two condition paths with different
      # journal bounds — both are distinct edges and must both persist.
      same_index_edges =
        Transition
        |> Ash.Query.filter(
          quest_version_id == "mg_excavation" and target_index == 40 and script_id == "hgwcscript"
        )
        |> Ash.read!(tenant: tenant())
        |> Enum.map(&{&1.from_min, &1.from_max})
        |> Enum.sort()

      assert same_index_edges == [{nil, 39}, {nil, nil}]
    end

    test "is idempotent — re-running clears and rebuilds rather than duplicating" do
      data = LoadedData.load(["MG_Excavation"], tenant())
      rows = Extractor.Transitions.discover(data)

      Persister.transitions(rows, tenant())
      first_count = Ash.count!(Transition, tenant: tenant())

      Persister.transitions(rows, tenant())
      second_count = Ash.count!(Transition, tenant: tenant())

      assert first_count == second_count
    end
  end
end
