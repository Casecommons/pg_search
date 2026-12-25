# frozen_string_literal: true

require "active_support/core_ext/hash/keys"

module PgSearch
  module Features
    class Feature
      VALID_OPTIONS = %i[only sort_only].freeze
      EMPTY_OPTIONS = {}.freeze
      private_constant :VALID_OPTIONS, :EMPTY_OPTIONS

      def self.valid_options
        VALID_OPTIONS
      end

      def initialize(query, options, all_columns, model, normalizer)
        @query = query
        @options = options ? options.assert_valid_keys(self.class.valid_options) : EMPTY_OPTIONS
        @all_columns = all_columns
        @model = model
        @normalizer = normalizer
      end

      private

      attr_reader :query, :options, :all_columns, :model, :normalizer

      def document
        space = Arel::Nodes.build_quoted(" ")
        columns.map(&:to_arel).inject do |memo, col|
          Arel::Nodes::InfixOperation.new(
            "||",
            Arel::Nodes::InfixOperation.new("||", memo, space),
            col
          )
        end
      end

      def columns
        @columns ||= if options[:only]
          only_names = Array.wrap(options[:only]).map(&:to_s)
          all_columns.select { |column| only_names.include?(column.name) }
        else
          all_columns
        end
      end

      def normalize(expression)
        normalizer.add_normalization(expression)
      end
    end
  end
end
