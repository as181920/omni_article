module OmniArticle
  class User::OwnerArticlesController < User::BaseController
    include User::ArticleOwnerContext

    skip_before_action :authenticate

    before_action :set_article_owner, :check_article_owner_presence
    before_action :check_tenant_state
    before_action :set_article, :check_article_presence, only: %i[show]

    def index
      articles = policy_scope([:omni_article, :user, Article]).where(owner: article_owner)
      @tags = articles.frequent_tag_list_for(owner: article_owner, limit: nil) if request.format.html? && !turbo_frame_request?
      @q = articles
        .then { |scope| params[:tag].present? ? scope.tagged_with(params[:tag]) : scope }
        .then { |scope| params[:q].is_a?(ActionController::Parameters) && params[:q][:s].present? ? scope : scope.order(id: :desc) }
        .ransack(params[:q])
      @articles = @q.result.with_attached_icon.page(params[:page]).per(params[:per] || 10)

      render "omni_article/user/articles/index"
    end

    def show
      authorize [:omni_article, :user, @article]
      render "omni_article/user/articles/show"
    end

    private

      def set_article
        @article = policy_scope([:omni_article, :user, Article]).find_by(uid: params[:uid], owner: article_owner)
      end
  end
end
