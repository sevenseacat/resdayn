defmodule Mix.Tasks.Resdayn.ExportDemo do
  @moduledoc """
  Exports a demo dialogue ESP for the Goatmire conference talk.

  Usage: mix resdayn.export_demo
  """

  use Mix.Task

  alias Resdayn.Catalog.Dialogue.{Topic, Response, QuestVersion, JournalEntry}
  alias Resdayn.Catalog.Dialogue.Response.Condition
  alias Resdayn.Catalog.Mechanics.Script

  @output_path "../exported/something_prepared_earlier.esp"
  @morrowind_esm_size 79_837_557

  # Outdoors in Gnisis — the dialogue NPC who walks over and coughs
  @npc "hainab lasamsi"

  # Seconds between putting the lockpick away and Hainab setting off, to leave
  # room for the "let's think about what we've actually done here" bit. His run
  # from Arvs-Drelen adds to this, so tune it down once that leg is timed.
  @spiel_delay 5

  def run(_argv) do
    records = [attention_script(), greeting(), many_others(), journal()]

    {:ok, binary} = Resdayn.Exporter.build([data_file() | records])
    File.write!(@output_path, binary)

    Mix.shell().info("Wrote #{byte_size(binary)} bytes to #{@output_path}")
  end

  defp data_file do
    %Resdayn.Catalog.Mechanics.DataFile{
      id: "goatmire_demo",
      filename: "goatmire_demo.esp",
      version: Decimal.new("1.0"),
      master: false,
      company: "Rebecca Le",
      description: "Goatmire conference talk demo dialogue",
      dependencies: [%{filename: "Morrowind.esm", size: @morrowind_esm_size}]
    }
  end

  # Auto-running start script: after a delay, makes the NPC run over to the
  # player, cough, and trigger the greeting dialogue.
  defp attention_script do
    %Script{
      id: "goatmire_attention",
      start_script: true,
      local_variables: ["dist", "px", "py", "pz", "timer", "stage", "eq", "drawn"],
      text: """
      Begin goatmire_attention
      float dist
      float px
      float py
      float pz
      float timer
      short stage
      short eq
      short drawn

      ; Disable a bunch of annoying NPCs that are getting in the way
      "molvirian palenix"->Disable
      "maeonius man-llu"->Disable
      "largakh gro-bulfim"->Disable
      "abishpulu shand"->Disable
      "ughash gro-batul"->Disable

      ; Hainab should be walking around up near Arvs-Drelen

      ; stage 0: waiting for the lockpick to come out
      ; stage 1: lockpick out, running around at a ridiculous speed
      ; stage 2: lockpick away, spiel window counting down
      ; stage 3: travelling to the player; 4: greeting fired

      if ( stage == 4 )
          return
      endif

      set eq to ( Player->HasItemEquipped "pick_apprentice_01" )
      set drawn to ( Player->GetWeaponDrawn )

      ; Needs both: equipping from the menu leaves the pick sheathed, and
      ; advancing on that alone would let stage 1 end on the very next frame
      if ( stage == 0 )
          if ( eq == 1 )
              if ( drawn == 1 )
                  set stage to 1
              endif
          endif
          return
      endif

      ; Wait for the pick to be put away with F rather than unequipped from the
      ; menu — rummaging in the inventory to advance the demo looks like a cheat
      if ( stage == 1 )
          if ( drawn == 0 )
              set timer to 0
              set stage to 2
          endif
          return
      endif

      ; Hold him back long enough for the spiel to get going, so the cough
      ; lands as an interruption instead of a second thing happening at once
      if ( stage == 2 )
          set timer to ( timer + GetSecondsPassed )
          if ( timer < #{@spiel_delay} )
              return
          endif
          set px to ( Player->GetPos x )
          set py to ( Player->GetPos y )
          set pz to ( Player->GetPos z )
          ; Silence his auto-greet so it doesn't pre-empt our cough
          "#{@npc}"->SetHello 0
          "#{@npc}"->ForceRun
          "#{@npc}"->AITravel px py pz
          set stage to 3
          return
      endif

      set dist to ( "#{@npc}"->GetDistance Player )

      if ( dist < 250 )
          ; Swap to follow AI at close range: it turns him to face the player
          ; and keeps him facing them until they start the conversation
          "#{@npc}"->AIFollow Player 0 0 0 0
          "#{@npc}"->Say "Vo\\d\\m\\Idl_DM001.mp3" "*cough cough*"
          MessageBox "Someone looks like they're trying to get your attention."
          set stage to 4
      endif

      End
      """
    }
  end

  defp greeting do
    %Topic{
      id: Ash.CiString.new("Greeting 0"),
      type: :greeting,
      responses: [
        %Response{
          id: "goatmire_greet_1",
          content:
            "Hello, %PCName! Though I suspect I'm not just talking to you.... " <>
              "I can sense many others listening to my words as well. " <>
              "Hello to you all!",
          speaker_npc_id: Ash.CiString.new(@npc),
          script_content: ~S(Journal "goatmire_demo" 10)
        }
      ]
    }
  end

  defp many_others do
    %Topic{
      id: Ash.CiString.new("many others"),
      type: :topic,
      responses: [
        %Response{
          id: "goatmire_choice_good",
          content: "Fantastic. Glad I could help! Enjoy the rest of the conference!",
          speaker_npc_id: Ash.CiString.new(@npc),
          conditions: [%Condition{function: :choice, operator: :=, value: 1}],
          script_content: "Goodbye
\"#{@npc}\"->ClearForceRun
\"#{@npc}\"->AIWander 50000 50000 50000 reset"
        },
        %Response{
          id: "goatmire_choice_bad",
          content: "Oh, I'm sorry to hear that. Maybe next time!",
          speaker_npc_id: Ash.CiString.new(@npc),
          conditions: [%Condition{function: :choice, operator: :=, value: 2}]
        },
        %Response{
          id: "goatmire_others_default",
          content:
            "Yes, there are lots of people reading right now! It's really quite interesting. " <>
              "Anyway, I wanted to ask you how your presentation is going - " <>
              "have you really demonstrated how interesting our world is?",
          speaker_npc_id: Ash.CiString.new(@npc),
          script_content: ~S(Choice "I think so!" 1 "Oh no it's going awfully" 2)
        }
      ]
    }
  end

  defp journal do
    %QuestVersion{
      id: Ash.CiString.new("goatmire_demo"),
      name: "Goatmire Conference Demo",
      journal_entries: [
        %JournalEntry{
          id: "goatmire_journal_1",
          index: 10,
          content:
            "I had a conversation with Hainab Lasamsi and he seemed to be aware " <>
              "that he's involved in my Goatmire talk demonstration. But how?"
        }
      ]
    }
  end
end
