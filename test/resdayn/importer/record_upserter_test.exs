defmodule Resdayn.Importer.RecordUpserterTest do
  use Resdayn.DataCase, async: true

  alias Resdayn.Importer.RecordUpserter
  alias Resdayn.Catalog.Mechanics.GameSetting

  describe "prepare_record/3" do
    setup do
      attributes = Ash.Resource.Info.attributes(GameSetting)
      %{attributes: attributes}
    end

    test "casts and dumps string id", %{attributes: attributes} do
      record = %{id: "sTestSetting", value: "hello"}
      result = RecordUpserter.prepare_record(record, attributes, "Test.esm")

      assert result.id == "sTestSetting"
    end

    test "casts and dumps string value in union type", %{attributes: attributes} do
      record = %{id: "sTestSetting", value: "hello world"}
      result = RecordUpserter.prepare_record(record, attributes, "Test.esm")

      # Union types dump to a tagged format with string keys and atom type value
      assert result.value == %{"type" => :string, "value" => "hello world"}
    end

    test "casts and dumps integer value in union type", %{attributes: attributes} do
      record = %{id: "iTestSetting", value: 42}
      result = RecordUpserter.prepare_record(record, attributes, "Test.esm")

      assert result.value == %{"type" => :integer, "value" => 42}
    end

    test "casts and dumps float value in union type", %{attributes: attributes} do
      record = %{id: "fTestSetting", value: 3.14}
      result = RecordUpserter.prepare_record(record, attributes, "Test.esm")

      assert result.value == %{"type" => :float, "value" => 3.14}
    end

    test "sets source_file_ids from parameter", %{attributes: attributes} do
      record = %{id: "sTest", value: "test"}
      result = RecordUpserter.prepare_record(record, attributes, "Morrowind.esm")

      assert result.source_file_ids == ["Morrowind.esm"]
    end

    test "sets default empty flags array", %{attributes: attributes} do
      record = %{id: "sTest", value: "test"}
      result = RecordUpserter.prepare_record(record, attributes, "Test.esm")

      assert result.flags == []
    end

    test "casts flags array of atoms", %{attributes: attributes} do
      # Use valid flag values: :blocked and :persistent
      record = %{id: "sTest", value: "test", flags: [:blocked, :persistent]}
      result = RecordUpserter.prepare_record(record, attributes, "Test.esm")

      # Flags should be dumped as strings for PostgreSQL array
      assert result.flags == ["blocked", "persistent"]
    end

    test "handles nil value in union type", %{attributes: attributes} do
      record = %{id: "sTest", value: nil}
      result = RecordUpserter.prepare_record(record, attributes, "Test.esm")

      # nil values are omitted from the prepared map (database defaults to NULL)
      refute Map.has_key?(result, :value)
    end
  end

  describe "import/3" do
    # Game settings are preset-scoped, so these need somewhere to write. Each
    # test gets its own preset — and so its own schema — because a shared name
    # would have concurrent tests fighting over `CREATE SCHEMA`. The sandbox
    # transaction rolls the schema back with everything else.
    setup context do
      id = "upserter_#{:erlang.phash2(context.test)}"

      Resdayn.Catalog.Presets.Preset
      |> Ash.Changeset.for_create(:create, %{
        id: id,
        name: "Upserter Test",
        subdomain: id,
        filenames: []
      })
      |> Ash.create!()

      %{tenant: "preset_#{id}"}
    end

    test "imports new records", %{tenant: tenant} do
      records = [
        %{id: "sTestImport1", value: "value1", flags: []},
        %{id: "sTestImport2", value: 123, flags: []},
        %{id: "sTestImport3", value: 1.5, flags: []}
      ]

      {:ok, stats} =
        RecordUpserter.import(records, GameSetting, source_file_id: "Test.esm", prefix: tenant)

      assert stats.total == 3

      # Verify records were inserted
      setting1 = Ash.get!(GameSetting, "sTestImport1", tenant: tenant)
      assert setting1.value == %Ash.Union{type: :string, value: "value1"}
      assert setting1.source_file_ids == ["Test.esm"]

      setting2 = Ash.get!(GameSetting, "sTestImport2", tenant: tenant)
      assert setting2.value == %Ash.Union{type: :integer, value: 123}

      setting3 = Ash.get!(GameSetting, "sTestImport3", tenant: tenant)
      assert setting3.value == %Ash.Union{type: :float, value: 1.5}
    end

    test "upserts existing records and merges source file ids", %{tenant: tenant} do
      # First import
      records1 = [%{id: "sTestUpsert", value: "original", flags: []}]

      {:ok, _} =
        RecordUpserter.import(records1, GameSetting, source_file_id: "Base.esm", prefix: tenant)

      # Verify initial state
      setting = Ash.get!(GameSetting, "sTestUpsert", tenant: tenant)
      assert setting.value == %Ash.Union{type: :string, value: "original"}
      assert setting.source_file_ids == ["Base.esm"]

      # Second import with different source file and updated value
      records2 = [%{id: "sTestUpsert", value: "updated", flags: []}]

      {:ok, stats} =
        RecordUpserter.import(records2, GameSetting,
          source_file_id: "Expansion.esm",
          prefix: tenant
        )

      assert stats.total == 1

      # Verify upsert merged source files and updated value
      updated = Ash.get!(GameSetting, "sTestUpsert", tenant: tenant)
      assert updated.value == %Ash.Union{type: :string, value: "updated"}
      assert updated.source_file_ids == ["Base.esm", "Expansion.esm"]
    end

    test "does not duplicate source file id on re-import", %{tenant: tenant} do
      # First import
      records = [%{id: "sTestDupe", value: "test", flags: []}]

      {:ok, _} =
        RecordUpserter.import(records, GameSetting, source_file_id: "Same.esm", prefix: tenant)

      # Re-import with same source file
      {:ok, _} =
        RecordUpserter.import(records, GameSetting, source_file_id: "Same.esm", prefix: tenant)

      # Verify source file not duplicated
      setting = Ash.get!(GameSetting, "sTestDupe", tenant: tenant)
      assert setting.source_file_ids == ["Same.esm"]
    end

    test "handles empty records list", %{tenant: tenant} do
      {:ok, stats} =
        RecordUpserter.import([], GameSetting, source_file_id: "Test.esm", prefix: tenant)

      assert stats.inserted == 0
      assert stats.updated == 0
    end

    test "handles large batches", %{tenant: tenant} do
      # Create 1500 records to test chunking (chunk size is 1000)
      records =
        for i <- 1..1500 do
          %{id: "sTestBatch#{i}", value: "value#{i}", flags: []}
        end

      {:ok, stats} =
        RecordUpserter.import(records, GameSetting, source_file_id: "Test.esm", prefix: tenant)

      assert stats.total == 1500

      # Spot check some records
      assert Ash.get!(GameSetting, "sTestBatch1", tenant: tenant).value == %Ash.Union{
               type: :string,
               value: "value1"
             }

      assert Ash.get!(GameSetting, "sTestBatch1500", tenant: tenant).value == %Ash.Union{
               type: :string,
               value: "value1500"
             }
    end
  end

  describe "type casting" do
    test "handles atom flags correctly" do
      attributes = Ash.Resource.Info.attributes(GameSetting)
      # Use valid flag values: :blocked and :persistent
      record = %{id: "sTest", value: "test", flags: [:blocked, :persistent]}
      result = RecordUpserter.prepare_record(record, attributes, "Test.esm")

      # Enum array types should be dumped as string arrays
      assert is_list(result.flags)
      assert "blocked" in result.flags
      assert "persistent" in result.flags
    end

    test "union types are correctly cast and dumped" do
      attributes = Ash.Resource.Info.attributes(GameSetting)

      record = %{id: "test_string", value: "hello", flags: []}
      prepared = RecordUpserter.prepare_record(record, attributes, "Test.esm")
      assert prepared.value == %{"type" => :string, "value" => "hello"}

      record = %{id: "test_int", value: 42, flags: []}
      prepared = RecordUpserter.prepare_record(record, attributes, "Test.esm")
      assert prepared.value == %{"type" => :integer, "value" => 42}

      record = %{id: "test_float", value: 3.14, flags: []}
      prepared = RecordUpserter.prepare_record(record, attributes, "Test.esm")
      assert prepared.value == %{"type" => :float, "value" => 3.14}
    end

    test "enum arrays (flags) are correctly cast and dumped" do
      attributes = Ash.Resource.Info.attributes(GameSetting)

      record = %{id: "test_flags", value: "test", flags: [:blocked, :persistent]}
      prepared = RecordUpserter.prepare_record(record, attributes, "Test.esm")
      assert prepared.flags == ["blocked", "persistent"]
    end

    test "source_file_ids is set correctly" do
      attributes = Ash.Resource.Info.attributes(GameSetting)

      record = %{id: "test_source", value: "test", flags: []}
      prepared = RecordUpserter.prepare_record(record, attributes, "MyMod.esm")
      assert prepared.source_file_ids == ["MyMod.esm"]
    end
  end
end
