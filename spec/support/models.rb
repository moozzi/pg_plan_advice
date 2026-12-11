require "active_record/connection_adapters/postgresql_adapter"

module Models
  class Author < ActiveRecord::Base
    has_many :posts
  end

  class Post < ActiveRecord::Base
    belongs_to :author
    belongs_to :commentable, polymorphic: true
    has_many :comments, class_name: "Note"
  end

  class Note < ActiveRecord::Base
  end
end
