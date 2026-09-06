defmodule Resdayn.Catalog.Changes.DeleteReferencableObject do
  use Ash.Resource.Change

  @impl true
  def change(changeset, _opts, _context) do
    # Run after the specialized resource is destroyed
    Ash.Changeset.after_action(changeset, fn changeset, record ->
      # Delete the corresponding ReferencableObject from the same preset.
      Resdayn.Catalog.World.ReferencableObject
      |> Ash.get!(record.id, tenant: changeset.tenant)
      |> Ash.destroy!(return_notifications?: true, tenant: changeset.tenant)

      {:ok, record}
    end)
  end
end
