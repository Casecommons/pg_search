# frozen_string_literal: true

require "spec_helper"

RSpec.describe "direct query strategy" do
  with_model :Book do
    table do |t|
      t.integer :tenant_id
      t.string :title
      t.string :shelf
      t.tsvector :title_vector
    end

    model do
      include PgSearch::Model

      pg_search_scope :search_title, against: :title
      pg_search_scope :search_title_subquery, against: :title, query_strategy: :subquery
      pg_search_scope :search_title_direct, against: :title, query_strategy: :direct
      pg_search_scope :search_shelf, against: :shelf
      pg_search_scope :search_shelf_direct, against: :shelf, query_strategy: :direct
      pg_search_scope :search_vector, using: {tsearch: {tsvector_column: :title_vector}}
      pg_search_scope :search_vector_direct,
        using: {tsearch: {tsvector_column: :title_vector}},
        query_strategy: :direct
      pg_search_scope :search_multi_direct,
        against: %i[title shelf],
        using: %i[tsearch trigram],
        query_strategy: :direct
    end
  end

  it "keeps the subquery strategy as the default and accepts :subquery explicitly" do
    expect(Book.search_title("ruby").to_sql).to include("INNER JOIN (SELECT")
    expect(Book.search_title_subquery("ruby").to_sql).to include("INNER JOIN (SELECT")
  end

  it "filters and orders on the base table without taking over SELECT" do
    best = Book.create!(tenant_id: 1, title: "ruby ruby", shelf: "red")
    next_best = Book.create!(tenant_id: 1, title: "ruby", shelf: "red")
    Book.create!(tenant_id: 2, title: "ruby ruby ruby", shelf: "red")
    Book.create!(tenant_id: 1, title: "crystal", shelf: "red")

    scope = Book.where(tenant_id: 1).search_title_direct("ruby")

    expect(scope.to_sql).not_to match(/\b(?:JOIN|WITH)\b/)
    expect(scope.to_sql).not_to include("AS pg_search_rank")
    expect(scope.pluck(:id)).to eq([best.id, next_best.id])
    expect(scope.count).to eq(2)
    expect(scope.select(:shelf).first.attributes.keys).to contain_exactly("id", "shelf")
    expect(scope.select(:shelf).with_pg_search_rank.first.attributes.keys)
      .to contain_exactly("id", "shelf", "pg_search_rank")
  end

  it "matches subquery ordering and ranks on a tenant-filtered tsvector search" do
    first = Book.create!(tenant_id: 1, title: "ruby ruby")
    second = Book.create!(tenant_id: 1, title: "ruby")
    third = Book.create!(tenant_id: 1, title: "ruby")
    Book.create!(tenant_id: 2, title: "ruby ruby ruby")
    Book.update_all("title_vector = to_tsvector('simple', title)")

    subquery_results = Book.where(tenant_id: 1).search_vector("ruby").with_pg_search_rank
    direct_results = Book.where(tenant_id: 1).search_vector_direct("ruby").with_pg_search_rank

    expect(direct_results.map(&:id)).to eq([first.id, second.id, third.id])
    expect(direct_results.map(&:id)).to eq(subquery_results.map(&:id))
    expect(direct_results.map(&:pg_search_rank)).to eq(subquery_results.map(&:pg_search_rank))
  end

  it "treats constant integer ranked_by expressions as scalar ranks rather than ORDER BY positions" do
    first = Book.create!(title: "alpha ruby", shelf: "a")
    second = Book.create!(title: "zeta ruby", shelf: "z")

    Book.pg_search_scope :search_ranked_zero, against: :title, ranked_by: "0", query_strategy: :direct
    Book.pg_search_scope :search_ranked_one, against: :title, ranked_by: "1", query_strategy: :direct

    expect(Book.search_ranked_zero("ruby").pluck(:id)).to eq([first.id, second.id])
    expect(Book.search_ranked_zero("ruby").with_pg_search_rank.map(&:pg_search_rank)).to eq([0.0, 0.0])

    expect(Book.search_ranked_one("ruby").pluck(:id)).to eq([first.id, second.id])
    expect(Book.search_ranked_one("ruby").select(:title).map(&:title)).to eq(["alpha ruby", "zeta ruby"])
    expect(Book.search_ranked_one("ruby").with_pg_search_rank.map(&:pg_search_rank)).to eq([1.0, 1.0])
  end

  it "groups multi-feature OR conditions so caller WHERE filters still apply" do
    same_tenant = Book.create!(tenant_id: 1, title: "ruby", shelf: "fiction")
    Book.create!(tenant_id: 2, title: "crystal", shelf: "rubies")

    results = Book.where(tenant_id: 1).search_multi_direct("ruby")

    expect(results).to eq([same_tenant])
  end

  it "retains the first search's rank across chained and mixed strategies" do
    Book.create!(title: "ruby ruby", shelf: "red")
    Book.create!(title: "ruby", shelf: "red red")

    title_scopes = {subquery: :search_title, direct: :search_title_direct}
    shelf_scopes = {subquery: :search_shelf, direct: :search_shelf_direct}

    %i[direct subquery].product(%i[direct subquery]).each do |first_strategy, second_strategy|
      title_only = Book.public_send(title_scopes.fetch(first_strategy), "ruby")
      chained = title_only.public_send(shelf_scopes.fetch(second_strategy), "red")

      expect(chained.with_pg_search_rank.map(&:pg_search_rank))
        .to eq(title_only.with_pg_search_rank.map(&:pg_search_rank))
    end
  end

  it "preserves scope arity for hash and dynamic proc scopes" do
    Book.pg_search_scope :dynamic_direct, lambda { |query, shelf_only|
      {
        query: query,
        against: shelf_only ? :shelf : :title,
        query_strategy: :direct
      }
    }

    match = Book.create!(title: "crystal", shelf: "ruby")
    Book.create!(title: "ruby", shelf: "crystal")

    expect(Book.dynamic_direct("ruby", true)).to eq([match])
    expect { Book.search_title_direct("ruby", :extra) }.to raise_error(ArgumentError)
    expect { Book.dynamic_direct("ruby") }.to raise_error(ArgumentError)
  end

  it "searches base columns and tsvectors supplied by a custom FROM" do
    stored = Book.create!(title: "original")
    title_projection = Book.select(:id, Arel.sql("'replacement' AS title"))
    vector_projection = Book.select(:id, Arel.sql("to_tsvector('simple', 'replacement') AS title_vector"))

    expect(Book.from(title_projection, Book.table_name).search_title_direct("replacement").pluck(:id))
      .to eq([stored.id])
    expect(Book.from(vector_projection, Book.table_name).search_vector_direct("replacement").pluck(:id))
      .to eq([stored.id])
  end

  it "rejects unknown query_strategy values" do
    Book.pg_search_scope :invalid_strategy, against: :title, query_strategy: :unknown
    Book.pg_search_scope :nil_strategy, against: :title, query_strategy: nil
    Book.pg_search_scope :dynamic_invalid_strategy,
      ->(query) { {query: query, against: :title, query_strategy: :unknown} }

    expect { Book.invalid_strategy("ruby") }.to raise_error(ArgumentError, /query_strategy.*unknown/)
    expect { Book.nil_strategy("ruby") }.to raise_error(ArgumentError, /query_strategy.*nil/)
    expect { Book.dynamic_invalid_strategy("ruby") }.to raise_error(ArgumentError, /query_strategy.*unknown/)
  end

  describe "documented differences from :subquery" do
    it "removes the match on unscope(:where) only for :direct" do
      matching = Book.create!(title: "ruby", shelf: "red")
      other = Book.create!(title: "crystal", shelf: "blue")

      expect(Book.search_title("ruby").where(shelf: "blue").unscope(:where)).to eq([matching])
      expect(Book.search_title_direct("ruby").where(shelf: "blue").unscope(:where))
        .to contain_exactly(matching, other)
    end

    it "exposes a named rank table to caller SQL only for :subquery" do
      Book.create!(title: "ruby")
      twice = Book.create!(title: "ruby ruby")
      rank_condition = "#{PgSearch::Configuration.alias(Book.table_name)}.rank > 0.07"

      expect(Book.search_title("ruby").where(rank_condition)).to eq([twice])
      expect { Book.search_title_direct("ruby").where(rank_condition).load }
        .to raise_error(ActiveRecord::StatementInvalid, /missing FROM-clause entry/)
    end
  end

  describe "association-backed scopes" do
    with_model :Review do
      table do |t|
        t.integer :book_id
        t.text :body
      end

      model do
        belongs_to :book
      end
    end

    before do
      Book.has_many :reviews
      Book.pg_search_scope :search_reviews_direct,
        against: :title,
        associated_against: {reviews: :body},
        query_strategy: :direct
    end

    it "keeps associated_against on the subquery path" do
      matching = Book.create!(title: "other")
      matching.reviews.create!(body: "great ruby book")
      other = Book.create!(title: "other")
      other.reviews.create!(body: "great crystal book")

      scope = Book.search_reviews_direct("ruby")

      expect(scope.to_sql).to include("INNER JOIN (SELECT")
      expect(scope).to eq([matching])
    end
  end
end
