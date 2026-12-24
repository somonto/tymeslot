defmodule TymeslotWeb.Dashboard.SomontoLeadDashboardTest do
  @moduledoc """
  Somonto fork: only the lead account can change the design in the dashboard.
  """

  # Not async: the setting is global.
  use TymeslotWeb.LiveCase, async: false
  @moduletag :utils

  import Tymeslot.DashboardTestHelpers

  setup :setup_dashboard_user_with_theme

  setup do
    before = Application.get_env(:tymeslot, :somonto_lead)
    on_exit(fn -> Application.put_env(:tymeslot, :somonto_lead, before) end)
  end

  @notice "Das Design gibt Somonto vor."

  test "is read-only for everybody else", %{conn: conn} do
    Application.put_env(:tymeslot, :somonto_lead, "somebody-else")
    {:ok, view, html} = live(conn, ~p"/dashboard/pages")

    assert html =~ @notice
    assert has_element?(view, "fieldset[disabled]")
    refute has_element?(view, "[phx-click='select_theme']")
  end

  test "stays open to the lead", %{conn: conn, profile: profile} do
    profile |> Ecto.Changeset.change(username: "the-lead") |> Tymeslot.Repo.update!()
    Application.put_env(:tymeslot, :somonto_lead, "the-lead")
    {:ok, view, html} = live(conn, ~p"/dashboard/pages")

    refute html =~ @notice
    refute has_element?(view, "fieldset[disabled]")
    assert has_element?(view, "[phx-click='select_theme']")
  end
end
