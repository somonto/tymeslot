defmodule Tymeslot.SomontoFixedDesignTest do
  @moduledoc """
  Somonto fork: with `:somonto_fixed_design` every booking page wears Somonto's
  colours, whatever its organiser saved.
  """

  # Not async: the flag is global.
  use Tymeslot.DataCase, async: false

  import Tymeslot.Factory

  alias Tymeslot.Demo
  alias Tymeslot.ThemeCustomizations

  setup do
    before = Application.get_env(:tymeslot, :somonto_fixed_design, false)
    on_exit(fn -> Application.put_env(:tymeslot, :somonto_fixed_design, before) end)

    profile = insert(:profile)

    {:ok, _saved} =
      ThemeCustomizations.upsert_theme_customization(profile.id, "1", %{
        "color_scheme" => "turquoise",
        "background_type" => "video",
        "background_value" => "preset:rhythm-default"
      })

    %{profile: profile}
  end

  test "ignores the organiser's colours and background, and keeps them stored", %{
    profile: profile
  } do
    Application.put_env(:tymeslot, :somonto_fixed_design, true)

    assert Demo.get_theme_customization(profile.id, "1").settings == %{
             "color_scheme" => "sunset",
             "background_type" => "color",
             "background_value" => "#ffffff"
           }

    stored = ThemeCustomizations.get_by_profile_and_theme(profile.id, "1")
    assert stored.settings["color_scheme"] == "turquoise"
  end

  test "serves the organiser's own design without the flag", %{profile: profile} do
    Application.put_env(:tymeslot, :somonto_fixed_design, false)

    assert Demo.get_theme_customization(profile.id, "1").settings["color_scheme"] == "turquoise"
  end
end
