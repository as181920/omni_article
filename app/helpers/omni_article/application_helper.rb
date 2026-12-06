module OmniArticle
  module ApplicationHelper
    def omni_article_cover_thumbnail_url(icon)
      cdn_url(icon.variable? ? icon.variant(resize_to_fill: [80, 80]) : icon)
    end

    def article_list_url(owner)
      case owner
      when TenantAuth::Tenant
        user_tenant_articles_url(owner.uid)
      when OrganizationAuth::Organization
        user_organization_articles_url(owner.uid)
      else
        raise ActiveRecord::RecordNotFound
      end
    end
  end
end
