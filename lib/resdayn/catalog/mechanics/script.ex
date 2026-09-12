defmodule Resdayn.Catalog.Mechanics.Script do
  use Ash.Resource,
    otp_app: :resdayn,
    domain: Resdayn.Catalog.Mechanics,
    data_layer: AshPostgres.DataLayer,
    extensions: [Resdayn.Catalog.Importable, Resdayn.Catalog.Exportable]

  postgres do
    table "scripts"
    repo Resdayn.Repo
  end

  actions do
    defaults [:read]
  end

  changes do
    change Resdayn.Catalog.Mechanics.Script.Changes.DeriveLocalVariables, on: [:create, :update]
  end

  attributes do
    attribute :id, Resdayn.Catalog.Types.RecordId, primary_key?: true, allow_nil?: false

    attribute :text, :string, allow_nil?: false
    attribute :local_variables, {:array, :string}, default: []
    attribute :start_script, :boolean, default: false
  end

  # The name stops at the first character an identifier can't contain, which is
  # how the original compiler read them: `MockChangeScript` declares
  # "short fir`stdream" and ships a variable called "fir".
  @declaration ~r/^[ \t]*(short|long|float)[ \t]+([A-Za-z0-9_]+)/im
  @kinds %{"short" => :short, "long" => :long, "float" => :float}
  @order [:short, :long, :float]

  @doc """
  The local variables `text` declares, as `{kind, name}` pairs.

  Ordered shorts, then longs, then floats, rather than by declaration: variable
  indices are assigned per kind, so Morrowind stores SCVR grouped that way.
  `Akula_doors` declares `float timer` above `short start` and ships as
  `["start", "timer"]`.
  """
  def declared_locals(text) when is_binary(text) do
    @declaration
    |> Regex.scan(text, capture: :all_but_first)
    |> Enum.map(fn [kind, name] -> {Map.fetch!(@kinds, String.downcase(kind)), name} end)
    |> Enum.sort_by(fn {kind, _name} -> Enum.find_index(@order, &(&1 == kind)) end)
  end

  def declared_locals(_), do: []
end
