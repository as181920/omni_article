module OmniArticle
  module RichTextHelper
    def omni_article_show_detail_title?(article)
      return false if article.title.blank?
      return true unless article.content.to_s.match?(/<h[1-6]\b/i)

      fragment = Nokogiri::HTML5.fragment(article.content)
      first_text = fragment.xpath(".//text()").find { |node| node.content.present? }
      heading = first_text&.ancestors&.find { |node| node.name.match?(/\Ah[1-6]\z/) }
      heading.nil? || heading.text.squish != article.title.squish
    end

    def rich_text_image_upload_url
      {
        "TenantAuth::User" => tenant_auth.shared_image_uploads_path
      }[current_user.class.name]
    end

    def rich_text_image_list_url
      {
        "TenantAuth::User" => tenant_auth.shared_image_uploads_path(format: :json)
      }[current_user.class.name]
    end
  end
end
