defmodule Resdayn.Repo do
  use AshPostgres.Repo, otp_app: :resdayn

  @doc """
  Schemas that tenant migrations run against — one per preset.

  Must stay in step with the `manage_tenant` template on
  `Resdayn.Catalog.Presets.Preset`; `PresetTest` asserts both agree.
  """
  def all_tenants do
    Resdayn.Catalog.Presets.list_presets!()
    |> Enum.map(&Resdayn.Catalog.Presets.tenant/1)
  end

  def min_pg_version do
    %Version{major: 17, minor: 4, patch: 0}
  end

  # Don't open unnecessary transactions
  # will default to `false` in 4.0
  def prefer_transaction? do
    false
  end

  def installed_extensions do
    # Add extensions here, and the migration generator will install them.
    ["ash-functions", "citext"]
  end
end
