# frozen_string_literal: true

module QueryStrategies
  module ScopeDefault
    def pg_search_scope(name, options)
      strategy = QueryStrategies.current
      if strategy
        options = if options.respond_to?(:call)
          original = options
          lambda do |*args, **kwargs|
            {query_strategy: strategy}.merge(original.call(*args, **kwargs))
          end
        elsif options.respond_to?(:merge)
          {query_strategy: strategy}.merge(options)
        else
          options
        end
      end

      super
    end
  end

  class << self
    attr_accessor :current

    def describe(description, &examples)
      %i[subquery direct].each do |strategy|
        RSpec.describe("#{description} (#{strategy})", query_strategy: strategy, &examples)
      end
    end
  end
end

PgSearch::Model::ClassMethods.prepend(QueryStrategies::ScopeDefault)

RSpec.configure do |config|
  config.around(:example, :query_strategy) do |example|
    previous = QueryStrategies.current
    QueryStrategies.current = example.metadata.fetch(:query_strategy)
    example.run
  ensure
    QueryStrategies.current = previous
  end
end
