module PgPlanAdvice
  module AR
    class Resolver
      def initialize(model)
        @model = model
      end

      def resolve(item)
        name = case item
               when Class  then model_table(item)
               when Symbol then association_table(item) || item.to_s
               when String then item
               else invalid!(item)
               end

        Ast::Target.new(alias_name: name)
      end

      private

      def model_table(model)
        invalid!(model, "is not an ActiveRecord model") unless model < ::ActiveRecord::Base

        model.table_name
      end

      def association_table(name)
        reflection = @model.reflect_on_association(name)
        return unless reflection

        invalid!(name, "is a polymorphic association") if reflection.polymorphic?

        reflection.klass.table_name
      end

      def invalid!(item, reason = nil)
        raise InvalidAdviceError, ["Invalid advice target: #{item.inspect}", reason].compact.join(" ")
      end
    end
  end
end
