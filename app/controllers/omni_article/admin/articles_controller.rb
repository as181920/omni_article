module OmniArticle
  class Admin::ArticlesController < Admin::BaseController
    before_action :add_article_index_breadcrumbs
    before_action :set_article, only: %i[show edit update destroy]
    before_action :set_tag_quick_inputs, only: %i[new edit]
    before_action :add_article_show_breadcrumb, only: %i[show edit]

    def index
      authorize [:omni_article, :admin, Article]
      @q = policy_scope([:omni_article, :admin, Article])
        .then { |scope| params[:q].is_a?(ActionController::Parameters) && params[:q][:s].present? ? scope : scope.order(id: :desc) }
        .ransack(params[:q])
      @articles = @q.result.with_attached_icon
        .select(:id, :uid, :title, :summary, :owner_type, :owner_id, :created_at, :updated_at)
        .page(params[:page]).per(params[:per] || 10)
    end

    def show
      authorize [:omni_article, :admin, @article]
    end

    def new
      @article = Article.new
      authorize [:omni_article, :admin, @article]
      add_breadcrumb t("omni_article.new"), %i[new admin article]
    end

    def edit
      authorize [:omni_article, :admin, @article]
      add_breadcrumb t("omni_article.edit"), [:edit, :admin, @article]
    end

    def create
      @article = Article.where(owner: UserAuthService.article_owner(current_user)).new(article_params)
      authorize [:omni_article, :admin, @article]

      if @article.save
        redirect_to [:admin, @article], notice: I18n.t("omni_article.flash.created_successfully")
      else
        redirect_back fallback_location: %i[new admin article], alert: @article.errors.full_messages
      end
    end

    def update
      authorize [:omni_article, :admin, @article]

      if @article.update(article_params)
        redirect_to [:admin, @article], notice: I18n.t("omni_article.flash.updated_successfully")
      else
        redirect_back fallback_location: %i[new admin article], alert: @article.errors.full_messages
      end
    end

    def destroy
      authorize [:omni_article, :admin, @article]

      if @article.destroy
        redirect_to %i[admin articles], notice: I18n.t("omni_article.flash.destroyed_successfully")
      else
        redirect_back fallback_location: [:admin, @article], alert: @article.errors.full_messages
      end
    end

    private

      def add_article_show_breadcrumb
        add_breadcrumb @article.title.presence || @article.id, [:admin, @article]
      end

      def add_article_index_breadcrumbs
        add_breadcrumb Article.model_name.human, [:admin, Article]
      end

      def set_article
        @article = Article.find(params[:id])
      end

      def article_params
        params.fetch(:article, {}).permit(
          :title, :summary, :template, :content,
          :icon, :tag_list,
          custom_settings: { ui: %i[list_display_style show_history_nav] }
        ).tap do |permitted_params|
          permitted_params[:tag_list] = permitted_params[:tag_list].to_s.split(/,|;|，|；|\s+/).compact_blank.join(",")
        end
      end

      def set_tag_quick_inputs
        @tag_quick_inputs = tag_quick_inputs_for(article_owner_for_form(@article))
      end

      def article_owner_for_form(article)
        article&.owner || UserAuthService.article_owner(current_user)
      end

      def tag_quick_inputs_for(owner)
        return [] if owner.blank?

        return owner.ext_info.content_quick_tags if owner.instance_of?(::TenantAuth::Tenant) && owner.ext_info&.content_quick_tags.present?

        Article.frequent_tag_list_for(owner:)
      end
  end
end
