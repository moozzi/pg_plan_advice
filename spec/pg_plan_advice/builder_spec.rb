RSpec.describe PgPlanAdvice::Builder do
  subject(:builder) { described_class.new }

  describe "#index_scan" do
    it "builds index targets from a hash" do
      expect(builder.index_scan(a: :a_idx, b: "s.b_idx").result.to_s).to eq("INDEX_SCAN(a a_idx b s.b_idx)")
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
end
