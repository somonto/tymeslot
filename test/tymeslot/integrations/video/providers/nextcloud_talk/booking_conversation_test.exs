defmodule Tymeslot.Integrations.Video.Providers.NextcloudTalk.BookingConversationTest do
  @moduledoc """
  A booking's Talk conversation is found again rather than created twice, and
  brought up to date when it is. Exercised through the provider's room
  creation, which is how every caller reaches it; only the HTTP client is
  stubbed.
  """

  # The database holds the organiser whose language the conversation is
  # written in.
  use Tymeslot.DataCase, async: true

  @moduletag :integrations
  @moduletag :video

  import Mox

  alias Tymeslot.HTTPClientMock
  alias Tymeslot.Integrations.Video.EventDetails
  alias Tymeslot.Integrations.Video.Providers.NextcloudTalk.BookingConversation
  alias Tymeslot.Integrations.Video.Providers.NextcloudTalk.Client
  alias Tymeslot.Integrations.Video.Providers.NextcloudTalkProvider
  alias Tymeslot.Integrations.Video.RoomData

  setup :verify_on_exit!

  @room_api "https://cloud.example.com/ocs/v2.php/apps/spreed/api/v4/room"
  @room_list @room_api <> "?noStatusUpdate=1&includeLastMessage=0"
  @start ~U[2026-10-01 14:00:00Z]
  @throttled ~s({"ocs":{"meta":{"status":"failure","statuscode":429,"message":"Reached maximum delay"},"data":[]}})

  # A booking's meeting id, and the first 16 hex characters of its SHA-256,
  # which is the reference its conversation carries.
  @meeting_id "0b7f2c9e-5d41-4c1a-9e3b-7a6f1d2c8e90"
  @reference "88348006c521d01e"
  @description "Ihr Termin mit Somonto.\n\nReference: " <> @reference

  # As Talk lists the conversation an earlier attempt made for the booking:
  # public (type 3), owned by the integration's account (participant type 1).
  @made_earlier %{
    "token" => "made1st9",
    "type" => 3,
    "participantType" => 1,
    "name" => "Intro call",
    "lobbyState" => 0,
    "lobbyTimer" => 0,
    "defaultPermissions" => 246,
    "description" => @description
  }

  @config %{
    base_url: "https://cloud.example.com",
    client_id: "organiser",
    client_secret: "Abcde-Fghij-Klmno-Pqrst-Uvwxy",
    needs_reauth: false
  }

  describe "creating a booking's conversation" do
    test "looks through the organiser's conversations first, then creates one carrying the booking's reference" do
      expect(HTTPClientMock, :request, fn :get, @room_list, "", _headers, _opts ->
        listed([
          %{"token" => "note2self", "type" => 6, "participantType" => 1, "description" => ""},
          %{@made_earlier | "token" => "other123", "description" => "Reference: 0123456789abcdef"}
        ])
      end)

      expect(HTTPClientMock, :request, fn :post, @room_api, body, _headers, _opts ->
        assert Jason.decode!(body) == %{
                 "roomType" => 3,
                 "roomName" => "Intro call",
                 "permissions" => 246,
                 "lobbyState" => 0,
                 "description" => @description
               }

        created(%{"token" => "abc123xy"})
      end)

      assert {:ok, %RoomData{room_id: "abc123xy"}} =
               NextcloudTalkProvider.create_meeting_room(booking(@config))
    end

    test "lets a guest start and join the call, speak and chat" do
      expect(HTTPClientMock, :request, fn :get, @room_list, _body, _headers, _opts ->
        listed([])
      end)

      expect(HTTPClientMock, :request, fn :post, @room_api, body, _headers, _opts ->
        permissions = Jason.decode!(body)["permissions"]

        # Start and join a call, publish audio, video and screen, post in the chat.
        for granted <- [2, 4, 16, 32, 64, 128] do
          assert Bitwise.band(permissions, granted) == granted
        end

        # Ignore the lobby: there is none to ignore.
        assert Bitwise.band(permissions, 8) == 0

        created(%{"token" => "abc123xy"})
      end)

      assert {:ok, %RoomData{}} = NextcloudTalkProvider.create_meeting_room(booking(@config))
    end

    test "asks for no permission bit the oldest supported Talk would refuse" do
      expect(HTTPClientMock, :request, fn :get, @room_list, _body, _headers, _opts ->
        listed([])
      end)

      expect(HTTPClientMock, :request, fn :post, @room_api, body, _headers, _opts ->
        # Talk refuses a value above the maximum it knows, which before
        # Nextcloud 34 was 255: every bit up to and including the chat one.
        assert Jason.decode!(body)["permissions"] <= 255
        created(%{"token" => "abc123xy"})
      end)

      assert {:ok, %RoomData{}} = NextcloudTalkProvider.create_meeting_room(booking(@config))
    end

    test "never shows the meeting id itself in the conversation" do
      expect(HTTPClientMock, :request, fn :get, @room_list, _body, _headers, _opts ->
        listed([])
      end)

      expect(HTTPClientMock, :request, fn :post, @room_api, body, _headers, _opts ->
        refute body =~ @meeting_id
        created(%{"token" => "abc123xy"})
      end)

      assert {:ok, %RoomData{}} = NextcloudTalkProvider.create_meeting_room(booking(@config))
    end

    test "writes the description in fixed German whatever the organiser's language, keeping the reference" do
      organiser = insert(:user, locale: "de")

      expect(HTTPClientMock, :request, fn :get, @room_list, _body, _headers, _opts ->
        listed([])
      end)

      expect(HTTPClientMock, :request, fn :post, @room_api, body, _headers, _opts ->
        assert Jason.decode!(body)["description"] ==
                 "Ihr Termin mit Somonto.\n\nReference: " <> @reference

        created(%{"token" => "abc123xy"})
      end)

      config = @config |> booking() |> Map.put(:user_id, organiser.id)
      assert {:ok, %RoomData{}} = NextcloudTalkProvider.create_meeting_room(config)
    end

    test "gives an all-day booking's conversation no lobby either" do
      expect(HTTPClientMock, :request, fn :get, @room_list, _body, _headers, _opts ->
        listed([])
      end)

      expect(HTTPClientMock, :request, fn :post, @room_api, body, _headers, _opts ->
        body = Jason.decode!(body)
        assert body["lobbyState"] == 0
        refute Map.has_key?(body, "lobbyTimer")
        created(%{"token" => "abc123xy"})
      end)

      config =
        put_in(booking(@config), [:event_details], %EventDetails{
          summary: "Offsite",
          start_time: ~D[2026-10-01],
          end_time: ~D[2026-10-02]
        })

      assert {:ok, %RoomData{}} = NextcloudTalkProvider.create_meeting_room(config)
    end

    test "names the conversation after the meeting type, in German, without the attendee" do
      expect(HTTPClientMock, :request, fn :get, @room_list, _body, _headers, _opts ->
        listed([])
      end)

      expect(HTTPClientMock, :request, fn :post, @room_api, body, _headers, _opts ->
        assert Jason.decode!(body)["roomName"] == "Ihr Erstgespräch"
        created(%{"token" => "abc123xy"})
      end)

      config =
        put_in(
          booking(@config),
          [:event_details, Access.key!(:summary)],
          "Erstgespräch mit Lea Muster"
        )

      assert {:ok, %RoomData{}} = NextcloudTalkProvider.create_meeting_room(config)
    end

    test "adds the booker's company after an en dash" do
      expect(HTTPClientMock, :request, fn :get, @room_list, _body, _headers, _opts ->
        listed([])
      end)

      expect(HTTPClientMock, :request, fn :post, @room_api, body, _headers, _opts ->
        assert Jason.decode!(body)["roomName"] ==
                 "Ihr Erstgespräch – A&P Außenanlagengestaltung & BaumPflege"

        created(%{"token" => "abc123xy"})
      end)

      config =
        update_in(booking(@config), [:event_details], fn details ->
          %{
            details
            | summary: "Erstgespräch mit Lea Muster",
              company: "A&P Außenanlagengestaltung & BaumPflege"
          }
        end)

      assert {:ok, %RoomData{}} = NextcloudTalkProvider.create_meeting_room(config)
    end

    test "names the meeting type in the description: Erstgespräch and Beratungsgespräch" do
      for {type, company, name} <- [
            {"Erstgespräch", "Tischlerei Holz", "Ihr Erstgespräch – Tischlerei Holz"},
            {"Beratungsgespräch (intern)", "Tischlerei Holz",
             "Ihr Beratungsgespräch – Tischlerei Holz"},
            {"Beratungsgespräch", nil, "Ihr Beratungsgespräch"}
          ] do
        plain = String.replace(type, " (intern)", "")

        expect(HTTPClientMock, :request, fn :get, @room_list, _body, _headers, _opts ->
          listed([])
        end)

        expect(HTTPClientMock, :request, fn :post, @room_api, body, _headers, _opts ->
          body = Jason.decode!(body)
          assert body["roomName"] == name

          assert body["description"] ==
                   "Ihr #{plain} mit Somonto.\n\nReference: " <> @reference

          created(%{"token" => "abc123xy"})
        end)

        config =
          update_in(booking(@config), [:event_details], fn details ->
            %{details | summary: type <> " with Lea Muster", company: company}
          end)

        assert {:ok, %RoomData{}} = NextcloudTalkProvider.create_meeting_room(config)
      end
    end

    test "description/1 falls back to the generic line for a title without a meeting type" do
      assert BookingConversation.description("Erstgespräch mit Lea Muster") ==
               "Ihr Erstgespräch mit Somonto."

      assert BookingConversation.description("Intro call") == "Ihr Termin mit Somonto."
      assert BookingConversation.description(nil) == "Ihr Termin mit Somonto."
    end

    test "creates nothing while the lookup is throttled" do
      expect(HTTPClientMock, :request, fn :get, @room_list, _body, _headers, _opts ->
        {:ok, %Req.Response{status: 429, body: @throttled}}
      end)

      assert {:error, :rate_limited} =
               NextcloudTalkProvider.create_meeting_room(booking(@config))
    end

    test "creates nothing when the lookup never completes" do
      failure = %Req.TransportError{reason: :timeout}

      expect(HTTPClientMock, :request, fn :get, @room_list, _body, _headers, _opts ->
        {:error, failure}
      end)

      assert {:error, ^failure} = NextcloudTalkProvider.create_meeting_room(booking(@config))
    end

    test "a lookup answer that is not a list of conversations is not a room" do
      expect(HTTPClientMock, :request, fn :get, @room_list, _body, _headers, _opts ->
        {:ok, %Req.Response{status: 200, body: ocs(%{"token" => "abc123xy"})}}
      end)

      assert {:error, :invalid_response} =
               NextcloudTalkProvider.create_meeting_room(booking(@config))
    end
  end

  describe "adopting the conversation an earlier attempt created" do
    test "adopts it, already up to date, without creating another" do
      # Only the lookup: any further request would fail the test as unexpected.
      expect(HTTPClientMock, :request, fn :get, @room_list, _body, _headers, _opts ->
        listed([%{"token" => "other123", "type" => 3, "description" => ""}, @made_earlier])
      end)

      assert {:ok, %RoomData{} = room} =
               NextcloudTalkProvider.create_meeting_room(booking(@config))

      assert room.room_id == "made1st9"
      assert room.meeting_url == "https://cloud.example.com/index.php/call/made1st9"
    end

    test "adopts one whose description was translated or edited around the reference line" do
      expect(HTTPClientMock, :request, fn :get, @room_list, _body, _headers, _opts ->
        listed([
          %{
            @made_earlier
            | "description" => "Über Tymeslot gebucht.\r\n\r\n  Reference: #{@reference}\nNotes"
          }
        ])
      end)

      assert {:ok, %RoomData{room_id: "made1st9"}} =
               NextcloudTalkProvider.create_meeting_room(booking(@config))
    end

    for {what, room} <- [
          {"one the account only takes part in", %{"participantType" => 3}},
          {"one that is not public", %{"type" => 2}},
          {"one whose reference only starts with the booking's",
           %{"description" => "Reference: 88348006c521d01e0"}},
          {"one naming the reference inside a sentence",
           %{"description" => "See Reference: 88348006c521d01e"}}
        ] do
      test "creates a new one rather than adopting #{what}" do
        room = Map.merge(@made_earlier, unquote(Macro.escape(room)))

        expect(HTTPClientMock, :request, fn :get, @room_list, _body, _headers, _opts ->
          listed([room])
        end)

        expect(HTTPClientMock, :request, fn :post, @room_api, _body, _headers, _opts ->
          created(%{"token" => "abc123xy"})
        end)

        assert {:ok, %RoomData{room_id: "abc123xy"}} =
                 NextcloudTalkProvider.create_meeting_room(booking(@config))
      end
    end

    test "takes the call away from guests of one an older Tymeslot left permissive" do
      permissive = Map.delete(@made_earlier, "defaultPermissions")

      expect(HTTPClientMock, :request, fn :get, @room_list, _body, _headers, _opts ->
        listed([permissive])
      end)

      expect(HTTPClientMock, :request, fn :put, url, body, _headers, _opts ->
        assert url == @room_api <> "/made1st9/permissions/default"
        assert Jason.decode!(body) == %{"permissions" => 246}
        {:ok, %Req.Response{status: 200, body: ocs(%{})}}
      end)

      assert {:ok, %RoomData{room_id: "made1st9"}} =
               NextcloudTalkProvider.create_meeting_room(booking(@config))
    end

    test "lifts its lobby and renames it when it was made with a lobby and an old title" do
      stale = %{
        @made_earlier
        | "name" => "Old title",
          "lobbyState" => 1,
          "lobbyTimer" => 1_700_000_000
      }

      expect(HTTPClientMock, :request, fn :get, @room_list, _body, _headers, _opts ->
        listed([stale])
      end)

      expect(HTTPClientMock, :request, fn :put, url, body, _headers, _opts ->
        assert url == @room_api <> "/made1st9/webinar/lobby"
        assert Jason.decode!(body) == %{"state" => 0}
        {:ok, %Req.Response{status: 200, body: ocs(%{})}}
      end)

      expect(HTTPClientMock, :request, fn :put, url, body, _headers, _opts ->
        assert url == @room_api <> "/made1st9"
        assert Jason.decode!(body) == %{"roomName" => "Intro call"}
        {:ok, %Req.Response{status: 200, body: ocs(%{})}}
      end)

      assert {:ok, %RoomData{room_id: "made1st9"}} =
               NextcloudTalkProvider.create_meeting_room(booking(@config))
    end

    test "keeps it when Talk refuses the update, which no retry would change" do
      stale = %{@made_earlier | "name" => "Old title", "lobbyState" => 1}

      expect(HTTPClientMock, :request, fn :get, @room_list, _body, _headers, _opts ->
        listed([stale])
      end)

      expect(HTTPClientMock, :request, 2, fn :put, _url, _body, _headers, _opts ->
        {:ok, %Req.Response{status: 403, body: ocs(%{"error" => "permissions"})}}
      end)

      assert {:ok, %RoomData{room_id: "made1st9"}} =
               NextcloudTalkProvider.create_meeting_room(booking(@config))
    end

    test "fails, for the room job to retry, when the update never completes" do
      stale = %{@made_earlier | "lobbyState" => 1}
      failure = %Req.TransportError{reason: :timeout}

      expect(HTTPClientMock, :request, fn :get, @room_list, _body, _headers, _opts ->
        listed([stale])
      end)

      expect(HTTPClientMock, :request, fn :put, _url, _body, _headers, _opts ->
        {:error, failure}
      end)

      assert {:error, ^failure} = NextcloudTalkProvider.create_meeting_room(booking(@config))
    end
  end

  describe "room_name/2" do
    import BookingConversation, only: [room_name: 1, room_name: 2]

    test "names the room after the meeting type in German, without the attendee" do
      assert room_name("Erstgespräch mit Lea Muster") == "Ihr Erstgespräch"
      assert room_name("Beratungsgespräch mit Lea Muster") == "Ihr Beratungsgespräch"
      assert room_name("Erstgespräch with Lea Muster") == "Ihr Erstgespräch"
    end

    test "drops the (intern) a private meeting type carries" do
      assert room_name("Erstgespräch (intern) mit Lea Muster") == "Ihr Erstgespräch"
      assert room_name("Beratungsgespräch (intern) with Lea") == "Ihr Beratungsgespräch"
    end

    test "keeps a title of another form as it is, cut to Talk's limit" do
      assert room_name("Offsite") == "Offsite"
      assert room_name("Intro call") == "Intro call"
      assert room_name(String.duplicate("a", 300)) == String.duplicate("a", 255)
    end

    test "gives a booking without a title a generic name" do
      assert room_name(nil) == "Meeting"
      assert room_name("") == "Meeting"
    end

    test "cuts a long meeting type to Talk's limit" do
      name = room_name(String.duplicate("b", 300) <> " mit Lea")
      assert name == String.slice("Ihr " <> String.duplicate("b", 300), 0, 255)
    end

    test "adds the booker's company after an en dash, trimmed and with single spaces" do
      assert room_name("Erstgespräch mit Lea Muster", "A&P Außenanlagengestaltung & BaumPflege") ==
               "Ihr Erstgespräch – A&P Außenanlagengestaltung & BaumPflege"

      assert room_name("Erstgespräch (intern) mit Lea", "  A&P \n  BaumPflege ") ==
               "Ihr Erstgespräch – A&P BaumPflege"
    end

    test "keeps the name without a dash when there is no company" do
      assert room_name("Erstgespräch mit Lea Muster", nil) == "Ihr Erstgespräch"
      assert room_name("Erstgespräch mit Lea Muster", "") == "Ihr Erstgespräch"
      assert room_name("Erstgespräch mit Lea Muster", "  \t ") == "Ihr Erstgespräch"
    end

    test "cuts a long company to Talk's limit, never the meeting type" do
      name = room_name("Erstgespräch mit Lea", String.duplicate("c", 300))

      assert String.length(name) == 255
      assert name == "Ihr Erstgespräch – " <> String.duplicate("c", 255 - 19)
    end

    test "drops the company when the meeting type already fills the name" do
      type = String.duplicate("b", 300)
      assert room_name(type <> " mit Lea", "A&P") == String.slice("Ihr " <> type, 0, 255)
      assert room_name(String.duplicate("b", 250) <> " mit Lea", "A&P") ==
               "Ihr " <> String.duplicate("b", 250)
    end
  end

  test "the network budget covers the slower of creating and bringing an adopted conversation up to date" do
    lookup = Client.request_budget_ms(:get)

    assert BookingConversation.budget_ms() >= lookup + Client.request_budget_ms(:post)
    assert BookingConversation.budget_ms() >= lookup + 2 * Client.request_budget_ms(:put)
  end

  defp booking(config) do
    Map.merge(config, %{
      meeting_id: @meeting_id,
      event_details: %EventDetails{
        summary: "Intro call",
        start_time: @start,
        end_time: DateTime.add(@start, 1800, :second)
      }
    })
  end

  defp listed(rooms), do: {:ok, %Req.Response{status: 200, body: ocs(rooms)}}

  defp created(data), do: {:ok, %Req.Response{status: 201, body: ocs(data)}}

  defp ocs(data), do: Jason.encode!(%{"ocs" => %{"meta" => %{"status" => "ok"}, "data" => data}})
end
