defmodule Resdayn.Catalog.Calculations.TypedObject do
  @moduledoc """
  Resolves a `{type, id}` pair into the record it names.

  The vocabulary of type atoms differs by caller, so `:type_module` names the
  module whose `type_to_resource/1` does the lookup. It defaults to
  `ReferencableObject.Type` — every world reference site speaks that one.
  Override speaks its own, narrower `ResourceType`, which covers records that
  are editable rather than placeable.
  """
  use Ash.Resource.Calculation
  require Ash.Query

  @default_type_module Resdayn.Catalog.World.ReferencableObject.Type

  @impl true
  def strict_loads?, do: false

  @impl true
  def load(_query, opts, _context) do
    if opts[:field] do
      [opts[:field]]
    else
      [opts[:type_field], opts[:id_field]]
    end
  end

  @impl true
  def calculate(records, opts, context) do
    {get_type, get_id} = accessors(opts)
    type_module = Keyword.get(opts, :type_module, @default_type_module)

    # Group by object type for efficient batch loading
    typed_objects =
      records
      |> Enum.filter(get_type)
      |> Enum.group_by(get_type)
      |> Enum.flat_map(fn {type, entries} ->
        object_ids = Enum.map(entries, get_id)
        resource = type_module.type_to_resource(type)

        # The tenant has to be carried across: the resource being resolved is
        # itself preset-scoped, so a bare read would have no schema to look in.
        resource
        |> Ash.Query.for_read(:read)
        |> Ash.Query.filter(id in ^object_ids)
        |> Ash.read!(tenant: context.tenant)
        |> Enum.map(&{to_string(&1.id), &1})
      end)
      |> Map.new()

    # Return in same order as input records
    Enum.map(records, fn record ->
      case get_id.(record) do
        nil -> nil
        id -> Map.get(typed_objects, to_string(id))
      end
    end)
  end

  defp accessors(opts) do
    if opts[:field] do
      # Single field pointing to a struct with .type and .id (e.g. ReferencableObject)
      field = opts[:field]

      {
        fn record -> record |> Map.fetch!(field) |> then(&(&1 && &1.type)) end,
        fn record -> record |> Map.fetch!(field) |> then(&(&1 && &1.id)) end
      }
    else
      # Separate type and id fields (e.g. Override with resource_type + record_id)
      type_field = Keyword.fetch!(opts, :type_field)
      id_field = Keyword.fetch!(opts, :id_field)

      {
        fn record -> Map.fetch!(record, type_field) end,
        fn record -> Map.fetch!(record, id_field) end
      }
    end
  end
end
