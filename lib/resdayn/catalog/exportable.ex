defmodule Resdayn.Catalog.Exportable do
  @moduledoc """
  An extension for resources that can be exported from the Library.

  This extension will:
  * Add a generic `:update` action accepting all editable attributes
  * Add a generic `:create` action, for authoring records that came from no
    data file
  * Create/upsert an Override record whenever the resource is created or updated

  Attributes excluded from both actions are `flags` and `source_file_ids`, both
  added by Importable and both meaningless for a hand-authored record.

  `:update` additionally excludes primary key attributes and anything ending in
  `_filename`. `:create` accepts both: the primary key is the record's editor
  ID, which is the author's most significant input, and there is no imported
  record to inherit asset paths from.
  """
  use Spark.Dsl.Extension, transformers: [__MODULE__.AddActions]

  defmodule AddActions do
    use Spark.Dsl.Transformer

    @excluded_attributes [:flags, :source_file_ids]

    def transform(dsl_state) do
      resource_type =
        dsl_state.persist.module
        |> Resdayn.Catalog.Export.Override.ResourceType.resource_to_type()

      attributes = Ash.Resource.Info.attributes(dsl_state)

      foreign_keys =
        dsl_state
        |> Ash.Resource.Info.relationships()
        |> Enum.filter(&(&1.type == :belongs_to))
        |> Enum.map(& &1.source_attribute)

      creatable = accepted(attributes, foreign_keys, fn _attr -> false end)

      updatable =
        accepted(attributes, foreign_keys, fn attr ->
          attr.primary_key? || String.ends_with?(to_string(attr.name), "_filename")
        end)

      dsl_state
      |> Ash.Resource.Builder.add_action(:create, :create,
        accept: creatable,
        changes: [override_change(resource_type, :create)]
      )
      |> Ash.Resource.Builder.add_action(:update, :update,
        accept: updatable,
        require_atomic?: false,
        changes: [override_change(resource_type, :update)]
      )
    end

    defp accepted(attributes, foreign_keys, also_reject?) do
      attributes
      |> Enum.reject(&(&1.name in @excluded_attributes || also_reject?.(&1)))
      |> Enum.map(& &1.name)
      |> Enum.concat(foreign_keys)
      |> Enum.uniq()
    end

    defp override_change(resource_type, on) do
      %Ash.Resource.Change{
        change: {Resdayn.Catalog.Changes.CreateOverride, resource_type: resource_type},
        on: [on],
        where: []
      }
    end

    def after?(Resdayn.Catalog.Importable.AddImportAttributes), do: true
    def after?(_), do: false
  end
end
