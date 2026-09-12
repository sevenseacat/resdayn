defmodule Resdayn.Catalog.Mechanics.Script.Changes.DeriveLocalVariables do
  @moduledoc """
  Fills `local_variables` from the declarations in the script source.

  Imported scripts take theirs from the file's SCVR subrecord, but a
  hand-authored script has only its text. The source is the authority either
  way, so this overwrites rather than defers — a stored list that disagrees
  with the declarations above it would be a bug, not a preference.
  """
  use Ash.Resource.Change

  alias Resdayn.Catalog.Mechanics.Script

  @impl true
  def change(changeset, _opts, _context) do
    locals =
      changeset
      |> Ash.Changeset.get_attribute(:text)
      |> Script.declared_locals()
      |> Enum.map(&elem(&1, 1))

    Ash.Changeset.force_change_attribute(changeset, :local_variables, locals)
  end
end
