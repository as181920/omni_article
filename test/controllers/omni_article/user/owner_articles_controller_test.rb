require "test_helper"

module OmniArticle
  class User::OwnerArticlesControllerTest < ActionDispatch::IntegrationTest
    include Engine.routes.url_helpers

    setup do
      @article = omni_article_articles(:one)
      @organization_article = omni_article_articles(:two)
      @tenant = tenant_auth_tenants(:one)
      @organization = organization_auth_organizations(:one)
    end

    test "should get tenant article index" do
      get user_tenant_articles_path(@tenant.uid)

      assert_response :success
    end

    test "should render tenant article index fields" do
      get user_tenant_articles_path(@tenant.uid)

      assert_includes @response.body, @article.title
      assert_includes @response.body, @article.summary
      assert_not_includes @response.body, @organization_article.title
    end

    test "should filter tenant article index by tag" do
      @article.update!(tag_list: "news")
      @organization_article.update!(tag_list: "platform")

      get user_tenant_articles_path(@tenant.uid), params: { tag: "news" }

      assert_response :success
    end

    test "anonymous keyword search ranks title before summary and respects owner, tag and explicit sorting" do
      @article.update!(title: "Aqua 20%", tag_list: "series")
      summary_match = Article.create!(owner: @tenant, title: "Additive", summary: "AQUA 20%", content: "Detail", tag_list: "series")
      Article.create!(owner: @tenant, title: "Aqua 200", content: "Detail", tag_list: "series")
      Article.create!(owner: @tenant, title: "Aqua 20% other", content: "Detail", tag_list: "other")
      @organization_article.update!(title: "Aqua 20% org", tag_list: "series")
      query = { keyword: " aqua 20% ", tag: "series" }
      get user_tenant_articles_path(@tenant.uid), params: query, as: :json

      assert_equal [@article.uid, summary_match.uid], response.parsed_body.pluck("uid")

      get user_tenant_articles_path(@tenant.uid), params: query.merge(q: { s: "title asc" }), as: :json

      assert_equal [summary_match.uid, @article.uid], response.parsed_body.pluck("uid")

      get user_organization_articles_path(@organization.uid), params: query, as: :json

      assert_equal [@organization_article.uid], response.parsed_body.pluck("uid")
    end

    test "search form preserves the current keyword and category and starts from the first page" do
      path = user_tenant_articles_path(@tenant.uid)
      get path, params: { keyword: "Primer", tag: "series", page: 2, categories: "expanded" }

      assert_select "form[role=search][method=get][action=?] input[type=search][name=keyword][value=Primer]", path
      assert_select "form input[type=hidden][name=tag][value=series]"
      assert_select "form input[name=page], form input[name=categories]", count: 0
    end

    test "keyword and category survive lazy pagination and switching categories" do
      @article.update!(title: "Primer", tag_list: "series")
      Article.create!(owner: @tenant, title: "Primer II", content: "Detail", tag_list: "series")
      path = user_tenant_articles_path(@tenant.uid)
      query = { keyword: "Primer", tag: "series", per: 1 }
      get path, params: query.merge(categories: "expanded")

      assert_select "nav a[href=?]", user_tenant_articles_path(@tenant.uid, query.except(:tag)), text: I18n.t("omni_article.all_categories")
      assert_select "turbo-frame[loading=lazy][src=?]", user_tenant_articles_path(@tenant.uid, query.merge(page: 2))

      get path, params: query.merge(page: 2), headers: { "Turbo-Frame" => "owner_articles_page_2" }

      assert_select "turbo-frame#owner_articles_page_2 .article-card-title", text: @article.title
    end

    test "empty results can broaden the category or clear the keyword" do
      path = user_tenant_articles_path(@tenant.uid)
      get path, params: { keyword: "Primer", tag: "series" }

      assert_select "p", text: I18n.t("omni_article.no_search_matches")
      assert_select "a[href=?]", user_tenant_articles_path(@tenant.uid, keyword: "Primer"), text: I18n.t("omni_article.search_all_categories")

      get path, params: { keyword: "Primer" }

      assert_select "a[href=?]", path, text: I18n.t("omni_article.clear_search")
    end

    test "blank keyword preserves ordinary browsing" do
      get user_tenant_articles_path(@tenant.uid), params: { keyword: "  " }

      assert_select ".article-card-title", text: @article.title
    end

    test "signed-in search loads article guidance only on the first page of matching tenant articles" do
      @tenant.create_ext_info!(ai_content_search_enabled: true)
      @article.update!(title: "Primer", tag_list: "series")
      Article.create!(owner: @tenant, title: "Primer II", content: "Detail", tag_list: "series")
      sign_in_as user_auth_users(:one)
      path = user_tenant_articles_path(@tenant.uid)
      query = { keyword: "Primer", tag: "series", per: 1 }

      get path, params: query

      frame = css_select("turbo-frame#omni-article-search-guidance").sole
      url = URI.parse(frame["src"])

      assert_equal user_tenant_article_ai_guidance_path(@tenant.uid), url.path
      assert_equal [query[:keyword], query[:tag]], Rack::Utils.parse_query(url.query).values_at("keyword", "tag")

      get path, params: query.merge(page: 2)

      assert_select "section.article-search-guidance", count: 0
    end

    test "article guidance is omitted for an empty search result or an organization" do
      @tenant.create_ext_info!(ai_content_search_enabled: true)
      sign_in_as user_auth_users(:one)
      get user_tenant_articles_path(@tenant.uid), params: { keyword: "Nothing here" }

      assert_select "section.article-search-guidance", count: 0

      get user_organization_articles_path(@organization.uid), params: { keyword: @organization_article.title }

      assert_select "section.article-search-guidance", count: 0
    end

    test "anonymous searches and tenants with AI disabled do not request guidance" do
      @tenant.create_ext_info!(ai_content_search_enabled: true)
      path = user_tenant_articles_path(@tenant.uid)
      query = { keyword: @article.title }

      get path, params: query

      assert_select "turbo-frame#omni-article-search-guidance", count: 0

      @tenant.ext_info.update!(ai_content_search_enabled: false)
      sign_in_as user_auth_users(:one)
      get path, params: query

      assert_select "section.article-search-guidance", count: 0
    end

    test "category back links use EasyStyle with the owner's directory as the fallback" do
      [user_tenant_articles_path(@tenant.uid), user_organization_articles_path(@organization.uid)].each do |path|
        get path, params: { tag: "products", keyword: "Primer", page: 2 }, headers: { "Referer" => "http://www.example.com/diywp/catalog" }

        assert_select "header a[data-controller=back-link][data-back-link-referrer-value=true][href=?][aria-label=?]",
          "#{path}?keyword=Primer", I18n.t("omni_article.back")
      end
    end

    test "tag navigation is scoped to the owner and resets pagination" do
      @article.update!(tag_list: "news")
      @organization_article.update!(tag_list: "internal")
      get user_tenant_articles_path(@tenant.uid), params: { tag: "news", page: 2 }

      assert_select "nav a[aria-current=page][href=?]", user_tenant_articles_path(@tenant.uid, tag: "news"), text: "news"
      assert_select "nav a[href=?]", user_tenant_articles_path(@tenant.uid), text: I18n.t("omni_article.all_categories")
      assert_select "nav a", text: "internal", count: 0
    end

    test "the directory starts expanded and a category entry can request the same view" do
      @article.update!(tag_list: %w[first second third fourth])
      path = user_tenant_articles_path(@tenant.uid)

      get path

      assert_select ".article-directory-more[open]"

      get path, params: { tag: "first", categories: "expanded" }

      assert_select ".article-directory-more[open]"
      assert_select "nav a[href*=categories]", count: 0
    end

    test "search results and later pages start with categories collapsed" do
      @article.update!(tag_list: %w[first second third fourth])
      path = user_tenant_articles_path(@tenant.uid)

      get path, params: { keyword: @article.title }

      assert_select ".article-directory-more:not([open])"

      get path, params: { page: 2 }

      assert_select ".article-directory-more:not([open])"
    end

    test "popular categories remain visible and the selected category titles the results" do
      @article.update!(tag_list: (1..12).map { |n| "series-#{n}" })
      Article.create!(owner: @tenant, title: "Another article", content: "Content", tag_list: "series-8")

      get user_tenant_articles_path(@tenant.uid), params: { tag: "series-9" }

      assert_select ".article-directory-tabs a:nth-child(2)", text: "series-8"
      assert_select "nav + h2.article-directory-result-title", text: "series-9"
      assert_select "details:not([open]) a", count: 9
    end

    test "the expanded category grid highlights the selection and the result title precedes the articles" do
      @article.update!(tag_list: %w[alpha beta delta gamma theta zeta])
      get user_tenant_articles_path(@tenant.uid), params: { tag: "theta", categories: "expanded" }

      assert_select "h2.article-directory-result-title + turbo-frame#owner_articles_page_1"
      assert_equal %w[gamma theta zeta], css_select("details[open] summary + .article-directory-options a").map(&:text)
      assert_select ".article-directory-options a[aria-current=page]", text: "theta", count: 1
    end

    test "should render filtered tenant article index by tag" do
      @article.update!(tag_list: "news")
      @organization_article.update!(tag_list: "platform")

      get user_tenant_articles_path(@tenant.uid), params: { tag: "news" }

      assert_includes @response.body, @article.title
      assert_not_includes @response.body, @organization_article.title
    end

    test "should get tenant article index as json" do
      get user_tenant_articles_path(@tenant.uid), as: :json

      assert_response :success
    end

    test "should render tenant article index json fields" do
      get user_tenant_articles_path(@tenant.uid), as: :json

      assert_equal @article.uid, @response.parsed_body.dig(0, "uid")
      assert_equal @article.summary, @response.parsed_body.dig(0, "summary")
      assert_equal @article.custom_settings.dig("ui", "list_display_style"), @response.parsed_body.dig(0, "list_display_style")
    end

    test "should get organization article index" do
      get user_organization_articles_path(@organization.uid)

      assert_response :success
    end

    test "should render organization article index fields" do
      get user_organization_articles_path(@organization.uid)

      assert_includes @response.body, @organization_article.title
      assert_not_includes @response.body, @article.title
    end

    test "should get organization article index as json" do
      get user_organization_articles_path(@organization.uid), as: :json

      assert_response :success
    end

    test "should render organization article index json fields" do
      get user_organization_articles_path(@organization.uid), as: :json

      assert_equal @organization_article.uid, @response.parsed_body.dig(0, "uid")
      assert_equal @organization_article.summary, @response.parsed_body.dig(0, "summary")
      assert_equal @organization_article.custom_settings.dig("ui", "list_display_style"), @response.parsed_body.dig(0, "list_display_style")
    end

    test "tenant article JSON serves original content to visitors" do
      original_content = '<table style="width: 4000px"><tr><td>Value</td></tr></table><form>Hidden</form>'
      @article.update!(content: original_content)

      get user_tenant_article_path(@tenant.uid, @article.uid), as: :json

      assert_response :success
      assert_equal original_content, response.parsed_body.fetch("content")
    end

    test "should render tenant article owner route json fields" do
      get user_tenant_article_path(@tenant.uid, @article.uid), as: :json

      assert_equal @article.uid, @response.parsed_body["uid"]
      assert_equal @article.summary, @response.parsed_body["summary"]
      assert_equal @article.custom_settings.dig("ui", "list_display_style"), @response.parsed_body["list_display_style"]
    end

    test "article JSON is scoped to the requested owner" do
      [@organization_article.uid, "missing"].each do |uid|
        get user_tenant_article_path(@tenant.uid, uid), as: :json

        assert_response :not_found
        assert_equal({ "error" => { "message" => I18n.t("omni_article.article_not_found") } }, response.parsed_body)
      end
    end

    test "an unresolved article shows the existing unavailable page with a not found status" do
      get user_tenant_article_path(@tenant.uid, @organization_article.uid)

      assert_response :not_found
      assert_includes response.body, I18n.t("omni_article.not_exist")
    end

    test "should show organization article from owner route as json" do
      get user_organization_article_path(@organization.uid, @organization_article.uid), as: :json

      assert_response :success
    end

    test "should render organization article owner route json fields" do
      get user_organization_article_path(@organization.uid, @organization_article.uid), as: :json

      assert_equal @organization_article.uid, @response.parsed_body["uid"]
      assert_equal @organization_article.summary, @response.parsed_body["summary"]
      assert_equal @organization_article.custom_settings.dig("ui", "list_display_style"), @response.parsed_body["list_display_style"]
    end
  end
end
