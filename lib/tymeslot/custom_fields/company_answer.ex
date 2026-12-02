defmodule Tymeslot.CustomFields.CompanyAnswer do
  @moduledoc """
  The booker's company, as the answer to a meeting type's company question
  (Somonto fork).

  A company question is a short-text question labelled "Firma…", "Firmen…",
  "Unternehmen" or "Name des Unternehmens", the labels the Somonto CRM reads.
  The booking page fills it from a booking link's `#company=…` fragment
  (`TymeslotWeb.Themes.Shared.LiveHelpers.StepEntry`), and the Talk
  conversation of a booking carries it in its name
  (`Tymeslot.Integrations.Video.Providers.NextcloudTalk.BookingConversation`).
  """

  @doc "Whether a custom-field definition is a company question."
  @spec company_question?(map()) :: boolean()
  def company_question?(%{"type" => "short_text"} = definition) do
    label = label(definition)
    Regex.match?(~r/^firm(a|en)/u, label) or Regex.match?(~r/^(name des )?unternehmens?$/u, label)
  end

  def company_question?(_definition), do: false

  @doc """
  The answer to the first company question in `snapshot`, trimmed and with
  runs of whitespace collapsed to one space, or `nil` when there is no such
  question or no answer to it.
  """
  @spec from_answers(term(), term()) :: String.t() | nil
  def from_answers(snapshot, answers) when is_list(snapshot) and is_map(answers) do
    case Enum.find(snapshot, &(is_map(&1) and company_question?(&1))) do
      %{"id" => id} -> clean(Map.get(answers, id))
      _none -> nil
    end
  end

  def from_answers(_snapshot, _answers), do: nil

  @doc "Trims a company name and collapses its whitespace; blank is `nil`."
  @spec clean(term()) :: String.t() | nil
  def clean(value) when is_binary(value) do
    case value |> String.split() |> Enum.join(" ") do
      "" -> nil
      company -> company
    end
  end

  def clean(_value), do: nil

  defp label(%{"label" => label}) when is_binary(label),
    do:
      label
      |> String.normalize(:nfc)
      |> String.trim()
      |> String.downcase()
      |> String.replace(~r/[\s*:]+$/u, "")

  defp label(_definition), do: ""
end
