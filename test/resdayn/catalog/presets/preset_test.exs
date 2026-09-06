defmodule Resdayn.Catalog.Presets.PresetTest do
  # Async so the sandbox stays in per-test ownership rather than shared mode,
  # which would take over the connection for other modules' setup_all. Preset
  # ids differ per test because creating one creates a schema named after it.
  use Resdayn.DataCase, async: true

  alias Resdayn.Catalog.Presets
  alias Resdayn.Catalog.Presets.Preset

  # Subdomains are unique with NULLS NOT DISTINCT, so presets default to
  # claiming their own id rather than all contending for the bare domain.
  def create!(attrs) do
    Preset
    |> Ash.Changeset.for_create(:create, Map.put_new(attrs, :subdomain, attrs.id))
    |> Ash.create!()
  end

  describe "creating a preset" do
    test "stores the file list in load order" do
      preset =
        create!(%{
          id: "main",
          name: "Main",
          filenames: ["Morrowind.esm", "Tribunal.esm", "Bloodmoon.esm"]
        })

      assert preset.filenames == ["Morrowind.esm", "Tribunal.esm", "Bloodmoon.esm"]
    end

    test "creates the preset's postgres schema" do
      create!(%{id: "main_tr", name: "Tamriel Rebuilt", filenames: ["Morrowind.esm"]})

      assert schema_exists?("preset_main_tr")
    end
  end

  describe "all_tenants/0" do
    test "returns a schema name per preset, so tenant migrations can find them" do
      create!(%{id: "main_pt", name: "Project Tamriel", filenames: ["Morrowind.esm"]})
      create!(%{id: "main_oaab", name: "OAAB", filenames: ["Morrowind.esm"]})

      # Not an equality check: other suites commit their own presets outside
      # this test's sandbox transaction, so the list is shared.
      tenants = Resdayn.Repo.all_tenants()

      assert "preset_main_pt" in tenants
      assert "preset_main_oaab" in tenants
    end
  end

  describe "by_subdomain" do
    test "finds the preset serving a host label" do
      create!(%{id: "sub_tr", name: "Tamriel Rebuilt", subdomain: "tr", filenames: []})

      assert {:ok, preset} = Presets.preset_by_subdomain("tr")
      assert preset.id == "sub_tr"
    end

    test "finds the bare-domain preset when given no label" do
      create!(%{id: "sub_bare", name: "Bare", subdomain: nil, filenames: []})

      assert {:ok, preset} = Presets.preset_by_subdomain(nil)
      assert preset.id == "sub_bare"
    end

    test "only one preset can serve the bare domain" do
      create!(%{id: "sub_bare_one", name: "One", subdomain: nil, filenames: []})

      assert_raise Ash.Error.Invalid, fn ->
        create!(%{id: "sub_bare_two", name: "Two", subdomain: nil, filenames: []})
      end
    end

    test "returns an error for an unknown label, so callers can 404" do
      assert {:error, %Ash.Error.Invalid{}} = Presets.preset_by_subdomain("nope")
    end

    test "distinguishes presets by label rather than id" do
      create!(%{id: "sub_a", name: "A", subdomain: "aaa", filenames: []})
      create!(%{id: "sub_b", name: "B", subdomain: "bbb", filenames: []})

      assert {:ok, %{id: "sub_a"}} = Presets.preset_by_subdomain("aaa")
      assert {:ok, %{id: "sub_b"}} = Presets.preset_by_subdomain("bbb")
    end
  end

  describe "tenant/1" do
    test "names the schema the preset's data lives in" do
      preset = create!(%{id: "sub_tenant", name: "Tenant", filenames: []})

      assert Presets.tenant(preset) == "preset_sub_tenant"
    end
  end

  defp schema_exists?(name) do
    %{rows: [[count]]} =
      Resdayn.Repo.query!("SELECT count(*) FROM pg_namespace WHERE nspname = $1", [name])

    count == 1
  end
end
