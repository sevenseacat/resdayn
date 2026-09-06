defmodule Resdayn.Catalog.World do
  use Ash.Domain,
    otp_app: :resdayn

  resources do
    resource __MODULE__.Activator
    resource __MODULE__.Door
    resource __MODULE__.InventoryItem

    resource __MODULE__.NPC do
      define :list_npcs, action: :read
      define :list_npc_names, action: :names
      define :get_npc_by_id, action: :read, get_by: :id
    end

    resource __MODULE__.NPC.SkillValue
    resource __MODULE__.ReferencableObject

    resource __MODULE__.Container do
      define :get_container_by_id, action: :read, get_by: :id
    end

    resource __MODULE__.Creature do
      define :get_creature_by_id, action: :read, get_by: :id
    end

    resource __MODULE__.CreatureLevelledList do
      define :get_creature_levelled_list_by_id, action: :read, get_by: :id
    end

    resource __MODULE__.Region do
      define :list_populated_regions, action: :populated
      define :get_region_by_id, action: :read, get_by: :id
    end

    resource __MODULE__.Cell do
      define :get_cell_by_id, action: :read, get_by: :id
      define :named_cells_in_region, action: :named_cells_in_region, args: [:region_id]
      define :list_exterior_cells, action: :exterior
    end

    resource __MODULE__.Cell.CellReference
  end
end
