defmodule Tymeslot.Integrations.Calendar.LastKnownEvents do
  @moduledoc """
  Somonto: the stand-in for a live availability read that failed.

  Upstream shows no times at all while one of the host's calendars cannot be
  read. Somonto prefers a visitor who can book over a calendar that is exact
  to the minute (Niklas, 23.12.2026): the events of the last sync answer
  instead, for at most `@max_age_hours` after it.

  Accepted risk: an event the host added after that sync is not known here,
  so its time can be booked twice. Meetings booked through Tymeslot come from
  its own tables and keep blocking.

  Every active calendar must have synced within the limit. One that has not
  could hold conflicts nobody knows of, so the failure then stands, as
  upstream.
  """

  require Logger

  alias Tymeslot.Clock
  alias Tymeslot.Integrations.Calendar.AvailabilityView
  alias Tymeslot.Integrations.Calendar.CalendarEventQueries
  alias Tymeslot.Integrations.Calendar.CalendarIntegrationQueries
  alias Tymeslot.Integrations.Calendar.ProviderCalendarEventSchema

  @max_age_hours 24
  @unavailable_reasons [:some_calendars_unavailable, :all_calendars_unavailable]

  @doc """
  Returns `result` unchanged unless it says the user's calendars could not all
  be read; then the stored events of `start_date..end_date`, in the plain-map
  shape of the live read, when they are recent enough.
  """
  @spec or_stored(result, pos_integer(), Date.t(), Date.t()) :: result | {:ok, [map()]}
        when result: {:ok, list()} | {:error, term()}
  def or_stored({:error, reason} = result, user_id, %Date{} = start_date, %Date{} = end_date)
      when reason in @unavailable_reasons do
    integrations = CalendarIntegrationQueries.list_active_for_user(user_id)

    if integrations != [] and Enum.all?(integrations, &recent?/1) do
      Logger.warning("Calendars unreadable, availability answers from the last sync",
        user_id: user_id,
        reason: reason
      )

      {:ok, stored(integrations, start_date, end_date)}
    else
      result
    end
  end

  def or_stored(result, _user_id, _start_date, _end_date), do: result

  defp recent?(%{last_external_sync_at: nil}), do: false

  defp recent?(%{last_external_sync_at: synced_at}),
    do: DateTime.diff(Clock.utc_now(), synced_at, :hour) < @max_age_hours

  # The end date is inclusive, as in the live read.
  defp stored(integrations, start_date, end_date) do
    integrations
    |> Enum.map(& &1.id)
    |> CalendarEventQueries.list_blocking_for_range(
      DateTime.new!(start_date, ~T[00:00:00], "Etc/UTC"),
      DateTime.new!(Date.add(end_date, 1), ~T[00:00:00], "Etc/UTC"),
      AvailabilityView.rules(integrations)
    )
    |> Enum.map(&ProviderCalendarEventSchema.to_read_path_map/1)
  end
end
