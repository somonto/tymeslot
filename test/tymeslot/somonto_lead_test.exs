defmodule Tymeslot.SomontoLeadTest do
  @moduledoc """
  Somonto fork: every booking page follows the lead account
  (`Tymeslot.SomontoLead`).
  """

  # Not async: the setting is global.
  use Tymeslot.DataCase, async: false

  import Tymeslot.Factory

  alias Tymeslot.Availability.Schedules
  alias Tymeslot.Demo
  alias Tymeslot.Profiles
  alias Tymeslot.ThemeCustomizations

  @own %{
    "color_scheme" => "turquoise",
    "background_type" => "video",
    "background_value" => "preset:rhythm-default"
  }

  setup do
    before = Application.get_env(:tymeslot, :somonto_lead)
    on_exit(fn -> Application.put_env(:tymeslot, :somonto_lead, before) end)
    Application.put_env(:tymeslot, :somonto_lead, "lead")

    lead =
      insert(:profile,
        username: "lead",
        booking_text_enabled: true,
        booking_heading: "Lassen Sie uns sprechen!",
        booking_greeting: "Ihr Berater ist Lead.",
        booking_instruction: "Bitte wählen."
      )

    other =
      insert(:profile,
        username: "other",
        full_name: "Peter Karner",
        booking_text_enabled: true,
        booking_heading: "Eigene Überschrift",
        booking_greeting: "Eigene Begrüßung",
        booking_instruction: "Eigener Hinweis"
      )

    {:ok, _own} = ThemeCustomizations.upsert_theme_customization(other.id, "1", @own)
    %{lead: lead, other: other}
  end

  describe "design" do
    test "another organiser wears the lead's, live, and keeps the own one stored", ctx do
      assert Demo.get_theme_customization(ctx.other.id, "1").settings["color_scheme"] == "sunset"

      {:ok, _saved} =
        ThemeCustomizations.upsert_theme_customization(ctx.lead.id, "1", %{
          "color_scheme" => "ocean",
          "background_type" => "color",
          "background_value" => "#eeeeee"
        })

      worn = Demo.get_theme_customization(ctx.other.id, "1").settings
      assert worn["color_scheme"] == "ocean"
      assert worn["background_value"] == "#eeeeee"

      stored = ThemeCustomizations.get_by_profile_and_theme(ctx.other.id, "1")
      assert stored.settings["color_scheme"] == "turquoise"
    end

    test "nothing changes without a lead", ctx do
      Application.put_env(:tymeslot, :somonto_lead, nil)

      assert Demo.get_theme_customization(ctx.other.id, "1").settings["color_scheme"] ==
               "turquoise"
    end
  end

  describe "a booking page" do
    test "follows the lead's page of the same address before the lead's profile", ctx do
      lead_page = insert_page(ctx.lead, "erstgespraech", "Überschrift der Seite")
      page = insert_page(ctx.other, "erstgespraech", "Eigene Überschrift")
      elsewhere = insert_page(ctx.other, "andere", "Eigene Überschrift")

      for {scope, scheme} <- [{ctx.lead.id, "ocean"}, {{ctx.lead.id, lead_page.id}, "forest"}] do
        {:ok, _saved} =
          ThemeCustomizations.upsert_theme_customization(scope, "1", %{
            "color_scheme" => scheme,
            "background_type" => "color",
            "background_value" => "#ffffff"
          })
      end

      scheme = fn page ->
        Demo.get_theme_customization({ctx.other.id, page.id}, "1").settings["color_scheme"]
      end

      assert scheme.(page) == "forest"
      assert scheme.(elsewhere) == "ocean"

      {:ok, %{profile: shown}} = Profiles.resolve_organizer_context("other/erstgespraech")
      assert shown.booking_heading == "Überschrift der Seite"
      assert shown.booking_greeting == "Mit Peter Karner."
    end

    defp insert_page(profile, slug, heading) do
      Tymeslot.Repo.insert!(%Tymeslot.BookingPages.BookingPageSchema{
        profile_id: profile.id,
        slug: slug,
        name: slug,
        booking_theme: "1",
        booking_text_enabled: true,
        booking_heading: heading,
        booking_greeting: "Eigene Begrüßung"
      })
    end
  end

  describe "wording" do
    test "another organiser shows the lead's heading and the short greeting" do
      {:ok, %{profile: profile}} = Profiles.resolve_organizer_context("other")

      assert profile.booking_heading == "Lassen Sie uns sprechen!"
      assert profile.booking_greeting == "Mit Peter Karner."
      assert profile.booking_instruction == "Bitte wählen."
    end

    test "the lead's own page is untouched" do
      {:ok, %{profile: profile}} = Profiles.resolve_organizer_context("lead")
      assert profile.booking_greeting == "Ihr Berater ist Lead."
    end
  end

  describe "booking window" do
    setup ctx do
      lead_type =
        insert(:meeting_type, user: ctx.lead.user, slug: "15-minuten", advance_booking_days: 5)

      own =
        insert(:availability_schedule,
          profile: ctx.other,
          advance_booking_days: 60,
          buffer_before_minutes: 45
        )

      type =
        insert(:meeting_type, user: ctx.other.user, slug: "15-minuten", advance_booking_days: 30)

      %{lead_type: lead_type, schedule: own, type: type}
    end

    test "is the lead's, both ways, while the buffer stays the organiser's own", ctx do
      config = Schedules.config(ctx.schedule, ctx.type)
      assert config.max_advance_booking_days == 5
      assert config.buffer_before_minutes == 45

      ctx.lead_type |> Ecto.Changeset.change(advance_booking_days: 40) |> Tymeslot.Repo.update!()
      assert Schedules.config(ctx.schedule, ctx.type).max_advance_booking_days == 40
    end

    test "stays the organiser's own at an address the lead does not offer", ctx do
      type = insert(:meeting_type, user: ctx.other.user, slug: "andere", advance_booking_days: 30)
      assert Schedules.config(ctx.schedule, type).max_advance_booking_days == 30
    end
  end
end
