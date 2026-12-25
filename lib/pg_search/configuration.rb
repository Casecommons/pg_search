# frozen_string_literal: true

require "pg_search/configuration/association"
require "pg_search/configuration/column"
require "pg_search/configuration/foreign_column"

module PgSearch
  class Configuration
    attr_reader :model

    def initialize(options, model)
      @options = DEFAULT_OPTIONS.merge(options)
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

    def columns
      @columns ||= regular_columns + associated_columns
    end

    def regular_columns
      @regular_columns ||= if options[:against]
        Array(options[:against]).map do |column_name, weight|
          Column.new(column_name, weight, model)
        end
      else
        []
      end
    end

    def associations
      @associations ||= if options[:associated_against]
        options[:associated_against].flat_map do |association, column_names|
          Association.new(model, association, column_names)
        end
      else
        []
      end
    end

    def associated_columns
      @associated_columns ||= associations.flat_map(&:columns)
    end

    def query
      @query ||= options[:query].to_s
    end

    def ignore
      @ignore ||= Array(options[:ignoring])
    end

    def ranking_sql = options[:ranked_by]

    def features
      @features ||= Array(options[:using])
    end

    def feature_options
      @feature_options ||= features.to_h { |name, opts| [name, opts] }
    end

    def order_within_rank = options[:order_within_rank]

    private

    attr_reader :options

    # standard:disable Lint/UselessConstantScoping
    DEFAULT_OPTIONS = {using: :tsearch}.freeze

    VALID_KEYS = %i[
      against ranked_by ignoring using query associated_against order_within_rank
    ].freeze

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
    end

    def using_tsvector_column?(options)
      return unless options.is_a?(Hash)

      options.dig(:dmetaphone, :tsvector_column).present? ||
        options.dig(:tsearch, :tsvector_column).present?
    end
  end
end
