# frozen_string_literal: true

require "active_support/core_ext/module/delegation"
require "active_support/deprecation"

module PgSearch
  module Features
    class TSearch < Feature
      include ActiveSupport::Deprecation::DeprecatedConstantAccessor

      TSQUERY_PUNCTUATION = "'?:\\"
      TSQUERY_REPLACEMENT_SPACES = (" " * TSQUERY_PUNCTUATION.length).freeze
      LEGACY_TSQUERY_REGEXP = Regexp.union(TSQUERY_PUNCTUATION.chars)
      private_constant :TSQUERY_PUNCTUATION, :TSQUERY_REPLACEMENT_SPACES, :LEGACY_TSQUERY_REGEXP

      deprecate_constant :DISALLOWED_TSQUERY_CHARACTERS, "PgSearch::Features::TSearch::LEGACY_TSQUERY_REGEXP",
        deprecator: ActiveSupport::Deprecation.new("3.0", "pg_search"),
        message: "PgSearch::Features::TSearch::DISALLOWED_TSQUERY_CHARACTERS will be removed in pg_search 3.0. " \
                 "Define your own regexp if you need to sanitize terms outside pg_search."

      VALID_OPTIONS = (superclass.valid_options + %i[dictionary prefix negation any_word normalization tsvector_column highlight]).freeze
      HEADLINE_OPTION_KEYS = %w[
        StartSel StopSel MaxFragments MaxWords MinWords ShortWord FragmentDelimiter HighlightAll
      ].freeze
      DEPRECATED_HEADLINE_OPTION_KEYS = %w[
        start_sel stop_sel max_fragments max_words min_words short_word fragment_delimiter highlight_all
      ].freeze
      private_constant :VALID_OPTIONS, :HEADLINE_OPTION_KEYS, :DEPRECATED_HEADLINE_OPTION_KEYS

      def self.valid_options
        VALID_OPTIONS
      end

      def conditions
        Arel::Nodes::Grouping.new(
          Arel::Nodes::InfixOperation.new("@@", Arel::Nodes::Grouping.new(tsdocument), Arel::Nodes::Grouping.new(tsquery))
        )
      end

      def rank
        Arel::Nodes::Grouping.new(tsearch_rank)
      end

      def highlight
        Arel::Nodes::Grouping.new(ts_headline)
      end

      private

      def ts_headline
        Arel::Nodes::NamedFunction.new("ts_headline", [
          dictionary,
          Arel::Nodes::Grouping.new(document),
          Arel::Nodes::Grouping.new(tsquery),
          Arel::Nodes.build_quoted(ts_headline_options)
        ])
      end

      def ts_headline_options
        return "" unless options[:highlight].is_a?(Hash)

        highlight = options[:highlight].with_indifferent_access
        parts = []

        HEADLINE_OPTION_KEYS.each_with_index do |key, idx|
          deprecated_key = DEPRECATED_HEADLINE_OPTION_KEYS[idx]
          deprecated_value = highlight[deprecated_key]
          if deprecated_value.nil?
            value = highlight[key]
            next if value.nil?
          else
            warn(
              "pg_search 3.0 will no longer accept :#{deprecated_key} as an argument to :ts_headline, " \
              "use :#{key} instead.",
              category: :deprecated,
              uplevel: 1
            )
            value = deprecated_value
          end

          parts << "#{key} = #{ts_headline_option_value(value)}"
        end

        parts.join(", ")
      end

      def ts_headline_option_value(value)
        case value
        when String
          %("#{value.gsub('"', '""')}")
        when true
          "TRUE"
        when false
          "FALSE"
        else
          value
        end
      end

      def tsquery_for_term(unsanitized_term)
        if options[:negation] && unsanitized_term.start_with?("!")
          unsanitized_term[0] = ""
          negated = true
        end

        tsquery_expr = tsquery_expression(sanitized_term(unsanitized_term), negated: negated, prefix: options[:prefix])

        Arel::Nodes::NamedFunction.new("to_tsquery", [dictionary, tsquery_expr])
      end

      # unaccent can introduce tsquery punctuation, so replace it after normalization.
      def sanitized_term(term)
        Arel::Nodes::NamedFunction.new("translate", [
          normalize(Arel::Nodes.build_quoted(term)),
          Arel::Nodes.build_quoted(TSQUERY_PUNCTUATION),
          Arel::Nodes.build_quoted(TSQUERY_REPLACEMENT_SPACES)
        ])
      end

      # After this, the SQL expression evaluates to a string containing the term surrounded by single-quotes.
      # If :prefix is true, then the term will have :* appended to the end.
      # If :negated is true, then the term will have ! prepended to the front.
      def tsquery_expression(term_node, negated:, prefix:)
        expr = Arel::Nodes.build_quoted("' ")
        expr = Arel::Nodes::InfixOperation.new("||", Arel::Nodes.build_quoted("!"), expr) if negated
        expr = Arel::Nodes::InfixOperation.new("||", expr, term_node)
        expr = Arel::Nodes::InfixOperation.new("||", expr, Arel::Nodes.build_quoted(" '"))
        expr = Arel::Nodes::InfixOperation.new("||", expr, Arel::Nodes.build_quoted(":*")) if prefix
        expr
      end

      def tsquery
        @tsquery ||= if query.blank?
          Arel::Nodes.build_quoted("")
        else
          operator = options[:any_word] ? "||" : "&&"
          query.split.map { |term| tsquery_for_term(term) }
            .inject { |memo, t| Arel::Nodes::InfixOperation.new(operator, memo, t) }
        end
      end

      def tsdocument
        @tsdocument ||= begin
          terms = (columns_to_use || []).map { |col| column_to_tsvector(col) }

          if options[:tsvector_column]
            Array.wrap(options[:tsvector_column]).each do |tsvector_column|
              terms << Arel::Attributes::Attribute.new(
                model.arel_table,
                tsvector_column.to_s
              )
            end
          end

          terms.inject { |memo, t| Arel::Nodes::InfixOperation.new("||", memo, t) } || Arel.sql("")
        end
      end

      # From http://www.postgresql.org/docs/8.3/static/textsearch-controls.html
      #   0 (the default) ignores the document length
      #   1 divides the rank by 1 + the logarithm of the document length
      #   2 divides the rank by the document length
      #   4 divides the rank by the mean harmonic distance between extents (this is implemented only by ts_rank_cd)
      #   8 divides the rank by the number of unique words in document
      #   16 divides the rank by 1 + the logarithm of the number of unique words in document
      #   32 divides the rank by itself + 1
      # The integer option controls several behaviors, so it is a bit mask: you can specify one or more behaviors
      def normalization
        options[:normalization] || 0
      end

      def tsearch_rank
        Arel::Nodes::NamedFunction.new("ts_rank", [
          Arel::Nodes::Grouping.new(tsdocument),
          Arel::Nodes::Grouping.new(tsquery),
          normalization
        ])
      end

      def dictionary
        @dictionary ||= Arel::Nodes.build_quoted(options[:dictionary] || :simple)
      end

      def columns_to_use
        if options[:tsvector_column]
          columns.select { |c| c.is_a?(PgSearch::Configuration::ForeignColumn) }
        else
          columns
        end
      end

      def column_to_tsvector(search_column)
        tsvector = Arel::Nodes::NamedFunction.new(
          "to_tsvector",
          [dictionary, normalize(search_column.to_arel)]
        )

        if search_column.weight.nil?
          tsvector
        else
          Arel::Nodes::NamedFunction.new(
            "setweight",
            [tsvector, Arel::Nodes.build_quoted(search_column.weight)]
          )
        end
      end
    end
  end
end
