RSpec.describe PgPlanAdvice::Builder do
  subject(:builder) { described_class.new }

  {
    seq_scan: "SEQ_SCAN",
    tid_scan: "TID_SCAN",
    bitmap_heap_scan: "BITMAP_HEAP_SCAN",
    do_not_scan: "DO_NOT_SCAN",
    join_order: "JOIN_ORDER",
    merge_join_materialize: "MERGE_JOIN_MATERIALIZE",
    merge_join_plain: "MERGE_JOIN_PLAIN",
    nested_loop_materialize: "NESTED_LOOP_MATERIALIZE",
    nested_loop_memoize: "NESTED_LOOP_MEMOIZE",
    nested_loop_plain: "NESTED_LOOP_PLAIN",
    hash_join: "HASH_JOIN",
    partitionwise: "PARTITIONWISE",
    semijoin_unique: "SEMIJOIN_UNIQUE",
    semijoin_non_unique: "SEMIJOIN_NON_UNIQUE",
    gather: "GATHER",
    gather_merge: "GATHER_MERGE",
    no_gather: "NO_GATHER"
  }.each do |method, tag|
    describe "##{method}" do
      it "builds #{tag} advice" do
        expect(builder.public_send(method, :a, "b").result.to_s).to eq("#{tag}(a b)")
      end
    end
  end

  describe "#foreign_join" do
    it "builds FOREIGN_JOIN advice" do
      expect(builder.foreign_join(builder.ordered(:a, :b)).result.to_s).to eq("FOREIGN_JOIN((a b))")
    end
  end

  describe "#index_scan" do
    it "builds index targets from a hash" do
      expect(builder.index_scan(a: :a_idx, b: "s.b_idx").result.to_s).to eq("INDEX_SCAN(a a_idx b s.b_idx)")
    end

    it "accepts targets as hash keys" do
      partition = target("a", partition_schema: "s", partition_name: "p")

      expect(builder.index_scan(partition => :a_idx).result.to_s).to eq("INDEX_SCAN(a/s.p a_idx)")
    end

    it "raises when targets are not a hash" do
      expect do
        builder.index_scan(:a)
      end.to raise_error(PgPlanAdvice::InvalidAdviceError, "invalid argument for index_scan/index_only_scan in a")
    end
  end

  describe "#index_only_scan" do
    it "builds index targets from a hash" do
      expect(builder.index_only_scan(a: :a_idx).result.to_s).to eq("INDEX_ONLY_SCAN(a a_idx)")
    end

    it "raises when targets are not a hash" do
      expect do
        builder.index_only_scan(%i[a a_idx])
      end.to raise_error(PgPlanAdvice::InvalidAdviceError,
                         "invalid argument for index_scan/index_only_scan in [:a, :a_idx]")
    end
  end

  describe "#ordered" do
    it "builds an ordered group of resolved targets" do
      expect(builder.ordered(:a, "b")).to eq(ordered_group(target("a"), target("b")))
    end

    it "keeps targets and groups as they are" do
      custom = target("a", occurrence_number: 2)
      nested = unordered_group(target("b"))

      expect(builder.ordered(custom, nested)).to eq(ordered_group(custom, nested))
    end
  end

  describe "#unordered" do
    it "builds an unordered group of resolved targets" do
      expect(builder.unordered(:a, "b")).to eq(unordered_group(target("a"), target("b")))
    end
  end

  describe "#result" do
    it "returns an empty advice set when nothing was added" do
      expect(builder.result.nodes).to be_empty
      expect(builder.result.to_s).to eq("")
    end

    it "keeps advice in the order it was added" do
      builder.seq_scan(:a)
      builder.hash_join(:b)

      expect(builder.result.to_s).to eq("SEQ_SCAN(a) HASH_JOIN(b)")
    end
  end

  describe "targets" do
    it "keeps targets as they are" do
      custom = target("a", occurrence_number: 2, plan_name: "sub")

      expect(builder.seq_scan(custom).result.to_s).to eq("SEQ_SCAN(a#2@sub)")
    end

    it "raises on targets the resolver can't resolve" do
      expect do
        builder.seq_scan(1)
      end.to raise_error(PgPlanAdvice::InvalidAdviceError, "Invalid advice target: 1")
    end

    it "raises on index targets in other advice" do
      expect do
        builder.seq_scan(a: :a_idx)
      end.to raise_error(PgPlanAdvice::InvalidAdviceError, /\ASEQ_SCAN accepts only target, got: \[\[.*IndexTarget/)
    end
  end

  describe "resolver" do
    let(:resolver) do
      Class.new do
        def resolve(item) = PgPlanAdvice::Ast::Target.new(alias_name: "resolved_#{item}")
      end.new
    end

    subject(:builder) { described_class.new(resolver:) }

    it "resolves targets in advice, groups and index advice" do
      builder.seq_scan(:a)
      builder.join_order(builder.ordered(:b), builder.unordered(:c))
      builder.index_scan(d: :d_idx)

      expect(builder.result.to_s)
        .to eq("SEQ_SCAN(resolved_a) JOIN_ORDER((resolved_b) {resolved_c}) INDEX_SCAN(resolved_d d_idx)")
    end

    it "doesn't resolve targets that are already built" do
      expect(builder.seq_scan(target("a")).result.to_s).to eq("SEQ_SCAN(a)")
    end
  end

  describe "PgPlanAdvice.build" do
    it "evaluates the block in the builder and returns the advice set" do
      advice = PgPlanAdvice.build do
        seq_scan :a
        join_order ordered(:a, :b)
      end

      expect(advice).to be_a(PgPlanAdvice::Ast::AdviceSet)
      expect(advice.to_s).to eq("SEQ_SCAN(a) JOIN_ORDER((a b))")
    end

    it "uses the given resolver" do
      resolver = PgPlanAdvice::DefaultResolver.new
      allow(resolver).to receive(:resolve).and_return(target("x"))

      expect(PgPlanAdvice.build(resolver:) { seq_scan :a }.to_s).to eq("SEQ_SCAN(x)")
      expect(resolver).to have_received(:resolve).with(:a)
    end
  end
end
