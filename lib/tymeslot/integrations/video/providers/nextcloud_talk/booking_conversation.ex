defmodule Tymeslot.Integrations.Video.Providers.NextcloudTalk.BookingConversation do
  @moduledoc """
  The Talk conversation a booking gets, and how it is found again.

  Every booking gets a public conversation named after its meeting type, with
  no lobby: a guest holding the link gets straight in (Somonto fork, decision
  of 02.12.2026). The name is German, "Ihr <meeting type>", without the
  attendee's name but with their company when they gave one, see
  `room_name/2`.

  ## What a guest may do

  The conversation's default permissions settle what a guest may do once in.
  The creating call sets them, which it may from Talk 21.1. In the Somonto
  fork a guest may start the call, so a lead never waits for the organiser
  to open it.

  ## One conversation per booking

  A room job that gave up waiting, or a server whose answer arrived too late,
  can leave a conversation behind that the booking never learnt about, and a
  retry would create a second one. So a booking's conversation carries a
  reference derived from its meeting id in the description, and creation first
  looks through the organiser's conversations for it, adopting the one an
  earlier attempt made instead of creating another.

  Talk offers no way to create a conversation idempotently. The object types a
  user may attach at creation each bring behaviour a booking cannot have:
  `event` refuses renaming, which a reschedule needs, `instant_meeting` is
  deleted after a day without activity, and the phone types refuse a lobby.
  The description is the one field left that the listing returns in full to
  the owner.

  The description is written in the organiser's language, with the reference
  on a line of its own after the translated text, so no translation can drop
  it. Only a public conversation the integration's account owns is adopted,
  and only when a line of its description is exactly that reference, so a
  conversation the organiser merely takes part in never counts.

  An adopted conversation is brought up to date: a booking rescheduled while
  it had no recorded room would otherwise keep the name the earlier attempt
  gave it, and one made before the fork dropped the lobby would still hold
  guests in it.

  The lookup lists conversations rather than asking for one by token, since
  only a lookup by token counts towards Nextcloud's brute-force throttling of
  the calling address. The reference is a hash, so the conversation never
  shows the meeting id itself.

  Transport only, like `Tymeslot.Integrations.Video.Providers.NextcloudTalk.Client`:
  a failure comes back as the client reported it, for the provider to judge.
  """

  use Gettext, backend: TymeslotWeb.Gettext

  alias Tymeslot.CustomFields.CompanyAnswer
  alias Tymeslot.Emails.RecipientLocale
  alias Tymeslot.Integrations.Video.Providers.LinkRoom
  alias Tymeslot.Integrations.Video.Providers.NextcloudTalk.Client

  require Logger

  # A public conversation: anyone holding the link may join as a guest.
  @public_conversation 3

  # The participant type of the account that owns a conversation.
  @owner 1

  # Lobby state 0: no lobby, everyone gets straight in.
  @no_lobby 0

  # What a guest may do, as Talk's attendee permission bits: start a call (2),
  # join it (4), publish audio (16), video (32) and their screen (64), and post
  # in the chat (128). Talk adds its own "custom" bit (1).
  #
  # Start call (2) is granted in the Somonto fork (02.12.2026): a lead joining
  # before the organiser starts the call instead of waiting for them.
  # "Ignore lobby" (8) stays out; with no lobby it would change nothing.
  #
  # Reactions (256) are left out too, though a guest arguably should have
  # them: the bit exists only from Nextcloud 34, and Talk refuses a value
  # above the maximum it knows, so sending it would break every server between
  # this provider's Talk 21.1 floor and that release. Before Nextcloud 34 the
  # chat bit carried reactions anyway.
  @guest_permissions 2 + 4 + 16 + 32 + 64 + 128

  @max_room_name_length 255

  # An en dash between spaces, as Austrian typography sets it.
  @company_separator " \u2013 "

  # Never translated: it is how an earlier attempt's conversation is found.
  @reference_label "Reference: "

  # Fixed German, not gettext: every Somonto guest speaks German. A booking
  # whose meeting type is known gets "Ihr <meeting type> mit Somonto."
  # (Niklas 03.12.2026), any other this generic line.
  @description "Ihr Termin mit Somonto."

  @doc """
  Returns the booking's conversation as Talk describes it, and whether it was
  `:created` now or `:adopted` from an earlier attempt and brought up to date.

  The two are told apart because an adopted conversation says nothing about
  what the server would do with a new one: it was made when the server still
  allowed it.

  `config` carries the booking's `:event_details`, its `:meeting_id` and the
  organiser's `:user_id`. Without a meeting id nothing earlier can belong to
  it, so a conversation is created straight away.
  """
  @spec find_or_create(Client.credentials(), map()) ::
          {:ok, term(), :created | :adopted} | {:error, Client.error()}
  def find_or_create(credentials, config) do
    case LinkRoom.slug(Map.get(config, :meeting_id)) do
      {:ok, reference} ->
        wanted = params(config, reference)

        case find(credentials, reference, wanted, config) do
          {:ok, nil} -> created(credentials, wanted)
          {:ok, room} -> {:ok, room, :adopted}
          {:error, _reason} = error -> error
        end

      {:error, :empty_meeting_id} ->
        created(credentials, params(config, nil))
    end
  end

  defp created(credentials, wanted) do
    with {:ok, room} <- Client.create_room(credentials, wanted), do: {:ok, room, :created}
  end

  @doc """
  The longest `find_or_create/2` can wait on the network, in milliseconds: a
  lookup, then either the creation it did not make unnecessary or the lobby
  move, rename and permissions that bring an adopted conversation up to date.
  """
  @spec budget_ms() :: pos_integer()
  def budget_ms do
    Client.request_budget_ms(:get) +
      max(Client.request_budget_ms(:post), 3 * Client.request_budget_ms(:put))
  end

  @doc """
  The lobby settings for a booking's conversation, as Talk's lobby endpoint
  takes them: no lobby, whenever the meeting starts. A reschedule sends them
  too, which also opens a conversation made while the lobby still held guests.
  """
  @spec lobby(DateTime.t() | NaiveDateTime.t() | Date.t() | nil) :: map()
  def lobby(_start_time), do: %{"state" => @no_lobby}

  @doc """
  The conversation name for a booking titled `summary`: "Ihr <meeting type>"
  when the title has the form "<meeting type> with/mit <name>", with a
  trailing " (intern)" dropped from the type. Any other title is kept as it
  is, a missing one gets a generic name.

  The booker's `company`, when given, follows after an en dash:
  "Ihr Erstgespräch – A&P Außenanlagengestaltung". The name is cut to Talk's
  limit, by cutting the company: the part before the dash stays whole.
  """
  @spec room_name(term(), term()) :: String.t()
  def room_name(summary, company \\ nil)

  def room_name(summary, company) when is_binary(summary) and summary != "" do
    name =
      case meeting_type(summary) do
        nil -> summary
        type -> "Ihr " <> type
      end

    name
    |> String.slice(0, @max_room_name_length)
    |> with_company(CompanyAnswer.clean(company))
  end

  def room_name(_summary, _company), do: dgettext("integrations_video", "Meeting")

  defp with_company(name, nil), do: name

  defp with_company(name, company) do
    room = @max_room_name_length - String.length(name) - String.length(@company_separator)

    case company |> String.slice(0, max(room, 0)) |> String.trim_trailing() do
      "" -> name
      company -> name <> @company_separator <> company
    end
  end

  # A booking title as `Tymeslot.Bookings.BookingTitle.render/2` builds it,
  # "<meeting type> with <name>" or "<meeting type> mit <name>"; the greedy
  # match cuts at the last separator. Regexes stay inline: OTP 28 cannot keep
  # a compiled one in a module attribute.
  defp meeting_type(summary) do
    with [_title, type] <- Regex.run(~r/\A(.+) (?:with|mit) .+\z/su, summary),
         type = type |> String.replace(~r/\s*\(intern\)\z/u, "") |> String.trim(),
         true <- type != "" do
      type
    else
      _ -> nil
    end
  end

  defp find(credentials, reference, wanted, config) do
    case Client.list_rooms(credentials) do
      {:ok, rooms} when is_list(rooms) ->
        case Enum.find(rooms, &earlier_attempt?(&1, reference)) do
          nil -> {:ok, nil}
          room -> adopt(credentials, room, wanted, config)
        end

      {:ok, _not_a_list} ->
        {:error, :invalid_response}

      {:error, _reason} = error ->
        error
    end
  end

  defp earlier_attempt?(
         %{"type" => @public_conversation, "participantType" => @owner, "description" => text},
         reference
       )
       when is_binary(text) do
    text
    |> String.split(~r/\R/)
    |> Enum.any?(&(String.trim(&1) == @reference_label <> reference))
  end

  defp earlier_attempt?(_room, _reference), do: false

  defp adopt(credentials, %{"token" => token} = room, wanted, config) when is_binary(token) do
    Logger.info("Nextcloud Talk already holds this booking's conversation, adopting it",
      integration_id: Map.get(config, :integration_id),
      meeting_id: Map.get(config, :meeting_id)
    )

    with :ok <- sync_lobby(credentials, room, wanted, config),
         :ok <- sync_name(credentials, room, wanted, config),
         :ok <- sync_permissions(credentials, room, wanted, config) do
      {:ok, room}
    end
  end

  # A listed room without a token is no room; the provider refuses it.
  defp adopt(_credentials, room, _wanted, _config), do: {:ok, room}

  defp sync_lobby(_credentials, %{"lobbyState" => @no_lobby}, _wanted, _config), do: :ok

  defp sync_lobby(credentials, room, _wanted, config) do
    credentials
    |> Client.set_lobby(room["token"], lobby(nil))
    |> settled(:move_lobby, config)
  end

  # A conversation this version created already carries them. One an older
  # Tymeslot made, back when the creating call said nothing about
  # permissions, hands out the server's defaults, which let a guest start a
  # call.
  defp sync_permissions(
         _credentials,
         %{"defaultPermissions" => permissions},
         %{"permissions" => permissions},
         _config
       ),
       do: :ok

  defp sync_permissions(credentials, room, %{"permissions" => permissions}, config) do
    credentials
    |> Client.set_default_permissions(room["token"], permissions)
    |> settled(:set_permissions, config)
  end

  defp sync_name(_credentials, %{"name" => name}, %{"roomName" => name}, _config), do: :ok

  defp sync_name(credentials, room, %{"roomName" => name}, config) do
    credentials
    |> Client.rename_room(room["token"], name)
    |> settled(:rename, config)
  end

  # A refusal (a 400 or 403) will not change on a retry, and the conversation
  # is usable without the change: the organiser moderates it and can open the
  # lobby. Failing for it would leave the booking with no link at all, so it
  # is logged. Anything else fails, for the room job to retry.
  defp settled({:ok, _data}, _action, _config), do: :ok

  defp settled({:error, {:rejected, status, error}}, action, config) do
    Logger.warning("Nextcloud Talk refused to change an adopted conversation",
      integration_id: Map.get(config, :integration_id),
      action: action,
      status: status,
      error: error
    )

    :ok
  end

  defp settled({:error, _reason} = error, _action, _config), do: error

  # Rendered in the organiser's language: the conversation is theirs, and its
  # guests are the organiser's own.
  defp params(config, reference) do
    RecipientLocale.with_user_id_locale(Map.get(config, :user_id), fn ->
      details = Map.get(config, :event_details) || %{}

      %{
        "roomType" => @public_conversation,
        "roomName" => room_name(Map.get(details, :summary), Map.get(details, :company)),
        "permissions" => @guest_permissions
      }
      |> Map.merge(lobby_params(Map.get(details, :start_time)))
      |> Map.merge(description_params(reference, Map.get(details, :summary)))
    end)
  end

  # No lobby, with or without a start time: guests get straight in.
  defp lobby_params(_start_time), do: %{"lobbyState" => @no_lobby}

  defp description_params(nil, _summary), do: %{}

  defp description_params(reference, summary) do
    %{
      "description" => description(summary) <> "\n\n" <> @reference_label <> reference
    }
  end

  @doc """
  The conversation's description for a booking titled `summary`: "Ihr
  <meeting type> mit Somonto." when the title names its meeting type (as
  `room_name/2` reads it), "Ihr Termin mit Somonto." otherwise.
  """
  @spec description(term()) :: String.t()
  def description(summary) when is_binary(summary) do
    case meeting_type(summary) do
      nil -> @description
      type -> "Ihr " <> String.slice(type, 0, @max_room_name_length) <> " mit Somonto."
    end
  end

  def description(_summary), do: @description

end
