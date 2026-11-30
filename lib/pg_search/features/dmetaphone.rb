# frozen_string_literal: true

require "active_support/core_ext/module/delegation"
require "pg_search/features/tsearch"

module PgSearch
  module Features
    class DMetaphone
      def initialize(query, options, columns, model, normalizer)
        options = (options || {}).merge(dictionary: "simple")
        @tsearch = PhoneticSearch.new(query, options, columns, model, normalizer)
      end

      delegate :conditions, to: :tsearch

      delegate :rank, to: :tsearch

      private

      attr_reader :tsearch

      class PhoneticSearch < TSearch
        private

        # Keep the existing phonetic word boundaries until the breaking change in #607.
        def sanitized_term(term) = normalize(Arel::Nodes.build_quoted(term.gsub(LEGACY_TSQUERY_REGEXP, " ")))

        def normalize(expression)
          folded = super
          folded = strip_folded_punctuation(folded) if normalizer.ignores_accents?
          Arel::Nodes::NamedFunction.new("pg_search_dmetaphone", [folded])
        end

        def strip_folded_punctuation(expression)
          # Preserve the expression used by existing phonetic indexes as well as its results.
          Arel::Nodes::NamedFunction.new("regexp_replace", [
            expression, Arel::Nodes.build_quoted("['?\\:]"), Arel::Nodes.build_quoted(""), Arel::Nodes.build_quoted("g")
          ])
        end
      end
      private_constant :PhoneticSearch
    end
  end
end
