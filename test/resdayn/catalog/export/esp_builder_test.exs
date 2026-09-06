defmodule Resdayn.Catalog.Export.EspBuilderTest do
  use Resdayn.IntegrationCase

  require Ash.Query

  alias Resdayn.Catalog.Export.{EspBuilder, Override}

  describe "run/2" do
    test "destroys overrides after successful export" do
      Override
      |> Ash.Changeset.for_create(:create, %{
        record_id: "hammer_repair",
        resource_type: :tool
      })
      |> Ash.create!(tenant: tenant())

      Override
      |> Ash.Changeset.for_create(:create, %{
        record_id: "pick_master",
        resource_type: :tool
      })
      |> Ash.create!(tenant: tenant())

      query =
        Override
        |> Ash.Query.filter(record_id in ["hammer_repair", "pick_master"])
        |> Ash.Query.set_tenant(tenant())

      {:ok, binary} = EspBuilder.run(query)
      assert byte_size(binary) > 0

      remaining = Ash.read!(query, tenant: tenant())
      assert remaining == []
    end

    test "does not destroy overrides outside the query" do
      Override
      |> Ash.Changeset.for_create(:create, %{
        record_id: "hammer_repair",
        resource_type: :tool
      })
      |> Ash.create!(tenant: tenant())

      keeper =
        Override
        |> Ash.Changeset.for_create(:create, %{
          record_id: "pick_apprentice",
          resource_type: :tool
        })
        |> Ash.create!(tenant: tenant())

      query =
        Override
        |> Ash.Query.filter(record_id == "hammer_repair")
        |> Ash.Query.set_tenant(tenant())

      {:ok, _binary} = EspBuilder.run(query)

      assert Ash.get!(Override, keeper.id, tenant: tenant())
    end
  end
end
