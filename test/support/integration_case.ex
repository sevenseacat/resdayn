defmodule Resdayn.IntegrationCase do
  @moduledoc """
  This module defines the setup for integration tests that require
  the Morrowind.esm data to be imported into the database.

  The import is run exactly once, before the first integration test runs,
  regardless of how many test modules use this case.

  ## Usage

      use Resdayn.IntegrationCase

      test "..." do
        Ash.get!(Skill, 1, tenant: tenant())
      end

  The corpus is imported into the `"preset_test"` schema rather than `public`,
  because every catalog resource is scoped to a load order preset. Reads have
  to name that tenant — there is no fallback, by design.

  Note: Integration tests cannot be async because they share the imported data.
  """

  use ExUnit.CaseTemplate

  alias Resdayn.Catalog.Presets.Preset

  @preset_id "test"
  @tenant "preset_#{@preset_id}"
  @filenames ["Morrowind.esm", "Tribunal.esm"]

  using do
    quote do
      alias Resdayn.Repo

      import Ecto
      import Ecto.Changeset
      import Ecto.Query
      import Resdayn.IntegrationCase

      @moduletag :integration
    end
  end

  @doc """
  The schema the test corpus lives in. Pass as `tenant:` to every Ash call.
  """
  def tenant, do: @tenant

  setup_all do
    ensure_morrowind_imported()
    :ok
  end

  setup_all tags do
    # Integration tests must not be async - they share the imported data
    if tags[:async] do
      raise "Integration tests cannot be async: true because they share imported data"
    end

    # Use shared mode for the sandbox since we're not async
    pid = Ecto.Adapters.SQL.Sandbox.start_owner!(Resdayn.Repo, shared: true)
    on_exit(fn -> Ecto.Adapters.SQL.Sandbox.stop_owner(pid) end)
    :ok
  end

  @doc """
  Ensures Morrowind.esm has been imported exactly once.
  Safe to call from multiple test modules - only the first call will run the import.
  """
  def ensure_morrowind_imported do
    case :persistent_term.get(:morrowind_imported, false) do
      true ->
        :ok

      false ->
        # Use a lock to prevent race conditions if tests somehow start in parallel
        :global.set_lock({__MODULE__, :import_lock})

        try do
          # Double-check after acquiring lock
          if :persistent_term.get(:morrowind_imported, false) do
            :ok
          else
            do_import()
            :persistent_term.put(:morrowind_imported, true)
          end
        after
          :global.del_lock({__MODULE__, :import_lock})
        end
    end
  end

  defp do_import do
    # Creating the preset creates its schema and runs the tenant migrations
    ensure_preset()
    truncate_all_tables()

    # Include Tribunal to get quest updates (named/finish/restart)
    Enum.each(@filenames, &Resdayn.Importer.Runner.run(&1, tenant: @tenant))

    # Collate QuestVersions by name into player-concept Quest records, matching
    # what the import_catalog mix task does after the per-file imports.
    Resdayn.Importer.Record.Quest.collate(@tenant)
  end

  defp ensure_preset do
    case Ash.get(Preset, @preset_id) do
      {:ok, _preset} ->
        :ok

      {:error, _} ->
        Preset
        # Claims a subdomain rather than leaving it nil, so the one bare-domain
        # preset stays available for tests that exercise it.
        |> Ash.Changeset.for_create(:create, %{
          id: @preset_id,
          name: "Test",
          subdomain: @preset_id,
          filenames: @filenames
        })
        |> Ash.create!()
    end
  end

  @doc """
  Returns the parsed Morrowind records, parsing them if not already cached.
  Useful for re-import tests.
  """
  def get_morrowind_records do
    case :persistent_term.get(:test_morrowind_records, nil) do
      nil ->
        path = Path.join([:code.priv_dir(:resdayn), "data", "Morrowind.esm"])
        records = Resdayn.Parser.read(path) |> Enum.to_list()
        :persistent_term.put(:test_morrowind_records, records)
        records

      records ->
        records
    end
  end

  defp truncate_all_tables do
    %{rows: rows} =
      Resdayn.Repo.query!(
        """
          SELECT tablename FROM pg_tables
          WHERE schemaname = $1
          AND tablename != 'schema_migrations'
        """,
        [@tenant]
      )

    tables = rows |> List.flatten() |> Enum.map_join(", ", &~s|"#{@tenant}"."#{&1}"|)

    if tables != "" do
      Resdayn.Repo.query!("TRUNCATE #{tables} CASCADE")
    end
  end
end
