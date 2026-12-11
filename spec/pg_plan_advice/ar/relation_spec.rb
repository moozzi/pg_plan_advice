RSpec.describe PgPlanAdvice::AR::Relation do
  let(:connection) { instance_double(ActiveRecord::ConnectionAdapters::PostgreSQLAdapter) }
  let(:relation) { Models::Post.plan_advice { seq_scan :posts } }

  before do
    allow(Models::Post).to receive(:with_connection).and_yield(connection)
  end

  def expect_advice_applied(times: 1)
    expect(PgPlanAdvice::AR::Execution)
      .to have_received(:with_advice).with(connection, "SEQ_SCAN(posts)").exactly(times)
  end

  describe "#plan_advice" do
    it "resolves targets with the relation's model" do
      advised = Models::Post.all.plan_advice { hash_join :author }

      expect(advised.plan_advice_value.to_s).to eq("HASH_JOIN(authors)")
    end

    it "merges advice from chained calls" do
      chained = relation.plan_advice { hash_join :author }

      expect(chained.plan_advice_value.to_s).to eq("SEQ_SCAN(posts) HASH_JOIN(authors)")
    end

    it "doesn't change the original relation" do
      relation.plan_advice { hash_join :author }

      expect(relation.plan_advice_value.to_s).to eq("SEQ_SCAN(posts)")
    end

    it "keeps the advice on relations chained afterwards" do
      expect(relation.limit(1).distinct.plan_advice_value.to_s).to eq("SEQ_SCAN(posts)")
    end

    it "has no advice by default" do
      expect(Models::Post.all.plan_advice_value).to be_nil
    end
  end

  # Checks that ActiveRecord routes queries through the overridden methods.
  # Execution doesn't yield, so no query reaches the database.
  describe "queries" do
    before do
      allow(PgPlanAdvice::AR::Execution).to receive(:with_advice).and_return(:result)
    end

    it "applies advice when loading records" do
      allow(PgPlanAdvice::AR::Execution).to receive(:with_advice).and_return(ActiveRecord::Result.empty)

      expect(relation.to_a).to eq([])
      expect_advice_applied
    end

    it "applies advice to pluck" do
      expect(relation.pluck(:id)).to eq(:result)
      expect_advice_applied
    end

    it "applies advice to exists?" do
      expect(relation.exists?).to eq(:result)
      expect_advice_applied
    end

    it "applies advice to calculations" do
      expect(relation.count).to eq(:result)
      expect_advice_applied
    end

    it "applies advice to update_all" do
      expect(relation.update_all(title: "x")).to eq(:result)
      expect_advice_applied
    end

    it "applies advice to delete_all" do
      expect(relation.delete_all).to eq(:result)
      expect_advice_applied
    end

    it "applies advice to the explained query and to EXPLAIN" do
      allow(PgPlanAdvice::AR::Execution).to receive(:with_advice).and_return(ActiveRecord::Result.empty)

      relation.explain.inspect

      expect_advice_applied(times: 2)
    end
  end

  # Checks that the overridden methods call the original ones with the same arguments.
  describe "delegation" do
    let(:base) do
      Class.new do
        def klass = Models::Post
        def pluck(*args) = [:pluck, *args]
        def exists?(*args) = [:exists?, *args]
        def update_all(updates) = [:update_all, updates]
        def delete_all = [:delete_all]
        def calculate(*args) = [:calculate, *args]
        def exec_explain(*args) = [:exec_explain, *args]
        def load(async: false) = exec_main_query(async:)

        private

        def exec_main_query(async: false)
          async ? ActiveRecord::FutureResult.wrap(%i[exec_main_query async]) : [:exec_main_query]
        end
      end
    end

    let(:advised) do
      advised = Class.new(base) { prepend PgPlanAdvice::AR::Relation }.new
      advised.plan_advice_value = PgPlanAdvice.build { seq_scan :posts }
      advised
    end

    before do
      allow(PgPlanAdvice::AR::Execution).to receive(:with_advice).and_yield
    end

    it "passes arguments and results through" do
      expect(advised.pluck(:id, :title)).to eq(%i[pluck id title])
      expect(advised.exists?(1)).to eq([:exists?, 1])
      expect(advised.update_all(title: "x")).to eq([:update_all, { title: "x" }])
      expect(advised.delete_all).to eq([:delete_all])
      expect(advised.calculate(:sum, :id)).to eq(%i[calculate sum id])
      expect(advised.exec_explain([], [:analyze])).to eq([:exec_explain, [], [:analyze]])
      expect(advised.load).to eq([:exec_main_query])
      expect_advice_applied(times: 7)
    end

    it "runs async queries synchronously with advice" do
      result = advised.load(async: true)

      expect(result).to be_a(ActiveRecord::FutureResult::Complete)
      expect(result.result).to eq([:exec_main_query])
      expect_advice_applied
    end

    it "runs async queries without advice as they are" do
      advised.plan_advice_value = nil

      expect(advised.load(async: true).result).to eq(%i[exec_main_query async])
      expect(PgPlanAdvice::AR::Execution).not_to have_received(:with_advice)
    end
  end
end
