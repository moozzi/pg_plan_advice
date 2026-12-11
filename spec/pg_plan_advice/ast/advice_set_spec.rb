RSpec.describe PgPlanAdvice::Ast::AdviceSet do
  def seq_scan(*targets) = PgPlanAdvice::Ast::SeqScan.new(targets)

  describe "#to_s" do
    it "returns an empty string without nodes" do
      expect(described_class.new([]).to_s).to eq("")
    end

    it "serializes a node with its tag and targets" do
      expect(described_class.new([seq_scan(target("a"), target("b"))]).to_s).to eq("SEQ_SCAN(a b)")
    end

    it "joins nodes with spaces" do
      nodes = [seq_scan(target("a")), PgPlanAdvice::Ast::HashJoin.new([target("b")])]

      expect(described_class.new(nodes).to_s).to eq("SEQ_SCAN(a) HASH_JOIN(b)")
    end

    it "serializes ordered and unordered groups" do
      node = PgPlanAdvice::Ast::JoinOrder.new(
        [target("a"), ordered_group(target("b"), unordered_group(target("c"), target("d")))]
      )

      expect(described_class.new([node]).to_s).to eq("JOIN_ORDER(a (b {c d}))")
    end

    it "serializes index targets" do
      node = PgPlanAdvice::Ast::IndexScan.new([index_target("a", "a_idx"), index_target("b", "s.b_idx")])

      expect(described_class.new([node]).to_s).to eq("INDEX_SCAN(a a_idx b s.b_idx)")
    end

    it "serializes full relation identifiers" do
      full = target("a", occurrence_number: 2, partition_schema: "s", partition_name: "p", plan_name: "sub")

      expect(described_class.new([seq_scan(full)]).to_s).to eq("SEQ_SCAN(a#2/s.p@sub)")
    end

    it "quotes identifiers that need quoting" do
      expect(described_class.new([seq_scan(target("My Table"))]).to_s).to eq('SEQ_SCAN("My Table")')
    end

    it "raises on items it can't serialize" do
      node_class = Struct.new(:targets) do
        def self.tag = "SEQ_SCAN"
      end

      expect do
        described_class.new([node_class.new(["a"])]).to_s
      end.to raise_error(PgPlanAdvice::InvalidAdviceError, "unable to serialize: String")
    end
  end

  describe "#merge" do
    let(:first) { described_class.new([seq_scan(target("a"))]) }
    let(:second) { described_class.new([PgPlanAdvice::Ast::TidScan.new([target("b")])]) }

    it "returns a new advice set with nodes of both sets" do
      merged = first.merge(second)

      expect(merged).to be_a(described_class)
      expect(merged.to_s).to eq("SEQ_SCAN(a) TID_SCAN(b)")
    end

    it "doesn't change the merged sets" do
      first.merge(second)

      expect(first.to_s).to eq("SEQ_SCAN(a)")
      expect(second.to_s).to eq("TID_SCAN(b)")
    end

    it "merges with an empty set" do
      expect(first.merge(described_class.new([])).to_s).to eq("SEQ_SCAN(a)")
      expect(described_class.new([]).merge(first).to_s).to eq("SEQ_SCAN(a)")
    end
  end
end
