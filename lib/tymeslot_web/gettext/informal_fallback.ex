defmodule TymeslotWeb.Gettext.InformalFallback do
  @moduledoc """
  Somonto fork: the "du" catalogue holds only the sentences that address the
  visitor. Every other lookup in that locale is answered from the German one.

  `use` it after `TymeslotWeb.Gettext.PseudoFallback`; `super` reaches that
  module's clauses for every other locale.
  """

  defmacro __using__(_opts) do
    quote do
      defoverridable handle_missing_translation: 5, handle_missing_plural_translation: 7

      @impl Gettext.Backend
      def handle_missing_translation("du", domain, msgctxt, msgid, bindings),
        do: lgettext("de", domain, msgctxt, msgid, bindings)

      def handle_missing_translation(locale, domain, msgctxt, msgid, bindings),
        do: super(locale, domain, msgctxt, msgid, bindings)

      @impl Gettext.Backend
      def handle_missing_plural_translation(
            "du",
            domain,
            msgctxt,
            msgid,
            msgid_plural,
            n,
            bindings
          ),
          do: lngettext("de", domain, msgctxt, msgid, msgid_plural, n, bindings)

      def handle_missing_plural_translation(
            locale,
            domain,
            msgctxt,
            msgid,
            msgid_plural,
            n,
            bindings
          ),
          do: super(locale, domain, msgctxt, msgid, msgid_plural, n, bindings)
    end
  end
end
