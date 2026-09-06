defmodule Resdayn.Catalog.Presets.Preset do
  @moduledoc """
  A named load order, stored in the public schema.

  `filenames` does double duty: it is both the set of files to import and the
  order to import them in, because the importer resolves overrides by import
  sequence — the last file to touch a record wins, which is what the game does.

  Creating a preset creates its Postgres schema and runs the tenant migrations
  against it, via `manage_tenant`. Populating it is a separate step.
  """
  use Ash.Resource,
    otp_app: :resdayn,
    domain: Resdayn.Catalog.Presets,
    data_layer: AshPostgres.DataLayer

  postgres do
    table "presets"
    repo Resdayn.Repo

    manage_tenant do
      template ["preset_", :id]
    end
  end

  actions do
    defaults [:read, :create]
    default_accept [:id, :name, :subdomain, :filenames, :position]

    @doc """
    The preset a host label selects. `nil` selects the preset served on the bare
    domain. Returns nothing when the label is unknown, so callers can 404.
    """
    read :by_subdomain do
      argument :subdomain, :string, allow_nil?: true
      get? true

      # The nil case needs spelling out: `==` compiles to SQL `=`, and
      # `subdomain = NULL` matches nothing.
      filter expr(
               subdomain == ^arg(:subdomain) or
                 (is_nil(subdomain) and is_nil(^arg(:subdomain)))
             )
    end
  end

  preparations do
    prepare build(sort: [:position])
  end

  attributes do
    attribute :id, :string, primary_key?: true, allow_nil?: false

    attribute :name, :string, allow_nil?: false, description: "Shown in the preset picker"

    attribute :subdomain, :string,
      description: ~s|Host label that selects this preset, eg. "tr". Nil serves on the bare host.|

    attribute :filenames, {:array, :string},
      allow_nil?: false,
      description: "Data files to import, in load order"

    attribute :position, :integer, default: 0, description: "Ordering in the preset picker"

    timestamps()
  end

  identities do
    identity :unique_subdomain, [:subdomain], nils_distinct?: false
  end
end
