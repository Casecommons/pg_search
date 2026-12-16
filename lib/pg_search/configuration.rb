# frozen_string_literal: true

require "pg_search/configuration/association"
require "pg_search/configuration/column"
require "pg_search/configuration/foreign_column"

module PgSearch
  class Configuration
    attr_reader :model

    def initialize(options, model)
      @options = default_options.merge(options)
      @model = model

      assert_valid_options(@options)
    end

    class << self
      def alias(*strings)
        name = Array(strings).compact.join("_")
        # By default, PostgreSQL limits names to 32 characters, so we hash and limit to 32 characters.
        "pg_search_#{Digest::SHA2.hexdigest(name)}".first(32)
      end
    end

    def columns = regular_columns + associated_columns

    def regular_columns
      return [] unless options[:against]

      Array(options[:against]).map do |column_name, weight|
        Column.new(column_name, weight, model)
      end
    end

    def associations
      return [] unless options[:associated_against]

      options[:associated_against].map do |association, column_names|
        Association.new(model, association, column_names)
      end.flatten
    end

    def associated_columns = associations.map(&:columns).flatten

    def query = options[:query].to_s

    def ignore = Array(options[:ignoring])

    def ranking_sql = options[:ranked_by]

    def features = Array(options[:using])

    def feature_options
      @feature_options ||= features.to_h { |name, opts| [name, opts] }
    end

    def order_within_rank = options[:order_within_rank]

    def query_strategy = options[:query_strategy]

    private

    attr_reader :options

    def default_options
      {using: :tsearch, query_strategy: :subquery}
    end

    # standard:disable Lint/UselessConstantScoping
    VALID_KEYS = %w[
      against ranked_by ignoring using query associated_against order_within_rank query_strategy
    ].map(&:to_sym)

    VALID_VALUES = {
      ignoring: [:accents]
    }.freeze
    # standard:enable Lint/UselessConstantScoping

    def assert_valid_options(options)
      unless options[:against] || options[:associated_against] || using_tsvector_column?(options[:using])
        raise(
          ArgumentError,
          "the search scope #{@name} must have :against, :associated_against, or :tsvector_column in its options"
        )
      end

      options.assert_valid_keys(VALID_KEYS)

      VALID_VALUES.each do |key, values_for_key|
        Array(options[key]).each do |value|
          raise ArgumentError, ":#{key} cannot accept #{value}" unless values_for_key.include?(value)
        end
      end

      unless %i[subquery direct].include?(options[:query_strategy])
        raise ArgumentError, ":query_strategy must be :subquery or :direct, got #{options[:query_strategy].inspect}"
      end
    end

    def using_tsvector_column?(options)
      return unless options.is_a?(Hash)

      options.dig(:dmetaphone, :tsvector_column).present? ||
        options.dig(:tsearch, :tsvector_column).present?
    end
  end
end
