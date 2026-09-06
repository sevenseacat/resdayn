defmodule Resdayn.Catalog.World.NPC.SkillValue do
  use Ash.Resource,
    otp_app: :resdayn,
    domain: Resdayn.Catalog.World,
    data_layer: AshPostgres.DataLayer

  postgres do
    table "npc_skill_values"
    repo Resdayn.Repo
  end

  actions do
    defaults [:read]
  end

  multitenancy do
    strategy :context
  end

  attributes do
    attribute :value, :integer, allow_nil?: false, constraints: [min: 0]
  end

  relationships do
    belongs_to :npc, Resdayn.Catalog.World.NPC,
      primary_key?: true,
      allow_nil?: false

    belongs_to :skill, Resdayn.Catalog.Characters.Skill,
      primary_key?: true,
      allow_nil?: false,
      attribute_type: :integer
  end
end
