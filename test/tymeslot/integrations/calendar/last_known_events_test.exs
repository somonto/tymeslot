defmodule Tymeslot.Integrations.Calendar.LastKnownEventsTest do
  @moduledoc """
  Somonto: while a host's calendar cannot be read, availability answers from
  the events of the last sync, for at most a day after it, and still counts
  the failed read for the operator's alerts.
  """

  use Tymeslot.DataCase, async: false

  import Mox

  alias Tymeslot.Integrations.Calendar.Events
  alias Tymeslot.Integrations.HealthCheck.AvailabilityRefusalSchema
  alias Tymeslot.TestMocks

  @moduletag :calendar
  @moduletag :capture_log

  @path "/cal/termine/"

  setup :verify_on_exit!

  setup do
    TestMocks.setup_calendar_mocks()
    %{user: insert(:user)}
  end

  defp integration(user, attrs) do
    insert(
      :calendar_integration,
      Keyword.merge(
        [user: user, calendar_paths: [@path], last_external_sync_at: minutes_ago(30)],
        attrs
      )
    )
  end

  defp minutes_ago(minutes),
    do: DateTime.utc_now() |> DateTime.add(-minutes, :minute) |> DateTime.truncate(:second)

  defp event(integration, attrs \\ []) do
    start_at = DateTime.add(DateTime.utc_now(:microsecond), 1, :day)

    insert(
      :provider_calendar_event,
      Keyword.merge(
        [
          calendar_integration: integration,
          provider: "caldav",
          provider_calendar_id: @path,
          start_at: start_at,
          end_at: DateTime.add(start_at, 1, :hour)
        ],
        attrs
      )
    )
  end

  defp read(user, live_result) do
    stub(Tymeslot.CalendarMock, :get_events_for_range_fresh, fn _user_id, _start, _end ->
      live_result
    end)

    today = Date.utc_today()
    Events.get_events_for_range_fresh(user.id, today, Date.add(today, 5))
  end

  for reason <- [:all_calendars_unavailable, :some_calendars_unavailable] do
    test "answers #{reason} with the events of the last sync", %{user: user} do
      stored = user |> integration([]) |> event()

      assert {:ok, [known]} = read(user, {:error, unquote(reason)})
      assert known.uid == stored.uid
      assert DateTime.compare(known.start_time, stored.start_at) == :eq
      assert DateTime.compare(known.end_time, stored.end_at) == :eq
    end
  end

  test "keeps status and transparency, so a free entry does not block", %{user: user} do
    user |> integration([]) |> event(transparency: "transparent")

    assert {:ok, [%{transparency: "transparent", status: "confirmed"}]} =
             read(user, {:error, :all_calendars_unavailable})
  end

  test "an empty calendar that synced recently reads as free", %{user: user} do
    integration(user, [])
    assert {:ok, []} = read(user, {:error, :all_calendars_unavailable})
  end

  test "still counts the failed read for the alerts", %{user: user} do
    integration(user, [])
    assert {:ok, []} = read(user, {:error, :all_calendars_unavailable})
    assert [%{refusals: 1}] = Repo.all(AvailabilityRefusalSchema)
  end

  test "refuses when the last sync is more than a day old", %{user: user} do
    user |> integration(last_external_sync_at: minutes_ago(24 * 60 + 5)) |> event()

    assert {:error, :all_calendars_unavailable} =
             read(user, {:error, :all_calendars_unavailable})
  end

  test "refuses when one of several calendars never synced", %{user: user} do
    integration(user, [])
    integration(user, last_external_sync_at: nil)

    assert {:error, :some_calendars_unavailable} =
             read(user, {:error, :some_calendars_unavailable})
  end

  test "refuses without any calendar", %{user: user} do
    assert {:error, :all_calendars_unavailable} =
             read(user, {:error, :all_calendars_unavailable})
  end

  test "leaves a live answer and any other error alone", %{user: user} do
    user |> integration([]) |> event()

    assert {:ok, []} = read(user, {:ok, []})
    assert {:error, :timeout} = read(user, {:error, :timeout})
  end
end
