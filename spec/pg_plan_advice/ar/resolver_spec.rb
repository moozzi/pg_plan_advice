RSpec.describe PgPlanAdvice::AR::Resolver do
  subject(:resolver) { described_class.new(Models::Post) }

  describe "#resolve" do
    it "resolves models to their table names" do
      expect(resolver.resolve(Models::Author)).to eq(target("authors"))
    end

    it "resolves associations to the table names of their models" do
      expect(resolver.resolve(:author)).to eq(target("authors"))
      expect(resolver.resolve(:comments)).to eq(target("notes"))
    end

    it "resolves other symbols to their names" do
      expect(resolver.resolve(:posts)).to eq(target("posts"))
    end

    it "uses strings as they are" do
      expect(resolver.resolve("author")).to eq(target("author"))
    end

    it "raises on polymorphic associations" do
      expect do
        resolver.resolve(:commentable)
      end.to raise_error(PgPlanAdvice::InvalidAdviceError,
                         "Invalid advice target: :commentable is a polymorphic association")
    end

    it "raises on classes that are not models" do
      expect do
        resolver.resolve(Object)
      end.to raise_error(PgPlanAdvice::InvalidAdviceError, "Invalid advice target: Object is not an ActiveRecord model")
    end

    it "raises on unsupported targets" do
      expect do
        resolver.resolve(1)
      end.to raise_error(PgPlanAdvice::InvalidAdviceError, "Invalid advice target: 1")
    end
  end
end
