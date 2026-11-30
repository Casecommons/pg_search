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

        def sanitized_term(term) = dmetaphone(super)

        def normalized_column(search_column) = dmetaphone(replace_tsquery_punctuation(super))

        def dmetaphone(expression) = Arel::Nodes::NamedFunction.new("pg_search_dmetaphone", [expression])
      end
      private_constant :PhoneticSearch
    end
  end
end
