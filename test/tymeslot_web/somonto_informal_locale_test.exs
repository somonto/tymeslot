defmodule TymeslotWeb.SomontoInformalLocaleTest do
  @moduledoc """
  Somonto fork: `?locale=du` renders a booking page in German that says "du".
  """
  use TymeslotWeb.ConnCase, async: false
  use Gettext, backend: TymeslotWeb.Gettext

  @moduletag :utils

  import Phoenix.LiveViewTest
  import Tymeslot.Factory
  import Mox

  alias Tymeslot.Profiles.ProfileSchema
  alias Tymeslot.Locales
  alias TymeslotWeb.Helpers.LocaleFormat
  alias TymeslotWeb.Themes.Shared.BookingText

  @catalogues Path.expand("../../priv/gettext", __DIR__)

  setup do
    user = insert(:user)
    insert(:profile, user: user, username: "dutest")

    stub(Tymeslot.CalendarMock, :get_events_for_range_fresh, fn _integration, _start, _stop ->
      {:ok, []}
    end)

    insert(:calendar_integration, user: user, provider: "google", is_active: true)
    insert(:meeting_type, user: user, name: "Gespräch", duration_minutes: 30, is_active: true)
    :ok
  end

  test "the page opens in the informal variant and is announced as German", %{conn: conn} do
    conn = get(conn, "/dutest?locale=du")
    assert html_response(conn, 200) =~ ~s(lang="de")
    assert conn.assigns.locale == "du"

    {:ok, view, _html} = live(conn)
    assert render(view) =~ ~s(data-locale="du")
  end

  test "it is never remembered: the next visit is formal again", %{conn: conn} do
    conn = get(conn, "/dutest?locale=de")
    conn = get(conn, "/dutest?locale=du")
    conn = get(conn, "/dutest")
    assert conn.assigns.locale == "de"
  end

  test "own sentences are informal, all others come from the German catalogue" do
    Gettext.with_locale("du", fn ->
      assert dgettext("booking", "Your details") == "Deine Angaben"
      assert dgettext("booking", "Schedule a meeting") == "Termin vereinbaren"

      assert dngettext(
               "booking",
               "You can add up to %{count} guest.",
               "You can add up to %{count} guests.",
               2
             ) == "Du kannst bis zu 2 Gäste hinzufügen."
    end)

    Gettext.with_locale("de", fn ->
      assert dgettext("booking", "Your details") == "Ihre Angaben"
    end)
  end

  test "the organiser's stored greeting is informal only on the informal page" do
    profile = %ProfileSchema{
      booking_text_enabled: true,
      booking_greeting: "Ihr Berater ist Max Muster."
    }

    Gettext.with_locale("du", fn ->
      assert BookingText.greeting(profile, "Max") == "Dein Berater ist Max Muster."
    end)

    Gettext.with_locale("de", fn ->
      assert BookingText.greeting(profile, "Max") == "Ihr Berater ist Max Muster."
    end)
  end

  test "dates, clock and numbers follow German, and no picker offers the variant" do
    for {date, time} <- [{~D[2026-12-05], ~T[16:30:00]}] do
      assert LocaleFormat.format_weekday_date(date, "du") ==
               LocaleFormat.format_weekday_date(date, "de")

      assert LocaleFormat.format_time(time, "du") == "16:30"
    end

    assert LocaleFormat.format_number(1234.5, "du", 2) == "1.234,50"
    assert Locales.acceptable?("du")
    assert Locales.base("du") == "de"
    refute "du" in Locales.supported_codes()
  end

  test "every informal sentence exists in the template and never says Sie" do
    for path <- Path.wildcard("#{@catalogues}/du/LC_MESSAGES/*.po") do
      domain = Path.basename(path, ".po")
      known = MapSet.new(keys("#{@catalogues}/#{domain}.pot"))

      for key <- keys(path), do: assert(key in known, "#{domain}: #{inspect(key)}")

      refute File.read!(path) =~ ~r/^msgstr.*\b(Sie|Ihr|Ihre|Ihren|Ihrem|Ihrer|Ihnen)\b/mu
    end
  end

  defp keys(path) do
    for message <- Expo.PO.parse_file!(path).messages, do: Expo.Message.key(message)
  end
end
