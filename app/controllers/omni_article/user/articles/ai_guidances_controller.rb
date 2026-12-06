module OmniArticle
  class User::Articles::AiGuidancesController < User::BaseController
    include User::ArticleOwnerContext

    prepend_before_action :set_article_owner
    before_action :check_article_owner_presence, :check_tenant_state, :no_store, :check_guidance_request
    rate_limit to: Integer(ENV["diywp_ai_guidance_user_limit_per_minute"].presence || 12), within: 1.minute,
      by: -> { "#{current_tenant.id}:#{current_user.id}" }, scope: "content_search_ai_guidance", with: -> { unavailable(:too_many_requests) }
    rate_limit to: Integer(ENV["diywp_ai_guidance_tenant_limit_per_minute"].presence || 300), within: 1.minute,
      by: -> { current_tenant.id }, scope: "content_search_ai_guidance", name: "tenant", with: -> { unavailable(:too_many_requests) }

    def show
      respond_to do |format|
        format.html { render_guidance }
      end
    end

    def create
      respond_to do |format|
        format.html { render_guidance }
        format.json do
          @result = generate_guidance
          head :no_content unless @result
        end
      end
    end

    private

      def check_guidance_request
        if !current_tenant.ai_content_search_enabled?
          unavailable(:not_found)
        elsif !params[:tag].nil? && !params[:tag].is_a?(String)
          unavailable(:bad_request)
        end
      end

      def generate_guidance(&on_text)
        authorize [:omni_article, :user, Article], :search_guidance?
        articles = policy_scope([:omni_article, :user, Article]).where(owner: current_tenant)
        articles = articles.tagged_with(params[:tag]) if params[:tag].present?
        ArticleSearchAiGuidance.new(articles, params[:keyword]).perform(&on_text)
      end

      def render_guidance
        stream_id = params[:stream_id].to_s
        @result =
          if request.get? && stream_id.match?(/\Aomni-article-guidance-[0-9a-f]{24}\z/)
            stream_guidance(stream_id)
          else
            generate_guidance
          end
        render :show, layout: false
      end

      def stream_guidance(stream_id)
        text = +""
        last_sent_at = nil
        generate_guidance do |delta|
          remaining = ArticleSearchAiGuidance::GUIDANCE_LIMIT - text.length
          next unless remaining.positive?

          text << delta.first(remaining)
          now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          next if last_sent_at && now - last_sent_at < 0.15

          Turbo::StreamsChannel.broadcast_update_to(current_tenant, current_user, stream_id,
            target: stream_id, html: ERB::Util.html_escape(text))
          last_sent_at = now
        end
      end

      def unavailable(status)
        @error_status = status
        respond_to do |format|
          format.html { render :show, layout: false, status: }
          format.json { render :unavailable, status: }
        end
      end
  end
end
