defmodule Resdayn.Catalog.Export.OverrideTest do
  use Resdayn.IntegrationCase

  alias Resdayn.Catalog.Export.Override
  alias Resdayn.Catalog.Mechanics.Script

  describe "create" do
    test "creates an override for a record" do
      override =
        Override
        |> Ash.Changeset.for_create(:create, %{
          record_id: "pick_apprentice_01",
          resource_type: :tool
        })
        |> Ash.create!(tenant: tenant())

      assert to_string(override.record_id) == "pick_apprentice_01"
      assert override.resource_type == :tool
      assert override.inserted_at
      assert override.updated_at
    end

    test "upserts on the same record, updating only updated_at" do
      attrs = %{record_id: "probe_apprentice_01", resource_type: :tool}

      original =
        Override
        |> Ash.Changeset.for_create(:create, attrs)
        |> Ash.create!(tenant: tenant())

      upserted =
        Override
        |> Ash.Changeset.for_create(:create, attrs)
        |> Ash.create!(tenant: tenant())

      assert original.id == upserted.id
      assert original.inserted_at == upserted.inserted_at
      assert DateTime.compare(upserted.updated_at, original.updated_at) == :gt
    end

    test "allows different records with different IDs" do
      Override
      |> Ash.Changeset.for_create(:create, %{
        record_id: "probe_journeyman_01",
        resource_type: :tool
      })
      |> Ash.create!(tenant: tenant())

      override2 =
        Override
        |> Ash.Changeset.for_create(:create, %{
          record_id: "probe_bent",
          resource_type: :tool
        })
        |> Ash.create!(tenant: tenant())

      assert to_string(override2.record_id) == "probe_bent"
    end
  end

  describe "exportable extension" do
    test "updating a tool automatically creates an override" do
      tool = Ash.get!(Resdayn.Catalog.Items.Tool, "hammer_repair", tenant: tenant())

      tool
      |> Ash.Changeset.for_update(:update, %{name: "Modified Hammer"}, tenant: tenant())
      |> Ash.update!()

      override =
        Override
        |> Ash.get!([record_id: "hammer_repair", resource_type: :tool], tenant: tenant())

      assert to_string(override.record_id) == "hammer_repair"
      assert override.resource_type == :tool
    end

    test "updating a tool twice upserts the same override" do
      tool = Ash.get!(Resdayn.Catalog.Items.Tool, "pick_master", tenant: tenant())

      tool
      |> Ash.Changeset.for_update(:update, %{name: "Modified Pick"}, tenant: tenant())
      |> Ash.update!()

      first_override =
        Override
        |> Ash.get!([record_id: "pick_master", resource_type: :tool], tenant: tenant())

      tool
      |> Ash.Changeset.for_update(:update, %{name: "Modified Pick Again"}, tenant: tenant())
      |> Ash.update!()

      second_override =
        Override
        |> Ash.get!([record_id: "pick_master", resource_type: :tool], tenant: tenant())

      assert first_override.id == second_override.id
      assert DateTime.compare(second_override.updated_at, first_override.updated_at) == :gt
    end

    test "updating a tool upserts its search index entry" do
      tool = Ash.get!(Resdayn.Catalog.Items.Tool, "probe_grandmaster", tenant: tenant())

      tool
      |> Ash.Changeset.for_update(:update, %{name: "Renamed Probe"}, tenant: tenant())
      |> Ash.update!()

      entry =
        Ash.get!(Resdayn.Catalog.Search.SearchIndex, "tool:probe_grandmaster", tenant: tenant())

      assert entry.name == "Renamed Probe"
      assert entry.type == :tool
      assert entry.icon_filename == tool.icon_filename
    end

    test "updating a resource with no name attribute does not raise" do
      script = Ash.get!(Script, "ahnassiScript", tenant: tenant())

      updated =
        script
        |> Ash.Changeset.for_update(:update, %{start_script: true}, tenant: tenant())
        |> Ash.update!()

      assert updated.start_script == true
    end
  end

  describe "exportable extension, creating records" do
    test "creating a script creates an override" do
      script = create_script!("goatmire_fast_pick")

      assert {:ok, _override} =
               Ash.get(Override, [record_id: script.id, resource_type: :script], tenant: tenant())
    end

    test "a created record belongs to no data file" do
      script = create_script!("goatmire_no_sources")

      assert script.source_file_ids == []
      assert script.flags == []
    end

    test "a created record loads through the override's record calculation" do
      script = create_script!("goatmire_loadable")

      override =
        Override
        |> Ash.get!([record_id: script.id, resource_type: :script], tenant: tenant())
        |> Ash.load!([:record], tenant: tenant())

      assert override.record.__struct__ == Script
      assert override.record.text == script.text
    end

    test "local variables are derived from the source, grouped by kind" do
      script = create_script!("goatmire_locals")

      assert script.local_variables == ["stage", "timer"]
    end

    test "creating a record whose editor ID is already imported is rejected" do
      assert {:error, _} = create_script("ahnassiScript")
    end
  end

  defp create_script(id) do
    Script
    |> Ash.Changeset.for_create(
      :create,
      %{
        id: id,
        text: "Begin #{id}\nfloat timer\nshort stage\nEnd",
        start_script: true
      },
      tenant: tenant()
    )
    |> Ash.create()
  end

  defp create_script!(id) do
    {:ok, script} = create_script(id)
    script
  end

  describe "record calculation" do
    test "loads the referenced record for an override" do
      override =
        Override
        |> Ash.Changeset.for_create(:create, %{
          record_id: "pick_grandmaster",
          resource_type: :tool
        })
        |> Ash.create!(tenant: tenant())

      loaded = Ash.load!(override, [:record], tenant: tenant())
      assert loaded.record.__struct__ == Resdayn.Catalog.Items.Tool
      assert to_string(loaded.record.id) == "pick_grandmaster"
    end

    test "loads records for multiple overrides of different types" do
      override1 =
        Override
        |> Ash.Changeset.for_create(:create, %{
          record_id: "pick_secretmaster",
          resource_type: :tool
        })
        |> Ash.create!(tenant: tenant())

      override2 =
        Override
        |> Ash.Changeset.for_create(:create, %{
          record_id: "probe_master",
          resource_type: :tool
        })
        |> Ash.create!(tenant: tenant())

      [loaded1, loaded2] = Ash.load!([override1, override2], [:record], tenant: tenant())

      assert loaded1.record.__struct__ == Resdayn.Catalog.Items.Tool
      assert loaded2.record.__struct__ == Resdayn.Catalog.Items.Tool
      assert to_string(loaded1.record.id) == "pick_secretmaster"
      assert to_string(loaded2.record.id) == "probe_master"
    end
  end
end
