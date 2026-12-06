module OmniArticle
  class User::ArticlePolicy < ApplicationPolicy
    def index?
      true
    end

    def show?
      true
    end

    def search_guidance?
      user.present?
    end

    class Scope < ApplicationPolicy::Scope
      def resolve
        scope.all
      end
    end
  end
end
