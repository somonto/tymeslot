defmodule Tymeslot.SomontoLead do
  @moduledoc """
  Somonto fork: every booking page follows one account, the lead
  (`config :tymeslot, :somonto_lead, "<username>"`, on in production).

  What the lead sets up in Tymeslot applies to everybody at once: the design,
  the introductory heading and instruction, and how many days ahead a meeting
  type of the same address can be booked. A booking page follows the lead's
  page of the same address (`erstgespraech`), and the lead's profile where the
  lead has no such page. What another organiser saves for
  these stays stored but is not used. Working hours, calendars, buffers and
  notice stay each organiser's own.

  Without the setting (tests, development) nothing here applies.
  """

  alias Tymeslot.BookingPages
  alias Tymeslot.BookingPages.BookingPageQueries
  alias Tymeslot.MeetingTypes.MeetingTypeQueries
  alias Tymeslot.Profiles.ProfileQueries
  alias Tymeslot.Profiles.ProfileSchema
  alias Tymeslot.ThemeCustomizations
  alias Tymeslot.ThemeCustomizations.ThemeCustomizationSchema

  # Orange on plain white: the look until the lead has saved one.
  @house_design %{
    "color_scheme" => "sunset",
    "background_type" => "color",
    "background_value" => "#ffffff"
  }

  @doc """
  Whether the organiser with this username follows the lead.
  """
  @spec follows?(String.t() | nil) :: boolean()
  def follows?(username) do
    lead = lead_username()
    is_binary(lead) and username != lead
  end

  @doc """
  The profile as its booking page shows it: with the lead's heading and
  instruction and the greeting "Mit <name>.", unless it is the lead's own.
  """
  @spec dress(ProfileSchema.t(), String.t()) :: ProfileSchema.t()
  def dress(profile, display_name) do
    with true <- follows?(profile.username),
         %ProfileSchema{} = lead <- lead_profile(),
         %{booking_text_enabled: true} = lead <- lead_as(lead, profile) do
      %{
        profile
        | booking_text_enabled: true,
          booking_heading: lead.booking_heading,
          booking_greeting: "Mit #{display_name}.",
          booking_instruction: lead.booking_instruction
      }
    else
      _own_wording -> profile
    end
  end

  @doc """
  The design a profile's pages wear in place of its own, or `:own` when it
  does not follow the lead.
  """
  @spec customization(ThemeCustomizations.scope(), String.t()) ::
          ThemeCustomizationSchema.t() | :own
  def customization(scope, theme_id) do
    profile_id = ThemeCustomizations.scope_profile_id(scope)

    case lead_username() && lead_profile() do
      nil ->
        if lead_username(), do: house_design(theme_id), else: :own

      %ProfileSchema{id: ^profile_id} ->
        :own

      %ProfileSchema{id: lead_id} ->
        page_design(lead_id, scope, theme_id) ||
          ThemeCustomizations.get_by_profile_and_theme(lead_id, theme_id) ||
          house_design(theme_id)
    end
  end

  defp page_design(lead_id, {profile_id, page_id}, theme_id) do
    with {:ok, %{slug: slug}} <- BookingPages.fetch(profile_id, page_id),
         %{id: lead_page_id} <- BookingPageQueries.get_by_slug(lead_id, slug) do
      ThemeCustomizations.get_by_profile_and_theme({lead_id, lead_page_id}, theme_id)
    else
      _no_such_page -> nil
    end
  end

  defp page_design(_lead_id, _profile_id, _theme_id), do: nil

  # The lead as the lead's page of the same address presents it.
  defp lead_as(lead, %{booking_page: %{slug: slug}}) do
    case BookingPageQueries.get_by_slug(lead.id, slug) do
      nil -> lead
      page -> BookingPages.apply_to_profile(lead, page)
    end
  end

  defp lead_as(lead, _own_page), do: lead

  @doc """
  The lead's active meeting type at the same address (`15-minuten`), whose
  booking window applies to `meeting_type`. Nil for the lead's own types, and
  for an address the lead does not offer.
  """
  @spec meeting_type_for(map() | nil) :: map() | nil
  def meeting_type_for(%{user_id: user_id, slug: slug})
      when is_integer(user_id) and is_binary(slug) do
    case lead_username() && lead_profile() do
      %ProfileSchema{user_id: lead_id} when lead_id != user_id ->
        lead_id
        |> MeetingTypeQueries.list_active_meeting_types()
        |> Enum.find(&(&1.slug == slug))

      _own_or_no_lead ->
        nil
    end
  end

  def meeting_type_for(_no_type), do: nil

  @doc """
  The lead's profile, or nil when there is none.
  """
  @spec lead_profile() :: ProfileSchema.t() | nil
  def lead_profile do
    with username when is_binary(username) <- lead_username(),
         {:ok, profile} <- ProfileQueries.get_by_username(username) do
      profile
    else
      _no_lead -> nil
    end
  end

  defp lead_username, do: Application.get_env(:tymeslot, :somonto_lead)

  defp house_design(theme_id),
    do: %ThemeCustomizationSchema{theme_id: theme_id, settings: @house_design}
end
