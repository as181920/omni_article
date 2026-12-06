require "test_helper"

module OmniArticle
  class ArticleSearchAiGuidanceTest < ActionDispatch::IntegrationTest
    setup do
      @tenant = tenant_auth_tenants(:one)
      (@tenant.ext_info || @tenant.build_ext_info).update!(ai_content_search_enabled: true)
      @user = user_auth_users(:one)
    end

    test "only the first six matching articles in the current tenant and tag supply the answer" do
      sign_in_as @user
      articles = 7.times.map { |i| article("P45A #{i}", tag: "additives") }
      article("P45A excluded tag", tag: "other")
      article("P45A excluded owner", tag: "additives", owner: @tenant.organization)
      article("Other model", tag: "additives")
      sources = articles.reverse.first(6)
      chat = mock_chat
      chat.expects(:ask).with do |payload|
        input = JSON.parse(payload)
        input.fetch("query") == "P45A" &&
          input.fetch("passages").map { |item| item.values_at("title", "content") } == sources.map { |source| [source.title, "Used for coatings"] }
      end.returns(Data.define(:content).new("Use it for coatings."))

      post guidance_path, params: { keyword: " P45A ", tag: "additives" }, as: :json

      assert_response :ok
      assert_equal "Use it for coatings.", response.parsed_body.fetch("guidance")
      assert_equal sources.map { |source| [source.title, "article", omni_article.article_path(source.uid)] },
        response.parsed_body.fetch("sources").map { |source| source.values_at("title", "source_type", "url") }
    end

    test "article search is public and generating its AI guidance requires login and the tenant setting" do
      RubyLLM.expects(:context).never
      post guidance_path, params: { keyword: "P45A" }, as: :json

      assert_response :unauthorized

      sign_in_as @user
      @tenant.ext_info.update!(ai_content_search_enabled: false)
      post guidance_path, params: { keyword: "P45A" }, as: :json

      assert_response :not_found
      assert_predicate response.parsed_body.dig("error", "message"), :present?
    end

    test "invalid filters, blank keywords and missing matches do not fall back to all articles" do
      sign_in_as @user
      article("P45A", tag: "hardware")
      RubyLLM.expects(:context).never

      post guidance_path, params: { keyword: "P45A", tag: ["hardware"] }, as: :json

      assert_response :bad_request
      post guidance_path, params: { keyword: "  " }, as: :json

      assert_response :no_content
      post guidance_path, params: { keyword: "P45A", tag: "other" }, as: :json

      assert_response :no_content
    end

    test "a transport timeout returns no answer and the matching articles remain searchable" do
      sign_in_as @user
      example = article("P45A", tag: "additives")
      mock_chat.expects(:ask).raises(Faraday::TimeoutError, "timeout")
      post guidance_path, params: { keyword: "P45A" }, as: :json

      assert_response :no_content
      get omni_article.user_tenant_articles_path(@tenant.uid), params: { keyword: "P45A" }

      assert_select "a[href=?]", omni_article.article_path(example.uid)
    end

    test "the frame streams to the signed-in user and renders the final answer with source links" do
      sign_in_as @user
      example = article("P45A", tag: "additives")
      stream = "omni-article-guidance-#{SecureRandom.hex(12)}"
      answer = Data.define(:content).new("P45A <sample>")
      mock_chat.expects(:ask).yields(answer).returns(answer)
      Turbo::StreamsChannel.expects(:broadcast_update_to).with(@tenant, @user, stream, target: stream, html: "P45A &lt;sample&gt;")

      get guidance_path, params: { keyword: "P45A", stream_id: stream }, headers: { "Turbo-Frame" => "omni-article-search-guidance" }

      assert_response :ok
      assert_select "turbo-frame#omni-article-search-guidance p", text: answer.content
      assert_select "turbo-frame#omni-article-search-guidance a[href=?]", omni_article.article_path(example.uid)
    end

    test "user and tenant rate limits apply across both guidance request methods" do
      sign_in_as @user
      RubyLLM.expects(:context).never
      controller = User::Articles::AiGuidancesController
      store = controller.cache_store
      user_key = "rate-limit:content_search_ai_guidance:#{@tenant.id}:#{@user.id}"
      tenant_key = "rate-limit:content_search_ai_guidance:tenant:#{@tenant.id}"
      user_limit = Integer(ENV["diywp_ai_guidance_user_limit_per_minute"].presence || 12)
      tenant_limit = Integer(ENV["diywp_ai_guidance_tenant_limit_per_minute"].presence || 300)

      [[user_key, user_limit], [tenant_key, tenant_limit]].each do |key, limit|
        store.delete(user_key)
        store.delete(tenant_key)
        store.write(key, limit - 1, expires_in: 1.minute)
        get guidance_path

        assert_response :ok
        post guidance_path, as: :json

        assert_response :too_many_requests
        assert_predicate response.parsed_body.dig("error", "message"), :present?
      end
    ensure
      store.delete(user_key)
      store.delete(tenant_key)
    end

    private

      def guidance_path
        omni_article.user_tenant_article_ai_guidance_path(@tenant.uid)
      end

      def article(title, tag:, owner: @tenant)
        Article.create!(owner:, title:, tag_list: tag, content: "<p>Used for coatings</p>")
      end

      def mock_chat
        chat = mock("article guidance")
        chat.expects(:with_instructions).returns(chat)
        RubyLLM.expects(:context).returns(stub(chat:))
        chat
      end
  end
end
