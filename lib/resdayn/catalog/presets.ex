defmodule Resdayn.Catalog.Presets do
  @moduledoc """
  Named load orders.

  A preset is an ordered list of data files that gets imported into its own
  Postgres schema, so the same catalog can be browsed as vanilla Morrowind, as
  Morrowind plus Tamriel Rebuilt, and so on. Every other resource in the catalog
  is scoped to a preset via schema-based multitenancy; `Preset` itself is not.
  """
  use Ash.Domain,
    otp_app: :resdayn

  resources do
    resource Resdayn.Catalog.Presets.Preset do
      define :list_presets, action: :read
      define :get_preset, action: :read, get_by: [:id]
      define :preset_by_subdomain, action: :by_subdomain, args: [:subdomain]
    end
  end

  @doc """
  The schema a preset's data lives in. Mirrors its `manage_tenant` template.
  """
  def tenant(%Resdayn.Catalog.Presets.Preset{id: id}), do: "preset_#{id}"
end
