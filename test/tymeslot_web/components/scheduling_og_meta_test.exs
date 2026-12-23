defmodule TymeslotWeb.SchedulingOgMetaTest do
  @moduledoc """
  Verifies the Open Graph / Twitter social-share meta tags rendered into the
  scheduling root layout when a booking link is shared.
  """
  use TymeslotWeb.ConnCase, async: false
  @moduletag :seo

  import Tymeslot.Factory
  import Mox

  alias TymeslotWeb.Endpoint
  alias TymeslotWeb.Layouts

  setup do
    user = insert(:user, name: "Ada Lovelace")
    profile = insert(:profile, user: user, username: "ada")

    stub(Tymeslot.CalendarMock, :get_events_for_range_fresh, fn _integration, _start, _stop ->
      {:ok, []}
    end)

    insert(:calendar_integration, user: user, provider: "google", is_active: true)
    insert(:meeting_type, user: user, name: "Intro Call", duration_minutes: 30, is_active: true)

    {:ok, user: user, profile: profile, username: profile.username}
  end

  describe "organiser booking page" do
    test "always shares the Somonto card, never the organiser's photo", %{conn: conn} do
      profile = insert(:profile, user: build(:user), username: "grace", avatar: "grace.png")

      html = conn |> get(~p"/#{profile.username}") |> html_response(200)

      image = "#{Endpoint.url()}/images/brand/somonto-linkbild.jpg"
      assert html =~ ~s(<meta property="og:image" content="#{image}")
      assert html =~ ~s(<meta name="twitter:image" content="#{image}")
      assert html =~ ~s(<meta name="twitter:card" content="summary_large_image")
      assert File.exists?("priv/static/images/brand/somonto-linkbild.jpg")
    end

    test "writes title and description in German whatever the request locale", %{
      conn: conn,
      username: username
    } do
      for query <- ["", "?locale=en"] do
        html = conn |> get("/#{username}#{query}") |> html_response(200)

        assert html =~ ~s(<meta property="og:title" content="Termin mit Ada Lovelace")
        assert html =~ "Vereinbaren Sie einen Termin mit Ada Lovelace."
        assert html =~ ~s(<meta property="og:type" content="profile")
        assert html =~ ~s(<meta property="og:site_name" content="Somonto")
      end
    end

    test "builds an absolute og:url for the booking page", %{conn: conn, username: username} do
      html = conn |> get(~p"/#{username}") |> html_response(200)

      assert html =~ ~s(<meta property="og:url" content="#{Endpoint.url()}/#{username}")
    end
  end

  describe "defensive fallback (no organiser context)" do
    test "og image is the Somonto card" do
      assert Layouts.booking_og_image(%{}) =~ "/images/brand/somonto-linkbild.jpg"
    end

    test "title and description fall back to a generic German prompt" do
      refute Layouts.booking_og_title(%{}) =~ "Schedule"
      refute Layouts.booking_og_description(%{}) =~ "Pick a time"
    end
  end
end
