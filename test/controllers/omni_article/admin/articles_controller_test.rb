require "test_helper"

module OmniArticle
  class Admin::ArticlesControllerTest < ActionDispatch::IntegrationTest
    include Engine.routes.url_helpers

    setup do
      @user = tenant_auth_users(:one)
      sign_in_as(@user)

      @article = omni_article_articles(:one)
      @owner = @user.tenant
      (@owner.ext_info || @owner.create_ext_info!).update!(content_quick_tags: [])
    end

    test "should get index" do
      get url_for(%i[admin articles])

      assert_response :success
      assert_select "a.btn-primary[href='#{new_admin_article_path}']", count: 1
      assert_select "div.table-responsive[data-controller='table-responsive'] table.table[data-table-responsive-target='table']", count: 1
    end

    test "index shows an optional thumbnail in the title column" do
      uncovered = Article.create!(owner: @owner, title: "Without a cover", content: "<p>Article</p>")

      get admin_articles_path

      assert_select "thead th", count: 7
      assert_select "tbody td:nth-child(2) img[width='40'][height='40'] + span", text: @article.title
      assert_select "tbody td:nth-child(2) span:only-child", text: uncovered.title
    end

    test "should get new" do
      get url_for(%i[new admin article])

      assert_response :success
    end

    test "should get new with summary and content fields" do
      get url_for(%i[new admin article])

      assert_select "form[action='#{admin_articles_path}'] input[type='text'][name='article[title]']", count: 1
      assert_select "textarea[name='article[summary]']", count: 1
      assert_select "textarea[name='article[content]'][data-form-target='richText']", count: 1
    end

    test "should get new with list display style field" do
      get url_for(%i[new admin article])

      assert_select "select[name='article[custom_settings][ui][list_display_style]']", count: 1
    end

    test "should get new with show history nav field" do
      get url_for(%i[new admin article])

      assert_select "input[type='checkbox'][name='article[custom_settings][ui][show_history_nav]']", count: 1
    end

    test "should get new with configured tag quick inputs" do
      (@owner.ext_info || @owner.create_ext_info!).update!(content_quick_tags: %w[文章 展讯])

      get url_for(%i[new admin article])

      assert_select "span.btn[data-action='click->form#quickInput']", text: "文章", count: 1
      assert_select "span.btn[data-action='click->form#quickInput']", text: "展讯", count: 1
    end

    test "should create admin_article" do
      assert_difference "Article.count", 1 do
        post admin_articles_path, params: { article: { summary: "SUMMARY", content: "FILLER" } }
      end

      record = Article.last

      assert_redirected_to admin_article_path(record)
      assert_equal I18n.t("omni_article.flash.created_successfully"), flash[:notice]
    end

    test "should create admin_article with summary" do
      post admin_articles_path, params: { article: { summary: "SUMMARY", content: "FILLER" } }

      record = Article.last

      assert_equal "SUMMARY", record.summary
    end

    test "should create admin_article with custom settings" do
      post admin_articles_path, params: { article: { content: "FILLER", custom_settings: { ui: { list_display_style: "large", show_history_nav: "1" } } } }

      assert_equal "large", Article.last.custom_settings.dig("ui", "list_display_style")
      assert_equal "1", Article.last.custom_settings.dig("ui", "show_history_nav")
    end

    test "should show article" do
      get admin_article_path(@article)

      assert_response :success
      assert_includes @response.body, @article.title
      assert_includes @response.body, @controller.view_context.render_rich_text(@article.content)
    end

    test "should use article title in breadcrumbs" do
      get admin_article_path(@article)

      assert_select "nav[aria-label='breadcrumb']", text: /#{Regexp.escape(@article.title)}/
    end

    test "should show article tag list" do
      @article.update tag_list: "abcdef,xxxyyy"

      get admin_article_path(@article)

      assert_includes @response.body, "abcdef"
      assert_includes @response.body, "xxxyyy"
    end

    test "should get edit" do
      get url_for([:edit, :admin, @article])

      assert_response :success
    end

    test "should get edit with summary and content fields" do
      get url_for([:edit, :admin, @article])

      assert_select "form[action='#{admin_article_path(@article)}'] input[type='text'][name='article[title]']", count: 1, value: @article.title
      assert_select "textarea[name='article[summary]']", text: @article.summary, count: 1
      assert_select "textarea[name='article[content]'][data-form-target='richText']", value: @article.content, count: 1
    end

    test "should get edit with selected list display style" do
      get url_for([:edit, :admin, @article])

      assert_select "select[name='article[custom_settings][ui][list_display_style]'] option[selected='selected'][value='small']", count: 1
    end

    test "should get edit with tag field" do
      get url_for([:edit, :admin, @article])

      assert_select "textarea[name='article[tag_list]'][data-action='form#validateField form#autoGrow form#autoSplit']",
        value: @article.tag_list,
        count: 1
    end

    test "should get edit with fallback tag quick inputs" do
      @article.update!(tag_list: "新闻,展会")
      Article.create!(owner: @owner, content: "FILLER", tag_list: "新闻,公告")

      get url_for([:edit, :admin, @article])

      assert_select "span.btn[data-action='click->form#quickInput']", text: "新闻", count: 1
      assert_select "span.btn[data-action='click->form#quickInput']", text: "公告", count: 1
      assert_select "span.btn[data-action='click->form#quickInput']", text: "展会", count: 1
    end

    test "should get edit with icon upload" do
      get url_for([:edit, :admin, @article])

      assert_select "form[action='#{admin_article_path(@article)}'] input[type='file'][name='article[icon]']", count: 1
      assert_select "form[action='#{admin_article_path(@article)}'] input[type='hidden'][name='article[icon]']",
        value: @article.icon.signed_id,
        count: 1
    end

    test "should update article" do
      assert_no_difference "Article.count" do
        patch admin_article_path(@article), params: {
          article: {
            title: "MODIFIED 2",
            summary: "MODIFIED SUMMARY",
            content: "<strong>MODIFIED 3</strong>"
          }
        }
      end

      assert_equal I18n.t("omni_article.flash.updated_successfully"), flash[:notice]
      assert_equal "MODIFIED 2", @article.reload.title
    end

    test "should update article summary" do
      patch admin_article_path(@article), params: {
        article: {
          title: "MODIFIED 2",
          summary: "MODIFIED SUMMARY",
          content: "<strong>MODIFIED 3</strong>"
        }
      }

      @article.reload

      assert_equal "MODIFIED SUMMARY", @article.summary
    end

    test "should show article summary" do
      get admin_article_path(@article)

      assert_includes @response.body, @article.summary
    end

    test "should show article list display style" do
      get admin_article_path(@article)

      assert_includes @response.body, OmniArticle::Article.human_attribute_name("list_display_style_values.small")
    end

    test "should update article tag list" do
      patch admin_article_path(@article), params: { article: { tag_list: "xxxxxx,yyyyyy" } }

      assert_equal %w[xxxxxx yyyyyy], @article.reload.tag_list
    end

    test "should update article list display style" do
      patch admin_article_path(@article), params: { article: { content: @article.content, custom_settings: { ui: { list_display_style: "large" } } } }

      assert_equal "large", @article.reload.custom_settings.dig("ui", "list_display_style")
    end

    test "should update article show history nav" do
      patch admin_article_path(@article), params: { article: { content: @article.content, custom_settings: { ui: { show_history_nav: "1" } } } }

      assert_equal "1", @article.reload.custom_settings.dig("ui", "show_history_nav")
    end

    test "should destroy admin_article" do
      assert_difference "Article.count", -1 do
        delete admin_article_path(@article)
      end

      assert_redirected_to admin_articles_path
      assert_equal I18n.t("omni_article.flash.destroyed_successfully"), flash[:notice]
    end
  end
end
