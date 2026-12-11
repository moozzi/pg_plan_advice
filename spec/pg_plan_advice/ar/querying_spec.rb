RSpec.describe PgPlanAdvice::AR::Querying do
  describe ".plan_advice" do
    it "returns a relation of the model with the advice" do
      relation = Models::Author.plan_advice { seq_scan :authors }

      expect(relation).to be_a(ActiveRecord::Relation)
      expect(relation.klass).to eq(Models::Author)
      expect(relation.plan_advice_value.to_s).to eq("SEQ_SCAN(authors)")
    end
  end
end
