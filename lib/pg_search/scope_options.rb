# frozen_string_literal: true

require "active_support/core_ext/enumerable"

module PgSearch
  class ScopeOptions
    attr_reader :config, :feature_options, :model

    def initialize(config)
      @config = config
      @model = config.model
      @feature_options = config.feature_options
    end

    def apply(scope)
      scope = include_table_aliasing_for_rank(scope)
      if direct_query?
        apply_rank_ordering(direct_scope(scope), direct_rank)
      else
        rank_subquery = subquery.arel.as(scope.pg_search_rank_table_alias(include_counter: true))
        apply_rank_ordering(scope.joins(rank_join(rank_subquery)), rank_subquery[:rank])
      end
    end

    module WithPgSearchHighlight
      def self.[](tsearch)
        Module.new do
          include WithPgSearchHighlight

          define_method(:tsearch) { tsearch }
        end
      end

      def tsearch
        raise TypeError, "You need to instantiate this module with []"
      end

      def with_pg_search_highlight
        scope = self
        scope = scope.select(arel_table[Arel.star]) if scope.select_values.empty?
        scope.select(tsearch.highlight.as("pg_search_highlight"))
      end
    end

    module WithPgSearchRank
      def self.[](expression)
        Module.new do
          include WithPgSearchRank

          define_method(:pg_search_rank_expression) { expression }
          private :pg_search_rank_expression
        end
      end

      def with_pg_search_rank
        scope = self
        scope = scope.select(arel_table[Arel.star]) if scope.select_values.empty?
        scope.select(pg_search_rank_expression.as("pg_search_rank"))
      end

      private

      def pg_search_rank_expression
        rank_table = arel_table.alias(pg_search_rank_table_alias)
        Arel::Attributes::Attribute.new(rank_table, "rank")
      end
    end

    module PgSearchRankTableAliasing
      def pg_search_rank_table_alias(include_counter: false)
        components = [arel_table.name]
        if include_counter
          count = increment_counter
          components << count if count > 0
        end

        Configuration.alias(components)
      end

      private

      def increment_counter
        @counter ||= 0
      ensure
        @counter += 1
      end
    end

    private

    def direct_query?
      config.query_strategy == :direct && config.associations.empty?
    end

    def direct_scope(scope)
      condition = conditions
      condition ? scope.where(condition) : scope
    end

    # Wrap custom SQL in CASE so PostgreSQL evaluates literals like "0" or "1"
    # as scalar values rather than SELECT-list positions in ORDER BY.
    def direct_rank
      return rank unless config.ranking_sql

      Arel::Nodes::Case.new.when(Arel::Nodes::True.new).then(rank)
    end

    def apply_rank_ordering(scope, rank_expression)
      scope = scope.order(rank_expression.desc).order(order_within_rank)
      scope = scope.extend(WithPgSearchRank[rank_expression]) unless scope.is_a?(WithPgSearchRank)
      scope.extend(WithPgSearchHighlight[feature_for(:tsearch)])
    end

    def subquery
      model
        .unscoped
        .select(*rank_key_selects)
        .select(rank.as("rank"))
        .joins(subquery_join)
        .where(conditions)
        .limit(nil)
        .offset(nil)
    end

    def conditions
      expressions =
        config.features
          .reject { |_feature_name, feature_options| feature_options && feature_options[:sort_only] }
          .map { |feature_name, _feature_options| feature_for(feature_name).conditions }

      return if expressions.empty?

      or_node = Arel::Nodes::Or.new(expressions)
      (expressions.size > 1) ? Arel::Nodes::Grouping.new(or_node) : or_node
    end

    def order_within_rank
      if config.order_within_rank
        Arel.sql(config.order_within_rank)
      else
        rank_keys.values.map(&:asc)
      end
    end

    def subquery_join
      config.associations.map(&:to_arel)
    end

    FEATURE_CLASSES = { # standard:disable Lint/UselessConstantScoping
      dmetaphone: Features::DMetaphone,
      tsearch: Features::TSearch,
      trigram: Features::Trigram
    }.freeze

    def feature_for(feature_name)
      feature_name = feature_name.to_sym
      feature_class = FEATURE_CLASSES[feature_name]

      raise ArgumentError, "Unknown feature: #{feature_name}" unless feature_class

      normalizer = Normalizer.new(config)

      feature_class.new(
        config.query,
        feature_options[feature_name],
        config.columns,
        config.model,
        normalizer
      )
    end

    def rank
      return feature_for(:tsearch).rank unless config.ranking_sql

      Arel.sql(config.ranking_sql.gsub(/:(\w*)/) do
        feature_for(Regexp.last_match(1)).rank.to_sql
      end)
    end

    def rank_join(rank_subquery)
      model.arel_table.join(rank_subquery).on(rank_join_condition(rank_subquery)).join_sources
    end

    def rank_join_condition(rank_subquery)
      Arel::Nodes::And.new(rank_keys.map { |key_alias, attribute| attribute.eq(rank_subquery[key_alias]) })
    end

    def include_table_aliasing_for_rank(scope)
      return scope if scope.include?(PgSearchRankTableAliasing)

      scope.all.spawn.tap do |new_scope|
        new_scope.instance_eval { extend PgSearchRankTableAliasing }
      end
    end

    # Maps each rank-subquery key alias to the model primary-key column it joins.
    # Hashed aliases keep the keys clear of user SQL and the rank column.
    def rank_keys
      primary_keys.index_by do |attribute|
        Configuration.alias(model.table_name, "primary_key", attribute.name)
      end
    end

    def rank_key_selects
      rank_keys.map { |key_alias, attribute| attribute.as(key_alias) }
    end

    def primary_keys
      Array(model.primary_key).map { |column| model.arel_table[column] }
    end
  end
end
