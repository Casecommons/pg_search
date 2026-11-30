# frozen_string_literal: true

require "spec_helper"

describe PgSearch::Features::DMetaphone do
  let(:sanitized_term_sql) { "pg_search_dmetaphone(translate('query', '''?:\\', '    '))" }

  describe "#rank" do
    with_model :Model do
      table do |t|
        t.string :name
        t.text :content
      end
    end

    it "returns an expression similar to a TSearch, but wraps the arguments in pg_search_dmetaphone()" do
      query = "query"
      columns = [
        PgSearch::Configuration::Column.new(:name, nil, Model),
        PgSearch::Configuration::Column.new(:content, nil, Model)
      ]
      options = {}
      config = instance_double(PgSearch::Configuration, :config, ignore: [])
      normalizer = PgSearch::Normalizer.new(config)

      feature = described_class.new(query, options, columns, Model, normalizer)
      expect(feature.rank.to_sql).to eq(
        %{(ts_rank((to_tsvector('simple', pg_search_dmetaphone(translate(coalesce(cast(#{Model.quoted_table_name}."name" AS text), ''), '''?:\\', '    '))) || to_tsvector('simple', pg_search_dmetaphone(translate(coalesce(cast(#{Model.quoted_table_name}."content" AS text), ''), '''?:\\', '    ')))), (to_tsquery('simple', ''' ' || #{sanitized_term_sql} || ' ''')), 0))}
      )
    end
  end

  describe "#conditions" do
    with_model :Model do
      table do |t|
        t.string :name
        t.text :content
      end
    end

    it "returns an expression similar to a TSearch, but wraps the arguments in pg_search_dmetaphone()" do
      query = "query"
      columns = [
        PgSearch::Configuration::Column.new(:name, nil, Model),
        PgSearch::Configuration::Column.new(:content, nil, Model)
      ]
      options = {}
      config = instance_double(PgSearch::Configuration, :config, ignore: [])
      normalizer = PgSearch::Normalizer.new(config)

      feature = described_class.new(query, options, columns, Model, normalizer)
      expect(feature.conditions.to_sql).to eq(
        %{((to_tsvector('simple', pg_search_dmetaphone(translate(coalesce(cast(#{Model.quoted_table_name}."name" AS text), ''), '''?:\\', '    '))) || to_tsvector('simple', pg_search_dmetaphone(translate(coalesce(cast(#{Model.quoted_table_name}."content" AS text), ''), '''?:\\', '    ')))) @@ (to_tsquery('simple', ''' ' || #{sanitized_term_sql} || ' ''')))}
      )
    end
  end
end
